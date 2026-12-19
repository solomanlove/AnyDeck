# 在临时的 Windows Runner 中操作安装后的 AnyDeck，坐标以固定大小窗口为基准。
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
if ($env:GITHUB_ACTIONS -ne 'true' -or !$env:ANYDECK_UI_PID) { throw '需要 Windows UI 验证进程' }
Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes,System.Drawing,System.Windows.Forms
Add-Type -ReferencedAssemblies System.Drawing @'
using System;
using System.Drawing;
using System.Runtime.InteropServices;

// 只捕获 Flutter 视图的客户区，不抓取整个桌面。
public static class AnyDeckWindow {
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] public static extern void mouse_event(uint flags, uint x, uint y, uint data, UIntPtr extra);
    [DllImport("user32.dll")] public static extern IntPtr WindowFromPoint(Point point);
    [DllImport("user32.dll")] public static extern IntPtr GetAncestor(IntPtr hwnd, uint flags);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hwnd, int state);
    [DllImport("user32.dll")] public static extern bool IsZoomed(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr hwnd, IntPtr hdc, uint flags);
    [DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr hwnd, int x, int y, int w, int h, bool repaint);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr hwnd, out Rectangle rect);
    [DllImport("user32.dll")] public static extern IntPtr ChildWindowFromPointEx(IntPtr hwnd, Point point, uint flags);

    [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr hwnd, ref Point point);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr hwnd, int index);

    // 对比桌面上实际可见的标题与窗口截图，上下底色需连续，关闭按钮需可见。
    public static bool CheckTitle(IntPtr hwnd, IntPtr view, Bitmap image) {
        Point origin = Point.Empty;
        if (GetForegroundWindow() != hwnd || !ClientToScreen(view, ref origin)) return false;
        if (GetAncestor(WindowFromPoint(new Point(origin.X + 400, origin.Y + 14)), 2) != hwnd)
            return false;
        using (var title = new Bitmap(image.Width, 36))
        using (var graphics = Graphics.FromImage(title)) {
            graphics.CopyFromScreen(origin, Point.Empty, title.Size);
            return HasTitle(title) && HasTitle(image) &&
                Math.Abs(title.GetPixel(400, 14).R - image.GetPixel(400, 14).R) < 10;
        }
    }

    static bool HasTitle(Bitmap image) {
        Color fill = image.GetPixel(400, 33);
        int strokes = 0;
        for (int y = 0; y < 26; y++) {
            if (Math.Abs(image.GetPixel(400, y).R - fill.R) > 10) return false;
            for (int x = image.Width - 31; x < image.Width - 15; x++)
                if (Math.Abs(image.GetPixel(x, y).R - fill.R) > 60) strokes++;
        }
        return strokes > 10;
    }

    // 识别安装入口以及重新检测按钮，避免向无关区域发送点击。
    public static bool NeedsAdb(Bitmap image) {
        int count = 0;
        for (int y = 355; y < 418; y++)
            for (int x = 648; x < 763; x++) {
                Color c = image.GetPixel(x, y);
                if (c.G - c.R > 50) count++;
            }
        return count > 100;
    }

    public static int RecheckY(Bitmap image) {
        for (int y = 510; y < image.Height - 55; y++) {
            Color c = image.GetPixel(508, y);
            if (c.G - c.R > 120) return y + 20;
        }
        throw new InvalidOperationException("ADB recheck button not found");
    }

    // 在标题或工具栏的固定区域检查文本笔画，不比较随时间变化的日志和 IP。
    public static int Ink(Bitmap image, int x, int y, int w, int h) {
        int count = 0;
        for (int row = y; row < y + h; row++)
            for (int col = x; col < x + w; col++)
                if (image.GetPixel(col, row).GetBrightness() < 0.48) count++;
        return count;
    }

    // 采样内容区的明暗像素，避免黑屏、白屏或只有外框也通过。
    public static bool HasContent(Bitmap image) {
        int dark = 0, light = 0;
        for (int y = 40; y < image.Height - 40; y += 3)
            for (int x = 90; x < image.Width - 30; x += 3) {
                float value = image.GetPixel(x, y).GetBrightness();
                if (value < 0.63) dark++;
                if (value > 0.77) light++;
            }
        return dark > 80 && light > 80;
    }
}
'@
[void][AnyDeckWindow]::SetProcessDPIAware()
$app = Get-Process -Id ([int]$env:ANYDECK_UI_PID)
$hwnd = $app.MainWindowHandle
$logs = (Resolve-Path 'build/windows/logs').Path
$screen = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
$preferences = "$env:APPDATA\github\AnyDeck\shared_preferences.json"
if ($app.Path -ne "$env:LOCALAPPDATA\Programs\AnyDeck\any_deck.exe" -or
    $screen.Width -lt 990 -or $screen.Height -lt 690) {
    throw "进程或桌面不符合验证要求 $screen"
}
[void][AnyDeckWindow]::SetForegroundWindow($hwnd)
[void][AnyDeckWindow]::MoveWindow($hwnd, 5, 5, 980, 680, $true)
$root = [Windows.Automation.AutomationElement]::FromHandle($hwnd)

# 在 100% 缩放的默认浅色桌面检查顶栏高亮、标题和设备视图选中底色。
function Test-Home([Drawing.Bitmap]$image, [bool]$list = $false) {
    $nav = $image.GetPixel(15, 54)
    $wallPixel = $image.GetPixel(767, 163)
    $listPixel = $image.GetPixel(836, 163)
    $difference = [int]$listPixel.R - [int]$wallPixel.R
    return ($nav.G - $nav.R -gt 12 -and
        [AnyDeckWindow]::Ink($image, 26, 83, 84, 28) -gt 150 -and
        (($list -and $difference -lt -12) -or (!$list -and $difference -gt 12)))
}

function Test-Console([Drawing.Bitmap]$image, [bool]$open) {
    $nav = $image.GetPixel(($image.Width - 70), 54)
    $highlight = $nav.G - $nav.R -gt 12
    $visible = [AnyDeckWindow]::Ink($image, 12, ($image.Height - 286), 67, 33) -gt 70
    return ($highlight -eq $open -and $visible -eq $open)
}

function Test-Settings([Drawing.Bitmap]$image, [bool]$english = $false) {
    $nav = $image.GetPixel(($image.Width - 34), 54)
    $tail = [AnyDeckWindow]::Ink($image, 70, 84, 46, 29)
    return ($nav.G - $nav.R -gt 12 -and
        [AnyDeckWindow]::Ink($image, 27, 83, 40, 28) -gt 50 -and
        (($english -and $tail -gt 50) -or (!$english -and $tail -lt 10)))
}

# 同一帧同时用于校验和存档。异步切换未完成时有界重试，超时保留失败帧。
function Save-Window([string]$name, [string]$description, [scriptblock]$check) {
    $timer = [Diagnostics.Stopwatch]::StartNew()
    do {
        $app.Refresh()
        if ($app.HasExited -or !$app.Responding -or $app.MainWindowHandle -ne $hwnd) {
            throw "$name 应用退出、无响应或主窗口已变化"
        }
        $view = [AnyDeckWindow]::ChildWindowFromPointEx($hwnd, [Drawing.Point]::new(200, 200), 7)
        $area = [Drawing.Rectangle]::Empty
        if ($view -eq $hwnd -or ![AnyDeckWindow]::GetClientRect($view, [ref]$area) -or
            $area.Width -lt 700 -or $area.Height -lt 400) { throw '无法读取 Flutter 视图' }
        $image = [Drawing.Bitmap]::new($area.Width, $area.Height)
        $graphics = [Drawing.Graphics]::FromImage($image)
        try {
            $dc = $graphics.GetHdc()
            try { $ok = [AnyDeckWindow]::PrintWindow($view, $dc, 3) }
            finally { $graphics.ReleaseHdc($dc) }
            if (!$ok) { throw 'Win32 窗口截图失败' }
            $titleOk = [AnyDeckWindow]::CheckTitle($hwnd, $view, $image)
            # 检查实际创建后的样式，防止系统在重绘时重新加上标题栏。
            $caption = ([AnyDeckWindow]::GetWindowLong($hwnd, -16) -band 0x00C00000) -eq 0x00C00000
            $passed = !$caption -and $titleOk -and [AnyDeckWindow]::HasContent($image) -and (& $check $image)
            if ($passed -or $timer.Elapsed.TotalSeconds -ge 8) {
                $image.Save("$logs\$name.png", [Drawing.Imaging.ImageFormat]::Png)
                if (!$passed) { throw "$name 未通过画面或状态校验，标题栏=$titleOk WS_CAPTION=$caption" }
                $result = "$name $description ($($area.Width) x $($area.Height))"
                Write-Host $result
                Add-Content "$logs\ui.txt" $result -Encoding UTF8
                Add-Content "$logs/ui.html" "<h2>$result</h2><img src='$name.png' alt='$description'>" -Encoding UTF8
                Add-Content $env:GITHUB_STEP_SUMMARY "- $result" -Encoding UTF8
                return
            }
        } finally {
            $graphics.Dispose()
            $image.Dispose()
        }
        Start-Sleep -Milliseconds 300
    } while ($true)
}

# 只有指定位置确实落在目标窗口时才允许发送鼠标事件。
function Invoke-Click([int]$x, [int]$y) {
    $area = $root.Current.BoundingRectangle
    if ($app.HasExited -or $area.Width -ne 980 -or $area.Height -ne 680) { throw '窗口尺寸已变化' }
    # 按客户区定位，负数 y 表示从底部起算，避免系统边框改变点击目标。
    $client = [Drawing.Rectangle]::Empty
    if (![AnyDeckWindow]::GetClientRect($hwnd, [ref]$client)) { throw '无法获取客户区' }
    if ($y -lt 0) { $y += $client.Height }
    $point = [Drawing.Point]::new($x, $y)
    if (![AnyDeckWindow]::ClientToScreen($hwnd, [ref]$point)) { throw '无法定位客户区' }
    if ([AnyDeckWindow]::GetAncestor([AnyDeckWindow]::WindowFromPoint($point), 2) -ne $hwnd) {
        throw "目标被遮挡 $point"
    }
    if (![AnyDeckWindow]::SetCursorPos($point.X, $point.Y)) { throw '鼠标定位失败' }
    Start-Sleep -Milliseconds 140
    [AnyDeckWindow]::mouse_event(2, 0, 0, 0, [UIntPtr]::Zero)
    Start-Sleep -Milliseconds 80
    [AnyDeckWindow]::mouse_event(4, 0, 0, 0, [UIntPtr]::Zero)
    Start-Sleep -Milliseconds 120
    [void][AnyDeckWindow]::SetCursorPos(1, 1)
    Start-Sleep -Milliseconds 700
}

# 回读 Flutter 实际写入的设置，不修改用户偏好文件。
function Test-Setting([string]$key, [string]$expected) {
    try {
        $prefs = Get-Content $preferences -Raw -Encoding UTF8 | ConvertFrom-Json
        return $prefs."flutter.settings.$key" -eq $expected
    } catch { return $false }
}

# HTML 索引仅引用本次截图，便于从 Actions 下载后离线逐张检查。
@'
<!doctype html><html lang="zh-CN"><meta charset="utf-8"><title>AnyDeck Windows UI</title>
<style>body{max-width:1024px;margin:2rem auto;padding:0 1rem;font:16px system-ui;color:#18302b}
img{display:block;max-width:100%;height:auto;border:1px solid #cbd5e1}h2{margin-top:2em;font-size:18px}</style>
<h1>AnyDeck Windows 界面验证</h1>
<p>下方按实际操作顺序列出通过检查的画面。完整结果见 verification.txt 和 Actions 日志。</p>
'@ | Set-Content "$logs/ui.html" -Encoding UTF8
Start-Sleep 3
Save-Window '00-adb-missing' '未安装 ADB 的首次引导' {
    (Test-Home $args[0]) -and [AnyDeckWindow]::NeedsAdb($args[0])
}

# 仅在临时 Runner 中模拟完成官方工具解压，不改 PATH，验证应用能重新发现下载目录。
$tools = "$env:APPDATA\github\AnyDeck\tools"
if ($env:ANYDECK_RUNNER -ne 'github-hosted' -or (Test-Path "$tools\platform-tools")) {
    throw '仅允许在干净的 GitHub 托管环境配置 ADB'
}
Expand-Archive "$env:RUNNER_TEMP\platform-tools.zip" -DestinationPath $tools
$adb = "$tools\platform-tools\adb.exe"
$startup = [Drawing.Bitmap]::new("$logs\00-adb-missing.png")
try {
    $buttonY = [AnyDeckWindow]::RecheckY($startup)
    Invoke-Click 540 $buttonY
}
finally { $startup.Dispose() }
Save-Window '01-startup' '重新检测后 ADB 就绪' {
    # 等待刷新结束、重新检测按钮恢复可用，避免截到处理中间态。
    $button = $args[0].GetPixel(574, $buttonY)
    ($button.G - $button.R -gt 120) -and (Test-Home $args[0]) -and
        ![AnyDeckWindow]::NeedsAdb($args[0]) -and
        @(Get-Process adb -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $adb }).Count -gt 0
}
Invoke-Click 832 174
Save-Window '02-list' '选中列表' { Test-Home $args[0] $true }
Invoke-Click 766 174
Save-Window '03-wall' '切回设备墙' { Test-Home $args[0] }
Invoke-Click 161 54
Save-Window '03a-emulators' '模拟器管理' {
    $nav = $args[0].GetPixel(120, 54)
    $nav.G - $nav.R -gt 12 -and [AnyDeckWindow]::Ink($args[0], 26, 83, 112, 28) -gt 150
}
Invoke-Click 272 54
Save-Window '03b-receivers' '投屏接收' {
    $nav = $args[0].GetPixel(232, 54)
    $nav.G - $nav.R -gt 12 -and [AnyDeckWindow]::Ink($args[0], 26, 83, 84, 28) -gt 150
}
Invoke-Click 380 54
Save-Window '03c-versions' '系统版本' {
    $nav = $args[0].GetPixel(338, 54)
    $nav.G - $nav.R -gt 12 -and [AnyDeckWindow]::Ink($args[0], 26, 83, 84, 28) -gt 150
}
Invoke-Click 48 54
Invoke-Click 908 54
Save-Window '04-console' '展开控制台' { Test-Console $args[0] $true }
Invoke-Click 908 54
Save-Window '05-console-closed' '收起控制台' {
    (Test-Home $args[0]) -and (Test-Console $args[0] $false)
}
Invoke-Click 944 54
Save-Window '06-settings' '从顶栏进入常规设置' { Test-Settings $args[0] }

# 966 像素宽的设置使用左侧分类，常规设置菜单从下方展开，每项高度 34。
Invoke-Click 901 294
Invoke-Click 878 365
Save-Window '07-dark' '深色模式' {
    ($args[0].GetPixel(10, 220).R -lt 80) -and (Test-Setting themeMode dark)
}
# 在深色模式下检查真实功能页与导航，随后回到相同设置项。
Invoke-Click 48 54
Save-Window '07a-dark-home' '深色设备管理' {
    ($args[0].GetPixel(10, 220).R -lt 80) -and ($args[0].GetPixel(15, 54).G -gt $args[0].GetPixel(15, 54).R + 12)
}
Invoke-Click 272 54
Save-Window '07b-dark-receivers' '深色投屏接收' {
    ($args[0].GetPixel(10, 220).R -lt 80) -and ($args[0].GetPixel(232, 54).G -gt $args[0].GetPixel(232, 54).R + 12)
}
Invoke-Click 944 54
Invoke-Click 901 294
Invoke-Click 878 331
Save-Window '08-light' '浅色模式' {
    ($args[0].GetPixel(10, 220).R -gt 220) -and (Test-Setting themeMode light)
}
Invoke-Click 901 228
Invoke-Click 878 300
Save-Window '09-english' '切换至英文' {
    (Test-Settings $args[0] $true) -and (Test-Setting language en)
}
Invoke-Click 901 228
Invoke-Click 878 265
Save-Window '10-chinese' '切回简体中文' {
    (Test-Settings $args[0]) -and (Test-Setting language zh)
}

[void][AnyDeckWindow]::ShowWindow($hwnd, 3)
Start-Sleep 1
Save-Window '11-maximized' '最大化' {
    $origin = [Drawing.Point]::Empty
    [AnyDeckWindow]::IsZoomed($hwnd) -and [AnyDeckWindow]::ClientToScreen($hwnd, [ref]$origin) -and
        $origin.X -eq $screen.X -and $origin.Y -eq $screen.Y -and
        $args[0].Width -eq $screen.Width -and $args[0].Height -eq $screen.Height
}
[void][AnyDeckWindow]::ShowWindow($hwnd, 9)
Start-Sleep 1
Save-Window '12-restored' '还原设置窗口' {
    ![AnyDeckWindow]::IsZoomed($hwnd) -and (Test-Settings $args[0])
}
Invoke-Click 48 54
Save-Window '13-home' '返回设备管理' { Test-Home $args[0] }
[void][AnyDeckWindow]::MoveWindow($hwnd, 5, 5, 760, 600, $true)
Start-Sleep 1
Save-Window '14-narrow' '缩小窗口' {
    $root.Current.BoundingRectangle.Width -eq 760 -and $args[0].Width -le 760 -and
        $args[0].Height -le 600 -and [AnyDeckWindow]::Ink($args[0], 26, 83, 84, 28) -gt 150
}
