# 每日提醒 · Daily Reminder

一个极简的 Windows 本地提醒工具：**每天、每周指定的几天，或某个具体日期**，到点弹窗。弹窗必须点「知道了」才关闭。

Windows 10 / 11 · 不需要安装运行时 · 不常驻后台 · 不联网 · 数据全本地

![弹窗预览](docs/preview.png)

## 功能

- **每天**：比如每天 08:00 提醒喝水。
- **每周**：星期可以多选，比如每周一、三、五 20:00。
- **指定日期**：只在某一天提醒一次，支持「明天」「12月31日」这类写法，确认后自动从列表移除。
- **必须确认**：弹窗没有关闭按钮，不会自动消失，也不会被 Alt+F4 关掉，只能点「知道了」或「10 分钟后再提醒」。
- **稍后提醒**：点「10 分钟后再提醒」会创建一个一次性的临时计划任务，重启或休眠也不丢。
- **多个同时到点**：弹窗从屏幕右下角向上错开，不会互相覆盖。
- **可靠**：用 Windows 自带的计划任务触发，不依赖任何常驻进程。关掉窗口、重启电脑也照常提醒。
- **数据本地**：`reminders.json` 是明文 JSON，程序会在每次修改前自动备份最近 5 份。

## 安装（Windows 10 / 11）

1. **下载**：打开 [Releases](https://github.com/tyro-qyh/daily-reminder/releases/latest)，在 **Assets** 里点 `daily-reminder-x.y.z.zip`（约 80 KB）。别下旁边的 `Source code (zip)`。
2. **解压**：右键 zip → **全部解压缩** → 解压到任意目录（如 `D:\SOFTWARE\daily-reminder`）。不要在压缩包里直接运行。
3. **安装**：进入解压出来的 `daily-reminder` 文件夹，双击 **`安装.cmd`**。
4. **完成**：看到「装好了：桌面已出现『每日提醒』」后按任意键关闭。双击桌面上的 **「每日提醒」** 就能用。
5. **第一次打开**如果弹出「Windows 已保护你的电脑」，点 **更多信息** → **仍要运行**。程序没有代码签名，这是正常现象。

> 也可以在该文件夹地址栏输入 `powershell` 回车，再执行 `.\install.ps1`。

## 使用

双击桌面 **「每日提醒」**（蓝色闹钟图标）或程序目录里的 `提醒.bat` 进入中文菜单：

```
每日 / 每周 / 指定日期提醒
[1] 添加提醒    [2] 删除提醒    [3] 测试弹窗    [0] 退出
```

选 `[1] 添加提醒`，再选类型：

| 类型 | 选法 | 还要填什么 | 示例 |
| --- | --- | --- | --- |
| 每天 | 选 `1`（直接回车也算） | 时间、内容 | 每天 08:30 喝水 |
| 每周 | 选 `2`；填星期几，可多选 | 时间、内容 | 每周五 18:00 交周报 |
| 指定日期（只提醒一次） | 选 `3`；填哪一天 | 时间、内容 | 2026-12-31 09:00 交材料 |

- 星期可写 `五`、`一、三、五`、`周一`、`星期三`、`1-7`（周一至周日）。
- 时间用 24 小时制，支持 `08:30`、`8:30`、`18：00`、`1800`。
- 指定日期支持 `2026-12-31`、`2026/12/31`、`2026年12月31日`、`12月31日`、`12-31`、`今天`、`明天`、`后天`，且必须晚于当前时间。
- 提醒内容最多 26 个字。
- 删除选 `[2]`，输入列表里的序号、时间或 `all`。同一时间有多条时会提示按序号删除。

## 命令行（可选）

在程序目录执行：

```powershell
.\reminder.ps1 -Add "喝一杯水" -At 08:30                 # 每天
.\reminder.ps1 -Add "复盘" -At 20:00 -Days 一,三,五      # 每周一、三、五
.\reminder.ps1 -Add "交材料" -At 09:00 -Date 2026-12-31  # 指定日期，只提醒一次

.\reminder.ps1 -List                                    # 查看列表与状态
.\reminder.ps1 -Remove <id>                             # 按唯一 id 删除（最稳）
.\reminder.ps1 -Remove 08:30                            # 按时间删除（该时间唯一时）
.\reminder.ps1 -Remove 20:00 -Days 一,三,五              # 按时间 + 星期筛选每周提醒
.\reminder.ps1 -Remove all                              # 全部删除（含稍后提醒）
.\reminder.ps1 -Resync                                  # 按 reminders.json 校验并重建计划任务
.\reminder.ps1 -Test                                    # 通过真实启动器弹测试窗（不动真实提醒）
```

## 弹窗与提醒规则

- 弹窗显示在屏幕右下角，置顶、带提示音，并让任务栏按钮闪烁。
- 没有自动关闭，只有点「知道了」才消失；想稍后处理就点「10 分钟后再提醒」。
- 电脑没开或错过了时间，下次登录后会补上最近一次（`StartWhenAvailable`）；不会唤醒睡眠中的电脑。
- 锁屏时窗口会被锁屏界面遮住，解锁后才能看到。
- 每周提醒按 Windows 本地时钟，只在选中的星期触发；指定日期提醒只触发一次。
- 如果错过期间出现了更晚的同类提醒，Windows 只补最近一次，不会补更早的欠账。

## 数据与隐私

- 提醒保存在程序目录的 `reminders.json`，纯文本，可直接查看或备份。
- 每次修改前自动把上一份存到 `backups\reminders-YYYYMMDD-HHMMSS-fff.json`，只保留最近 5 份。
- 不联网、不上传、没有账号、没有遥测，也不需要安装任何第三方运行时（用 Windows 自带的 PowerShell 5.1）。
- 升级时保留 `reminders.json` 和 `backups\`，不要直接整目录覆盖成空白。
- 卸载：菜单选 `[2]` 输入 `all` 清空提醒，然后删除桌面快捷方式和程序目录即可。

## 文件结构

| 文件 | 作用 |
| --- | --- |
| `reminder.ps1` | 主程序：三种提醒、增删查、弹窗、稍后提醒、恢复 |
| `提醒.bat` | 菜单入口（双击打开） |
| `install.ps1` / `安装.cmd` | 创建桌面快捷方式 |
| `launcher.exe` | 无黑框启动器（计划任务直接调用它，内部隐藏拉起 PowerShell） |
| `launcher.cs` / `build-launcher.ps1` | 启动器源码和重新编译脚本（仅改启动器时需要） |
| `assets\icon.ico` | 桌面快捷方式图标 |
| `docs\preview.png` | 弹窗预览 |
| `reminders.json` | 你自己的提醒数据（运行时生成，不进版本库） |
| `backups\` | 自动备份最近 5 份（运行时生成，不进版本库） |
| `reminder.log` | 操作与确认日志（运行时生成，不进版本库） |

## 实现说明

- 每条提醒对应一个 Windows 计划任务，名称 `DailyReminder_<id>`；每天/每周用重复触发器，指定日期用一次性 `TimeTrigger`。
- 任务设置：不限运行时长、允许多任务并行；允许电池供电启动、切换到电池不停止、不要求空闲、错过会补跑；不会唤醒睡眠中的电脑。
- 稍后提醒的临时任务命名为 `DailyReminder_Snooze_<id>_<时间戳>`；`-Resync` 会保留尚未触发的稍后任务，并清理找不到原提醒的孤立稍后任务。
- 写入 `reminders.json` 时先写临时文件并重新解析校验，再原子替换并保留最近 5 份备份。
- 多个弹窗通过本地命名 Mutex 占用显示槽位，从右下角向上错位。
- `launcher.exe` 是 GUI 子系统的 .NET 小程序，以隐藏方式拉起 `powershell.exe -File reminder.ps1`，不会闪黑框。若丢失，脚本会退回到 `cmd.exe` 启动（会短暂闪黑框）。

## English

Daily Reminder is a minimal local reminder for Windows 10/11. Set a reminder for a time of day: every day, on selected weekdays, or on one specific date. At the scheduled time a topmost popup appears in the bottom-right corner with a sound; it disappears only after you click "知道了" (Got it), or you can snooze it for 10 minutes. No background process, no account, no network: it uses built-in Windows Task Scheduler and a plain local JSON file. Download the release ZIP, extract it, run `安装.cmd`, then use the desktop shortcut.

## 更新日志

见 [CHANGELOG.md](CHANGELOG.md)。

## License

[MIT](LICENSE)
