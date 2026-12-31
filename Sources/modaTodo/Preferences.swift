import AppKit
import ModaAppCore
import ModaDesign
import ModaDiagnostics
import ModaHotKey
import ModaUpdate
import SwiftUI

enum MenuDisplay: String, CaseIterable {
    case icon, count, task

    static var preference: MenuDisplay {
        let defaults = UserDefaults.standard
        if let value = defaults.string(forKey: "menuDisplay"), let mode = MenuDisplay(rawValue: value) {
            return mode
        }
        return defaults.bool(forKey: "countOnly") ? .count : .icon
    }

    var label: String {
        switch self {
        case .icon: tr("仅图标", "Icon only")
        case .count: tr("剩余数量", "Remaining count")
        case .task: tr("当前待办", "Current task")
        }
    }

    func title(for tasks: [Todo]) -> String {
        switch self {
        case .icon: return ""
        case .count: return " \(tasks.count)"
        case .task:
            guard let title = tasks.first?.title else { return "" }
            return " " + String(title.prefix(16)) + (title.count > 16 ? "…" : "")
        }
    }
}

enum SettingsPage: CaseIterable {
    case general, shortcuts, updates

    var title: String {
        switch self {
        case .general: tr("通用", "General")
        case .shortcuts: tr("快捷键", "Shortcuts")
        case .updates: tr("更新", "Updates")
        }
    }
}

enum TodoProduct {
    private static let bundleID = "com.modainnovation.modatodo"
    static let app = ModaEcosystemCatalog.currentProduct(bundleID: bundleID) ?? ModaEcosystemProduct(
        productID: "moda.todo", slug: "modatodo", bundleID: bundleID,
        displayName: "modaTodo", brandPrefix: "moda", productSuffix: "Todo",
        summaryEN: "Capture to-dos and keep one in view",
        summaryZH: "从菜单栏记录待办，用桌面浮条查看当前任务",
        symbolName: "checkmark.circle",
        iconURL: URL(string: "https://modainnovation.com/modatodo/icon.png"),
        websiteURL: URL(string: "https://modainnovation.com/modatodo")
    )
    static let repository = URL(string: "https://github.com/ModaInnovation/modatodo")!

    static var downloads: URL {
        URL(string: tr("https://modainnovation.com/downloads/modatodo/zh",
                       "https://modainnovation.com/downloads/modatodo"))!
    }

    // 离线且目录尚未收录时补足官网来源。
    static func attributed(_ url: URL) -> URL {
        guard url.scheme == "https", url.host == "modainnovation.com",
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              var items = parts.queryItems, items.contains(where: { $0.name == "slot" }),
              !items.contains(where: { $0.name == "from" }) else { return url }
        items.insert(URLQueryItem(name: "from", value: app.slug), at: 0)
        parts.queryItems = items
        return parts.url ?? url
    }

    @MainActor static func ecosystem() -> ModaEcosystemStore {
        ModaEcosystemStore(
            bundleID: app.bundleID,
            initialSnapshot: ModaEcosystemSnapshot(currentSlug: app.slug),
            openURL: { NSWorkspace.shared.open(attributed($0)) }
        )
    }
}

struct Preferences: View {
    let app: Controller
    @ObservedObject private var updates = UpdateCenter.shared
    @AppStorage("menuDisplay") private var menuDisplay = MenuDisplay.preference

    var body: some View {
        @Bindable var state = app.workspace
        ModaSettingsContainer(
            productSuffix: TodoProduct.app.productSuffix,
            items: [
                .init(id: .general, title: SettingsPage.general.title, symbol: "gearshape"),
                .init(id: .shortcuts, title: SettingsPage.shortcuts.title, symbol: "keyboard"),
                .init(id: .updates, title: SettingsPage.updates.title, symbol: "arrow.triangle.2.circlepath",
                      group: .system, hasBadge: updates.hasPendingUpdate)
            ],
            selection: $state.settingsPage, pageTitle: state.settingsPage.title,
            allowsRemoteCatalog: updates.automatic, ecosystemStore: app.ecosystem
        ) {
            switch state.settingsPage {
            case .general:
                general
            case .shortcuts:
                ModaSettingsCard {
                    ModaHotKeyRow(action: .capture, center: app.hotKeys)
                    key(tr("保存待办", "Save task"), "↩")
                    key(tr("新起一行", "New line"), "⇧ ↩")
                    key(tr("先做这件事", "Do first"), "⌘ ↩")
                    key(tr("搜索全部", "Search all"), "⌘ F")
                    key(tr("收起面板", "Dismiss"), "Esc")
                }
            case .updates:
                ModaUpdateView(
                    productSuffix: TodoProduct.app.productSuffix,
                    repositoryURL: TodoProduct.repository,
                    releasesURL: TodoProduct.repository.appending(path: "releases"),
                    downloadsURL: TodoProduct.downloads,
                    center: updates, ecosystemStore: app.ecosystem
                )
            }
        }
        .appLocale()
        .modaAppearance()
    }

    @ViewBuilder private var general: some View {
        ModaSettingsCard {
            ModaAppearanceRow()
            ModaSettingsDivider()
            ModaLanguageRow()
            ModaSettingsDivider()
            let label = tr("菜单栏显示", "Menu bar")
            ModaSettingRow(label) {
                ModaMenuPicker(label, selection: $menuDisplay, options: MenuDisplay.allCases, label: { $0.label })
                    .onChange(of: menuDisplay) { app.updateStatus() }
            }
        }
        ModaDiagnosticsSection(
            config: TodoDiagnostics.feedback, center: app.diagnostics.center,
            extraSectionsProvider: app.diagnosticSections
        )
    }

    @ViewBuilder private func key(_ title: String, _ shortcut: String) -> some View {
        ModaSettingsDivider()
        ModaSettingRow(title) { Text(shortcut).foregroundStyle(.secondary) }
    }
}
