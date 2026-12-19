import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Locale;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/l10n/app_localizations.dart';
import '../receiver/receiver_identity.dart';
import '../receiver/receiver_name_probe.dart';
import '../receiver/receiver_names.dart';
import 'dlna_name_conflict_monitor.dart';
import 'dlna_protocol.dart';
import 'dlna_discovery_address.dart';
import 'dlna_player_bridge.dart';
import 'dlna_fallback_player.dart';

part 'dlna_renderer_playback.dart';
part 'dlna_renderer_name.dart';
part 'dlna_renderer_pin.dart';
part 'dlna_renderer_control.dart';
part 'dlna_renderer_discovery.dart';
part 'dlna_renderer_conflicts.dart';

/// 桌面 DLNA MediaRenderer：SSDP 发现、UPnP 控制与原生播放器生命周期。
class DlnaRendererService extends ChangeNotifier {
  DlnaRendererService._({
    required this._nativePlayer,
    int httpPort = _defaultHttpPort,
    bool discovery = true,
    String? uuid,
    DlnaFallbackPlayer? fallback,
    this._stopWindowDelay = const Duration(seconds: 5),
  }) : _configuredHttpPort = httpPort,
       _discoveryEnabled = discovery,
       _configuredUuid = uuid {
    _fallback =
        fallback ??
        DlnaFallbackPlayer(
          onStopped: () {
            _endMediaSession();
          },
          onFailed: (detail) {
            _transportState = 'STOPPED';
            _playbackError = detail;
            debugPrint('[DLNA] libmpv playback failed: $detail');
            _notifyControlChange();
            unawaited(_notifySubscribers());
          },
          onAction: _handlePlaybackAction,
          onPinChanged: (pinned) => _alwaysOnTop = pinned,
        );
    _player.setMethodCallHandler((call) async {
      if (call.method == 'playerStopped') {
        final arguments = call.arguments;
        if (arguments is Map && arguments['generation'] == _mediaGeneration) {
          _endMediaSession();
        }
      } else if (call.method == 'playerFailed') {
        final arguments = call.arguments;
        if (arguments is Map && arguments['generation'] == _mediaGeneration) {
          await _handleNativeFailure(
            '${arguments['detail']}',
            arguments['generation'] as int,
          );
        }
      } else if (call.method == 'playbackAction') {
        await _handlePlaybackAction(call.arguments);
      } else if (call.method == 'pinChanged' && call.arguments is bool) {
        _alwaysOnTop = call.arguments as bool;
      }
    });
  }

  @visibleForTesting
  DlnaRendererService.forTest({
    bool nativePlayer = true,
    DlnaFallbackPlayer? fallback,
    Duration stopWindowDelay = const Duration(seconds: 5),
    String uuid = DlnaProtocol.uuid,
  }) : this._(
         nativePlayer: nativePlayer,
         httpPort: 0,
         discovery: false,
         uuid: uuid,
         fallback: fallback,
         stopWindowDelay: stopWindowDelay,
       );

  // 只有 macOS Runner 注册了 DLNA 原生播放器。
  /// macOS 使用原生播放器，Linux 与 Windows 通过 media_kit 打开独立播放窗口。
  static bool get isSupported => Platform.isMacOS || Platform.isWindows || Platform.isLinux;
  static final instance = DlnaRendererService._(nativePlayer: Platform.isMacOS);
  final bool _nativePlayer;
  static const _player = DlnaPlayerBridge.channel;
  static final _multicast = InternetAddress('239.255.255.250');
  static const _defaultHttpPort = 18583;
  final int _configuredHttpPort;
  final bool _discoveryEnabled;
  final String? _configuredUuid;
  final Duration _stopWindowDelay;

  late final DlnaFallbackPlayer _fallback;

  HttpServer? _http;
  RawDatagramSocket? _ssdp;
  StreamSubscription<RawSocketEvent>? _ssdpSubscription;
  Timer? _advertiseTimer;
  Timer? _stopWindowTimer;
  Timer? _nameSearchTimer;
  final Set<Timer> _nameSearchRetries = {};
  DlnaNameConflictMonitor? _nameMonitor;
  Future<void> Function(String, String)? _onNameConflict;
  Future<void>? _nameChange;
  int _discoveryGeneration = 0;
  int _nameGeneration = 0;
  String _baseServerName = DlnaProtocol.serverName;
  bool _starting = false;
  Future<void>? _fallbackOperation;
  int? _openingFallbackGeneration;
  Future<void>? _playerReset;
  bool _dashSource = false;
  bool _alwaysOnTop = false;
  bool _muted = false;
  double _volume = 1;
  String get _serverHeader => Platform.isWindows
      ? 'Windows/10.0 UPnP/1.0 AnyDeck/1.0'
      : Platform.isLinux
      ? 'Linux/1.0 UPnP/1.0 AnyDeck/1.0'
      : 'macOS/1.0 UPnP/1.0 AnyDeck/1.0';
  Future<void>? _controlOperation;
  int _mediaGeneration = 0;
  int? _pendingPlatinumPlayGeneration;
  String _serverName = DlnaProtocol.serverName;
  String _uuid = DlnaProtocol.uuid;
  String _loadingText = '';
  String? _currentUrl;
  String _currentMetadata = '';
  String _transportState = 'NO_MEDIA_PRESENT';
  String? _error;
  String? _playbackError;
  final Map<String, _DlnaSubscription> _subscriptions = {};
  final Map<String, ({Future<InternetAddress?> address, DateTime expires})>
  _discoveryAddressCache = {};
  int _nextSubscription = 0;

  bool get isRunning => _http != null && (_ssdp != null || !_discoveryEnabled);
  int get httpPort => _http?.port ?? _configuredHttpPort;
  bool get isBusy => _starting;
  String? get error => _error;

  /// 当前媒体的播放错误，与接收服务的启动错误分开。
  String? get playbackError => _playbackError;
  bool get hasActiveMedia => _currentUrl != null;
  void _notifyNameChange() => notifyListeners();
  void _notifyControlChange() {
    unawaited(_syncPlaybackControls());
    notifyListeners();
  }

  /// 用户关窗或 Stop 等待期结束后清除会话；下一次投屏需重新设置媒体地址。
  void _endMediaSession() {
    _stopWindowTimer?.cancel();
    _stopWindowTimer = null;
    _mediaGeneration++;
    _pendingPlatinumPlayGeneration = null;
    _currentUrl = null;
    _alwaysOnTop = false;
    _currentMetadata = '';
    _dashSource = false;
    _transportState = 'NO_MEDIA_PRESENT';
    _playbackError = null;
    _notifyControlChange();
    unawaited(_notifySubscribers());
  }

  /// 播放窗口的加载文案由主窗口当前语言提供。
  Future<void> setLoadingText(String value) async {
    if (_loadingText == value) return;
    _loadingText = value;
    if (_nativePlayer) await _player.invokeMethod<void>('setLoadingText', value);
    if (_fallback.hasWindow) {
      await _fallback.invoke<bool>('dlnaSetLoadingText', value);
    }
  }

  Future<void> start() async {
    if (isRunning || _starting) return;
    if (!isSupported) {
      throw UnsupportedError('DLNA receiver unavailable');
    }
    _starting = true;
    _error = null;
    notifyListeners();
    try {
      // 正式广播前加载本机持久身份，重启和改名都不改变 UDN。
      _uuid = _configuredUuid ?? (await ReceiverIdentity.load()).uuid;
      final server = await HttpServer.bind(
        InternetAddress.anyIPv4,
        _configuredHttpPort,
      );
      _http = server;
      server.listen(_serve, onError: (Object error) => _error = '$error');
      _startNameMonitor();
      if (!_discoveryEnabled) return;
      final socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        1900,
        reuseAddress: true,
        reusePort: !Platform.isWindows,
      );
      _ssdp = socket;
      socket.broadcastEnabled = true;
      socket.multicastLoopback = false;
      for (final interface in await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      )) {
        try {
          socket.joinMulticast(_multicast, interface);
        } catch (error) {
          debugPrint('[DLNA] multicast on ${interface.name}: $error');
        }
      }
      _ssdpSubscription = socket.listen((event) {
        if (event == RawSocketEvent.read) {
          Datagram? datagram;
          while ((datagram = socket.receive()) != null) {
            _handleSearch(datagram!);
          }
        }
      });
      await _advertise(alive: true);
      _startNameSearches();
      _advertiseTimer = Timer.periodic(
        const Duration(minutes: 4),
        (_) => unawaited(_advertise(alive: true)),
      );
    } catch (error) {
      _error = '$error';
      debugPrint('[DLNA] receiver start failed: $error');
      await stop();
      rethrow;
    } finally {
      _starting = false;
      notifyListeners();
    }
  }

  Future<void> stop() async {
    _stopNameMonitoring();
    _stopWindowTimer?.cancel();
    _stopWindowTimer = null;
    _advertiseTimer?.cancel();
    _advertiseTimer = null;
    if (_ssdp != null) await _advertise(alive: false);
    await _ssdpSubscription?.cancel();
    _ssdpSubscription = null;
    _ssdp?.close();
    _ssdp = null;
    await _http?.close(force: true);
    _http = null;
    _currentUrl = null;
    _alwaysOnTop = false;
    _currentMetadata = '';
    _mediaGeneration++;
    _dashSource = false;
    _transportState = 'NO_MEDIA_PRESENT';
    _playbackError = null;
    _subscriptions.clear();
    _discoveryAddressCache.clear();
    try {
      await _resetPlayers(keepWindow: false);
    } catch (error) {
      debugPrint('[DLNA] stop player failed: $error');
    }
    notifyListeners();
  }

  /// 切源只清空画面；真正结束投屏时才销毁窗口。
  Future<void> _resetPlayers({
    required bool keepWindow,
    int? expectedGeneration,
  }) async {
    final previous = _playerReset;
    final operation = () async {
      if (previous != null) await previous;
      if (expectedGeneration != null &&
          expectedGeneration != _mediaGeneration) {
        return;
      }
      if (keepWindow) {
        await _fallback.prepare();
        if (_nativePlayer) await _player.invokeMethod<void>('prepare', _loadingText);
      } else {
        await _fallback.stop();
        if (_nativePlayer) await _player.invokeMethod<void>('close');
      }
    }();
    _playerReset = operation;
    try {
      await operation;
    } finally {
      if (identical(_playerReset, operation)) _playerReset = null;
    }
  }

  Future<void> _serve(HttpRequest request) async {
    final response = request.response;
    response.headers.set('Server', _serverHeader);
    try {
      final path = request.uri.path;
      debugPrint(
        '[DLNA] HTTP ${request.method} $path from=${request.connectionInfo?.remoteAddress.address}',
      );
      if (request.method == 'GET' && path == '/device.xml') {
        final authority = request.headers.value(HttpHeaders.hostHeader) ?? '';
        final host = Uri.tryParse('http://$authority')?.host ?? '';
        // 部分控制端请求设备描述时会省略 Host 端口，控制地址仍须指向接收服务。
        final baseUrl = Uri(
          scheme: 'http',
          host: host.isEmpty ? InternetAddress.loopbackIPv4.address : host,
          port: request.connectionInfo?.localPort ?? httpPort,
        );
        _writeXml(
          response,
          DlnaProtocol.deviceDescription(
            baseUrl.toString(),
            name: _serverName,
            deviceUuid: _uuid,
          ),
        );
      } else if (request.method == 'GET' &&
          [
            '/avtransport.xml',
            '/rendering.xml',
            '/connection.xml',
          ].contains(path)) {
        _writeXml(
          response,
          DlnaProtocol.serviceDescription(path.substring(1, path.length - 4)),
        );
      } else if (request.method == 'POST' && path.endsWith('/control')) {
        await _control(request);
      } else if (request.method == 'SUBSCRIBE' && path.endsWith('/event')) {
        final previousSid = request.headers.value('SID');
        if (previousSid != null && _subscriptions.containsKey(previousSid)) {
          _subscriptions[previousSid]!.expires = DateTime.now().add(
            const Duration(minutes: 5),
          );
          response.headers.set('SID', previousSid);
          response.headers.set('TIMEOUT', 'Second-300');
        } else {
          final rawCallback = request.headers.value('CALLBACK');
          final callback = rawCallback == null
              ? null
              : Uri.tryParse(rawCallback.replaceAll(RegExp(r'[<>]'), ''));
          final remote = request.connectionInfo?.remoteAddress.address;
          if (callback == null ||
              callback.scheme != 'http' ||
              callback.host != remote) {
            response.statusCode = HttpStatus.preconditionFailed;
          } else {
            final sid = 'uuid:$_uuid-${++_nextSubscription}';
            _subscriptions[sid] = _DlnaSubscription(callback, path);
            response.headers.set('SID', sid);
            response.headers.set('TIMEOUT', 'Second-300');
            unawaited(
              Future<void>.delayed(
                const Duration(milliseconds: 100),
                () => _notifySubscribers(),
              ),
            );
          }
        }
      } else if (request.method == 'UNSUBSCRIBE' && path.endsWith('/event')) {
        _subscriptions.remove(request.headers.value('SID'));
        response.statusCode = HttpStatus.ok;
      } else {
        response.statusCode = HttpStatus.notFound;
      }
    } catch (error) {
      debugPrint('[DLNA] request failed: $error');
      response.statusCode = HttpStatus.internalServerError;
    } finally {
      await response.close();
    }
  }

  Future<void> _control(HttpRequest request) async {
    final response = request.response;
    final body = await utf8.decoder.bind(request).join();
    if (body.length > 1024 * 1024 ||
        body.contains('<!DOCTYPE') ||
        body.contains('<!ENTITY')) {
      response.statusCode = HttpStatus.badRequest;
      return;
    }
    final service = request.uri.path.split('/')[1];
    final type = switch (service) {
      'avtransport' => DlnaProtocol.transportType,
      'rendering' => DlnaProtocol.renderingType,
      'connection' => DlnaProtocol.connectionType,
      _ => '',
    };
    final soapAction =
        request.headers.value('SOAPACTION')?.replaceAll('"', '').trim() ?? '';
    final action = soapAction.split('#').last;
    if ([
      'SetAVTransportURI',
      'Play',
      'Pause',
      'Stop',
      'Seek',
      'GetProtocolInfo',
    ].contains(action)) {
      debugPrint('[DLNA] SOAP $service/$action');
    }
    if (type.isEmpty || !soapAction.startsWith(type) || action.isEmpty) {
      response.statusCode = HttpStatus.badRequest;
      return;
    }
    final values = await _dispatch(
      action,
      body,
      userAgent: request.headers.value(HttpHeaders.userAgentHeader),
    );
    final payload = values == null
        ? DlnaProtocol.soapFault
        : DlnaProtocol.soapResponse(type, action, values);
    if (values == null) {
      response.statusCode = HttpStatus.internalServerError;
    }
    _writeXml(response, payload);
  }

  /// 描述与 SOAP 统一使用 UTF-8 字节长度，兼容不解析 chunked 的控制端。
  void _writeXml(HttpResponse response, String xml) {
    final bytes = utf8.encode(xml);
    response.headers.contentType = ContentType('text', 'xml', charset: 'utf-8');
    response.contentLength = bytes.length;
    response.add(bytes);
  }

  Future<void> _notifySubscribers({bool renderingOnly = false}) async {
    final now = DateTime.now();
    _subscriptions.removeWhere(
      (_, subscription) => subscription.expires.isBefore(now),
    );
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
    try {
      for (final entry in _subscriptions.entries.toList()) {
        try {
          final state = entry.value;
          if (renderingOnly && !state.path.startsWith('/rendering/')) continue;
          final volume = state.path.startsWith('/rendering/')
              ? await _initialVolume()
              : 1.0;
          final lastChange = state.path.startsWith('/rendering/')
              ? '<Event xmlns="urn:schemas-upnp-org:metadata-1-0/RCS/"><InstanceID val="0">'
                    '<Volume channel="Master" val="${(volume * 100).round()}"/>'
                    '<Mute channel="Master" val="${_muted ? 1 : 0}"/></InstanceID></Event>'
              : '<Event xmlns="urn:schemas-upnp-org:metadata-1-0/AVT/"><InstanceID val="0"><TransportState val="$_transportState"/></InstanceID></Event>';
          final property = state.path.startsWith('/connection/')
              ? '<SinkProtocolInfo>${DlnaProtocol.sinkProtocolInfo}</SinkProtocolInfo>'
              : '<LastChange>${DlnaProtocol.escape(lastChange)}</LastChange>';
          final body =
              '<?xml version="1.0"?><e:propertyset xmlns:e="urn:schemas-upnp-org:event-1-0"><e:property>$property</e:property></e:propertyset>';
          final request = await client
              .openUrl('NOTIFY', state.callback)
              .timeout(const Duration(seconds: 3));
          request.headers.set('NT', 'upnp:event');
          request.headers.set('NTS', 'upnp:propchange');
          request.headers.set('SID', entry.key);
          request.headers.set('SEQ', '${state.sequence++}');
          request.headers.contentType = ContentType(
            'text',
            'xml',
            charset: 'utf-8',
          );
          // 事件通知同样避免 chunked，确保订阅握手与控制响应行为一致。
          final bytes = utf8.encode(body);
          request.contentLength = bytes.length;
          request.add(bytes);
          await request.close().timeout(const Duration(seconds: 3));
        } catch (error) {
          debugPrint('[DLNA] event delivery failed: $error');
        }
      }
    } finally {
      client.close(force: true);
    }
  }
}
