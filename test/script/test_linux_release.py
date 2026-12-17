"""离线执行发布与补发的合并步骤，屏蔽网络并检查缺包时不会进入发布。"""
from hashlib import sha256
from pathlib import Path
import subprocess
import tempfile
import unittest


class LinuxReleaseTest(unittest.TestCase):
    def exercise(self, workflow, missing=False):
        text = (Path('.github/workflows') / workflow).read_text()
        # 从已下载的三个目录开始，命令与实际发布工作流共享。
        commands = text[text.index('          cd release\n'):]
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            expected = set()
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
            prefix = """
set -euo pipefail
RELEASE_TAG=v1.0.0
gh() { printf '%s\\n' "$@" > ../arguments; }
"""
            run = subprocess.run(
                ['bash', '-c', prefix + commands], cwd=root, timeout=15,
                capture_output=True, text=True, check=False,
            )
            arguments = root / 'arguments'
            if missing:
                self.assertNotEqual(run.returncode, 0)
                self.assertFalse(arguments.exists())
                return
            self.assertEqual(run.returncode, 0, run.stderr)
            args = arguments.read_text().splitlines()
            self.assertEqual(args[:3], ['release', 'create', 'v1.0.0'])
            self.assertEqual(set(args[3:args.index('--verify-tag')]), expected | {'SHA256SUMS'})
            lines = (root / 'release/SHA256SUMS').read_text().splitlines()
            self.assertEqual({line.split()[1] for line in lines}, expected)

    def test_release_and_recovery(self):
        for workflow in ('release-macos.yml', 'publish-macos-verified.yml'):
            for missing in (False, True):
                with self.subTest(workflow=workflow, missing=missing):
                    self.exercise(workflow, missing)
