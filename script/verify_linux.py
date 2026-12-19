#!/usr/bin/env python3
"""在隔离的 Linux 桌面启动 AnyDeck，检查主窗口和模拟 Android 设备探查。"""
import json
import os
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import time


# 使用应用真正的 CLI 路径解析、列表解析和元数据探查，禁止接触宿主设备。
ADB = r"""#!/bin/sh
printf '%s\n' "$*" >> "$ANYDECK_ADB_LOG"
case "$*" in
  "devices -l")
    printf 'List of devices attached\nLINUX123\tdevice product:demo model:Linux_Phone device:demo transport_id:7\n\n' ;;
  "version"|"--version") echo 'Android Debug Bridge version 1.0.41' ;;
  "-s LINUX123 get-state") echo device ;;
  "-s LINUX123 exec-out screencap -p") cat "$HOME/preview.png" ;;
  "-s LINUX123 shell getprop ro.build.version.release") echo 14 ;;
  "-s LINUX123 shell getprop ro.build.version.sdk") echo 34 ;;
  "-s LINUX123 shell getprop ro.serialno") echo LINUX123 ;;
  *) exit 1 ;;
esac
"""


def check_bundle(bundle):
    """阻止误传非 x64 程序、裁剪目录或遗漏动态依赖。"""
    app = bundle / 'any_deck'
    if not os.access(app, os.X_OK):
        raise RuntimeError('缺少可执行的 any_deck')
    for path in ('data/icudtl.dat', 'data/flutter_assets/assets/brand/app_logo.png',
                 'lib/libflutter_linux_gtk.so', 'lib/libapp.so', 'lib/libanydeck_device_bridge.so'):
        if not (bundle / path).stat().st_size:
            raise RuntimeError(f'空文件 {path}')
    for binary in [app, *(bundle / 'lib').glob('*.so')]:
        with binary.open('rb') as stream:
            header = stream.read(20)
        if header[:6] != b'\x7fELF\x02\x01' or header[18:20] != b'\x3e\x00':
            raise RuntimeError(f'不是 Linux x64 ELF {binary}')
        # 插件由引擎加载，单独检查时补上与主程序 RPATH 相同的目录。
        env = dict(os.environ, LC_ALL='C')
        if binary != app:
            env['LD_LIBRARY_PATH'] = str(bundle / 'lib')
        deps = subprocess.check_output(['ldd', binary], text=True, timeout=10, env=env)
        if 'not found' in deps:
            raise RuntimeError(f'{binary}\n{deps}')
    return app


def probe_complete(log):
    """必须对列表返回的序列号继续执行属性查询。"""
    commands = log.read_text().splitlines() if log.exists() else []
    return {'devices -l', '-s LINUX123 shell getprop ro.build.version.sdk'} <= set(commands)


def visible_window(pid):
    result = subprocess.run(
        ['xdotool', 'search', '--onlyvisible', '--all', '--pid', str(pid),
         '--name', '^AnyDeck$'], capture_output=True, text=True, timeout=4, check=False,
    )
    return result.stdout.strip().splitlines() if result.returncode == 0 else []


def prepare_preferences(home, theme):
    """只在一次性 XDG 数据目录初始化，防止联网更新提示挡住测试点击。"""
    prefs = home / 'data' / 'com.github.anydeck' / 'shared_preferences.json'
    prefs.parent.mkdir(parents=True, exist_ok=True)
    with prefs.open('x') as output:
        json.dump({'flutter.settings.automaticUpdates': False,
                   'flutter.settings.themeMode': theme}, output)
    return prefs


def wait_for_sidebar(prefs, visible):
    """回读真实点击写入的偏好，拒绝未切换侧栏的截图。"""
    deadline = time.monotonic() + 5
    while time.monotonic() < deadline:
        try:
            if json.loads(prefs.read_text()).get('flutter.dashboard.sidebarVisible') is visible:
                return
        except (FileNotFoundError, json.JSONDecodeError):
            # 读写并发时可能暂时读到空文件。
            pass
        time.sleep(0.1)
    raise RuntimeError(f'侧栏未切换，期望 visible={visible}')


def capture_navigation(window, logs, prefs):
    """在隔离的 Xvfb 桌面保留宽窗、折叠、设置和窄窗的真实渲染结果。"""
    def capture(name):
        # 等待侧栏动画、路由以及软件渲染完成。
        time.sleep(1)
        subprocess.run(['scrot', str(logs / name)], timeout=5, check=True)

    def click(x, y):
        subprocess.run(['xdotool', 'mousemove', '--window', window, str(x), str(y),
                        'click', '1', 'mousemove', '0', '0'], timeout=5, check=True)

    capture('desktop.png')
    # 1100 × 780 默认窗口，左上角三色按钮后是侧栏开关。
    click(94, 18)
    wait_for_sidebar(prefs, False)
    capture('collapsed.png')
    click(94, 18)
    wait_for_sidebar(prefs, True)
    time.sleep(1)
    click(80, 736)
    capture('settings.png')
    subprocess.run(['xdotool', 'windowsize', window, '900', '780'], timeout=5, check=True)
    capture('narrow.png')


def verify(app, logs, home):
    # 使用可识别的测试色条检查真实 screencap 读取路径，不包含任何手机数据。
    from PIL import Image, ImageDraw
    preview = Image.new('RGB', (360, 740), '#162337')
    draw = ImageDraw.Draw(preview)
    for i, color in enumerate(('#43cfad', '#50b1f0', '#ae9afc', '#ffa75f')):
        draw.rectangle((90*i, 272, 90*i+89, 468), fill=color)
    preview.save(home / 'preview.png')
    platform_tools = home / 'platform-tools'
    platform_tools.mkdir()
    adb = platform_tools / 'adb'
    adb.write_text(ADB)
    adb.chmod(0o755)
    log = logs / 'adb.log'
    # 两个独立用户分别覆盖浅色和深色，DEB 按系统主题启动。
    theme = {'portable': 'light', 'appimage': 'dark'}.get(logs.name, 'system')
    prefs = prepare_preferences(home, theme)
    env = dict(os.environ, HOME=str(home), ANDROID_HOME=str(home),
               ANDROID_SDK_ROOT=str(home), ANYDECK_ADB_LOG=str(log),
               PATH=f'{platform_tools}:{os.environ["PATH"]}',
               ADB_SERVER_SOCKET=f'localfilesystem:{home}/no-server',
               XDG_CONFIG_HOME=str(home / 'config'), XDG_DATA_HOME=str(home / 'data'),
               XDG_CACHE_HOME=str(home / 'cache'))
    with (logs / 'app.log').open('w') as output:
        process = subprocess.Popen([app], env=env, stdout=output,
                                   stderr=subprocess.STDOUT, start_new_session=True)
        try:
            start = time.monotonic()
            ready = None
            while time.monotonic() - start < 90:
                if process.poll() is not None:
                    raise RuntimeError(f'程序提前退出 {process.returncode}')
                windows = visible_window(process.pid)
                if ready is None:
                    if windows and probe_complete(log):
                        ready = time.monotonic()
                    elif time.monotonic() - start >= 60:
                        break
                elif not windows:
                    raise RuntimeError('主窗口消失')
                elif time.monotonic() - ready >= 30:
                    if logs.name in ('portable', 'appimage'):
                        capture_navigation(windows[0], logs, prefs)
                        if not visible_window(process.pid):
                            raise RuntimeError('切换导航后主窗口消失')
                    print('AnyDeck 主窗口和模拟设备属性探查通过，持续可见 30 秒')
                    return
                time.sleep(1)
            raise RuntimeError('主窗口或设备属性查询超时')
        except Exception:
            # 渲染库由 GTK 运行时加载，ldd 无法捕获全部缺失依赖。
            for path in (logs / 'app.log', log):
                if path.exists():
                    print(path.name, path.read_text(errors='replace')[-4096:], file=sys.stderr)
            raise
        finally:
            # 关闭窗口可能驻留托盘，仅回收本次创建的进程组。
            try:
                if not (logs / 'desktop.png').exists():
                    subprocess.run(['scrot', str(logs / 'desktop.png')], timeout=5, check=True)
            finally:
                try:
                    os.killpg(process.pid, signal.SIGTERM)
                    process.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    os.killpg(process.pid, signal.SIGKILL)
                    process.wait(timeout=5)
                except ProcessLookupError:
                    pass


if __name__ == '__main__':
    directory = Path(sys.argv[2]).resolve()
    directory.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as temporary:
        app = check_bundle(Path(sys.argv[1]).resolve())
        launcher = Path(sys.argv[3]).absolute() if len(sys.argv) > 3 else app
        verify(launcher, directory, Path(temporary))
