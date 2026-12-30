import AppKit
import ModaAppCore
import ModaDesign
import ModaHotKey
import SwiftUI

enum Shortcut: String, CaseIterable, HotKeyAction {
    case capture
    var title: String { tr("快速记录", "Quick capture") }
    var defaultCombo: KeyCombo? { KeyCombo(keyCode: 45, modifiers: [.option, .command], name: "N") }
}

@MainActor @Observable
final class Workspace {
    var lane: Lane = .today
    var project = ""
    var query = ""
    var draft = ""
    var target: Lane = .inbox
    var literal = false
    var batch = false
    var expanded = false
    var editing: Todo?
    var deleting: Todo?
    var searchRequest = 0

    func select(_ lane: Lane, project: String = "") {
        self.lane = lane
        self.project = project
        query = ""
        expanded = false
        if draft.isEmpty { target = lane == .later ? .later : .inbox }
    }
}

@MainActor
final class Controller: NSObject, NSApplicationDelegate {
    let workspace = Workspace()
    let hotKeys = HotKeyCenter<Shortcut>()
    private(set) var board: Board!
    private lazy var status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

    private lazy var window: NSWindow = {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 880, height: 620),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = "modaTodo"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 720, height: 480)
        let host = NSHostingView(rootView: Planner(app: self, compact: false))
        host.safeAreaRegions = []
        host.sizingOptions = []
        window.contentView = host
        window.center()
        window.setFrameAutosaveName("modaTodo")
        return window
    }()
    // 主窗口关闭后应用会切到 accessory，切换期间的短暂失焦不应关闭快速记录。
    private lazy var panel = ModaFloatingPanel(contentSize: CGSize(width: 400, height: 442),
                                               dismissOnResignKey: false) {
        Planner(app: self, compact: true)
    }
    private lazy var strip: ModaFloatingPanel = {
        let strip = ModaFloatingPanel(
            contentSize: CGSize(width: 324, height: 54), allowsKeyFocus: false,
            dismissOnResignKey: false, dismissOnOutsideClick: false
        ) { CurrentStrip(app: self) }
        strip.positionCentered(verticalOffset: 180)
        return strip
    }()
    private lazy var settings = ModaSettingsWindow(
        title: tr("设置", "Settings"), tabCount: 2,
        isShortcutRecording: { self.hotKeys.editing != nil },
        onWillClose: { self.hotKeys.cancelRecording() }
    ) { Preferences(app: self) }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let launch = AppLaunch.current()
        Task {
            guard await launch.claimInstanceAsync() else { NSApp.terminate(nil); return }
            let id = Bundle.main.bundleIdentifier ?? "com.modainnovation.modatodo"
            let file = URL.applicationSupportDirectory.appending(path: id).appending(path: "tasks.json")
            do {
                board = try Board(file: file)
            } catch {
                let alert = NSAlert(error: error)
                alert.messageText = tr("无法打开待办清单", "Could not open your tasks")
                alert.runModal()
                NSApp.terminate(nil)
                return
            }
            configure()
            if launch == .interactive { showMain() }
        }
    }

    private func configure() {
        installMenu()
        if let button = status.button {
            let url = Bundle.main.url(forResource: "modaTodo-menu", withExtension: "svg")
            let icon = url.flatMap(NSImage.init(contentsOf:))
            icon?.size = NSSize(width: 18, height: 18)
            icon?.isTemplate = true
            button.image = icon
            button.imagePosition = .imageLeading
            button.target = self
            button.action = #selector(togglePanel)
        }
        board.onChange = { [weak self] in self?.updateStatus() }
        updateStatus()
        hotKeys.perform = { [weak self] _ in self?.showPanel() }
        hotKeys.start()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(hidePanel), name: NSWindow.didBecomeKeyNotification, object: window)
        center.addObserver(self, selector: #selector(installMenu), name: ModaLocale.changedNotification, object: nil)
        for name in [Notification.Name.NSCalendarDayChanged, NSApplication.didBecomeActiveNotification,
                     .NSSystemClockDidChange, .NSSystemTimeZoneDidChange] {
            center.addObserver(self, selector: #selector(refresh), name: name, object: nil)
        }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(refresh),
                                                         name: NSWorkspace.didWakeNotification, object: nil)
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.handle(event) == true ? nil : event
        }
    }

    @objc private func refresh() { board.refresh() }

    @objc private func installMenu() {
        ModaAppMenuBuilder(appName: "modaTodo", onSettings: showSettings, onHelp: showSettings).install()
    }

    func updateStatus() {
        let countOnly = UserDefaults.standard.bool(forKey: "countOnly")
        let title = board.current?.title ?? "modaTodo"
        let abbreviated = String(title.prefix(16)) + (title.count > 16 ? "…" : "")
        status.button?.title = " " + (countOnly ? String(board.rows(.today).count) : abbreviated)
        status.button?.toolTip = countOnly ? "modaTodo" : title
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if board != nil { showMain() }
        return true
    }

    func showMain() {
        panel.dismiss()
        strip.dismiss()
        WindowActivationCoordinator.shared.register(window)
        window.makeKeyAndOrderFront(nil)
    }

    @objc private func togglePanel() {
        if panel.isVisible { panel.dismiss() } else { showPanel() }
    }

    @objc private func hidePanel() { panel.dismiss() }

    func showPanel() {
        guard window.attachedSheet == nil else { showMain(); return }
        refresh()
        strip.dismiss()
        if workspace.draft.isEmpty || ![.today, .inbox, .later].contains(workspace.lane) {
            workspace.select(.today)
        }
        if let anchor = status.button?.window, anchor.screen != nil {
            panel.position(anchoredTo: anchor.frame)
        } else {
            panel.positionCentered()
        }
        DispatchQueue.main.async {
            self.panel.show()
            self.focusInput()
        }
    }

    func switchToPanel() {
        window.close()
        showPanel()
    }

    func showStrip() {
        panel.dismiss()
        window.close()
        strip.show(makeKey: false)
    }

    func hideStrip() { strip.dismiss() }

    func showSettings() {
        panel.dismiss()
        settings.title = tr("设置", "Settings")
        settings.present()
    }

    weak var mainInput: NSTextView?
    weak var compactInput: NSTextView?

    func focusInput() {
        let target = panel.isVisible ? compactInput : mainInput
        target?.window?.makeFirstResponder(target)
    }

    static func undoListIfNeeded(_ board: Board, editing field: NSTextView?) -> Bool {
        // 全选删除后输入框虽然为空，⌘Z 仍应交给 AppKit 恢复草稿。
        if let field, !field.string.isEmpty || field.undoManager?.canUndo == true { return false }
        guard board.previous != nil else { return false }
        board.undo()
        return true
    }

    private func handle(_ event: NSEvent) -> Bool {
        guard event.window === window || event.window === panel, window.attachedSheet == nil else { return false }
        let field = event.window?.firstResponder as? NSTextView
        guard field?.hasMarkedText() != true else { return false }
        let flags = event.modifierFlags.intersection([.command, .control, .shift, .option])
        if flags == .command && event.keyCode == 6 {
            return Self.undoListIfNeeded(board, editing: field)
        }
        if flags == .command && event.keyCode == 3 {
            showMain()
            workspace.searchRequest += 1
            return true
        }
        guard flags.isEmpty else { return false }
        switch event.keyCode {
        case 53:
            if !workspace.query.isEmpty { workspace.query = "" }
            else if workspace.batch { workspace.batch = false }
            else if panel.isVisible { panel.dismiss() }
            else { window.close() }
        case 45 where field == nil: focusInput()
        case 44 where field == nil:
            showMain()
            workspace.searchRequest += 1
        default: return false
        }
        return true
    }
}

let application = NSApplication.shared
application.setActivationPolicy(.accessory)
let controller = MainActor.assumeIsolated {
    ModaAppearancePreference.shared.applyToApplication()
    return Controller()
}
application.delegate = controller
application.run()
