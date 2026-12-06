---
name: maximize-windows
description: Move all open application windows on the current Windows desktop to a chosen monitor and maximize them, including minimized windows. 当用户要求把打开的窗口全部集中到主屏或指定显示器并最大化时使用。
license: MIT
---

# 窗口集中与最大化

在用户登录的 Windows 桌面会话中运行随附的脚本。脚本路径以本文件所在的目录为起点。若终端当前位于其他目录，可把命令中的相对路径替换成脚本的绝对路径。

用户要求集中到主屏，或没有指定显示器时，可直接执行以下命令。

```powershell
powershell.exe -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File ".\scripts\maximize-windows.ps1"
```

用户指定了显示器设备名时，可在命令末尾加上 `-Monitor DISPLAY2`，并把 `DISPLAY2` 换成用户选的设备名。若用户按位置指定显示器，可先用 `-ListMonitors` 读取各屏幕的设备名和桌面坐标，再对符合描述的显示器执行命令。用户要求预览时，可加上 `-Preview` 获取待处理窗口清单。

整理完成后，可用 `changed` 和 `alreadyMaximized` 汇报通过核验的窗口数。若 `skippedUnsupported` 大于零，应说明有多少窗口因缺少最大化功能被跳过。预览中标有 `wouldMaximize` 的窗口预计会变动。退出码为 `2` 时应报告未能核实的窗口数及对应记录中的原因。若脚本无法执行请求，可以从标准错误流读取原因。
