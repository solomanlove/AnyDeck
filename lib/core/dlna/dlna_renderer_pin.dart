part of 'dlna_renderer_service.dart';

/// 两种 DLNA 窗口共用原生标题栏，libmpv 子窗口另外维护图钉与加载文案。
extension DlnaRendererPin on DlnaRendererService {
  Future<void> setWindowLanguage(Locale locale) async {
    if (!Platform.isMacOS && !Platform.isWindows) return;
    final l10n = AppLocalizations(locale);
    final pin = l10n.t('pinAlwaysOnTop');
    final unpin = l10n.t('unpinAlwaysOnTop');
    try {
      await Future.wait([
        setLoadingText(l10n.t('dlnaLoading')),
        if (_nativePlayer) DlnaRendererService._player.invokeMethod<void>('setPinLabels', {
          'pin': pin,
          'unpin': unpin,
          'pause': l10n.t('dlnaPause'),
          'play': l10n.t('dlnaResume'),
          'mute': l10n.t('dlnaMute'),
          'unmute': l10n.t('dlnaUnmute'),
        }),
        _fallback.setPinLabels(pin, unpin),
      ]);
    } catch (error) {
      debugPrint('[DLNA] window labels unavailable: $error');
    }
  }
}
