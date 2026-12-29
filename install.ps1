#Requires -Version 5.1
<#
    每日提醒 · 安装
    在桌面创建「每日提醒」快捷方式，不需要管理员权限。
#>
[CmdletBinding()]
param(
    [string]$ShortcutPath = ''
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Definition

foreach ($name in @('reminder.ps1', '提醒.bat', 'launcher.exe', 'assets\icon.ico')) {
    if (-not (Test-Path -LiteralPath (Join-Path $root $name))) {
        throw "找不到 $name，请先把整个 zip 完整解压后再运行安装。"
    }
}

if ([string]::IsNullOrWhiteSpace($ShortcutPath)) {
    $desktop = [Environment]::GetFolderPath('Desktop')
    if ([string]::IsNullOrWhiteSpace($desktop)) { throw '找不到桌面文件夹。' }
    $ShortcutPath = Join-Path $desktop '每日提醒.lnk'
}

$shell = New-Object -ComObject WScript.Shell
$shortcut = $shell.CreateShortcut($ShortcutPath)
$shortcut.TargetPath       = Join-Path $root '提醒.bat'
$shortcut.WorkingDirectory = $root
$shortcut.IconLocation     = (Join-Path $root 'assets\icon.ico') + ',0'
$shortcut.Description      = '每日提醒 - 每天 / 每周 / 指定日期'
$shortcut.WindowStyle      = 1
$shortcut.Save()

Write-Host ''
Write-Host '  装好了：桌面已出现「每日提醒」' -ForegroundColor Green
Write-Host '  双击它打开菜单： [1] 添加提醒  [2] 删除提醒  [3] 测试弹窗  [0] 退出'
Write-Host "  快捷方式：$ShortcutPath"
Write-Host ''
