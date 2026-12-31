import AppKit
import ModaAppCore
import ModaDesign
import ModaDiagnostics
import ModaHotKey
import ModaUpdate
import SwiftUI

enum Shortcut: String, CaseIterable, HotKeyAction {
    case capture
    var title: String { tr("快速记录", "Quick capture") }
    var defaultCombo: KeyCombo? { KeyCombo(keyCode: 45, modifiers: [.option, .command], name: "N") }
}

@MainActor @Observable
final class Workspace {
    private let defaults: UserDefaults
    var stripMode: StripViewMode {
        didSet { defaults.set(try? JSONEncoder().encode(stripMode), forKey: "stripViewMode") }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        stripMode = defaults.data(forKey: "stripViewMode").flatMap {
            try? JSONDecoder().decode(StripViewMode.self, from: $0)
        } ?? .all
    }

    var lane: Lane = .today
    var project = ""
    var query = ""
    var draft = ""
    var draftRecurrence: Recurrence?
    var target: Lane = .today
    var stripDraft = ""
    var creatingProject = false
    var literal = false
    var batch = false
    var editing: Todo?
    var deleting: Todo?
    var searchRequest = 0
    var settingsPage: SettingsPage = .general

    var updateBlocker: String? {
        if editing != nil {
            return tr("请先保存或取消正在编辑的待办。", "Save or cancel the task you’re editing first.")
        }
        if creatingProject {
            return tr("请先完成或取消新建项目。", "Finish creating the project or cancel first.")
        }
        if !stripDraft.isEmpty {
            return tr("请先提交或清空桌面浮条里的草稿。", "Save or clear the draft in the today strip first.")
        }
        if !draft.isEmpty {
            return tr("请先添加待办或清空快速记录。", "Add the task or clear your draft first.")
        }
        return nil
    }

    func select(_ lane: Lane, project: String = "") {
        self.lane = lane
        self.project = project
        query = ""
        target = lane.captureTarget
    }
}

@MainActor
final class Controller: NSObject, NSApplicationDelegate {
    let workspace = Workspace()
    let hotKeys = HotKeyCenter<Shortcut>()
    let diagnostics = TodoDiagnostics()
    lazy var ecosystem = TodoProduct.ecosystem()
    private var exporting = false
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
            contentSize: CGSize(width: 352, height: TodayStrip.height(for: 0)),
            dismissOnResignKey: false, dismissOnOutsideClick: false
        ) { TodayStrip(app: self) }
        strip.positionCentered(verticalOffset: 160)
        return strip
    }()
    private lazy var settings = ModaSettingsWindow(
        title: tr("设置", "Settings"), tabCount: SettingsPage.allCases.count,
        isShortcutRecording: { self.hotKeys.editing != nil },
        onSelectTabIndex: { self.workspace.settingsPage = SettingsPage.allCases[$0] },
        onWillClose: {
            self.hotKeys.cancelRecording()
            self.diagnostics.hide(.settings)
        }
    ) { Preferences(app: self) }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let launch = AppLaunch.current()
        Task {
            guard await launch.claimInstanceAsync() else { NSApp.terminate(nil); return }
            diagnostics.start()
            let id = Bundle.main.bundleIdentifier ?? TodoProduct.app.bundleID
            let file = URL.applicationSupportDirectory.appending(path: id).appending(path: "tasks.json")
            do {
                board = try Board(file: file, diagnostics: diagnostics)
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
        let updates = UpdateCenter.shared
        updates.updateBlocker = { [weak self] in self?.workspace.updateBlocker }
        updates.onEvent = diagnostics.update
        updates.start()
        ecosystem.refresh(allowsRemoteCatalog: false)
        if let button = status.button {
            let url = Bundle.main.url(forResource: "modaTodo-menu", withExtension: "svg")
            let icon = url.flatMap(NSImage.init(contentsOf:))
                ?? NSImage(systemSymbolName: "checkmark.circle", accessibilityDescription: "modaTodo")
            icon?.size = NSSize(width: 18, height: 18)
            icon?.isTemplate = true
            button.image = icon
            button.setAccessibilityLabel("modaTodo")
            button.target = self
            button.action = #selector(togglePanel)
        }
        board.onChange = { [weak self] in
            self?.updateStatus()
            if self?.strip.isVisible == true { self?.resizeStrip() }
        }
        updateStatus()
        hotKeys.perform = { [weak self] _ in
            self?.diagnostics.center.info(category: "shortcut", event: "capture")
            self?.showPanel()
        }
        hotKeys.onFailure = { [weak self] _, _, _ in
            self?.diagnostics.center.error(category: "shortcut", event: "registration_failed")
        }
        hotKeys.start()
        panel.onDismiss = { [weak self] in self?.diagnostics.hide(.capture) }
        strip.onDismiss = { [weak self] in self?.diagnostics.hide(.strip) }
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(mainClosed), name: NSWindow.willCloseNotification, object: window)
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

    @objc private func mainClosed() { diagnostics.hide(.main) }

    @objc private func installMenu() {
        ModaAppMenuBuilder(
            appName: "modaTodo", onCheckForUpdates: {
                self.showUpdates()
                UpdateCenter.shared.check()
            },
            onSettings: showSettings, onHelp: showSettings,
            helpMenuItems: [.item(tr("导出诊断包…", "Export Diagnostics…"), action: exportDiagnostics)]
        ).install()
    }

    func diagnosticSections() -> [DiagnosticSection] {
        diagnostics.sections(taskCount: board.items.count,
                             shortcutActive: hotKeys.bindings[.capture] != nil && !hotKeys.failed.contains(.capture))
    }

    private func exportDiagnostics() {
        guard !exporting else { return }
        exporting = true
        Task {
            defer { exporting = false }
            let result = await DiagnosticBundleExporter.presentSavePanelAsync(
                appName: "modaTodo", center: diagnostics.center, extraSectionsProvider: diagnosticSections
            )
            if case .failure(let error) = result { NSAlert(error: error).runModal() }
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard workspace.updateBlocker != nil else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = tr("有未保存的待办，仍要退出吗？", "Quit with unsaved tasks?")
        alert.informativeText = tr("退出会丢弃草稿和未保存的编辑。", "Quitting will discard your draft and unsaved edits.")
        alert.addButton(withTitle: tr("继续编辑", "Keep Editing"))
        alert.addButton(withTitle: tr("丢弃并退出", "Discard and Quit")).hasDestructiveAction = true
        guard alert.runModal() != .alertSecondButtonReturn else { return .terminateNow }
        if !workspace.stripDraft.isEmpty && window.attachedSheet == nil {
            showStrip()
            strip.makeKey()
            strip.makeFirstResponder(stripInput)
            return .terminateCancel
        }
        showMain()
        if window.attachedSheet == nil { focusInput() }
        return .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotKeys.stop()
        diagnostics.finish()
    }

    func updateStatus() {
        let tasks = board.rows(.today)
        let display = MenuDisplay.preference
        let title = display.title(for: tasks)
        status.button?.title = title
        status.button?.imagePosition = title.isEmpty ? .imageOnly : .imageLeading
        status.button?.toolTip = display == .count ? "modaTodo" : tasks.first?.title ?? "modaTodo"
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
        diagnostics.show(.main, window: window)
    }

    @objc private func togglePanel() {
        diagnostics.center.info(category: "menu", event: panel.isVisible ? "dismiss" : "capture")
        if panel.isVisible { panel.dismiss() } else { showPanel() }
    }

    @objc private func hidePanel() { panel.dismiss() }

    func showPanel() {
        guard window.attachedSheet == nil else { showMain(); return }
        refresh()
        strip.dismiss()
        if workspace.draft.isEmpty || !workspace.project.isEmpty || ![.today, .inbox, .later].contains(workspace.lane) {
            workspace.select(.today)
        }
        if let anchor = status.button?.window, anchor.screen != nil {
            panel.position(anchoredTo: anchor.frame)
        } else {
            panel.positionCentered()
        }
        DispatchQueue.main.async {
            self.panel.show()
            self.diagnostics.show(.capture, window: self.panel)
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
        refresh()
        resizeStrip()
        strip.show(makeKey: false)
        diagnostics.show(.strip, window: strip)
    }

    func resizeStrip() {
        guard let screen = strip.screen ?? ModaFloatingPanel.activeScreen() else { return }
        let old = strip.frame
        let list = board.stripList(workspace.stripMode)
        let height = min(TodayStrip.height(for: list.count, headings: list.headings), screen.visibleFrame.height - 16)
        let size = CGSize(width: old.width, height: height)
        let origin = CGPoint(x: old.minX, y: old.maxY - height)
        let frame = ModaPanelPlacement.clamp(origin, size: size, in: screen.visibleFrame)
        if frame != old { strip.setFrame(frame, display: true) }
    }

    func hideStrip() { strip.dismiss() }

    func showSettings() {
        panel.dismiss()
        settings.title = tr("设置", "Settings")
        settings.present()
        diagnostics.show(.settings, window: settings)
    }

    func showUpdates() {
        workspace.settingsPage = .updates
        showSettings()
    }

    weak var mainInput: NSTextView?
    weak var compactInput: NSTextView?
    weak var stripInput: NSTextView?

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
        guard event.window === window || event.window === panel || event.window === strip,
              window.attachedSheet == nil else { return false }
        let field = event.window?.firstResponder as? NSTextView
        guard field?.hasMarkedText() != true else { return false }
        let flags = event.modifierFlags.intersection([.command, .control, .shift, .option])
        if flags == .command && event.keyCode == 6 {
            return Self.undoListIfNeeded(board, editing: field)
        }
        if event.window === strip {
            if flags.isEmpty && event.keyCode == 53 { hideStrip(); return true }
            return false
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
