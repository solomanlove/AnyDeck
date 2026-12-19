# 只编译未签名的原生扩展和模拟测试，不安装设备、注册 COM 或更改系统策略。
param([ValidateSet('microphone','camera')][string]$Target)
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot
$vs = & "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
Import-Module "$vs\Common7\Tools\Microsoft.VisualStudio.DevShell.dll"
Enter-VsDevShell -VsInstallPath $vs -SkipAutomaticLocation -DevCmdArguments '-arch=x64 -host_arch=x64'
$work = New-Item -Type Directory -Force "$repo\build\windows\extensions\$Target"
Set-Location $work
function Get-ExtensionSource($project, $revision) {
  git init -q .
  if ($LASTEXITCODE -or !(Test-Path .git)) { throw "初始化扩展目录失败" }
  git fetch --depth=1 "https://github.com/$project.git" $revision
  if ($LASTEXITCODE -or (git rev-parse FETCH_HEAD) -ne $revision) { throw '上游版本校验失败' }
  git checkout -q --detach -f FETCH_HEAD
  if ($LASTEXITCODE) { throw '源码提取失败' }
}
if ($Target -eq 'camera') {
  Get-ExtensionSource 'tshino/softcam' '9f249cf8620a52f4f43a18fb91c8120aeeee5b3b'
  # 单独的 CLSID、共享内存及互斥量，避免与其它 DirectShow 软件冲突。
  $file = 'src/softcam/softcam.cpp'
  (Get-Content $file -Raw).Replace('0xaef3b972, 0x5fa5, 0x4647', '0x6f32d654, 0xe4b0, 0x426a').Replace('DirectShow Softcam','AnyDeck Camera') | Set-Content $file
  $file = 'src/softcamcore/FrameBuffer.cpp'
  (Get-Content $file -Raw).Replace('DirectShow Softcam/', 'AnyDeck.Camera.v1/') | Set-Content $file
  msbuild softcam.sln /t:softcam /p:Platform=x64 /p:Configuration=Release /v:minimal
  if ($LASTEXITCODE) { throw 'DirectShow 编译失败' }
  Copy-Item dist/bin/x64/softcam.dll AnyDeckCamera.dll
  return
}

Get-ExtensionSource 'VirtualDrivers/Virtual-Audio-Driver' 'bb34fba15faf569a6ae9bdea360bc1cf4821354e'
$mic = "$repo\windows\extensions\microphone"
cl /nologo /std:c++17 /utf-8 /W4 /WX "$mic\pcm_test.cpp"
if ($LASTEXITCODE) { throw 'PCM 测试编译失败' }
.\pcm_test.exe
if ($LASTEXITCODE) { throw 'PCM 模拟失败' }
python "$mic\prepare.py" .
if ($LASTEXITCODE) { throw '生成 WaveRT 采集端失败' }

# 在构建目录解开 WDK，直接使用头文件和静态库，不运行签名和部署目标。
nuget install Microsoft.Windows.WDK.x64 -Version 10.0.26100.6584 -OutputDirectory packages -Source https://api.nuget.org/v3/index.json -NonInteractive -DirectDownload
if ($LASTEXITCODE) { throw 'WDK 获取失败' }
function Find-KitDirectory($pattern) {
  $file = Get-ChildItem packages -Recurse -File | Where-Object FullName -like $pattern | Select-Object -First 1
  if (!$file) { throw "WDK 缺少 $pattern" }
  return $file.DirectoryName
}
$km = Find-KitDirectory '*\km\ntddk.h'
$wdf = Find-KitDirectory '*\kmdf\1.33\wdf.h'
$lib = Find-KitDirectory '*\km\x64\portcls.lib'
$wdfLib = Find-KitDirectory '*\kmdf\x64\1.33\WdfDriverEntry.lib'
$files = (Get-ChildItem Source/*/*.cpp).FullName
cl /nologo /c /kernel /Zl /GR- /GS /O2 /std:c++17 /utf-8 /D_AMD64_ /DAMD64 /D_WIN64 /D_WIN32_WINNT=0x0A00 /DNTDDI_VERSION=0x0A00000C /D_KERNEL_MODE /DUNICODE /D_UNICODE /DKMDF_VERSION_MAJOR=1 /DKMDF_VERSION_MINOR=33 /D_USE_WAVERT_ /D_USE_IPortClsRuntimePower /D_NEW_DELETE_OPERATORS_ /DPC_IMPLEMENTATION /DDEBUG_LEVEL=DEBUGLVL_TERSE "/I$km" "/I$km\crt" "/I$wdf" /ISource/Inc /ISource/Main /ISource/Filters /ISource/Utilities /ISource $files
if ($LASTEXITCODE) { throw 'WaveRT 编译失败' }
$objects = $files | ForEach-Object { [IO.Path]::GetFileNameWithoutExtension($_) + '.obj' }
link /nologo /driver /subsystem:native /nodefaultlib /entry:FxDriverEntry /out:AnyDeckMicrophone.sys "/libpath:$lib" "/libpath:$wdfLib" $objects WdfDriverEntry.lib WdfLdr.lib BufferOverflowFastFailK.lib ntoskrnl.lib hal.lib wmilib.lib portcls.lib stdunk.lib libcntpr.lib ks.lib
if ($LASTEXITCODE) { throw 'WaveRT 链接失败' }
