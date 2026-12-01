"""在私有临时目录验证真实签名、父进程交接与 App Bundle 原子替换。"""
import hashlib
import os
from pathlib import Path
import plistlib
import platform
import shutil
import subprocess
import sys
import tempfile
import time
import unittest

ROOT = Path(__file__).resolve().parents[2]


@unittest.skipUnless(sys.platform == 'darwin', 'requires macOS')
class MacOSUpdaterTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tools = tempfile.TemporaryDirectory()
        cls.addClassCleanup(cls.tools.cleanup)
        root = Path(cls.tools.name)
        subprocess.run([ROOT / 'script/build_macos_updater.sh'], check=True, env={
            **os.environ, 'ARCHS': platform.machine(), 'PROJECT_DIR': str(ROOT / 'macos'),
            'TARGET_BUILD_DIR': str(root), 'WRAPPER_NAME': 'Tools.app'})
        cls.binary = root / 'Tools.app/Contents/Helpers/anydeck-updater'
        cls.app_binary = root / 'AnyDeck'
        # 目标 App 用标记文件证明 Launch Services 启动了新版进程。
        source = root / 'fixture.m'
        source.write_text('''#import <Foundation/Foundation.h>
int main(void) { @autoreleasepool {
 NSString *app = NSBundle.mainBundle.bundlePath;
 NSString *path = [app.stringByDeletingLastPathComponent stringByAppendingPathComponent:@"launched"];
 return ![[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"]
     writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil]; } }''')
        subprocess.run(['clang', '-fobjc-arc', '-framework', 'Foundation', source, '-o', cls.app_binary], check=True)

    def setUp(self):
        workspace = tempfile.TemporaryDirectory(prefix='anydeck update fixture ')
        self.addCleanup(workspace.cleanup)
        self.root = Path(workspace.name)
        self.old = self.bundle(self.root, '1.0.1')
        self.helper = self.old / 'Contents/Helpers/anydeck-updater'
        self.new = self.bundle(self.root / 'source', '1.0.2')
        self.archive = self.root / 'update.zip'
        self.pack()

    def bundle(self, folder, version):
        app = folder / 'AnyDeck.app'
        (app / 'Contents/MacOS').mkdir(parents=True)
        (app / 'Contents/Helpers').mkdir()
        shutil.copy2(self.binary, app / 'Contents/Helpers/anydeck-updater')
        shutil.copy2(self.app_binary, app / 'Contents/MacOS/AnyDeck')
        (app / 'Contents/Info.plist').write_bytes(plistlib.dumps({
            'CFBundleIdentifier': 'com.github.anydeck', 'CFBundleShortVersionString': version,
            'CFBundleVersion': '1', 'CFBundleExecutable': 'AnyDeck', 'CFBundlePackageType': 'APPL',
            'LSUIElement': True}))
        subprocess.run(['codesign', '-fs', '-', '--deep', app], check=True, capture_output=True)
        return app

    def pack(self):
        subprocess.run(['ditto', '-c', '-k', '--keepParent', self.new, self.archive], check=True)
        self.digest = hashlib.sha256(self.archive.read_bytes()).hexdigest()

    def args(self):
        return [str(self.helper), str(self.archive), self.digest, '1.0.1', '1.0.2']

    def test_digest_mismatch_keeps_old_bundle(self):
        self.digest = '0' * 64
        result = subprocess.run(self.args() + [str(os.getpid())], capture_output=True, timeout=15)
        self.assertEqual(result.returncode, 6)
        self.assertNotIn(b'READY', result.stdout)
        self.assertFalse(list(self.root.glob('.anydeck-update.*')))

    def test_rejects_wrong_bundle_version(self):
        args = self.args()
        args[4] = '2.0.0'
        result = subprocess.run(args + [str(os.getpid())], capture_output=True, timeout=15)
        self.assertEqual(result.returncode, 8)
        self.assertNotIn(b'READY', result.stdout)

    def test_wrong_architecture_never_allows_quit(self):
        other = 'x86_64' if platform.machine() == 'arm64' else 'arm64'
        subprocess.run(['clang', '-arch', other, '-x', 'c', '-', '-o', self.new / 'Contents/MacOS/AnyDeck'],
                       input=b'int main(void) { return 0; }', check=True)
        subprocess.run(['codesign', '-fs', '-', '--deep', self.new], check=True, capture_output=True)
        self.pack()
        result = subprocess.run(self.args() + [str(os.getpid())], capture_output=True, timeout=15)
        self.assertEqual(result.returncode, 9)
        self.assertNotIn(b'READY', result.stdout)

    def test_invalid_signature_never_allows_quit(self):
        (self.new / 'Contents/unsealed-file').write_text('modified')
        self.pack()
        result = subprocess.run(self.args() + [str(os.getpid())], capture_output=True, timeout=15)
        self.assertEqual(result.returncode, 9)
        self.assertNotIn(b'READY', result.stdout)

    def test_cancelled_quit_discards_staging(self):
        result = subprocess.run(self.args() + [str(os.getpid())], input=b'cancel\n', capture_output=True, timeout=15)
        self.assertEqual(result.stdout, b'READY\n')
        self.assertEqual(result.returncode, 11)
        self.assertFalse(list(self.root.glob('.anydeck-update.*')))
        self.assertEqual(plistlib.loads((self.old / 'Contents/Info.plist').read_bytes())['CFBundleShortVersionString'], '1.0.1')

    def test_exit_then_relaunch_new_bundle(self):
        wrapper = """import subprocess, sys, os
p = subprocess.Popen(sys.argv[1:] + [str(os.getpid())], stdout=subprocess.PIPE)
if p.stdout.readline() != b'READY\\n': sys.exit(1)
os._exit(0)"""
        subprocess.run([sys.executable, '-c', wrapper, *self.args()], check=True, timeout=20)
        deadline = time.monotonic() + 20
        marker = self.root / 'launched'
        while time.monotonic() < deadline:
            if marker.exists() and not list(self.root.glob('.anydeck-update.*')):
                break
            time.sleep(.1)
        self.assertEqual(marker.read_text(), '1.0.2')
        self.assertFalse(list(self.root.glob('.anydeck-update.*')))

    def test_failed_launch_restores_original_inode(self):
        # 对真实交换函数注入启动失败，避免依赖系统弹出的启动错误对话框。
        harness = self.root / 'rollback.m'
        harness.write_text('''#define main updaterMain
#import "main.m"
#undef main
static int attempts;
static BOOL launch(NSString *app) { return ++attempts == 2; }
int main(int argc, const char **argv) { @autoreleasepool {
 NSString *app = @(argv[1]), *next = @(argv[2]);
 struct stat old, restored; lstat(argv[1], &old); BOOL keep = NO;
 int status = exchangeAndReopen(app, next, old, &keep, launch);
 lstat(argv[1], &restored);
 return !(status == 13 && !keep && attempts == 2 && old.st_ino == restored.st_ino);
} }''')
        binary = self.root / 'rollback'
        subprocess.run(['clang', '-fobjc-arc', '-I', ROOT / 'macos/Updater', '-framework', 'Foundation',
                        '-framework', 'CoreFoundation', harness, '-o', binary], check=True)
        subprocess.run([binary, self.old, self.new], check=True)
