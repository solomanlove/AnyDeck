# 仅在 Windows 构建环境准备 UCRT64 工具及协议依赖，不启动接收服务。
$ErrorActionPreference = 'Stop'
Set-Location "$PSScriptRoot/.."
$env:MSYSTEM = 'UCRT64'
$env:CHERE_INVOKING = '1'
$bash = 'C:\msys64\usr\bin\bash.exe'
if (!(Test-Path $bash)) { throw '缺少 MSYS2 UCRT64 构建工具' }
& $bash -lc 'pacman -Sy --noconfirm --needed make mingw-w64-ucrt-x86_64-{gcc,pkgconf,libplist,openssl}'
if ($LASTEXITCODE) { throw 'MSYS2 依赖安装失败' }
& $bash -lc 'bash script/windows_airplay.sh'
if ($LASTEXITCODE) { throw 'UxPlay 构建失败' }
