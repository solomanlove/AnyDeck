# 仅供持有已核准 Windows x64 私有制品与独立发布摘要的构建环境使用。
# 不从 PATH 加载核心，不将私有文件、密钥或私有仓库凭据上传到公开工作流。
param(
    [Parameter(Mandatory)][string] $Core,
    [Parameter(Mandatory)][ValidatePattern('^[a-fA-F0-9]{64}$')][string] $Sha256
)
$ErrorActionPreference = 'Stop'
Set-Location "$PSScriptRoot/.."
$source = Get-Item -LiteralPath $Core
if ($source.PSIsContainer -or $source.Name -ne 'anydeck-share-core.exe' -or
    (Get-FileHash -LiteralPath $source.FullName -Algorithm SHA256).Hash -ne $Sha256) {
    throw 'Windows Share Core 文件名或摘要不匹配'
}
$expected = $Sha256.ToLowerInvariant()
flutter build windows --release --no-pub --dart-define=ANYDECK_ENABLE_SHARE_CORE=true "--dart-define=ANYDECK_WINDOWS_SHARE_CORE_SHA256=$expected"
if ($LASTEXITCODE) { throw 'Windows 构建失败' }
$dir = New-Item -ItemType Directory -Force 'build/windows/x64/runner/Release/ShareCore'
$dest = Join-Path $dir.FullName 'anydeck-share-core.exe'
Copy-Item -LiteralPath $source.FullName -Destination $dest -Force
if ((Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash -ne $expected) {
    throw 'Windows Share Core 安装后校验失败'
}
