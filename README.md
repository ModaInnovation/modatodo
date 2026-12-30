# modaTodo

原生 macOS 待办应用。主窗口、菜单栏面板和可拖动的桌面浮条共用本机清单，无需登录。需要 macOS 15 或更高版本。

## 构建与试用

使用与 CI 相同的 Xcode 27.3 并选用其命令行工具。首次构建需要联网获取锁定的 ModaKit 依赖。

```sh
swift test --disable-automatic-resolution
./build.sh
open .build/modaTodo.app
```

脚本为本机架构构建 Release 包，生成多尺寸应用图标，使用 ad hoc 签名并校验。可将生成的 `.app` 拷贝到本地其他目录。任务文件位于 `~/Library/Application Support/com.modainnovation.modatodo/tasks.json`。

## 日常操作

- 按 ⌥⌘N 呼出快速记录。每行一件，↩ 保存，⇧↩ 换行，Esc 收起。快捷键、语言、外观和菜单栏数量模式可在设置中调整。
- 输入「明天下午三点回电话 #客户」可预览排期和项目。可选择「保留原文」，保存后通过行尾菜单编辑或改期。普通记录默认进收集箱。
- 按 ⌘↩ 把单件任务排到最前。完成后继续上一件。今天优先显示前三件，余下的定时、跟进和逾期任务单独列出。
- 在「等回复」设置跟进日期，到期后任务也会出现在「今天」。⌘F 搜索所有清单，撤销可恢复上一步更改。
