#Requires -Version 5.1
<#
    每日 / 每周 / 指定日期提醒 · 简易版
    ------------------------------------------------------------
    每条提醒 = 一个 Windows 计划任务。每天、每周指定的星期几，
    或只在一个具体日期到点弹窗。弹窗要点「知道了」或稍后提醒才关闭。

    用法（双击桌面「每日提醒」或 提醒.bat 有菜单，也可以命令行）：
        reminder.ps1 -Add "喝水" -At 08:30                      每天
        reminder.ps1 -Add "交单" -At 18:00 -Days 一,三,五       每周
        reminder.ps1 -Add "交材料" -At 09:00 -Date 2026-12-31   指定日期，只提醒一次
        reminder.ps1 -List                                      查看全部
        reminder.ps1 -Remove <id>                               按唯一 id 删除
        reminder.ps1 -Remove 08:30                              按时间删除（唯一时）
        reminder.ps1 -Remove all                                全部删除
        reminder.ps1 -Resync                                    按现有数据重建任务
        reminder.ps1 -Test                                      通过真实启动器弹测试窗
#>
[CmdletBinding()]
param(
    [switch]$List,
    [string]$Add    = '',
    [string]$At     = '',
    [string]$Days   = '',
    [string]$Date   = '',
    [string]$Remove = '',
    [string]$Show   = '',
    [string]$SnoozeTask = '',
    [switch]$Resync,
    [switch]$Test,
    [switch]$TestLaunch
)

$ErrorActionPreference = 'Stop'
$SelfPath   = $MyInvocation.MyCommand.Definition
$Root       = Split-Path -Parent $SelfPath
$DataFile   = Join-Path $Root 'reminders.json'
$BackupDir  = Join-Path $Root 'backups'
$LogFile    = Join-Path $Root 'reminder.log'
$LauncherPath = Join-Path $Root 'launcher.exe'
$TaskPrefix = 'DailyReminder_'
$LegacyTaskPrefix = 'DshReminder_'
$SnoozePrefix = $TaskPrefix + 'Snooze_'
$LegacySnoozePrefix = $LegacyTaskPrefix + 'Snooze_'
$SnoozeMinutes = 10
$DayNames = @('日', '一', '二', '三', '四', '五', '六')
if ($args.Count -gt 0) { throw ('无法识别的参数：' + ($args -join ' ')) }

# ---------------------------------------------------------------- 日志 / 数据

function Write-Log([string]$Message) {
    try {
        $line = '{0}  {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
        Add-Content -LiteralPath $LogFile -Value $line -Encoding UTF8
    } catch { }
}

function Convert-LegacyOnceItems($Items) {
    # 旧版「按最近星期几的一次提醒」没有具体日期；在读取时转换为确定日期并保存，
    # 避免以后 -Resync 时按“下一个周X”反复复活。
    $changed = $false
    foreach ($it in @($Items)) {
        if ([string]$it.repeat -ne 'once') { continue }
        $days = @($it.days)
        if ($days.Count -ne 1) { throw ("旧版一次提醒 {0} 缺少星期，无法转换。" -f $it.id) }
        $n = [int]$days[0]
        if ($n -lt 0 -or $n -gt 6) { throw ("旧版一次提醒 {0} 的星期无效。" -f $it.id) }
        $timeText = Normalize-Time $it.time
        $dt = (Get-Date).Date.Add([timespan]::ParseExact($timeText, 'hh\:mm', [cultureinfo]::InvariantCulture))
        while ([int]$dt.DayOfWeek -ne $n) { $dt = $dt.AddDays(1) }
        if ($dt -le (Get-Date)) { $dt = $dt.AddDays(7) }
        $it | Add-Member -NotePropertyName repeat -NotePropertyValue 'date' -Force
        $it | Add-Member -NotePropertyName date -NotePropertyValue $dt.ToString('yyyy-MM-dd') -Force
        if ($it.PSObject.Properties['days']) { $it.PSObject.Properties.Remove('days') }
        $changed = $true
    }
    return $changed
}

function Read-Reminders {
    if (-not (Test-Path -LiteralPath $DataFile)) { return @() }
    try { $raw = Get-Content -LiteralPath $DataFile -Raw -Encoding UTF8 } catch { throw '无法读取 reminders.json。' }
    if ([string]::IsNullOrWhiteSpace($raw)) { return @() }
    try { $data = $raw | ConvertFrom-Json } catch { throw 'reminders.json 内容损坏，请从 backups 文件夹恢复。' }
    if ($null -eq $data) { return @() }
    # PowerShell 5.1 会把整个数组作为单个对象返回，必须用管道枚举，才能逐条转换旧数据并保持计数。
    $list = @($data | ForEach-Object { $_ })
    if (Convert-LegacyOnceItems $list) {
        Write-Reminders $list
        Write-Log '已把旧版按星期的一次提醒转换为具体日期。'
    }
    return $list
}

function Write-Reminders($Items) {
    $list = @($Items)
    if ($list.Count -eq 0) { $json = '[]' } else { $json = ConvertTo-Json -InputObject $list -Depth 5 }
    if ($list.Count -gt 0) {
        $check = $json | ConvertFrom-Json
        if (@($check).Count -ne $list.Count) { throw '提醒数据校验失败，未写入。' }
    }
    $utf8 = New-Object System.Text.UTF8Encoding($true)
    $tmp = $DataFile + '.tmp'
    [System.IO.File]::WriteAllText($tmp, $json, $utf8)
    try {
        $checkTmp = Get-Content -LiteralPath $tmp -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($list.Count -gt 0 -and @($checkTmp).Count -ne $list.Count) { throw '写入校验失败。' }
        if (Test-Path -LiteralPath $DataFile) {
            if (-not (Test-Path -LiteralPath $BackupDir)) { New-Item -ItemType Directory -Path $BackupDir -Force | Out-Null }
            $bak = Join-Path $BackupDir ('reminders-' + (Get-Date -Format 'yyyyMMdd-HHmmss-fff') + '.json')
            [System.IO.File]::Replace($tmp, $DataFile, $bak)
            Get-ChildItem -LiteralPath $BackupDir -Filter 'reminders-*.json' -File |
                Sort-Object LastWriteTime -Descending | Select-Object -Skip 5 |
                Remove-Item -Force -ErrorAction SilentlyContinue
        } else {
            [System.IO.File]::Move($tmp, $DataFile)
        }
    } catch {
        Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
        throw
    }
}

function Remove-RemindersById($Items, [string]$Id) {
    # 用 -cne 比较字符串，避免数组被 PowerShell 的 -ne 当作“包含该 id”而误删。
    return @(@($Items) | Where-Object { [string]$_.id -cne $Id })
}

function New-ItemId {
    return 'r' + [guid]::NewGuid().ToString('N').Substring(0, 6)
}

function Normalize-Time([string]$Value) {
    if ($Value -match '^\s*(\d{1,2})\s*[:：]\s*(\d{1,2})\s*$') {
        $h = [int]$Matches[1]; $m = [int]$Matches[2]
    } elseif ($Value -match '^\s*(\d{1,2})(\d{2})\s*$') {
        $h = [int]$Matches[1]; $m = [int]$Matches[2]
    } else {
        throw "时间格式不对：'$Value'。请写成 08:30 这种 24 小时制。"
    }
    if ($h -lt 0 -or $h -gt 23 -or $m -lt 0 -or $m -gt 59) {
        throw "时间超出范围：'$Value'。小时 0-23，分钟 0-59。"
    }
    return ('{0:00}:{1:00}' -f $h, $m)
}

function Resolve-DateText([string]$Value) {
    if ([string]::IsNullOrWhiteSpace($Value)) { throw '请填写日期，例如 2026-12-31 或 明天。' }
    $v = $Value.Trim()
    $today = (Get-Date).Date
    if ($v -match '^(今天|今日)$') { return $today }
    if ($v -match '^(明天|明日)$') { return $today.AddDays(1) }
    if ($v -match '^后天$') { return $today.AddDays(2) }
    if ($v -match '^(\d{4})\s*[-/.年]\s*(\d{1,2})\s*[-/.月]\s*(\d{1,2})\s*日?$') {
        try { return [datetime]::new([int]$Matches[1], [int]$Matches[2], [int]$Matches[3]) }
        catch { throw "日期不存在：'$Value'。" }
    }
    if ($v -match '^(\d{1,2})\s*[-/.月]\s*(\d{1,2})\s*日?$') {
        try {
            $dt = [datetime]::new($today.Year, [int]$Matches[1], [int]$Matches[2])
            if ($dt -lt $today) { $dt = [datetime]::new($today.Year + 1, [int]$Matches[1], [int]$Matches[2]) }
            return $dt
        } catch { throw "日期不存在：'$Value'。请写完整年份。" }
    }
    throw "日期格式不对：'$Value'。请写 2026-12-31、12月31日、明天 等。"
}

function Get-ReminderKind($Item) {
    $r = [string]$Item.repeat
    if ($r -eq 'date') { return 'date' }
    if ($r -eq 'weekly') { return 'weekly' }
    if ($r -eq '' -or $r -eq 'daily') { return 'daily' }
    throw ("提醒 {0} 的重复方式无法识别。" -f $Item.id)
}

function Get-ReminderDays($Item) {
    $kind = Get-ReminderKind $Item
    if ($kind -eq 'daily') { return @(0..6) }
    if ($kind -ne 'weekly') { throw ("提醒 {0} 不是按星期重复的提醒。" -f $Item.id) }
    if ($null -eq $Item.days) { throw ("提醒 {0} 缺少星期设置，请先修正数据。" -f $Item.id) }
    $result = @()
    foreach ($d in @($Item.days)) {
        $n = [int]$d
        if ($n -lt 0 -or $n -gt 6 -or ($result -contains $n)) { throw ("提醒 {0} 的星期设置无效。" -f $Item.id) }
        $result += $n
    }
    if ($result.Count -eq 0) { throw ("提醒 {0} 未选择星期。" -f $Item.id) }
    return @($result | Sort-Object)
}

function ConvertTo-WeekIndex([string]$Value) {
    switch ($Value) {
        '日' { 0 }; '一' { 1 }; '二' { 2 }; '三' { 3 }
        '四' { 4 }; '五' { 5 }; '六' { 6 }
    }
}

function Resolve-Weekdays([string]$Value) {
    if ([string]::IsNullOrWhiteSpace($Value) -or $Value -match '^[每天日]$') {
        throw '请指定星期，例如 五 或 一,三,五。'
    }
    $raw = @($Value -split '[,，、\s]+' | Where-Object { $_ })
    $found = @()
    foreach ($token in $raw) {
        if ($token -match '^[日天]$') { $n = 0 }
        elseif ($token -match '^星期([日天一二三四五六])$' -or $token -match '^周([日一二三四五六])$') { $n = ConvertTo-WeekIndex $Matches[1] }
        elseif ($token -match '^[1-7]$') { $n = [int]$token % 7 }
        else { $n = ConvertTo-WeekIndex $token }
        if ($n -lt 0) { throw "星期 '${token}' 无法识别。请用 一 到 日，例如 一,三,五。" }
        if ($found -notcontains $n) { $found += $n }
    }
    return @($found | Sort-Object)
}

function Get-ReminderDateTime($Item) {
    if ((Get-ReminderKind $Item) -ne 'date') { throw ("提醒 {0} 不是指定日期提醒。" -f $Item.id) }
    try {
        $d = [datetime]::ParseExact([string]$Item.date, 'yyyy-MM-dd', [cultureinfo]::InvariantCulture)
        $t = [timespan]::ParseExact((Normalize-Time $Item.time), 'hh\:mm', [cultureinfo]::InvariantCulture)
        return $d.Add($t)
    } catch {
        throw ("提醒 {0} 的日期或时间无效。" -f $Item.id)
    }
}

function Get-ReminderScheduleText($Item) {
    $kind = Get-ReminderKind $Item
    if ($kind -eq 'date') { return ('{0} {1}' -f $Item.date, $Item.time) }
    if ($kind -eq 'weekly') {
        $days = @(Get-ReminderDays $Item)
        return ('每周{0} {1}' -f (($days | ForEach-Object { $DayNames[$_] }) -join '、'), $Item.time)
    }
    return ('每天 {0}' -f $Item.time)
}

function Get-ReminderKey($Item) {
    $kind = Get-ReminderKind $Item
    if ($kind -eq 'date') { return ('date|{0}|{1}' -f $Item.date, $Item.time) }
    if ($kind -eq 'weekly') { return ('weekly|{0}|{1}' -f $Item.time, ((Get-ReminderDays $Item) -join ',')) }
    return ('daily|{0}' -f $Item.time)
}

# ---------------------------------------------------------------- 计划任务

function Get-TaskState([string]$TaskName) {
    try { return (Get-ScheduledTask -TaskName $TaskName -ErrorAction Stop).State.ToString() }
    catch { return '未注册' }
}

function Quote-Arg([string]$Value) {
    if ($Value -match '[\s"]') { return '"' + $Value.Replace('"', '\"') + '"' }
    return $Value
}

function New-ReminderTaskAction([string[]]$ReminderArgs) {
    $argLine = (($ReminderArgs | ForEach-Object { Quote-Arg ([string]$_) }) -join ' ')
    if (Test-Path -LiteralPath $LauncherPath) {
        return New-ScheduledTaskAction -Execute $LauncherPath -Argument $argLine
    }
    $psLine = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $SelfPath + '" ' + $argLine
    return New-ScheduledTaskAction -Execute 'cmd.exe' -Argument ('/c ' + $psLine)
}

function Register-ReminderTask($Item) {
    $taskName = $TaskPrefix + $Item.id
    $kind = Get-ReminderKind $Item
    $oneShot = ($kind -eq 'date')
    if ($oneShot) {
        $next = Get-ReminderDateTime $Item
        if ($next -le (Get-Date)) { throw ("这个日期时间已经过去了：{0}" -f (Get-ReminderScheduleText $Item)) }
    } else {
        $next = (Get-Date).Date.Add([timespan]::ParseExact((Normalize-Time $Item.time), 'hh\:mm', [cultureinfo]::InvariantCulture))
        if ($next -le (Get-Date)) { $next = $next.AddDays(1) }
        if ($kind -eq 'weekly') {
            $days = @(Get-ReminderDays $Item)
            while ($days -notcontains ([int]$next.DayOfWeek)) { $next = $next.AddDays(1) }
        }
    }
    $action = New-ReminderTaskAction @('-Show', $Item.id)
    if ($oneShot) {
        $trigger = New-ScheduledTaskTrigger -Once -At $next
    } elseif ($kind -eq 'daily') {
        $trigger = New-ScheduledTaskTrigger -Daily -At $next
    } else {
        $selected = @((Get-ReminderDays $Item) | ForEach-Object { [System.Enum]::ToObject([System.DayOfWeek], $_) })
        $trigger = New-ScheduledTaskTrigger -Weekly -At $next -DaysOfWeek $selected
    }
    $trigger.StartBoundary = $next.ToString('yyyy-MM-ddTHH:mm:ss', [cultureinfo]::InvariantCulture)
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
        -StartWhenAvailable -MultipleInstances Parallel -ExecutionTimeLimit ([TimeSpan]::Zero)
    Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger `
        -Settings $settings -Description ('每日提醒：' + $Item.text) -Force | Out-Null
    Write-Log ("注册任务 {0}：{1}  {2}" -f $taskName, (Get-ReminderScheduleText $Item), $Item.text)
}

function Unregister-TaskSafe([string]$TaskName) {
    if ([string]::IsNullOrWhiteSpace($TaskName)) { return }
    try { Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction Stop } catch { }
}

function Unregister-ReminderTask([string]$Id) {
    Unregister-TaskSafe ($TaskPrefix + $Id)
    Unregister-TaskSafe ($LegacyTaskPrefix + $Id)
    Write-Log "删除任务 $($TaskPrefix + $Id)"
}

function Get-ReminderSnoozeTasks([string]$Id) {
    $all = @(Get-ScheduledTask -TaskName ($SnoozePrefix + $Id + '_*') -ErrorAction SilentlyContinue)
    $all += @(Get-ScheduledTask -TaskName ($LegacySnoozePrefix + $Id + '_*') -ErrorAction SilentlyContinue)
    return $all
}

function Remove-ReminderSnoozeTasks([string]$Id) {
    foreach ($t in @(Get-ReminderSnoozeTasks $Id)) { Unregister-TaskSafe $t.TaskName }
}

function Register-SnoozeTask($Item, [int]$Minutes = $SnoozeMinutes) {
    $name = $SnoozePrefix + $Item.id + '_' + (Get-Date -Format 'yyyyMMddHHmmssfff')
    $at = (Get-Date).AddMinutes($Minutes)
    $action = New-ReminderTaskAction @('-Show', $Item.id, '-SnoozeTask', $name)
    $trigger = New-ScheduledTaskTrigger -Once -At $at
    $trigger.StartBoundary = $at.ToString('yyyy-MM-ddTHH:mm:ss', [cultureinfo]::InvariantCulture)
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
        -StartWhenAvailable -MultipleInstances Parallel -ExecutionTimeLimit ([TimeSpan]::Zero)
    Register-ScheduledTask -TaskName $name -Action $action -Trigger $trigger -Settings $settings `
        -Description ('稍后提醒：' + $Item.text) -Force | Out-Null
    Write-Log ("安排稍后提醒 {0} 分钟：{1}  {2} -> {3}" -f $Minutes, (Get-ReminderScheduleText $Item), $Item.text, $name)
    return $name
}

# ---------------------------------------------------------------- 弹窗

function Get-PopupSlot {
    # 每个并发弹窗占用一个命名 Mutex，进程退出时系统自动释放；槽位决定错位位置。
    for ($i = 0; $i -lt 24; $i++) {
        $created = $false
        $m = $null
        try {
            $m = [System.Threading.Mutex]::new($true, ("Local\DailyReminder_PopupSlot_$i"), [ref]$created)
        } catch [System.Threading.AbandonedMutexException] {
            $m = $_.Exception.Mutex
            $created = $true
        } catch {
            return @{ Mutex = $null; Slot = 0 }
        }
        if ($created) { return @{ Mutex = $m; Slot = $i } }
        if ($m) { $m.Dispose() }
    }
    return @{ Mutex = $null; Slot = 0 }
}

function Show-Popup {
    param(
        [string]$Text,
        [string]$When = '',
        [switch]$NoSnooze
    )

    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    if (-not ('ReminderFlash' -as [type])) {
        Add-Type @'
using System;
using System.Runtime.InteropServices;
public class ReminderFlash {
  [StructLayout(LayoutKind.Sequential)]
  public struct FLASHWINFO {
    public uint cbSize; public IntPtr hwnd; public uint dwFlags; public uint uCount; public uint dwTimeout;
  }
  [DllImport("user32.dll")] public static extern bool FlashWindowEx(ref FLASHWINFO pwfi);
}
'@
    }

    $slot = Get-PopupSlot
    try {
        try { [System.Media.SystemSounds]::Asterisk.Play() } catch { }
        try { [console]::beep(880, 150); [console]::beep(1175, 200) } catch { }

        $form = New-Object System.Windows.Forms.Form
        $form.Text            = '每日提醒'
        $form.ClientSize      = New-Object System.Drawing.Size(320, 140)
        $form.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedToolWindow
        $form.ControlBox      = $false
        $form.StartPosition   = [System.Windows.Forms.FormStartPosition]::Manual
        $form.TopMost         = $true
        $form.ShowInTaskbar   = $true
        $form.BackColor       = [System.Drawing.Color]::FromArgb(255, 250, 250, 250)
        $form.Font            = New-Object System.Drawing.Font('Microsoft YaHei UI', 9)

        $head = New-Object System.Windows.Forms.Label
        $head.AutoSize  = $true
        $head.Location  = New-Object System.Drawing.Point(18, 9)
        $head.ForeColor = [System.Drawing.Color]::FromArgb(255, 128, 128, 128)
        $head.Font      = New-Object System.Drawing.Font('Microsoft YaHei UI', 8.5)
        if ($When) { $head.Text = "每日提醒 · $When" } else { $head.Text = '每日提醒' }
        $form.Controls.Add($head)

        $body = New-Object System.Windows.Forms.Label
        $body.Location  = New-Object System.Drawing.Point(16, 29)
        $body.Size      = New-Object System.Drawing.Size(288, 44)
        $body.Text      = $Text
        $body.ForeColor = [System.Drawing.Color]::FromArgb(255, 28, 28, 28)
        $body.Font      = New-Object System.Drawing.Font('Microsoft YaHei UI', 13, [System.Drawing.FontStyle]::Bold)
        $form.Controls.Add($body)

        $hint = New-Object System.Windows.Forms.Label
        $hint.AutoSize  = $true
        $hint.Location  = New-Object System.Drawing.Point(18, 79)
        $hint.ForeColor = [System.Drawing.Color]::FromArgb(255, 150, 150, 150)
        $hint.Font      = New-Object System.Drawing.Font('Microsoft YaHei UI', 8)
        $hint.Text      = '点「知道了」才关闭'
        $form.Controls.Add($hint)

        $ok = New-Object System.Windows.Forms.Button
        $ok.Text         = '知道了'
        $ok.Size         = New-Object System.Drawing.Size(76, 28)
        $ok.Location     = New-Object System.Drawing.Point(226, 102)
        $ok.DialogResult = [System.Windows.Forms.DialogResult]::OK
        $ok.FlatStyle    = [System.Windows.Forms.FlatStyle]::System
        $form.Controls.Add($ok)

        $later = New-Object System.Windows.Forms.Button
        $later.Text         = ("{0} 分钟后再提醒" -f $SnoozeMinutes)
        $later.Size         = New-Object System.Drawing.Size(128, 28)
        $later.Location     = New-Object System.Drawing.Point(16, 102)
        $later.Font         = New-Object System.Drawing.Font('Microsoft YaHei UI', 8.5)
        $later.DialogResult = [System.Windows.Forms.DialogResult]::Retry
        $later.FlatStyle    = [System.Windows.Forms.FlatStyle]::System
        $later.Enabled      = (-not $NoSnooze)
        $form.Controls.Add($later)
        $form.AcceptButton = $ok

        # 多个同时到点的提醒不重叠：按槽位从右下角向上排列，放不下时向左再开一列。
        $area = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
        $rows = [Math]::Max(1, [int][Math]::Floor(($area.Height - 48 + 12) / ($form.Height + 12)))
        $row = $slot.Slot % $rows
        $col = [int][Math]::Floor($slot.Slot / $rows)
        $x = $area.Right - $form.Width - 24 - $col * ($form.Width + 12)
        $y = $area.Bottom - $form.Height - 24 - $row * ($form.Height + 12)
        if ($x -lt $area.Left + 8) { $x = $area.Left + 8 }
        $form.Location = New-Object System.Drawing.Point([int]$x, [int]$y)

        $form.Add_Shown({
            $form.Activate()
            try {
                $fi = New-Object ReminderFlash+FLASHWINFO
                $fi.cbSize    = [System.Runtime.InteropServices.Marshal]::SizeOf($fi)
                $fi.hwnd      = $form.Handle
                $fi.dwFlags   = 3
                $fi.uCount    = 6
                $fi.dwTimeout = 0
                [void][ReminderFlash]::FlashWindowEx([ref]$fi)
            } catch { }
        })
        # 没有 × 按钮；Alt+F4 等用户关闭也拦住，只能点「知道了」或「稍后」。
        $form.Add_FormClosing({
            param($sender, $ev)
            if ($ev.CloseReason -eq [System.Windows.Forms.CloseReason]::UserClosing) { $ev.Cancel = $true }
        })

        $result = $form.ShowDialog()
        $form.Dispose()
        if ($result -eq [System.Windows.Forms.DialogResult]::Retry) { return 'snooze' }
        return 'ok'
    } finally {
        if ($slot.Mutex) {
            try { $slot.Mutex.ReleaseMutex() } catch { }
            $slot.Mutex.Dispose()
        }
    }
}

# ---------------------------------------------------------------- 命令

function Measure-Width([string]$Text) {
    $wide = [regex]::Matches($Text, '[\u1100-\u115F\u2E80-\uA4CF\uAC00-\uD7A3\uF900-\uFAFF\uFE30-\uFE6F\uFF00-\uFF60\uFFE0-\uFFE6]').Count
    return ($Text.Length + $wide)
}

function Pad-Cell([string]$Text, [int]$Width) {
    $w = Measure-Width $Text
    if ($w -ge $Width) { return $Text }
    return $Text + (' ' * ($Width - $w))
}

function Show-ReminderList {
    Write-Host ''
    Write-Host '  每日 / 每周 / 指定日期提醒' -ForegroundColor Cyan
    Write-Host ''
    $items = @(Read-Reminders)
    if ($items.Count -eq 0) {
        Write-Host '  还没有任何提醒。选 [1] 添加一条吧。' -ForegroundColor DarkGray
        return
    }
    Write-Host ('  ' + (Pad-Cell '序号' 6) + (Pad-Cell '计划' 26) + (Pad-Cell '内容' 30) + '状态') -ForegroundColor DarkGray
    Write-Host ('  ' + ('-' * 66)) -ForegroundColor DarkGray
    $i = 0
    foreach ($it in $items) {
        $i++
        $state = Get-TaskState ($TaskPrefix + $it.id)
        if ($state -eq '未注册') { $state = Get-TaskState ($LegacyTaskPrefix + $it.id) }
        if ($state -eq 'Ready') { $state = '正常' }
        elseif ($state -eq 'Running') { $state = '等待确认' }
        elseif ($state -eq 'Disabled') { $state = '已停用' }
        elseif ($state -eq '未注册') { $state = '任务丢失' }
        $kind = Get-ReminderKind $it
        if ($kind -eq 'date' -and (Get-ReminderDateTime $it) -le (Get-Date)) {
            if (@(Get-ReminderSnoozeTasks $it.id).Count -gt 0) { $state = '稍后待提醒' }
            else { $state = '已过期' }
        }
        $text = [string]$it.text
        if ($text.Length -gt 14) { $text = $text.Substring(0, 13) + '…' }
        $schedule = Get-ReminderScheduleText $it
        Write-Host ('  ' + (Pad-Cell ([string]$i) 6) + (Pad-Cell $schedule 26) + (Pad-Cell $text 30) + $state)
    }
}

function Add-Reminder([string]$Text, [string]$Time, [string]$ScheduleDays = '', [string]$DateText = '', [string]$Mode = '') {
    if ([string]::IsNullOrWhiteSpace($Text)) { throw '提醒内容是空的。' }
    if ($Text.Length -gt 26) { throw '提醒内容太长，请控制在 26 个字以内，避免弹窗里显示不完整。' }
    $time2 = Normalize-Time $Time
    $kind = 'daily'
    if (-not [string]::IsNullOrWhiteSpace($DateText)) {
        if (-not [string]::IsNullOrWhiteSpace($ScheduleDays)) { throw '指定日期提醒不要同时填星期。' }
        $kind = 'date'
    } elseif ($Mode -eq 'date') {
        throw '指定日期提醒请用 -Date 填写日期，例如 -Date 2026-12-31。'
    } elseif ($Mode -eq 'weekly' -or ($Mode -eq '' -and -not [string]::IsNullOrWhiteSpace($ScheduleDays) -and $ScheduleDays -ne '每天')) {
        $kind = 'weekly'
    } elseif ($Mode -notin @('', 'daily', 'weekly')) {
        throw '请选择每天、每周或指定日期提醒。'
    }

    $item = [pscustomobject]@{
        id   = (New-ItemId)
        time = $time2
        text = $Text.Trim()
    }
    if ($kind -eq 'date') {
        $dateObj = Resolve-DateText $DateText
        $dateStr = $dateObj.ToString('yyyy-MM-dd')
        $when = $dateObj.Add([timespan]::ParseExact($time2, 'hh\:mm', [cultureinfo]::InvariantCulture))
        if ($when -le (Get-Date)) { throw "这个日期时间已经过去了：$dateStr $time2" }
        $item | Add-Member -NotePropertyName repeat -NotePropertyValue 'date'
        $item | Add-Member -NotePropertyName date -NotePropertyValue $dateStr
    } elseif ($kind -eq 'weekly') {
        $selected = @(Resolve-Weekdays $ScheduleDays)
        if ($selected.Count -ge 7) { throw '每周提醒至少留一天不选，否则属于每天提醒。' }
        $item | Add-Member -NotePropertyName repeat -NotePropertyValue 'weekly'
        $item | Add-Member -NotePropertyName days -NotePropertyValue @($selected)
    }

    $items = @(Read-Reminders)
    $key = Get-ReminderKey $item
    foreach ($it in $items) {
        if ((Get-ReminderKey $it) -eq $key -and $it.text -eq $item.text) {
            Write-Host ("  这条已经有了：{0}  {1}" -f (Get-ReminderScheduleText $it), $it.text) -ForegroundColor Yellow
            return
        }
    }
    Register-ReminderTask $item
    Write-Reminders (@($items) + $item)
    Write-Host ("  已添加：{0}  {1}" -f (Get-ReminderScheduleText $item), $item.text) -ForegroundColor Green
    if ($kind -eq 'date') { Write-Host ("  星期：周{0}" -f $DayNames[[int]$dateObj.DayOfWeek]) -ForegroundColor DarkGray }
}

function Remove-Reminder([string]$Key, [string]$ScheduleDays = '') {
    $items = @(Read-Reminders)
    if ($items.Count -eq 0) { Write-Host '  列表是空的。' -ForegroundColor DarkGray; return }

    if ($Key -eq 'all') {
        foreach ($it in $items) {
            Unregister-ReminderTask $it.id
            Remove-ReminderSnoozeTasks $it.id
        }
        foreach ($prefix in @($SnoozePrefix, $LegacySnoozePrefix)) {
            foreach ($st in @(Get-ScheduledTask -TaskName ($prefix + '*') -ErrorAction SilentlyContinue)) {
                Unregister-TaskSafe $st.TaskName
            }
        }
        Write-Reminders @()
        Write-Host "  已删除全部 $($items.Count) 条提醒。" -ForegroundColor Green
        return
    }

    $hit = @()
    if ($Key -match '^\s*(\d{1,2})\s*[:：]\s*(\d{1,2})\s*$') {
        $t = Normalize-Time $Key
        $hit = @($items | Where-Object { $_.time -eq $t })
        if (-not [string]::IsNullOrWhiteSpace($ScheduleDays)) {
            $selected = @(Resolve-Weekdays $ScheduleDays)
            $hit = @($hit | Where-Object {
                (Get-ReminderKind $_) -eq 'weekly' -and ((Get-ReminderDays $_) -join ',') -eq ($selected -join ',')
            })
        }
    } else {
        $hit = @($items | Where-Object { $_.id -eq $Key })
    }
    if ($hit.Count -eq 0) { Write-Host '  没找到。可以先查看列表，再按序号删除。' -ForegroundColor Yellow; return }
    if ($hit.Count -gt 1) {
        Write-Host '  这个时间有多条提醒，请按序号删除：' -ForegroundColor Yellow
        Show-ReminderList
        return
    }
    $target = $hit[0]
    Unregister-ReminderTask $target.id
    Remove-ReminderSnoozeTasks $target.id
    $rest = Remove-RemindersById $items $target.id
    Write-Reminders $rest
    Write-Host ("  已删除：{0}  {1}" -f (Get-ReminderScheduleText $target), $target.text) -ForegroundColor Green
}

function Invoke-ReminderShow([string]$Id, [string]$SnoozeTaskName = '') {
    $items = @(Read-Reminders)
    $target = $items | Where-Object { $_.id -eq $Id } | Select-Object -First 1
    if ($null -eq $target) {
        Write-Log "找不到提醒 id=$Id"
        if ($SnoozeTaskName) { Unregister-TaskSafe $SnoozeTaskName }
        return
    }
    $kind = Get-ReminderKind $target
    $result = Show-Popup -Text $target.text -When (Get-ReminderScheduleText $target)
    if ($result -eq 'snooze') {
        try {
            $newSnooze = Register-SnoozeTask $target $SnoozeMinutes
            if ($SnoozeTaskName) { Unregister-TaskSafe $SnoozeTaskName }
            Write-Log ("稍后 {0} 分钟：{1}" -f $SnoozeMinutes, $target.text)
        } catch {
            Write-Log ('安排稍后提醒失败：' + $_.Exception.Message)
            [void](Show-Popup -Text ('设置稍后提醒失败：' + $_.Exception.Message) -When '错误' -NoSnooze)
        }
        return
    }

    if ($SnoozeTaskName) { Unregister-TaskSafe $SnoozeTaskName }
    if ($kind -eq 'date') {
        # 重新读一次，防止期间用户手动删了记录或数据被改动。
        $fresh = @(Read-Reminders)
        if (@($fresh | Where-Object { [string]$_.id -ceq $Id }).Count -gt 0) {
            Write-Reminders (Remove-RemindersById $fresh $Id)
        }
        Unregister-ReminderTask $Id
        Remove-ReminderSnoozeTasks $Id
        Write-Log ("已完成并移除：{0}  {1}" -f (Get-ReminderScheduleText $target), $target.text)
    } else {
        Write-Log ("已确认：{0}  {1}" -f (Get-ReminderScheduleText $target), $target.text)
    }
}

function Invoke-TestReminder {
    if (-not (Test-Path -LiteralPath $LauncherPath)) { throw '缺少 launcher.exe，无法运行测试。请确认程序目录完整。' }
    Start-Process -FilePath $LauncherPath -ArgumentList '-TestLaunch' | Out-Null
    Write-Host '  已通过真实启动器弹出测试提醒。' -ForegroundColor Green
}

function Invoke-Menu {
    while ($true) {
        Clear-Host
        Show-ReminderList
        Write-Host ''
        Write-Host '  [1] 添加提醒    [2] 删除提醒    [3] 测试弹窗    [0] 退出' -ForegroundColor Cyan
        Write-Host ''
        $choice = Read-Host '  请输入序号'

        switch ($choice) {
            '1' {
                while ($true) {
                    Write-Host ''
                    $m = Read-Host '  每天 / 每周 / 指定日期（只提醒一次）？输入 1、2 或 3（直接回车＝每天）'
                    if ([string]::IsNullOrWhiteSpace($m)) { $m = '1' }
                    if ($m -in @('1', '2', '3')) { break }
                    Write-Host '  请输入 1、2 或 3。' -ForegroundColor Yellow
                }
                $mode = @{ '1' = 'daily'; '2' = 'weekly'; '3' = 'date' }[$m]
                $selected = ''
                $dateText = ''
                if ($mode -eq 'weekly') {
                    while ($true) {
                        $selected = Read-Host '  每周哪几天？（例如 五 或 一、三、五）'
                        try {
                            $wd = @(Resolve-Weekdays $selected)
                            if ($wd.Count -eq 7) { throw '每周提醒至少留一天不选；每天都提醒请选 1。' }
                            break
                        } catch { Write-Host ('  ' + $_.Exception.Message) -ForegroundColor Yellow }
                    }
                } elseif ($mode -eq 'date') {
                    while ($true) {
                        $dateText = Read-Host '  哪一天？（例如 2026-12-31、明天、12月31日）'
                        try {
                            $dObj = Resolve-DateText $dateText
                            $dateText = $dObj.ToString('yyyy-MM-dd')
                            Write-Host ("  目标日期：{0}（周{1}）" -f $dateText, $DayNames[[int]$dObj.DayOfWeek]) -ForegroundColor DarkGray
                            break
                        } catch { Write-Host ('  ' + $_.Exception.Message) -ForegroundColor Yellow }
                    }
                }
                $t = Read-Host '  提醒时间？（24 小时制，例如 08:30）'
                $text = Read-Host '  提醒什么内容？'
                try { Add-Reminder $text $t $selected $dateText $mode }
                catch { Write-Host ('  出错：' + $_.Exception.Message) -ForegroundColor Red }
                Read-Host '  按回车返回菜单' | Out-Null
            }
            '2' {
                Write-Host ''
                Show-ReminderList
                $key = Read-Host '  要删哪个？输入序号 / 时间 / all'
                if ($key -eq 'all') {
                    Remove-Reminder 'all'
                } elseif ($key -match '^\s*\d+\s*$') {
                    $items = @(Read-Reminders)
                    $idx = [int]$key
                    if ($idx -ge 1 -and $idx -le $items.Count) { Remove-Reminder $items[$idx - 1].id }
                    else { Write-Host '  序号超出范围。' -ForegroundColor Yellow }
                } else {
                    Remove-Reminder $key
                }
                Read-Host '  按回车返回菜单' | Out-Null
            }
            '3' {
                try { Invoke-TestReminder } catch { Write-Host ('  出错：' + $_.Exception.Message) -ForegroundColor Red }
            }
            '0' { return }
            default { }
        }
    }
}

# ---------------------------------------------------------------- 入口

try {
    if ($Show) {
        Invoke-ReminderShow $Show $SnoozeTask
        return
    }
    if ($TestLaunch) {
        # 用内存中的示例，不读取也不修改真实提醒数据。
        $testItem = [pscustomobject]@{ id='__test__'; time=(Get-Date -Format 'HH:mm'); text='这是一条测试提醒。'; repeat='daily' }
        [void](Show-Popup -Text $testItem.text -When ('测试 · ' + $testItem.time) -NoSnooze)
        return
    }
    if ($Test) {
        Invoke-TestReminder
        return
    }
    if ($List) {
        Show-ReminderList
        return
    }
    if ($Resync) {
        $items = @(Read-Reminders)
        foreach ($it in $items) {
            if (-not $it.id -or ([string]$it.id) -notmatch '^r[0-9a-f]{6}$' -or -not $it.time -or -not $it.text) { throw '提醒数据不完整，请检查 reminders.json。' }
            $kind = Get-ReminderKind $it
            [void](Normalize-Time $it.time)
            if ($kind -eq 'weekly') { [void](@(Get-ReminderDays $it)) }
            elseif ($kind -eq 'date') { [void](Get-ReminderDateTime $it) }
        }

        # 过期的一次性提醒不再重建；若还有未完成的稍后提醒任务则先保留记录。
        $keep = @()
        $removed = @()
        foreach ($it in $items) {
            if ((Get-ReminderKind $it) -eq 'date' -and (Get-ReminderDateTime $it) -le (Get-Date)) {
                if (@(Get-ReminderSnoozeTasks $it.id).Count -eq 0) {
                    Unregister-ReminderTask $it.id
                    Write-Log ("清除已过期的一次性提醒：{0}  {1}" -f (Get-ReminderScheduleText $it), $it.text)
                    $removed += $it
                    continue
                }
            }
            $keep += $it
        }
        if ($removed.Count -gt 0) { Write-Reminders $keep; $items = $keep }

        # 清理孤立的稍后任务（对应提醒已不在数据里）。
        $allSnooze = @(Get-ScheduledTask -TaskName ($SnoozePrefix + '*') -ErrorAction SilentlyContinue)
        $allSnooze += @(Get-ScheduledTask -TaskName ($LegacySnoozePrefix + '*') -ErrorAction SilentlyContinue)
        foreach ($st in $allSnooze) {
            if ($st.TaskName -match '^(?:DailyReminder|DshReminder)_Snooze_(r[0-9a-f]{6})_') {
                $sid = $Matches[1]
                if (@($items | Where-Object { $_.id -eq $sid }).Count -eq 0) { Unregister-TaskSafe $st.TaskName }
            }
        }

        $oldTasks = @(Get-ScheduledTask -TaskName ($TaskPrefix + '*') -ErrorAction SilentlyContinue |
            Where-Object { $_.TaskName -notmatch '_Snooze_' })
        $oldTasks += @(Get-ScheduledTask -TaskName ($LegacyTaskPrefix + '*') -ErrorAction SilentlyContinue |
            Where-Object { $_.TaskName -notmatch '_Snooze_' })
        $oldTasks | Unregister-ScheduledTask -Confirm:$false
        $n = 0
        try {
            foreach ($it in $items) {
                if ((Get-ReminderKind $it) -eq 'date' -and (Get-ReminderDateTime $it) -le (Get-Date)) { continue }
                Register-ReminderTask $it
                $n++
            }
        } catch {
            foreach ($task in $oldTasks) { Register-ScheduledTask -TaskName $task.TaskName -InputObject $task -Force | Out-Null }
            throw
        }
        Write-Host "  已重建 $n 个计划任务。" -ForegroundColor Green
        return
    }
    if ($PSBoundParameters.ContainsKey('Add')) {
        Add-Reminder $Add $At $Days $Date
        return
    }
    if ($PSBoundParameters.ContainsKey('Remove')) {
        Remove-Reminder $Remove $Days
        return
    }
    Invoke-Menu
} catch {
    Write-Host ('  出错：' + $_.Exception.Message) -ForegroundColor Red
    Write-Log ('ERROR ' + $_.Exception.Message)
    exit 1
}
