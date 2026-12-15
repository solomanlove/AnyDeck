part of '../dashboard_screen.dart';

class _DeviceWirelessConnectionDialog extends ConsumerStatefulWidget {
  const _DeviceWirelessConnectionDialog({this.harmony = false});

  /// 从鸿蒙教程进入时不启动 Android 配对发现。
  final bool harmony;

  @override
  ConsumerState<_DeviceWirelessConnectionDialog> createState() =>
      _DeviceWirelessConnectionDialogState();
}

class _DeviceWirelessConnectionDialogState extends ConsumerState<_DeviceWirelessConnectionDialog>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  late String _ssid;
  late String _password;
  Timer? _pairingTimer;
  bool _isPairing = false;
  String _statusMessage = '';
  bool _isError = false;

  final _addressController = TextEditingController(text: '192.168.1.10:37123');
  final _codeController = TextEditingController();
  int _selectedPlatform = 0; // 0: Android, 1: HarmonyOS

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _generateQrCredentials();
    _selectedPlatform = widget.harmony ? 1 : 0;
    if (!widget.harmony) _startMdnsDiscovery();
  }

  @override
  void dispose() {
    _pairingTimer?.cancel();
    _tabController.dispose();
    _addressController.dispose();
    _codeController.dispose();
    super.dispose();
  }

  void _generateQrCredentials() {
    final rand = Random.secure();
    const chars =
        'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    final randomString = List.generate(
      6,
      (index) => chars[rand.nextInt(chars.length)],
    ).join();
    _ssid = 'adb-manage-$randomString';

    const digits = '0123456789';
    _password = List.generate(
      6,
      (index) => digits[rand.nextInt(digits.length)],
    ).join();
  }

  void _startMdnsDiscovery() {
    _pairingTimer?.cancel();
    // 单次计时器串行查询；切换标签或关窗后丢弃迟到的发现结果。
    final discovery = AdbMdnsDiscovery(ref.read(adbServiceProvider));
    late final Timer request;
    _pairingTimer = request = Timer(const Duration(milliseconds: 1500), () async {
      final endpoints = await discovery.discover(pairing: true);
      if (!mounted || request != _pairingTimer || _isPairing ||
          _selectedPlatform != 0 || _tabController.index != 0) {
        return;
      }
      final target = endpoints.where((e) => e.name == _ssid).firstOrNull;
      if (target == null) {
        _startMdnsDiscovery();
      } else {
        await _performPairAndConnect(target.address, _password);
      }
    });
  }

  Future<void> _performPairAndConnect(String address, String code) async {
    setState(() {
      _isPairing = true;
      _statusMessage = context.l10n.t('pairing');
      _isError = false;
    });

    final result = await ref
        .read(deviceRegistryProvider.notifier)
        .pairAndConnect(address, code);
    if (!mounted) return;

    setState(() {
      _isPairing = false;
      if (result.isSuccess) {
        _statusMessage = result is AdbWirelessResult
            ? context.l10n.t(result.messageKey) : context.l10n.t('pairSuccess');
        Future.delayed(const Duration(milliseconds: 1000), () {
          if (mounted) {
            Navigator.of(context).pop();
          }
        });
      } else {
        _statusMessage = result is AdbWirelessResult
            ? context.l10n.t(result.messageKey)
            : '${context.l10n.t('pairFailed')}: ${result.message}';
        _isError = true;
        // Resume QR code discovery if we were on the QR tab
        if (_tabController.index == 0) {
          _startMdnsDiscovery();
        }
      }
    });
  }

  Future<void> _manualPair() async {
    final address = _addressController.text.trim();
    final code = _codeController.text.trim();
    if (address.isEmpty || code.isEmpty) {
      return;
    }
    _pairingTimer?.cancel();
    _pairingTimer = null;
    await _performPairAndConnect(address, code);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return AlertDialog(
      title: Text(context.l10n.t('pairDeviceTitle')),
      content: SizedBox(
        width: 440,
        height: 500,
        child: Column(
          children: [
            SegmentedButton<int>(
              segments: [
                ButtonSegment<int>(
                  value: 0,
                  label: Text(context.l10n.t('pairAndroid')),
                  icon: buildPlatformIcon(PlatformDistributionType.android, size: 18),
                ),
                ButtonSegment<int>(
                  value: 1,
                  label: Text(context.l10n.t('pairHarmony')),
                  icon: buildPlatformIcon(PlatformDistributionType.harmony, size: 18),
                ),
              ],
              selected: {_selectedPlatform},
              onSelectionChanged: (set) {
                setState(() {
                  _selectedPlatform = set.first;
                  if (_selectedPlatform != 0) {
                    _pairingTimer?.cancel();
                  } else if (_tabController.index == 0) {
                    _startMdnsDiscovery();
                  }
                });
              },
            ),
            const SizedBox(height: 12),
            Expanded(
              child: _selectedPlatform == 0
                  ? Column(
                      children: [
                        TabBar(
                          controller: _tabController,
                          tabs: [
                            Tab(text: context.l10n.t('pairQr')),
                            Tab(text: context.l10n.t('pairCode')),
                          ],
                          onTap: (index) {
                            if (index == 0) {
                              _startMdnsDiscovery();
                            } else {
                              _pairingTimer?.cancel();
                            }
                          },
                        ),
                        const SizedBox(height: 16),
                        Expanded(
                          child: TabBarView(
                            controller: _tabController,
                            physics: const NeverScrollableScrollPhysics(),
                            children: [
                              // Tab 1: QR Code
                              Center(
                                child: SingleChildScrollView(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text.rich(
                                        TextSpan(
                                          children: [
                                            TextSpan(
                                              text: context.l10n.t(
                                                'qrImageCaptionPrefix',
                                              ),
                                            ),
                                            const TextSpan(text: ' '),
                                            TextSpan(
                                              text: context.l10n.t(
                                                'qrImageCaptionDevice',
                                              ),
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            const TextSpan(text: '\n'),
                                            TextSpan(
                                              text: context.l10n.t(
                                                'qrImageCaptionAction',
                                              ),
                                            ),
                                          ],
                                        ),
                                        style: theme.textTheme.titleMedium
                                            ?.copyWith(
                                          color: isDark
                                              ? const Color(0xffeceff1)
                                              : const Color(0xff202124),
                                          fontWeight: FontWeight.w600,
                                          height: 1.32,
                                        ),
                                        textAlign: TextAlign.center,
                                      ),
                                      const SizedBox(height: 12),
                                      Container(
                                        padding: const EdgeInsets.all(12),
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          borderRadius: BorderRadius.circular(12),
                                          boxShadow: [
                                            BoxShadow(
                                              color: Colors.black.withValues(alpha: 0.1),
                                              blurRadius: 20,
                                              offset: const Offset(1, 4),
                                            ),
                                          ],
                                        ),
                                        child: QrImageView(
                                          data: 'WIFI:T:ADB;S:$_ssid;P:$_password;;',
                                          version: QrVersions.auto,
                                          size: 180,
                                          eyeStyle: const QrEyeStyle(
                                            eyeShape: QrEyeShape.square,
                                            color: Colors.black,
                                          ),
                                          dataModuleStyle: const QrDataModuleStyle(
                                            dataModuleShape: QrDataModuleShape.square,
                                            color: Colors.black,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 16),
                                      Text(
                                        context.l10n.t('qrInstruction'),
                                        style: theme.textTheme.bodyMedium?.copyWith(
                                          color: theme.colorScheme.onSurfaceVariant,
                                        ),
                                        textAlign: TextAlign.center,
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        '${context.l10n.t('pairingCode')}: $_password',
                                        style: theme.textTheme.titleMedium?.copyWith(
                                          fontWeight: FontWeight.bold,
                                          color: theme.colorScheme.primary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              // Tab 2: Pairing Code
                              SingleChildScrollView(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    const SizedBox(height: 8),
                                    Text(
                                      context.l10n.t('codeInstruction'),
                                      style: theme.textTheme.bodyMedium?.copyWith(
                                        color: theme.colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                    const SizedBox(height: 20),
                                    TextField(
                                      controller: _addressController,
                                      decoration: InputDecoration(
                                        labelText:
                                            '${context.l10n.t('ipAddress')} & ${context.l10n.t('pairingPort')}',
                                        hintText: '192.168.1.10:37123',
                                        border: const OutlineInputBorder(),
                                        prefixIcon: const Icon(CupertinoIcons.link),
                                      ),
                                      keyboardType: TextInputType.text,
                                    ),
                                    const SizedBox(height: 16),
                                    TextField(
                                      controller: _codeController,
                                      decoration: InputDecoration(
                                        labelText: context.l10n.t('pairingCode'),
                                        hintText: '123456',
                                        border: const OutlineInputBorder(),
                                        prefixIcon: const Icon(CupertinoIcons.number),
                                      ),
                                      keyboardType: TextInputType.number,
                                      maxLength: 6,
                                    ),
                                    const SizedBox(height: 16),
                                    FilledButton.icon(
                                      onPressed: _isPairing ? null : _manualPair,
                                      icon: const Icon(CupertinoIcons.link),
                                      label: Text(context.l10n.t('connect')),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        // Common Status indicator
                        if (_isPairing || _statusMessage.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              if (_isPairing) ...[
                                const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                ),
                                const SizedBox(width: 8),
                              ],
                              Flexible(
                                child: Text(
                                  _statusMessage,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: _isError
                                        ? theme.colorScheme.error
                                        : _statusMessage == context.l10n.t('pairSuccess')
                                        ? Colors.green
                                        : theme.colorScheme.primary,
                                    fontWeight: FontWeight.bold,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    )
                  : const HarmonyWirelessConnectionView(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.t('close')),
        ),
      ],
    );
  }
}
