import ModaAppCore
import ModaDesign
import ModaHotKey
import SwiftUI

struct Preferences: View {
    let app: Controller
    @State private var shortcuts = false
    @AppStorage("countOnly") private var countOnly = false

    var body: some View {
        let general = tr("通用", "General")
        let keys = tr("快捷键", "Shortcuts")
        ModaSettingsContainer(
            productSuffix: "Todo",
            items: [.init(id: false, title: general, symbol: "gearshape"),
                    .init(id: true, title: keys, symbol: "keyboard")],
            selection: $shortcuts, pageTitle: shortcuts ? keys : general, showsMoreApps: false
        ) {
            ModaSettingsCard {
                if shortcuts {
                    ModaHotKeyRow(action: .capture, center: app.hotKeys)
                    key(tr("保存待办", "Save task"), "↩")
                    key(tr("新起一行", "New line"), "⇧ ↩")
                    key(tr("先做这件事", "Do first"), "⌘ ↩")
                    key(tr("搜索全部", "Search all"), "⌘ F")
                    key(tr("收起面板", "Dismiss"), "Esc")
                } else {
                    ModaAppearanceRow()
                    ModaSettingsDivider()
                    ModaLanguageRow()
                    ModaSettingsDivider()
                    let label = tr("菜单栏只显示剩余数量", "Only show today’s count in the menu bar")
                    ModaSettingRow(label) {
                        Toggle(label, isOn: $countOnly).labelsHidden().toggleStyle(.switch)
                            .onChange(of: countOnly) { app.updateStatus() }
                    }
                }
            }
        }
        .modaAppearance()
    }

    @ViewBuilder private func key(_ title: String, _ shortcut: String) -> some View {
        ModaSettingsDivider()
        ModaSettingRow(title) { Text(shortcut).foregroundStyle(.secondary) }
    }
}
