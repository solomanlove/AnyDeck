# 在临时的 Windows Runner 中操作安装后的 AnyDeck，坐标以固定大小窗口为基准。
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
if ($env:GITHUB_ACTIONS -ne 'true' -or !$env:ANYDECK_UI_PID) { throw '需要 Windows UI 验证进程' }
Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes,System.Drawing,System.Windows.Forms
Add-Type -ReferencedAssemblies System.Drawing @'
using System;
using System.Drawing;
using System.Runtime.InteropServices;

// 仅捕获目标 HWND 的客户区，避免 PrintWindow 在自绘标题栏上叠加系统装饰。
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
    [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr hwnd, ref Point point);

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
if ($app.ProcessName -ne 'any_deck' -or $screen.Width -lt 990 -or $screen.Height -lt 690) {
    throw "进程或桌面不符合验证要求 $screen"
}
[void][AnyDeckWindow]::SetForegroundWindow($hwnd)
[void][AnyDeckWindow]::MoveWindow($hwnd, 5, 5, 980, 680, $true)
$root = [Windows.Automation.AutomationElement]::FromHandle($hwnd)

function Save-Window([string]$name) {
    $app.Refresh()
    if ($app.HasExited -or !$app.Responding -or $app.MainWindowHandle -ne $hwnd) {
        throw "$name 应用退出、无响应或主窗口已变化"
    }
    $area = [Drawing.Rectangle]::Empty
    $origin = [Drawing.Point]::Empty
    if (![AnyDeckWindow]::GetClientRect($hwnd, [ref]$area) -or
        ![AnyDeckWindow]::ClientToScreen($hwnd, [ref]$origin)) { throw '无法读取客户区' }
    Write-Host "$name $area $origin"
    $image = [Drawing.Bitmap]::new($area.Width, $area.Height)
    $graphics = [Drawing.Graphics]::FromImage($image)
    try {
        $dc = $graphics.GetHdc()
        try { $ok = [AnyDeckWindow]::PrintWindow($hwnd, $dc, 3) }
        finally { $graphics.ReleaseHdc($dc) }
        if (!$ok) { throw 'Win32 窗口截图失败' }
        $image.Save("$logs\$name.png", [Drawing.Imaging.ImageFormat]::Png)
        if (![AnyDeckWindow]::HasContent($image)) { throw "$name 客户区缺少有效内容" }
    } finally {
        $graphics.Dispose()
        $image.Dispose()
    }
}

# 只有指定位置确实落在目标窗口时才允许发送鼠标事件。
function Invoke-Click([int]$x, [int]$y) {
    $area = $root.Current.BoundingRectangle
    if ($area.Width -ne 980 -or $area.Height -ne 680) { throw '窗口尺寸已变化' }
    $point = [Drawing.Point]::new($area.X + $x, $area.Y + $y)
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
    $value = (Get-Content $preferences -Raw -Encoding UTF8 | ConvertFrom-Json)."flutter.settings.$key"
    Write-Host "$key=$value"
    if ($value -ne $expected) { throw "设置未生效 $key，应为 $expected" }
}

Start-Sleep 5
Save-Window '01-startup'
Invoke-Click 840 138
Save-Window '02-list'
Invoke-Click 774 138
Save-Window '03-wall'
Invoke-Click 46 575
Save-Window '04-console'
Invoke-Click 46 575
Save-Window '05-console-closed'
Invoke-Click 46 627
Save-Window '06-settings'

# 常规设置菜单从下方展开，每项高度 34。
Invoke-Click 910 294
Invoke-Click 882 365
Save-Window '07-dark'
Test-Setting themeMode dark
Invoke-Click 910 294
Invoke-Click 882 331
Save-Window '08-light'
Test-Setting themeMode light
Invoke-Click 910 228
Invoke-Click 882 300
Save-Window '09-english'
Test-Setting language en
Invoke-Click 910 228
Invoke-Click 882 265
Save-Window '10-chinese'
Test-Setting language zh

[void][AnyDeckWindow]::ShowWindow($hwnd, 3)
Start-Sleep 1
Save-Window '11-maximized'
if (![AnyDeckWindow]::IsZoomed($hwnd)) { throw '未最大化' }
[void][AnyDeckWindow]::ShowWindow($hwnd, 9)
Start-Sleep 1
Save-Window '12-restored'
if ([AnyDeckWindow]::IsZoomed($hwnd)) { throw '未还原' }
Invoke-Click 46 138
Save-Window '13-home'
[void][AnyDeckWindow]::MoveWindow($hwnd, 5, 5, 760, 600, $true)
Start-Sleep 1
Save-Window '14-narrow'
if ($root.Current.BoundingRectangle.Width -ne 760) { throw '未缩放' }
