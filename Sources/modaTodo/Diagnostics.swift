import AppKit
import ModaAppCore
import ModaDiagnostics
import ModaUpdate

@MainActor
final class TodoDiagnostics {
    enum Surface: String { case main, capture, strip, settings }
    enum Operation: String { case load, add, start, move, toggle, delete, edit, undo }

    static let feedback = FeedbackConfig(
        appName: TodoProduct.app.displayName,
        issueURL: TodoProduct.repository.appending(path: "issues/new"),
        supportEmail: FeedbackConfig.defaultSupportEmail
    )

    let center: DiagnosticCenter
    private var run: DiagnosticRun?
    private var session: DiagnosticSession?
    private var visible: Set<Surface> = []

    init(center: DiagnosticCenter = .shared) {
        self.center = center
    }

    func start() {
        run = DiagnosticRun(center: center)
        center.info(category: "app", event: "launched")
    }

    func finish() {
        session?.stop()
        session = nil
        run?.finish()
    }

    // 仅在有窗口或浮层显示时探测主线程，多个窗口共用一条心跳。
    func show(_ surface: Surface, window: NSWindow) {
        visible.insert(surface)
        if session == nil { session = DiagnosticSession(center: center, category: "workspace") }
        var fields = DiagnosticEnvironment.windowFields(for: window)
        fields["surface"] = surface.rawValue
        session?.record("shown", fields: fields)
    }

    func hide(_ surface: Surface) {
        guard visible.remove(surface) != nil else { return }
        session?.record("hidden", fields: ["surface": surface.rawValue])
        if visible.isEmpty {
            session?.stop()
            session = nil
        }
    }

    func persistence(_ operation: Operation, since start: DispatchTime, error: Error? = nil) {
        let elapsed = DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds
        var fields = ["operation": operation.rawValue, "durationMs": String(elapsed / 1_000_000)]
        // 文件系统的错误描述可能含有路径，仅保留错误码。
        if let error {
            fields["code"] = String((error as NSError).code)
            center.error(category: "storage", event: "failed", fields: fields)
        } else {
            center.info(category: "storage", event: "completed", fields: fields)
        }
    }

    func update(_ event: UpdateEvent) {
        // 仅记录状态，丢弃更新器返回的自由文本。
        switch event {
        case .startFailed: center.error(category: "updater", event: "startFailed")
        case .error: center.error(category: "updater", event: "error")
        case .blocked: center.warning(category: "updater", event: "blocked")
        case .updateAvailable: center.info(category: "updater", event: "updateAvailable")
        case .started, .checkStarted, .upToDate, .downloadStarted, .extracting, .readyToInstall, .installing, .installed:
            center.recordUpdateEvent(event)
        }
    }

    func sections(taskCount: Int, shortcutActive: Bool) -> [DiagnosticSection] {
        [DiagnosticSection(
            id: "modatodo-state", title: tr("modaTodo 状态", "modaTodo state"),
            pairs: [
                ("taskCount", String(taskCount)),
                ("countOnly", String(UserDefaults.standard.bool(forKey: "countOnly"))),
                ("shortcutActive", String(shortcutActive)),
                ("windows", visible.map(\.rawValue).sorted().joined(separator: ","))
            ]
        )]
    }
}
