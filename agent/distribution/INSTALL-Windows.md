# AnyDeck Windows x64 安装说明

- 安装版下载 `AnyDeck-Windows-x64-Setup.exe`，按提示安装到当前用户目录。可从开始菜单启动，在 Windows「已安装的应用」中卸载。
- 便携版下载 `AnyDeck-Windows-x64.zip`，完整解压后运行 `any_deck.exe`，请保留同目录的 DLL 和 data 文件夹。
- 本版未签名。请从 AnyDeck 官方 Release 下载，在 PowerShell 中用以下命令核对结果与同一版本的 `SHA256SUMS`。如果摘要不一致，请勿运行。

```powershell
Get-FileHash .\AnyDeck-Windows-x64-Setup.exe -Algorithm SHA256
Get-FileHash .\AnyDeck-Windows-x64.zip -Algorithm SHA256
```

设备连接需要相应的 ADB 或 HDC 等工具。Windows 版未包含 macOS 的 Share Core 私有互传组件。安装、启动和卸载检查不涵盖所有设备的投屏或控制兼容性。
