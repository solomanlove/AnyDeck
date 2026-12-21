"""合并同一次构建的 macOS 和 Windows 制品，校验后创建正式版。"""
import hashlib
from pathlib import Path
import re
import shutil
import subprocess
import sys


def digest(path):
    """流式计算大安装包的 SHA-256。"""
    with path.open('rb') as stream:
        result = hashlib.sha256()
        for block in iter(lambda: stream.read(1024 * 1024), b''):
            result.update(block)
        return result.hexdigest()


def prepare(root, tag):
    """按锁定版本和文件名读取清单，Windows 对外保持固定文件名。"""
    version = re.search(r'^version: (\d+\.\d+\.\d+\+\d+)$',
                        (root / 'pubspec.yaml').read_text(), re.M)[1]
    if tag != 'v' + version.split('+')[0]:
        raise ValueError('发布标签与项目版本不一致')
    release = root / 'release'
    output = release / 'public'
    output.mkdir(exist_ok=True)
    files = []

    def copy(source, name, manifest):
        if not source.stat().st_size or f'{digest(source)}  {source.name}' not in manifest:
            raise ValueError(f'未通过 SHA-256 校验 {source.name}')
        shutil.copyfile(source, output / name)
        files.append(name)

    for arch in ('arm64', 'x86_64'):
        folder = release / arch
        manifest = (folder / 'SHA256SUMS').read_text().splitlines()
        for ext in ('dmg', 'zip'):
            name = f'AnyDeck-macOS-{arch}.{ext}'
            copy(folder / name, name, manifest)
        guide = folder / 'INSTALL-macOS.md'
        if guide.read_bytes() != (root / 'agent/distribution' / guide.name).read_bytes():
            raise ValueError('macOS 安装说明不一致')
        if arch == 'arm64':
            copy(guide, guide.name, manifest)

    folder = release / 'windows'
    # PowerShell 输出大写摘要和 CRLF，统一转为小写摘要与 LF。
    manifest = [line[:64].lower() + line[64:] for line in
                (folder / 'SHA256SUMS.txt').read_text(encoding='utf-8-sig').splitlines()]
    for suffix, target in [('-setup.exe', '-Setup.exe'), ('.zip', '.zip')]:
        copy(folder / f'AnyDeck-{version}-windows-x64{suffix}',
             'AnyDeck-Windows-x64' + target, manifest)
    guide = root / 'agent/distribution/INSTALL-Windows.md'
    shutil.copyfile(guide, output / guide.name)
    files.append(guide.name)
    (output / 'SHA256SUMS').write_text(''.join(
        f'{digest(output / name)}  {name}\n' for name in sorted(files)))
    notes = '\n\n'.join((output / f'INSTALL-{system}.md').read_text()
                        for system in ('Windows', 'macOS'))
    (output / 'notes.md').write_text(notes)
    return output, files + ['SHA256SUMS']


if __name__ == '__main__':
    tag = sys.argv[1]
    output, files = prepare(Path.cwd(), tag)
    title = f'AnyDeck {tag} · macOS Apple Silicon / Intel · Windows x64'
    existing = subprocess.run(
        ['gh', 'release', 'view', tag], cwd=output, check=False,
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
    ).returncode == 0
    if existing:
        # 标签创建与构建发布可以分开完成，已有空 Release 时直接补齐正式附件。
        subprocess.run(
            ['gh', 'release', 'upload', tag, *files, '--clobber'],
            cwd=output, check=True,
        )
        subprocess.run(
            ['gh', 'release', 'edit', tag, '--title', title,
             '--notes-file', 'notes.md'],
            cwd=output, check=True,
        )
    else:
        subprocess.run(
            ['gh', 'release', 'create', tag, *files, '--verify-tag',
             '--title', title, '--notes-file', 'notes.md'],
            cwd=output, check=True,
        )
