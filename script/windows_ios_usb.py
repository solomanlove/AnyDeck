"""构建 AnyDeck Windows USB helper，仅借用锁定版本的 QuickTime 协议解析。"""
from pathlib import Path
import os
import re
import shutil
import subprocess
import sys
import tempfile

revision = 'd81396e2e7758d98c2a594853b64f98b54a8a871'
repo = Path(__file__).resolve().parents[1]
out = repo / 'build/windows/ios_usb'
out.mkdir(parents=True, exist_ok=True)
source = Path(sys.argv[1]) if len(sys.argv) == 2 else out / 'upstream'
if not source.exists():
    subprocess.run(['git', 'init', '-q', str(source)], check=True)
    subprocess.run(['git', 'fetch', '--depth=1',
                    'https://github.com/danielpaulus/quicktime_video_hack.git', revision],
                   cwd=source, check=True)
    subprocess.run(['git', 'checkout', '--detach', revision], cwd=source, check=True)
if subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=source).decode().strip() != revision:
    raise ValueError('QuickTime 源码版本不符')
root = Path(tempfile.mkdtemp(dir=out))
shutil.copytree(repo / 'windows/ios_usb', root, dirs_exist_ok=True)
(root / 'go.mod').write_text('module github.com/danielpaulus/quicktime_video_hack\n\ngo 1.23\n')
shutil.copy2(source / 'LICENSE', out / 'ios-usb-LICENSE.txt')
capture = source / 'screencapture'
files = [capture / 'messageprocessor.go', capture / 'interfaces.go']
for module in ['common', 'coremedia', 'packet']:
    files.extend(p for p in (capture / module).glob('*.go') if not p.name.endswith('_test.go'))
for path in files:
    target = root / path.relative_to(source)
    target.parent.mkdir(exist_ok=True, parents=True)
    # 标准库日志走 stderr，stdout 只允许二进制帧。去掉外部日志、libusb 和 GStreamer 依赖。
    text = path.read_text().replace('"github.com/sirupsen/logrus"', '"log"')
    text = text.replace('logrus.', 'log.')
    text = re.sub(r'log\.(Debug|Info|Warn|Error)(f?)\(', r'log.Print\2(', text)
    target.write_text(text)
subprocess.run(['go', 'test', '-count=1', '.'], cwd=root, check=True)
subprocess.run(['go', 'build', '-trimpath', '-o', str(out / 'anydeck-ios-usb.exe'), '.'],
               cwd=root, check=True, env=dict(os.environ, GOOS='windows', GOARCH='amd64', CGO_ENABLED='0'))
