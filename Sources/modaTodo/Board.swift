import Foundation
import ModaAppCore
import Observation

enum Lane: String, CaseIterable, Codable {
    case today, inbox, upcoming, waiting, later, done

    var label: String {
        switch self {
        case .today: tr("今天", "Today")
        case .inbox: tr("收集箱", "Inbox")
        case .upcoming: tr("接下来", "Upcoming")
        case .waiting: tr("等回复", "Waiting")
        case .later: tr("稍后", "Later")
        case .done: tr("已完成", "Completed")
        }
    }

    var symbol: String {
        switch self {
        case .today: "sun.max"
        case .inbox: "tray"
        case .upcoming: "calendar"
        case .waiting: "arrowshape.turn.up.left"
        case .later: "clock"
        case .done: "checkmark.circle"
        }
    }

    var destination: String { self == .upcoming ? tr("明天", "Tomorrow") : label }
}

extension Date {
    func addingDays(_ days: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: days, to: self)!
    }
}

struct Todo: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var project = ""
    var lane: Lane = .inbox
    var date: Date?
    var timed = false
    var completed = false
    var interrupted: UUID?

    func section(on today: Date) -> Lane {
        if completed { return .done }
        guard let date else { return lane }
        if date < today.addingDays(1) { return .today }
        return lane == .waiting ? .waiting : .upcoming
    }

    func isUrgent(on today: Date) -> Bool {
        timed || lane == .waiting || (date ?? today) < today
    }

    mutating func move(to target: Lane, on today: Date) {
        lane = target
        interrupted = nil
        switch target {
        case .today, .upcoming, .waiting:
            let day = target == .today ? today : today.addingDays(1)
            let time = Calendar.current.dateComponents([.hour, .minute], from: date ?? day)
            date = Calendar.current.date(bySettingHour: time.hour!, minute: time.minute!, second: 0, of: day)
        default:
            date = nil
            timed = false
        }
    }
}

@MainActor @Observable
final class Board {
    private let file: URL
    private let diagnostics: TodoDiagnostics?
    private(set) var items: [Todo] = [] { didSet { onChange?() } }
    private(set) var today: Date { didSet { onChange?() } }
    private(set) var previous: [Todo]?
    var error: String?
    @ObservationIgnored var onChange: (() -> Void)?

    init(file: URL, now: Date = .now, diagnostics: TodoDiagnostics? = nil) throws {
        self.file = file
        self.diagnostics = diagnostics
        today = Calendar.current.startOfDay(for: now)
        let start = DispatchTime.now()
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            items = try JSONDecoder().decode([Todo].self, from: Data(contentsOf: file))
        } catch CocoaError.fileReadNoSuchFile {
            items = []
        } catch {
            diagnostics?.persistence(.load, since: start, error: error)
            throw error
        }
        diagnostics?.persistence(.load, since: start)
    }

    func refresh(_ now: Date = .now) {
        today = Calendar.current.startOfDay(for: now)
    }

    func rows(_ lane: Lane) -> [Todo] {
        items.filter { item in
            if lane == .waiting { return !item.completed && item.lane == .waiting }
            return item.section(on: today) == lane
        }
    }

    var current: Todo? { items.first { $0.section(on: today) == .today } }

    @discardableResult
    private func save(_ updated: [Todo], operation: TodoDiagnostics.Operation) -> Bool {
        let start = DispatchTime.now()
        do {
            try JSONEncoder().encode(updated).write(to: file, options: .atomic)
            diagnostics?.persistence(operation, since: start)
            previous = operation == .undo ? nil : items
            items = updated
            error = nil
            return true
        } catch {
            diagnostics?.persistence(operation, since: start, error: error)
            self.error = tr("保存失败，变更未生效。", "Could not save changes. ") + error.localizedDescription
            return false
        }
    }

    func undo() {
        if let previous { save(previous, operation: .undo) }
    }

    @discardableResult
    func add(_ entries: [Todo], first: Bool) -> Bool {
        guard let item = entries.first else { return false }
        return first && entries.count == 1 ? start(item) : save(items + entries, operation: .add)
    }

    @discardableResult
    func start(_ item: Todo) -> Bool {
        var promoted = item
        let rest = items.filter { $0.id != item.id }
        // 让被打断的队列紧随新任务，跨日到期的记录也不会插进接续顺序。
        let active = rest.filter { $0.section(on: today) == .today }
        if item.section(on: today) != .today {
            promoted.move(to: .today, on: today)
            promoted.date = today
            promoted.timed = false
        }
        promoted.interrupted = active.first?.id
        return save([promoted] + active + rest.filter { $0.section(on: today) != .today }, operation: .start)
    }

    func move(_ item: Todo, to lane: Lane) {
        var moved = item
        moved.move(to: lane, on: today)
        save(items.filter { $0.id != item.id } + [moved], operation: .move)
    }

    func toggle(_ item: Todo) {
        guard items.contains(item) else { return }
        var changed = item
        changed.completed.toggle()
        changed.interrupted = nil
        var rest = items.filter { $0.id != item.id }
        rest.insert(changed, at: changed.completed ? 0 : rest.count)
        save(rest, operation: .toggle)
    }

    func delete(_ item: Todo) {
        save(items.filter { $0.id != item.id }, operation: .delete)
    }

    func edit(_ original: Todo, to changed: Todo) -> Bool {
        guard let index = items.firstIndex(of: original) else {
            error = tr("待办已变更，请重新打开。", "This task has changed. Reopen it to edit.")
            return false
        }
        var updated = items
        updated[index] = changed
        return save(updated, operation: .edit)
    }
}
