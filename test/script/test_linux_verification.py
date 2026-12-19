"""验证 Linux 制品检查能拒绝错误架构、缺库和未继续探查的设备。"""
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

from script.verify_linux import ADB, check_bundle, prepare_preferences, probe_complete, wait_for_sidebar


class LinuxVerificationTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.bundle = Path(temporary.name)
        self.app = self.bundle / 'any_deck'
        for item in ('any_deck', 'lib/libapp.so', 'lib/libanydeck_device_bridge.so', 'lib/libflutter_linux_gtk.so',
                     'data/icudtl.dat', 'data/flutter_assets/assets/brand/app_logo.png'):
            path = self.bundle / item
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(b'\x7fELF\x02\x01' + bytes(12) + b'\x3e\x00')
        self.app.chmod(0o755)

    @patch('subprocess.check_output', return_value='')
    def test_bundle(self, _):
        self.assertEqual(check_bundle(self.bundle), self.app)
        (self.bundle / 'lib/libapp.so').write_bytes(b'wrong arch')
        with self.assertRaisesRegex(RuntimeError, 'ELF'):
            check_bundle(self.bundle)

    @patch('subprocess.check_output', return_value='libgtk => not found')
    def test_missing_dependency(self, _):
        with self.assertRaisesRegex(RuntimeError, 'libgtk'):
            check_bundle(self.bundle)

    def test_isolated_navigation_preferences(self):
        # 仅写入本次测试目录，禁止覆盖已有设置。
        prefs = prepare_preferences(self.bundle, 'dark')
        data = json.loads(prefs.read_text())
        self.assertIs(data['flutter.settings.automaticUpdates'], False)
        self.assertEqual(data['flutter.settings.themeMode'], 'dark')
        with self.assertRaises(FileExistsError):
            prepare_preferences(self.bundle, 'light')
        with patch('time.monotonic', side_effect=[0, 1, 6]), patch('time.sleep'):
            with self.assertRaisesRegex(RuntimeError, '侧栏未切换'):
                wait_for_sidebar(prefs, False)
        for visible in (False, True):
            data['flutter.dashboard.sidebarVisible'] = visible
            prefs.write_text(json.dumps(data))
            wait_for_sidebar(prefs, visible)

    def test_device_probe(self):
        log = self.bundle / 'adb.log'

        def run(*args):
            return subprocess.check_output(
                ['sh', '-c', ADB, 'adb', *args], text=True,
                env={'ANYDECK_ADB_LOG': str(log)}, timeout=5,
            )

        self.assertIn('Android Debug Bridge', run('--version'))
        self.assertEqual(run('-s', 'LINUX123', 'get-state').strip(), 'device')
        self.assertIn('LINUX123\tdevice', run('devices', '-l'))
        self.assertFalse(probe_complete(log))
        with self.assertRaises(subprocess.CalledProcessError):
            run('-s', 'WRONG', 'shell', 'getprop', 'ro.build.version.sdk')
        self.assertFalse(probe_complete(log))
        self.assertEqual(run('-s', 'LINUX123', 'shell', 'getprop',
                             'ro.build.version.sdk').strip(), '34')
        self.assertTrue(probe_complete(log))
