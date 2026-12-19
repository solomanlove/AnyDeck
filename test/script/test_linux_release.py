"""离线执行发布与补发的合并步骤，屏蔽网络并检查缺包时不会进入发布。"""
from hashlib import sha256
from pathlib import Path
import runpy
import sys
from unittest.mock import patch
import tempfile
import unittest


class LinuxReleaseTest(unittest.TestCase):
    def exercise(self, workflow, missing=False):
        text = (Path('.github/workflows') / workflow).read_text()
        # 正式发布和补发必须下载同一轮制品，且复用同一个校验入口。
        run = 'RELEASE_RUN' if workflow == 'release-macos.yml' else 'SOURCE_RUN'
        if run == 'RELEASE_RUN':
            self.assertIn('needs: [build, windows, linux]', text)
        for system in ('linux', 'windows'):
            self.assertIn(f'gh run download "${run}" --name AnyDeck-{system}-x64 --dir release/{system}', text)
        self.assertIn('python3 script/publish_desktop.py "$RELEASE_TAG"', text)
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / 'pubspec.yaml').write_text('version: 1.0.0+1\n')
            guides = root / 'agent/distribution'
            guides.mkdir(parents=True)
            for system in ('Linux', 'macOS', 'Windows'):
                name = f'INSTALL-{system}.md'
                (guides / name).write_text(name)
            windows = root / 'release/windows'
            windows.mkdir(parents=True)
            source = 'AnyDeck-1.0.0+1-windows-x64'
            for ext in ('.zip', '-setup.exe'):
                (windows / (source + ext)).write_bytes(b'win')
            (windows / 'SHA256SUMS.txt').write_text(''.join(
                f"{sha256(b'win').hexdigest()}  {source}{ext}\n" for ext in ('.zip', '-setup.exe')))
            expected = {'AnyDeck-Windows-x64.zip', 'AnyDeck-Windows-x64-Setup.exe', 'INSTALL-Windows.md'}
            for platform in ('linux', 'arm64', 'x86_64'):
                path = root / 'release' / platform
                path.mkdir(parents=True)
                if platform == 'linux':
                    files = ['AnyDeck-linux-x64.' + suffix for suffix in
                             ('AppImage', 'deb', 'tar.gz')] + ['INSTALL-Linux.md']
                else:
                    files = [f'AnyDeck-macOS-{platform}.{ext}' for ext in
                             ('dmg', 'zip')] + ['INSTALL-macOS.md']
                expected.update(files)
                lines = []
                for name in files:
                    data = name.encode()
                    if not (missing and name.endswith('.deb')):
                        (path / name).write_bytes(data)
                    lines.append(f'{sha256(data).hexdigest()}  {name}\n')
                (path / 'SHA256SUMS').write_text(''.join(lines))
            with patch.object(Path, 'cwd', return_value=root), patch.object(
                sys, 'argv', ['publish_desktop.py', 'v1.0.0']
            ), patch('subprocess.run') as publish:
                if missing:
                    with self.assertRaises(FileNotFoundError):
                        runpy.run_path('script/publish_desktop.py', run_name='__main__')
                    publish.assert_not_called()
                    return
                runpy.run_path('script/publish_desktop.py', run_name='__main__')
                publish.assert_called_once()
            args = publish.call_args.args[0][1:]
            self.assertEqual(args[:3], ['release', 'create', 'v1.0.0'])
            self.assertEqual(set(args[3:args.index('--verify-tag')]), expected | {'SHA256SUMS'})
            lines = (root / 'release/public/SHA256SUMS').read_text().splitlines()
            self.assertEqual({line.split()[1] for line in lines}, expected)

    def test_release_and_recovery(self):
        for workflow in ('release-macos.yml', 'publish-macos-verified.yml'):
            for missing in (False, True):
                with self.subTest(workflow=workflow, missing=missing):
                    self.exercise(workflow, missing)
