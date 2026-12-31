# modaTodo

modaTodo is a native task list for Apple silicon Macs running macOS 15 or later. The main window, menu bar panel and floating strip share one local list. Press ⌥⌘N to capture a task, Return to save or Shift-Return to add another line. Tasks support local recurring schedules (daily, weekdays, weekly, monthly with month-end clamping, and custom intervals) stored directly in `tasks.json`.

The modaTodo source code is licensed under the [Apache License 2.0](LICENSE).

## Build and run

Select Xcode 27.3 for the command line. The first build downloads ModaKit 0.8.1, Sparkle 2.11.0 and the pinned Moda macOS build scripts. Run the signing setup once to create a local build identity.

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
- 在「今天」或桌面浮条直接输入，默认安排到今天。按 ⌘↩ 把单件任务排到最前。
- 拖动浮条边框或标题栏可以移动浮条。浮条列出今天全部待办，勾选后置灰并排到末尾，再点一次恢复。点「归档」移入已完成。
- 浮条顶部可直接切换「全部」「按项目」「按时间」。点「项目」可多选、全选或反选，点「全部」恢复完整清单。浮条会记住选择。只看一个项目时，新待办默认归入该项目。
- 点「项目」旁的加号创建项目。选中项目后，新待办自动归入该项目。也可以输入「明天下午三点回电话 #客户」预览排期和项目，点待办标题可修改安排或移出项目。
- 在「等回复」设置跟进日期，到期后任务也会出现在「今天」。⌘F 搜索所有清单，撤销可恢复上一步更改。
- 支持纯本地重复任务（每天、工作日、每周、每月及自定义间隔），规则直接保存在 `tasks.json` 中。可在编辑窗口、右键菜单或输入栏设置重复，也支持「每天下午三点复盘」「every weekday 09:00 Standup」等快捷输入；月末日期在短月会自动落在月底，完成当前项后仅生成下一次待办。
