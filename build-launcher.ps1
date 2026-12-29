# 重新编译无黑框启动器（只有修改 launcher.cs 后才需要运行）
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Definition
$csc = 'C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path -LiteralPath $csc)) { $csc = 'C:\Windows\Microsoft.NET\Framework\v4.0.30319\csc.exe' }
if (-not (Test-Path -LiteralPath $csc)) { throw '找不到系统自带的 .NET 编译器 csc.exe。' }
$out = Join-Path $root 'launcher.exe'
& $csc /nologo /target:winexe /optimize+ /out:$out (Join-Path $root 'launcher.cs')
if ($LASTEXITCODE -ne 0) { throw 'launcher.exe 编译失败。' }
Write-Host "已编译：$out"
