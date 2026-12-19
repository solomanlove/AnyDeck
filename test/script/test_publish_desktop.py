"""桌面正式版必须同时包含两种 macOS 架构及 Windows、Linux x64 的可信制品。"""
import hashlib
from pathlib import Path
import tempfile
import unittest

from script.publish_desktop import prepare


class DesktopReleaseTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        (self.root / 'pubspec.yaml').write_text('version: 1.2.3+7\n')
        guides = self.root / 'agent/distribution'
        guides.mkdir(parents=True)
        for system in ('Windows', 'macOS', 'Linux'):
            name = f'INSTALL-{system}.md'
            (guides / name).write_text(name)
        for arch in ('arm64', 'x86_64'):
            self.write_manifest(arch, [f'AnyDeck-macOS-{arch}.{ext}' for ext in
                                       ('zip', 'dmg')] + ['INSTALL-macOS.md'])
        self.write_manifest('linux', ['AnyDeck-linux-x64.' + suffix
                                      for suffix in ('AppImage', 'deb', 'tar.gz')]
                            + ['INSTALL-Linux.md'])
        self.write_manifest('windows', ['AnyDeck-1.2.3+7-windows-x64' + suffix
                                        for suffix in ('.zip', '-setup.exe')])

    def write_manifest(self, arch, names):
        folder = self.root / 'release' / arch
        folder.mkdir(parents=True)
        lines = []
        for name in names:
            (folder / name).write_text(name)
            value = hashlib.sha256(name.encode()).hexdigest()
            lines.append(f"{value.upper() if arch == 'windows' else value}  {name}")
        manifest = 'SHA256SUMS.txt' if arch == 'windows' else 'SHA256SUMS'
        (folder / manifest).write_bytes(('\r\n'.join(lines)).encode())

    def test_combined_manifest(self):
        output, names = prepare(self.root, 'v1.2.3')
        self.assertEqual(len(names), 13)
        self.assertIn('AnyDeck-Windows-x64-Setup.exe', names)
        self.assertIn('AnyDeck-Windows-x64.zip', names)
        lines = (output / 'SHA256SUMS').read_text().splitlines()
        self.assertEqual(len(lines), 12)
        for name in set(names) - {'SHA256SUMS'}:
            self.assertIn(hashlib.sha256((output / name).read_bytes()).hexdigest()
                          + '  ' + name, lines)

    def test_linux_integrity(self):
        package = self.root / 'release/linux/AnyDeck-linux-x64.deb'
        package.write_bytes(b'bad')
        with self.assertRaisesRegex(ValueError, 'SHA-256'):
            prepare(self.root, 'v1.2.3')
        package.unlink()
        with self.assertRaises(FileNotFoundError):
            prepare(self.root, 'v1.2.3')

    def test_invalid_tag(self):
        with self.assertRaises(ValueError):
            prepare(self.root, 'v1.2.4')

    def test_corrupt_windows(self):
        next((self.root / 'release/windows').glob('*.exe')).write_bytes(b'bad')
        with self.assertRaises(ValueError):
            prepare(self.root, 'v1.2.3')

    def test_missing_mac(self):
        next((self.root / 'release/x86_64').glob('*.dmg')).unlink()
        with self.assertRaises(FileNotFoundError):
            prepare(self.root, 'v1.2.3')
