import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../core/nearby_share/share_send_selection.dart';
import 'harmony_share_format.dart';
import 'harmony_share_panels.dart';

/// 展示 macOS 已配对且有 Object Push 服务的设备。点选后复用文件确认框，由系统负责实际传输。
class HarmonyBluetoothSendPanel extends StatefulWidget {
  const HarmonyBluetoothSendPanel({super.key});

  @override
  State<HarmonyBluetoothSendPanel> createState() =>
      _HarmonyBluetoothSendPanelState();
}

class _HarmonyBluetoothSendPanelState extends State<HarmonyBluetoothSendPanel> {
  static const _channel = MethodChannel('any_deck/bluetooth_file_exchange');
  var _devices = <({String id, String name})>[];
  bool _loading = true;
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    try {
      final rows = await _channel.invokeListMethod<Object?>('devices') ?? [];
      if (!mounted) return;
      setState(() {
        _devices = [
          for (final row in rows)
            if (row case {'id': final String id, 'name': final String name})
              (id: id, name: name),
        ];
        _error = null;
      });
    } on MissingPluginException {
      _showUnavailable();
    } on PlatformException {
      _showUnavailable();
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _showUnavailable() {
    if (!mounted) return;
    setState(() {
      _devices = [];
      _error = 'shareBluetoothUnavailable';
    });
  }

  Future<void> _send(({String id, String name}) device) async {
    if (_sending) return;
    setState(() => _sending = true);
    try {
      final selected = await openFile();
      if (selected == null || !mounted) return;
      final selection = await ShareSendSelection.inspect([File(selected.path)]);
      if (!mounted) return;
      final file = selection.files.single;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => HarmonyShareConfirmDialog(
          receiving: false,
          device: device.name,
          summary:
              '${file.name} · ${formatShareBytes(file.bytes)}\n\n${context.l10n.t("shareBluetoothConfirm")}',
        ),
      );
      if (confirmed != true || !mounted) return;
      await _channel.invokeMethod<void>('send', {
        'id': device.id,
        'name': device.name,
        'path': file.file.path,
      });
      if (mounted) _message('shareBluetoothHandedOff');
    } on PlatformException {
      if (mounted) _message('shareBluetoothUnavailable');
    } on FileSystemException {
      if (mounted) _message('harmonyShareFileUnavailable');
    } on FormatException {
      if (mounted) _message('harmonyShareSelectionLimit');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _message(String key) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.l10n.t(key))));

  @override
  Widget build(BuildContext context) {
    final t = context.l10n.t;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.bluetooth),
                const SizedBox(width: 8),
                Expanded(child: Text(t('shareBluetoothTitle'))),
                IconButton(
                  tooltip: t('harmonyShareScanAgain'),
                  icon: const Icon(Icons.refresh),
                  onPressed: _loading || _sending
                      ? null
                      : () {
                          setState(() => _loading = true);
                          _refresh();
                        },
                ),
              ],
            ),
            if (_error != null)
              Text(t(_error!))
            else if (!_loading && _devices.isEmpty)
              Text(t('shareBluetoothPairHint'))
            else
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final device in _devices)
                    OutlinedButton.icon(
                      onPressed: _sending ? null : () => _send(device),
                      icon: const Icon(Icons.send_outlined),
                      label: Text(
                        _devices.where((d) => d.name == device.name).length > 1
                            ? '${device.name} (${device.id})'
                            : device.name,
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
