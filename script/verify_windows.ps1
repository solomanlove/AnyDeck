# 只在独立的 GitHub Windows Runner 上执行，保护已有安装和用户数据。
param([switch]$CheckUI)
$ErrorActionPreference = 'Stop'
if (!$IsWindows -or $env:GITHUB_ACTIONS -ne 'true') { throw '需要 Windows Actions Runner' }
Set-Location "$PSScriptRoot/.."
$logs = (New-Item -ItemType Directory -Force 'build/windows/logs').FullName
$dist = (Resolve-Path 'build/windows/dist').Path
$install = "$env:LOCALAPPDATA\Programs\AnyDeck"
$key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\AnyDeck_is1'
$link = Join-Path ([Environment]::GetFolderPath('Programs')) 'AnyDeck.lnk'
$uninstaller = "$install\unins000.exe"
$portable = "$env:RUNNER_TEMP\AnyDeck portable"

function Write-Result([string]$message) {
    Write-Host $message
    Add-Content "$logs/verification.txt" $message
    Add-Content $env:GITHUB_STEP_SUMMARY "- $message"
}

function Invoke-Setup([string]$exe, [string]$phase) {
    $arguments = "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /LOG=`"$logs\$phase.log`""
    $process = Start-Process -FilePath $exe -ArgumentList $arguments -PassThru
    if (!$process.WaitForExit(120000)) {
        $process.Kill($true)
        throw "$phase 超时"
    }
    if ($process.ExitCode -ne 0) { throw "$phase 退出码 $($process.ExitCode)" }
}

function Test-Package {
    $sums = @(Get-Content "$dist/SHA256SUMS.txt")
    if ($sums.Count -ne 2) { throw '校验清单应包含 ZIP 和 EXE' }
    foreach ($file in @($zip, $setup)) {
        $hash = (Get-FileHash $file.FullName -Algorithm SHA256).Hash
        if ("$hash  $($file.Name)" -notin $sums) { throw "SHA256 不匹配 $file" }
        Write-Result "$($file.Name) SHA256 $hash"
    }
    [IO.Compression.ZipFile]::ExtractToDirectory($zip.FullName, $portable)
    Invoke-Setup $setup.FullName 'install'
    if (!(Test-Path $uninstaller)) { throw "缺少卸载程序 $uninstaller" }
    if (!(Test-Path $link)) { throw "缺少快捷方式 $link" }
    $entry = Get-ItemProperty $key
    Write-Result "卸载项 $($entry.DisplayName)，版本 $($entry.DisplayVersion)"
    if ($entry.DisplayName -ne 'AnyDeck' -or
        $setup.Name -ne "AnyDeck-$($entry.DisplayVersion)-windows-x64-setup.exe") {
        throw '卸载项产品名或版本与安装包不一致'
    }

    # 用绿色版逐文件比对，覆盖所有插件 DLL、AOT、资源和本地 CRT。
    $files = Get-ChildItem $portable -Recurse -File -Force
    foreach ($file in $files) {
        $relative = [IO.Path]::GetRelativePath($portable, $file.FullName)
        if ((Get-FileHash -LiteralPath "$install\$relative").Hash -ne
            (Get-FileHash -LiteralPath $file.FullName).Hash) { throw "安装文件不一致 $relative" }
    }
    Write-Result "静默安装通过，$($files.Count) 个文件与 ZIP 一致，卸载项和快捷方式已创建"
}

function Test-Launch {
    # 只在 UI 作业准备官方测试工具，首次截图前不解压，不随安装包分发。
    if ($CheckUI) {
        $url = 'https://dl.google.com/android/repository/platform-tools_r37.0.4-win.zip'
        $sdk = "$env:RUNNER_TEMP\platform-tools.zip"
        curl.exe -fsSL --retry 3 --max-time 60 $url -o $sdk
        if ($LASTEXITCODE -or (Get-FileHash $sdk).Hash -ne '03970b47fa3fa4115287c1ed1a47226bbee4d7af467abf42b31ddcdbac02722a') {
            throw 'Platform-Tools 校验失败'
        }
    }
    $options = @{}
    if ($CheckUI) {
        # 仅隔离待测子进程的预装 SDK，保留 verify 作业的真实 SDK 环境。
        $options.Environment = @{ ANDROID_HOME = $null; ANDROID_SDK_ROOT = $null }
    }
    $app = Start-Process "$install\any_deck.exe" -WorkingDirectory $install -PassThru @options
    try {
        # 主窗口在 Flutter 首帧后显示。拒绝只活着但没有窗口的进程。
        $timer = [Diagnostics.Stopwatch]::StartNew()
        do {
            if ($app.WaitForExit(500)) { throw "启动时退出 $($app.ExitCode)" }
            $app.Refresh()
            if ($timer.Elapsed.TotalSeconds -gt 60) { throw '主窗口未就绪' }
        } until ($app.MainWindowHandle -ne 0 -and $app.MainWindowTitle -like '*AnyDeck*' -and $app.Responding)
        Write-Result "主窗口就绪 PID=$($app.Id) HWND=$($app.MainWindowHandle) $($app.MainWindowTitle)"
        if ($CheckUI) {
            # Windows PowerShell 提供原生 UI Automation 和 System.Drawing。
            $env:ANYDECK_UI_PID = $app.Id
            powershell.exe -NoProfile -STA -Command "& ([scriptblock]::Create((Get-Content script/windows_ui.ps1 -Raw -Encoding UTF8)))"
            if ($LASTEXITCODE -or @(Get-ChildItem "$logs/*.png").Count -ne 20) {
                throw 'Windows 界面验证失败或截图不完整'
            }
        }
        if ($app.WaitForExit(30000)) { throw "30 秒内退出 $($app.ExitCode)" }
        $app.Refresh()
        if (!$app.MainWindowHandle -or !$app.Responding) { throw '主窗口消失或无响应' }
        Write-Result '启动后 30 秒主窗口仍可响应'
        $servers = @(Get-Process adb -ErrorAction SilentlyContinue)
        foreach ($server in $servers) { Write-Result "运行中的 ADB Server $($server.Path)" }
        # 按 PID 读取本次会话，不上传包含设备信息的完整应用日志。
        $log = Get-Content "$env:APPDATA\github\AnyDeck\logs\anydeck_$($app.Id)_main.log" -Raw
        if (!$log -or $log -notmatch "Session started; windows; pid=$($app.Id)" -or
            $log -match 'MissingPluginException|\[DLNA\] player title update failed|Process error: adb|\[DeviceDiscoveryTracker\] AdbException') {
            throw '主进程日志缺失或出现 ADB、插件异常'
        }
        Write-Result '本次主进程日志未发现 ADB 进程错误、设备发现异常或 DLNA 标题调用失败'
    } finally {
        # 关闭窗口会隐藏到托盘，只回收本次启动的进程树。
        if (!$app.HasExited) {
            $app.Kill($true)
            if (!$app.WaitForExit(10000)) { throw '应用进程未退出' }
        }
    }
}

foreach ($path in @($install, $key, $link, $portable)) {
    if (Test-Path $path) { throw "拒绝覆盖已有路径 $path" }
}
try {
    $zip = Get-Item "$dist/*.zip"
    $setup = Get-Item "$dist/*-setup.exe"
    if ($zip.Count -ne 1 -or $setup.Count -ne 1) { throw '制品缺失或不唯一' }
    try {
        Test-Package
        $installed = $true
        Test-Launch
    } finally {
        if (Test-Path $uninstaller) {
            Invoke-Setup $uninstaller 'uninstall'
            # Inno Setup 需要在临时副本退出后删除自身。
            for ($i = 0; $i -lt 30 -and (Test-Path $install); $i++) { Start-Sleep 1 }
            foreach ($path in @($install, $key, $link)) {
                if (Test-Path $path) { throw "卸载残留 $path" }
            }
            if (Get-Process -Name any_deck -ErrorAction SilentlyContinue) { throw '仍有应用进程' }
            Write-Result '卸载通过，安装目录、快捷方式、卸载项和应用进程均已清除'
        } elseif ($installed) { throw '未找到卸载程序' }
    }
} catch {
    Write-Result "验证失败 $($_.Exception.Message)"
    throw
}
