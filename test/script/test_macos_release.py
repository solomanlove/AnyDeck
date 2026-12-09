"""用真实最小 Mach-O 包验证发布门禁与 ZIP/DMG，不启动 App。"""
import importlib.util
import json
import os
from pathlib import Path
import plistlib
import platform
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location('release_verifier', ROOT / 'script/verify_macos_release.py')
VERIFIER = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(VERIFIER)


@unittest.skipUnless(sys.platform == 'darwin' and shutil.which('clang'), 'requires macOS tools')
class MacOSReleaseTests(unittest.TestCase):
    def setUp(self):
        # Fixture 版本独立于触发 CI 的真实版本 Tag。
        environment = patch.dict(os.environ, {'GITHUB_REF_TYPE': 'branch'})
        environment.start()
        self.addCleanup(environment.stop)
        temporary = tempfile.TemporaryDirectory(prefix='anydeck-release-test-')
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.architecture = platform.machine()
        # 用实际发布版本验证 Tag 匹配，避免版本升级后仍只覆盖旧值。
        pubspec = (ROOT / 'pubspec.yaml').read_text().splitlines()
        version = next(line.partition(':')[2].strip() for line in pubspec
                       if line.startswith('version:'))
        self.version, build_number = version.split('+', 1)
        self.app = self.root / 'AnyDeck.app'
        source = self.root / 'main.c'
        source.write_text('int main(void) { return 0; }\n')
        self.binary = self.root / 'helper'
        self.run_command(['clang', '-arch', self.architecture, str(source), '-o', str(self.binary)])
        library = self.root / 'bridge.dylib'
        self.run_command(['clang', '-arch', self.architecture, '-dynamiclib', str(source),
                          '-Wl,-install_name,@rpath/libanydeck_device_bridge.dylib', '-o', str(library)])
        for name in VERIFIER.REQUIRED:
            target = self.app / name
            target.parent.mkdir(parents=True, exist_ok=True)
            if name.endswith('.json'):
                target.write_text(json.dumps({'architecture': self.architecture}))
            else:
                shutil.copyfile(library if name.endswith('.dylib') else self.binary, target)
                target.chmod(0o755)
        (self.app / 'Contents/Info.plist').write_bytes(plistlib.dumps({
            'CFBundleIdentifier': 'com.github.anydeck.release-test',
            'CFBundleExecutable': 'AnyDeck', 'CFBundlePackageType': 'APPL',
            'CFBundleShortVersionString': self.version, 'CFBundleVersion': build_number}))
        preview_info = plistlib.loads((ROOT / 'macos/AnyDeckAPKPreview/Info.plist').read_bytes())
        preview_info.update(CFBundleIdentifier='com.github.anydeck.release-test.apk-preview',
                            CFBundleExecutable='AnyDeckAPKPreview', CFBundleName='AnyDeckAPKPreview',
                            CFBundleShortVersionString=self.version, CFBundleVersion=build_number)
        self.preview_plist = self.app / VERIFIER.APK_PREVIEW / 'Info.plist'
        self.preview_plist.write_bytes(plistlib.dumps(preview_info))
        (self.app / 'Contents/Resources/fixture-link').symlink_to('ShareCore/manifest.json')
        self.sign()

    def run_command(self, arguments, **kwargs):
        return subprocess.run(arguments, check=True, capture_output=True, timeout=120, **kwargs)

    def sign(self):
        self.run_command(['codesign', '--force', '--deep', '--sign', '-', str(self.app)])

    def test_valid_bundle_and_version_tag(self):
        with patch.dict(os.environ, {'GITHUB_REF_TYPE': 'tag', 'GITHUB_REF_NAME': f'v{self.version}'}):
            VERIFIER.verify(self.app)

    def test_rejects_version_mismatch(self):
        with patch.dict(os.environ, {'GITHUB_REF_TYPE': 'tag', 'GITHUB_REF_NAME': f'v{self.version}-rc'}):
            with self.assertRaisesRegex(ValueError, '不一致'):
                VERIFIER.verify(self.app)

    def test_rejects_missing_component(self):
        (self.app / 'Contents/Helpers/anydeck-apk-inspector').unlink()
        with self.assertRaisesRegex(ValueError, '缺少分发组件'):
            VERIFIER.verify(self.app)

    def test_rejects_preview_without_apk_registration(self):
        preview = plistlib.loads(self.preview_plist.read_bytes())
        preview['NSExtension']['NSExtensionAttributes']['QLSupportedContentTypes'] = ['public.zip-archive']
        self.preview_plist.write_bytes(plistlib.dumps(preview))
        self.sign()
        with self.assertRaisesRegex(ValueError, 'APK Quick Look'):
            VERIFIER.verify(self.app)

    def test_rejects_mislabeled_architecture_before_packaging(self):
        other = 'x86_64' if self.architecture == 'arm64' else 'arm64'
        manifest = self.app / 'Contents/Resources/ShareCore/manifest.json'
        with self.assertRaisesRegex(ValueError, 'manifest 与发布架构不一致'):
            VERIFIER.verify(self.app, other)
        # 即使 manifest 被错误标为另一架构，Mach-O 检查仍必须拒绝它。
        manifest.write_text(json.dumps({'architecture': other}))
        self.sign()
        with self.assertRaises(subprocess.CalledProcessError):
            VERIFIER.verify(self.app, other)

    def test_rejects_tampered_signature(self):
        (self.app / 'Contents/Resources/ShareCore/manifest.json').write_text(json.dumps({'architecture': self.architecture, 'changed': True}))
        with self.assertRaises(subprocess.CalledProcessError):
            VERIFIER.verify(self.app)

    def test_rejects_development_machine_library(self):
        library = self.app / 'Contents/Frameworks/libanydeck_device_bridge.dylib'
        self.run_command(['install_name_tool', '-id', '/opt/homebrew/lib/unbundled.dylib', str(library)])
        self.sign()
        with self.assertRaisesRegex(ValueError, '非便携动态库依赖'):
            VERIFIER.verify(self.app)

    def test_archives_preserve_signature_permissions_and_symlinks(self):
        output = self.root / 'release'
        self.run_command(['bash', str(ROOT / 'script/package_macos_release.sh'), str(self.app), str(output)])
        self.run_command(['shasum', '-a', '256', '-c', 'SHA256SUMS'], cwd=output)
        self.run_command(['hdiutil', 'verify', str(output / f'AnyDeck-macOS-{self.architecture}.dmg')])
        extracted = self.root / 'extracted'
        self.run_command(['ditto', '-x', '-k', str(output / f'AnyDeck-macOS-{self.architecture}.zip'), str(extracted)])
        app = extracted / 'AnyDeck.app'
        VERIFIER.verify(app)
        self.assertTrue((app / 'Contents/Resources/fixture-link').is_symlink())
        self.assertTrue(os.access(app / 'Contents/Helpers/anydeck-apk-inspector', os.X_OK))
        instructions = (output / 'INSTALL-macOS.md').read_text()
        self.assertIn('brew install android-platform-tools\n', instructions)
        self.assertNotIn('brew install android-platform-tools scrcpy', instructions)
        self.assertIn('无需在电脑上另外安装 scrcpy', instructions)
        self.assertIn('电脑本地录制', instructions)


if __name__ == '__main__':
    unittest.main()
