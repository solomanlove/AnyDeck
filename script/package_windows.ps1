# 将同一份 Flutter Release 目录封装为绿色版和当前用户安装包。
$ErrorActionPreference = 'Stop'
Set-Location "$PSScriptRoot/.."
$release = (Resolve-Path 'build/windows/x64/runner/Release').Path
$dist = (New-Item -ItemType Directory -Force 'build/windows/dist').FullName
if ((Get-Content pubspec.yaml -Raw) -notmatch '(?m)^version: (\d+\.\d+\.\d+\+\d+)\s*$') {
    throw '无法识别 pubspec.yaml 版本'
}
$version = $Matches[1]

# 将可再分发的 x64 CRT 放在 exe 旁，避免依赖目标机的 Visual Studio 环境。
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$vs = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
$crt = Get-ChildItem "$vs\VC\Redist\MSVC\*\x64\Microsoft.VC*.CRT" -Directory |
    Sort-Object FullName -Descending | Select-Object -First 1
if (!$crt) { throw '找不到 x64 VC++ CRT' }
Copy-Item "$($crt.FullName)\*.dll" $release -Force
foreach ($file in @('any_deck.exe', 'flutter_windows.dll', 'msvcp140.dll', 'vcruntime140.dll',
        'vcruntime140_1.dll', 'data/app.so', 'data/icudtl.dat', 'data/flutter_assets/AssetManifest.bin',
        'data/flutter_assets/assets/scrcpy/scrcpy-server.jar')) {
    if ((Get-Item "$release/$file").Length -eq 0) { throw "空文件 $file" }
}

$compiler = "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe"
if (!(Test-Path $compiler)) {
    choco install innosetup --version=6.4.3 --yes --no-progress
    if ($LASTEXITCODE) { throw 'Inno Setup 安装失败' }
}
& $compiler "/DAppVersion=$version" 'windows/AnyDeck.iss'
if ($LASTEXITCODE) { throw "Inno Setup 编译失败 $LASTEXITCODE" }
$base = "AnyDeck-$version-windows-x64"
$zip = "$dist/$base.zip"
if (Test-Path $zip) { Remove-Item $zip }
[IO.Compression.ZipFile]::CreateFromDirectory($release, $zip)
Get-FileHash $zip, "$dist/$base-setup.exe" -Algorithm SHA256 |
    ForEach-Object { "$($_.Hash)  $(Split-Path $_.Path -Leaf)" } |
    Tee-Object -FilePath "$dist/SHA256SUMS.txt"
