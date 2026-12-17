"""验证 Linux 制品检查能拒绝错误架构、缺库和未继续探查的设备。"""
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

from script.verify_linux import ADB, check_bundle, probe_complete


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

    def test_device_probe(self):
        log = self.bundle / 'adb.log'

        def run(*args):
            return subprocess.check_output(
                ['sh', '-c', ADB, 'adb', *args], text=True,
                env={'ANYDECK_ADB_LOG': str(log)}, timeout=5,
            )

        self.assertIn('LINUX123\tdevice', run('devices', '-l'))
        self.assertFalse(probe_complete(log))
        with self.assertRaises(subprocess.CalledProcessError):
            run('-s', 'WRONG', 'shell', 'getprop', 'ro.build.version.sdk')
        self.assertFalse(probe_complete(log))
        self.assertEqual(run('-s', 'LINUX123', 'shell', 'getprop',
                             'ro.build.version.sdk').strip(), '34')
        self.assertTrue(probe_complete(log))
