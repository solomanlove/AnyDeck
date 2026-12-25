import 'package:any_deck/app/l10n/app_localizations.dart';
import 'package:any_deck/app/settings/app_settings.dart';
import 'package:any_deck/app/settings/app_settings_controller.dart';
import 'package:any_deck/app/theme/app_theme.dart';
import 'package:any_deck/app/widget/settings_group.dart';
import 'package:any_deck/core/airplay/airplay_server_service.dart';
import 'package:any_deck/core/airplay/airplay_server_state.dart';
import 'package:any_deck/features/receivers/receiver_dashboard_tab.dart';
import 'package:any_deck/features/receivers/widgets/receiver_name_section.dart';
import 'package:any_deck/features/receivers/widgets/receiver_service_card.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('自动名称已含短码时，接收页和设置页都展示重名原因及同一名称', (tester) async {
    const name = 'zsj-50A0-AirPlay';
    const session = AirPlaySessionData(
      id: 1,
      serverName: name,
      rtspPort: 7000,
      videoPort: 7100,
      status: AirPlayServerStatus.idle,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appSettingsProvider.overrideWith(() => _ConfiguredSettings(
            const AppSettings(
              airplayServerName: name,
              defaultAirplayReceiverName: name,
              airplayConflictName: name,
            ),
          )),
          airplaySessionProvider.overrideWith(() => _Session(session)),
        ],
        child: MaterialApp(
          localizationsDelegates: const [
            AppLocalizationsDelegate(),
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('zh'),
          home: const Scaffold(body: Column(children: [
            ReceiverNameSection.airplay(),
            ReceiverNameSection.airplay(showLabel: false),
          ])),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('接收端名称'), findsOneWidget);
    // 输入框的默认占位符也使用此名称，直接核对两个实际显示值。
    final fields = tester.widgetList<TextField>(find.byType(TextField));
    expect(fields.map((field) => field.controller!.text), [name, name]);
    const l10n = AppLocalizations(Locale('zh'));
    expect(find.text(l10n.t('receiverNameConflict')), findsOneWidget);
    expect(find.text(l10n.t('receiverNameConflictShort')), findsOneWidget);
    expect(find.byType(SelectableText), findsNothing);
  });

  testWidgets('设置页重名提示与输入框对齐，悬停保留完整说明', (tester) async {
    const name = 'AnyDeck-50A0-AirPlay';
    for (final brightness in Brightness.values) {
      for (final locale in AppLocalizations.supportedLocales) {
        final l10n = AppLocalizations(locale);
        for (final width in [320.0, 760.0]) {
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                appSettingsProvider.overrideWith(
                  () => _ConfiguredSettings(
                    const AppSettings(
                      airplayServerName: name,
                      defaultAirplayReceiverName: 'Office-AirPlay',
                      airplayConflictName: name,
                    ),
                  ),
                ),
                airplaySessionProvider.overrideWith(
                  () => _Session(
                    const AirPlaySessionData(
                      id: 1,
                      serverName: name,
                      rtspPort: 7000,
                      videoPort: 7100,
                      status: AirPlayServerStatus.idle,
                    ),
                  ),
                ),
              ],
              child: MaterialApp(
                theme: buildAppTheme(brightness),
                locale: locale,
                localizationsDelegates: const [
                  AppLocalizationsDelegate(),
                  ...GlobalMaterialLocalizations.delegates,
                ],
                supportedLocales: AppLocalizations.supportedLocales,
                home: Scaffold(
                  body: SizedBox(
                    width: width,
                    child: SettingsControlRow(
                      label: l10n.t('iosAirplayName'),
                      subtitle: l10n.t('iosAirplayNameDesc'),
                      child: const ReceiverNameSection.airplay(showLabel: false),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final field = tester.getRect(find.byType(TextField));
          final hint = find.byTooltip(l10n.t('receiverNameConflict'));
          expect(find.byTooltip(l10n.t('iosAirplayNameReset')), findsOneWidget);
          expect(find.text(l10n.t('receiverNameConflictShort')), findsOneWidget);
          expect(find.byIcon(Icons.info_outline_rounded), findsOneWidget);
          final rect = tester.getRect(hint);
          expect(rect.left, field.left);
          expect(rect.right, field.right);
          expect(rect.top, greaterThan(field.bottom));
          expect(tester.takeException(), isNull);
        }
      }
    }
  });

  testWidgets('AirPlay 未确认名称不冒充手机广播名，确认前后保持活跃会话状态', (tester) async {
    addTearDown(() => tester.view.resetPhysicalSize());
    addTearDown(() => tester.view.resetDevicePixelRatio());
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1200);
    for (final brightness in Brightness.values) {
      for (final locale in ['zh', 'en']) {
        for (final activity in ['idle', 'mirror', 'video']) {
          for (final published in [false, true]) {
            const actualName = 'AnyDeck-会议室电脑-A7K2-AirPlay';
            final session = AirPlaySessionData(
              id: 1,
              serverName: actualName,
              rtspPort: 7000,
              videoPort: 7100,
              status: activity == 'mirror'
                  ? AirPlayServerStatus.mirrorStarting
                  : AirPlayServerStatus.idle,
              isVideoPlaying: activity == 'video',
              isPublished: published,
            );
            await tester.pumpWidget(
              ProviderScope(
                key: ValueKey('$brightness-$locale-$activity-$published'),
                overrides: [
                  appSettingsProvider.overrideWith(() => _ConfiguredSettings()),
                  airplaySessionProvider.overrideWith(() => _Session(session)),
                ],
                child: MaterialApp(
                  theme: buildAppTheme(brightness),
                  localizationsDelegates: const [
                    AppLocalizationsDelegate(),
                    ...GlobalMaterialLocalizations.delegates,
                  ],
                  supportedLocales: AppLocalizations.supportedLocales,
                  locale: Locale(locale),
                  home: const Scaffold(body: AirPlayReceiverCard()),
                ),
              ),
            );
            await tester.pump();
            final l10n = AppLocalizations(Locale(locale));
            final card = tester.widget<ReceiverServiceCard>(
              find.byType(ReceiverServiceCard),
            );
            expect(card.value, isTrue);
            expect(
              card.statusLabel,
              activity == 'mirror'
                  ? l10n
                        .t('receiverAirplayMirroring')
                        .replaceAll('{count}', '1')
                  : activity == 'video'
                  ? l10n.t('airplayVideoTitle')
                  : l10n.t(
                      published ? 'receiverWaiting' : 'receiverNamePending',
                    ),
            );
            expect(
              find.byKey(const Key('airplayNamePending')),
              published ? findsNothing : findsOneWidget,
            );
            expect(
              find.text(l10n.t('receiverNameNextStart')),
              published ? findsOneWidget : findsNothing,
            );
            expect(find.text(l10n.t('receiverNameConflict')), findsNothing);
            if (!published) {
              expect(find.textContaining(actualName), findsNothing);
              if (activity == 'idle') {
                expect(
                  card.statusDetail,
                  l10n.t('receiverAirplayNamePendingDesc'),
                );
              }
            }
            expect(
              tester.widget<TextField>(find.byType(TextField)).controller!.text,
              published ? actualName : '会议室电脑',
            );
            expect(tester.takeException(), isNull);
          }
        }
      }
    }
  });
}

/// 固定用户配置，验证会话尚未切换到新名称时不会误报重名。
class _ConfiguredSettings extends AppSettingsController {
  _ConfiguredSettings([this.settings = const AppSettings(airplayServerName: '会议室电脑')]);
  final AppSettings settings;

  @override
  AppSettings build() => settings;
}

/// 注入 native 发布状态，测试不注册 Bonjour 或启动投屏。
class _Session extends AirPlayServerNotifier {
  _Session(this.session);
  final AirPlaySessionData session;
  @override
  AirPlaySessionData? build() => session;
}
