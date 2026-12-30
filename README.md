# modaTodo

modaTodo is a native task list for Apple silicon Macs running macOS 15 or later. The main window, menu bar panel and floating strip share one local list. Press ⌥⌘N to capture a task, Return to save or Shift-Return to add another line.

The modaTodo source code is licensed under the [Apache License 2.0](LICENSE).

## Build and run

Select Xcode 27.3 for the command line. The first build downloads ModaKit 0.8.0, Sparkle 2.11.0 and the pinned Moda macOS build scripts. Run the signing setup once to create a local build identity.

```sh
swift test --disable-automatic-resolution
./setup-signing.sh
./build.sh
open .build/modaTodo.app
```

The Release build produces a signed arm64 app and DMG in `.build/`. Set `MODA_OUTPUT_DIR` to change the destination. Use the same `MODA_SIGNING_DIR` for setup and builds if overriding the local keychain directory. CI uses `./build.sh --unsigned` to stage the app before the shared signing step embeds Sparkle.

Settings → Updates controls daily checks. Save or clear drafts and finish editing before installing an update. Export a local diagnostic archive from Help or Settings → General → Diagnostics & Feedback. Reports contain operation results, timings and window state. Task text, project names, searches, clipboard contents and file paths stay out of reports.

## 构建与试用

modaTodo 是 Apple 芯片 Mac 上的原生待办应用，需要 macOS 15 或更高版本。主窗口、菜单栏面板和可拖动的桌面浮条共用本机清单，无需登录。

modaTodo 源代码采用 [Apache 许可证 2.0 版](LICENSE)。

选用 Xcode 27.3 的命令行工具，按上方命令测试和构建。首次构建需要联网，并运行一次 `./setup-signing.sh` 创建本机签名身份。`./build.sh` 在 `.build/` 生成签名应用和 DMG。任务文件位于 `~/Library/Application Support/com.modainnovation.modatodo/tasks.json`。

在「设置 → 更新」管理每日检测。安装更新前，请添加或清空草稿并完成编辑。在「帮助」或「设置 → 通用 → 诊断与反馈」中可导出本地诊断包。报告包含操作结果、耗时和窗口状态，排除待办正文、项目名、搜索、剪贴板内容及文件路径。

## 日常操作

- 按 ⌥⌘N 呼出快速记录。每行一件，↩ 保存，⇧↩ 换行，Esc 收起。快捷键、语言、外观和菜单栏数量模式可在设置中调整。
- 输入「明天下午三点回电话 #客户」可预览排期和项目。可选择「保留原文」，保存后通过行尾菜单编辑或改期。普通记录默认进收集箱。
- 按 ⌘↩ 把单件任务排到最前。完成后继续上一件。今天优先显示前三件，余下的定时、跟进和逾期任务单独列出。
- 在「等回复」设置跟进日期，到期后任务也会出现在「今天」。⌘F 搜索所有清单，撤销可恢复上一步更改。
