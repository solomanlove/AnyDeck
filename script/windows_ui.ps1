# 从已安装的 AnyDeck 进程获取窗口和辅助功能树，仅截图该窗口。
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes,System.Drawing,System.Windows.Forms
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class AnyDeckWindow {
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

Start-Sleep 5
Save-Window '01-startup'
$nodes = $root.FindAll([Windows.Automation.TreeScope]::Descendants, [Windows.Automation.Condition]::TrueCondition)
Write-Host "控件数 $($nodes.Count)"
$nodes | ForEach-Object {
    "$($_.Current.ControlType.ProgrammaticName) $($_.Current.BoundingRectangle) $($_.Current.Name)"
} | Out-File "$logs\controls.txt" -Encoding utf8
