# 从已安装的 AnyDeck 进程获取窗口和辅助功能树，仅截图该窗口。
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes,System.Drawing,System.Windows.Forms
Add-Type -ReferencedAssemblies System.Drawing @'
using System;
using System.Runtime.InteropServices;
public static class AnyDeckWindow {
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] public static extern void mouse_event(uint flags, uint x, uint y, uint data, UIntPtr extra);
    [DllImport("user32.dll")] public static extern IntPtr WindowFromPoint(System.Drawing.Point point);
    [DllImport("user32.dll")] public static extern IntPtr GetAncestor(IntPtr hwnd, uint flags);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hwnd, int state);
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr hwnd, IntPtr hdc, uint flags);
    [DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr hwnd, int x, int y, int w, int h, bool repaint);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hwnd);
}
'@
[void][AnyDeckWindow]::SetProcessDPIAware()
$app = Get-Process -Id ([int]$env:ANYDECK_UI_PID)
$hwnd = $app.MainWindowHandle
$logs = (Resolve-Path 'build/windows/logs').Path
$screen = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
Write-Host "工作区 $screen"
[void][AnyDeckWindow]::SetForegroundWindow($hwnd)
[void][AnyDeckWindow]::MoveWindow($hwnd, 5, 5, 980, 680, $true)
$root = [Windows.Automation.AutomationElement]::FromHandle($hwnd)

function Save-Window([string]$name) {
    $area = $root.Current.BoundingRectangle
    Write-Host "$name $area"
    $image = [Drawing.Bitmap]::new([int]$area.Width, [int]$area.Height)
    $graphics = [Drawing.Graphics]::FromImage($image)
    try {
        $dc = $graphics.GetHdc()
        try { $ok = [AnyDeckWindow]::PrintWindow($hwnd, $dc, 2) }
        finally { $graphics.ReleaseHdc($dc) }
        if (!$ok) { throw 'Win32 窗口截图失败' }
        $image.Save("$logs\$name.png", [Drawing.Imaging.ImageFormat]::Png)
    } finally {
        $graphics.Dispose()
        $image.Dispose()
    }
}

# 只有指定位置确实落在目标窗口时才允许发送鼠标事件。
function Invoke-Click([int]$x, [int]$y) {
    $area = $root.Current.BoundingRectangle
    $point = [Drawing.Point]::new($area.X + $x, $area.Y + $y)
    if ([AnyDeckWindow]::GetAncestor([AnyDeckWindow]::WindowFromPoint($point), 2) -ne $hwnd) {
        throw "目标被遮挡 $point"
    }
    [void][AnyDeckWindow]::SetCursorPos($point.X, $point.Y)
    Start-Sleep -Milliseconds 140
    [AnyDeckWindow]::mouse_event(2, 0, 0, 0, [UIntPtr]::Zero)
    Start-Sleep -Milliseconds 80
    [AnyDeckWindow]::mouse_event(4, 0, 0, 0, [UIntPtr]::Zero)
    Start-Sleep -Milliseconds 120
    [void][AnyDeckWindow]::SetCursorPos(1, 1)
    Start-Sleep -Milliseconds 700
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
Invoke-Click 46 627
Save-Window '05-settings'
$nodes = $root.FindAll([Windows.Automation.TreeScope]::Descendants, [Windows.Automation.Condition]::TrueCondition)
Write-Host "控件数 $($nodes.Count)"
$nodes | ForEach-Object {
    "$($_.Current.ControlType.ProgrammaticName) $($_.Current.BoundingRectangle) $($_.Current.Name)"
} | Out-File "$logs\controls.txt" -Encoding utf8
Get-ChildItem "$env:APPDATA\*\*\shared_preferences.json" | ForEach-Object { Write-Host $_.FullName }
[void][AnyDeckWindow]::ShowWindow($hwnd, 3)
Start-Sleep 1
Save-Window '06-maximized'
