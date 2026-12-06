# maximize-windows

在多屏 Windows 电脑上，你可以对智能体说 **“把所有打开的窗口移到主显示器并最大化”**。智能体会运行技能自带的 PowerShell 脚本。你也可以指定副屏，例如“把所有窗口集中到左边的竖屏并最大化”。

## 安装

在目标电脑的 PowerShell 中运行一次下面的命令，就能把技能装到当前用户的共享技能目录。

```powershell
git clone https://github.com/FrankeyLing/maximize-windows.git "$env:USERPROFILE\.agents\skills\maximize-windows"
```

Codex、ZCode 和 DeepSeek Harness 都支持从技能目录读取 `SKILL.md`。安装后可在新对话中直接提出窗口整理要求。ZCode 也可以在“设置 → 技能”中刷新列表。[技能格式](https://agentskills.io/specification) · [ZCode 技能文档](https://zcode.z.ai/cn/docs/skill) · [DeepSeek Harness 技能目录](https://github.com/deepseek-ai/deepseek-harness/blob/master/docs/subsystems/skills.md#local-discovery-priority)

其他支持这种技能格式的智能体可以把整个 `maximize-windows` 目录放进自己的技能目录，例如 Claude Code 的 `~/.claude/skills/`。只要智能体能在目标 Windows 桌面会话中运行本地命令，也可以直接使用下面的脚本入口。[Claude Code 技能目录](https://code.claude.com/docs/en/skills#choose-where-skills-load)

## 命令

在技能目录中运行这一行，就会把当前桌面上可最大化的应用窗口移到主显示器并最大化。脚本也会处理已最小化的窗口。

```powershell
.\scripts\maximize-windows.ps1
```

若要集中到其他显示器，可以先列出设备名，再把示例中的 `DISPLAY2` 换成目标设备名。列表中的 `primary` 标出主屏，`left` 和 `top` 给出屏幕左上角在桌面中的坐标。

```powershell
.\scripts\maximize-windows.ps1 -ListMonitors
.\scripts\maximize-windows.ps1 -Monitor DISPLAY2
```

加上 `-Preview` 可以先查看会处理哪些窗口。若只想整理某个进程的窗口，可以从任务管理器取得进程编号并替换示例中的 `12345`。

```powershell
.\scripts\maximize-windows.ps1 -Monitor DISPLAY2 -Preview
.\scripts\maximize-windows.ps1 -ProcessId 12345
```

## 窗口范围和运行结果

脚本使用 Windows 10（1607 及以上版本）或 Windows 11 自带的 PowerShell 5.1 即可运行。它会枚举当前桌面上的应用主窗口，跳过任务栏、工具浮窗和其他虚拟桌面上被系统隐藏的窗口。没有最大化功能的固定尺寸窗口会计入 `skippedUnsupported`。

脚本会读取每个窗口的最大化状态和所在显示器，核对成功后才计入 `changed`。再次对同一屏幕执行时，已经就位的窗口会计入 `alreadyMaximized`。若某个应用拒绝操作或超时，输出中的 `windows` 会列出对应窗口和原因，方便智能体报告部分完成的结果。

| 退出码 | 含义 |
| --- | --- |
| `0` | 本次查询或整理完成，包括没有符合条件的窗口。 |
| `1` | 脚本无法执行请求，例如指定的显示器不存在。 |
| `2` | 有窗口未能在目标显示器上完成最大化。 |

## 在本机验证

源码仓库附有桌面测试。在仓库目录中运行下面的命令，测试会创建自己的临时窗口，然后检查它们的屏幕位置和最大化状态。测试只会把临时窗口的进程编号传给整理脚本。

```powershell
.\tests\Test-WindowLayout.ps1
```

## 许可证

项目采用 MIT(麻省理工学院许可证, Massachusetts Institute of Technology License, 允许使用、修改和分发，分发时须保留版权及许可声明)。[许可全文](LICENSE)
