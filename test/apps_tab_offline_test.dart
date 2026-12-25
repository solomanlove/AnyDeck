import 'dart:async';

import 'package:any_deck/app/l10n/app_localizations.dart';
import 'package:any_deck/core/adb/discovered_device.dart';
import 'package:any_deck/core/apps/adb_package.dart';
import 'package:any_deck/core/apps/app_management_service.dart';
import 'package:any_deck/core/providers/app_providers.dart';
import 'package:any_deck/core/scrcpy/fusion_mode_preference.dart';
import 'package:any_deck/features/dashboard_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_adb_service.dart';

const _device = DiscoveredDevice(id: 'offline-test', status: 'device');
const _apps = [AdbPackage(name: 'example.app', label: '测试应用')];

/// 隔离真实设备发现，允许在列表请求返回前断开连接。
class _Connection extends Notifier<bool> {
  @override
  bool build() => false;

  void setOnline(bool online) => state = online;
}

final _connection = NotifierProvider<_Connection, bool>(_Connection.new);

class _Registry extends DeviceRegistryNotifier {
  @override
  List<RegisteredDevice> build() => const [];
}

/// 控制本地缓存和设备返回时机，保留真实 PackagesNotifier 和应用页。
class _Service extends AppManagementService {
  _Service() : super(FakeAdbService());

  final cache = Completer<List<AdbPackage>?>();
  final response = Completer<List<AdbPackage>>();
  int reads = 0;

  @override
  Future<List<AdbPackage>?> loadPackageCache(
    String deviceId, {
    String? canonicalId,
    List<String> fallbackKeys = const [],
  }) => cache.future;

  @override
  Future<List<AdbPackage>> listPackages(
    String deviceId, {
    bool forceRefresh = false,
    String? canonicalId,
    List<String> fallbackKeys = const [],
    bool isHarmony = false,
  }) {
    reads++;
    return response.future;
  }
}

void main() {
  late _Service service;
  late ProviderContainer container;

  Future<void> mount(
    WidgetTester tester, {
    String language = 'zh',
    bool online = false,
  }) async {
    // 在 Widget 测试的 FakeAsync 内创建可控 Future。
    SharedPreferences.setMockInitialValues({});
    service = _Service();
    container = ProviderContainer(
      overrides: [
        deviceRegistryProvider.overrideWith(_Registry.new),
        appManagementServiceProvider.overrideWithValue(service),
        deviceOnlineProvider(_device.id)
            .overrideWith((ref) => ref.watch(_connection)),
        deviceFusionModeProvider(_device.id).overrideWith(
          (ref) async => const FusionModeStatus(FusionModeState.unsupported),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.read(_connection.notifier).setOnline(online);
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: Locale(language),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizationsDelegate(),
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: const Scaffold(body: AppsTab(device: _device)),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('离线无缓存结束加载，重连后自动读取应用', (tester) async {
    await mount(tester);
    service.cache.complete(null);
    await tester.pump();
    expect(find.text('无数据'), findsOneWidget);
    expect(find.text('正在加载应用'), findsNothing);
    expect(container.read(packagesProvider(_device.id)).requireValue, isEmpty);
    expect(service.reads, 0);

    container.read(_connection.notifier).setOnline(true);
    await tester.pump();
    await tester.pump();
    expect(find.text('正在加载应用'), findsOneWidget);
    expect(service.reads, 1);
    service.response.complete(_apps);
    await tester.pumpAndSettle();
    expect(find.text('测试应用'), findsOneWidget);

    container.read(_connection.notifier).setOnline(false);
    await tester.pumpAndSettle();
    expect(find.text('测试应用'), findsOneWidget);
    expect(find.text('无数据'), findsNothing);
    expect(service.reads, 1);
  });

  testWidgets('离线期间缓存晚到后直接显示应用，不访问设备', (tester) async {
    await mount(tester, language: 'en');
    expect(find.text('No data'), findsOneWidget);
    expect(find.text('Loading packages'), findsNothing);
    service.cache.complete(_apps);
    await tester.pumpAndSettle();
    expect(find.text('测试应用'), findsOneWidget);
    expect(find.text('No data'), findsNothing);
    expect(service.reads, 0);
  });

  testWidgets('读取应用中断线立即显示无数据，迟到的失败不覆盖空态', (tester) async {
    await mount(tester, online: true);
    service.cache.complete([]);
    await tester.pump();
    expect(find.text('正在加载应用'), findsOneWidget);
    container.read(_connection.notifier).setOnline(false);
    await tester.pump();
    expect(find.text('无数据'), findsOneWidget);
    service.response.completeError(StateError('offline'));
    await tester.pumpAndSettle();
    expect(find.text('无数据'), findsOneWidget);
    expect(find.text('应用列表加载失败'), findsNothing);
  });

  testWidgets('断线后仍接收已发出请求返回的应用，保留筛选行为', (tester) async {
    await mount(tester, online: true);
    service.cache.complete(null);
    await tester.pump();
    expect(service.reads, 1);
    container.read(_connection.notifier).setOnline(false);
    service.response.complete(_apps);
    await tester.pumpAndSettle();
    expect(find.text('测试应用'), findsOneWidget);
    await tester.tap(find.text('系统应用'));
    await tester.pumpAndSettle();
    expect(find.text('未发现应用'), findsOneWidget);
    expect(service.reads, 1);
  });

  testWidgets('在线读取失败仍显示错误，离线后切换为空态', (tester) async {
    await mount(tester, online: true);
    service.cache.complete(null);
    await tester.pump();
    service.response.completeError(StateError('read failed'));
    await tester.pumpAndSettle();
    expect(find.text('应用列表加载失败'), findsOneWidget);
    container.read(_connection.notifier).setOnline(false);
    await tester.pumpAndSettle();
    expect(find.text('无数据'), findsOneWidget);
    expect(find.text('应用列表加载失败'), findsNothing);
  });
}
