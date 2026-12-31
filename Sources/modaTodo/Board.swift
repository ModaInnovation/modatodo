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

    var captureTarget: Lane { self == .done ? .inbox : self }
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
    // 旧清单没有这个字段。留在原位置，取消勾选时即可恢复原顺序。
    var pendingArchive: Bool?
    var recurrence: Recurrence?

    var isPendingArchive: Bool { pendingArchive == true && !completed }
    var isOpen: Bool { !completed && !isPendingArchive }

    func nextOccurrence(on today: Date, calendar: Calendar = .current) -> Todo? {
        guard var rule = recurrence?.normalized else { return nil }
        if rule.kind == .monthly && rule.anchorDay == nil {
            rule.anchorDay = calendar.component(.day, from: date ?? calendar.startOfDay(for: today))
        }
        let hasTime = timed && date != nil
        let nextDate = rule.nextDate(after: date, today: today, timed: hasTime, calendar: calendar)
        return Todo(
            title: title,
            project: project,
            lane: lane == .waiting ? .waiting : .upcoming,
            date: nextDate,
            timed: hasTime,
            completed: false,
            interrupted: nil,
            pendingArchive: nil,
            recurrence: rule
        )
    }

    func section(on today: Date) -> Lane {
        if completed { return .done }
        if isPendingArchive { return .today }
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
    private var projectFile: URL { file.deletingLastPathComponent().appending(path: "projects.json") }
    private var savedProjects: Set<String> = []
    private var projectLoadFailed = false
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
        do {
            savedProjects = try JSONDecoder().decode(Set<String>.self, from: Data(contentsOf: projectFile))
        } catch CocoaError.fileReadNoSuchFile {
            // 旧版本的项目名直接保存在待办上。
        } catch {
            projectLoadFailed = true
            self.error = tr("无法读取项目列表。", "Could not read projects.")
            diagnostics?.persistence(.projects, since: start, error: error)
        }
    }

    var projects: [String] {
        savedProjects.union(items.lazy.map(\.project).filter { !$0.isEmpty })
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    static func projectName(_ input: String) -> String {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        return String(trimmed.drop(while: { $0 == "#" || $0 == "＃" })).trimmingCharacters(in: .whitespaces)
    }

    func createProject(_ input: String) -> String? {
        let trimmed = Self.projectName(input)
        guard !trimmed.isEmpty else { return nil }
        let name = projects.first { $0.caseInsensitiveCompare(trimmed) == .orderedSame } ?? trimmed
        if savedProjects.contains(name) { return name }
        return saveProjects(savedProjects.union([name])) ? name : nil
    }

    func removeEmptyProject(_ name: String) -> Bool {
        guard savedProjects.contains(name), !items.contains(where: { $0.project == name }) else { return false }
        return saveProjects(savedProjects.subtracting([name]))
    }

    private func saveProjects(_ names: Set<String>) -> Bool {
        guard !projectLoadFailed else {
            error = tr("无法读取项目列表。", "Could not read projects.")
            return false
        }
        let start = DispatchTime.now()
        do {
            try JSONEncoder().encode(names.sorted()).write(to: projectFile, options: .atomic)
            savedProjects = names
            error = nil
            diagnostics?.persistence(.projects, since: start)
            return true
        } catch {
            self.error = tr("项目保存失败。", "Could not save projects.")
            diagnostics?.persistence(.projects, since: start, error: error)
            return false
        }
    }

    func refresh(_ now: Date = .now) {
        today = Calendar.current.startOfDay(for: now)
    }

    func stripEntries(_ draft: String, mode: StripViewMode = .all) -> [Todo] {
        let names = projects
        let project = mode.validated(projects: names).singleProject ?? ""
        return Capture(today: today, target: .today, project: project, projects: names).parse(draft)
    }

    func stripList(_ mode: StripViewMode) -> StripList {
        StripList(tasks: todayList, today: today, mode: mode.validated(projects: projects))
    }

    func rows(_ lane: Lane) -> [Todo] {
        items.filter { item in
            if item.isPendingArchive { return false }
            if lane == .waiting { return !item.completed && item.lane == .waiting }
            return item.section(on: today) == lane
        }
    }

    var todayList: [Todo] { rows(.today) + items.filter(\.isPendingArchive) }
    var current: Todo? { items.first { $0.isOpen && $0.section(on: today) == .today } }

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
        let active = rest.filter { $0.isOpen && $0.section(on: today) == .today }
        if item.section(on: today) != .today {
            promoted.move(to: .today, on: today)
            promoted.date = today
            promoted.timed = false
        }
        promoted.interrupted = active.first?.id
        let other = rest.filter { !$0.isOpen || $0.section(on: today) != .today }
        return save([promoted] + active + other, operation: .start)
    }

    func move(_ item: Todo, to lane: Lane) {
        var moved = item
        moved.move(to: lane, on: today)
        save(items.filter { $0.id != item.id } + [moved], operation: .move)
    }

    @discardableResult
    func togglePending(_ item: Todo) -> Bool {
        guard item.section(on: today) == .today, let index = items.firstIndex(of: item) else { return false }
        var updated = items
        updated[index].pendingArchive = item.isPendingArchive ? nil : true
        return save(updated, operation: .toggle)
    }

    func toggle(_ item: Todo) {
        guard items.contains(item) else { return }
        var changed = item
        changed.pendingArchive = nil
        changed.completed.toggle()
        changed.interrupted = nil
        var rest = items.filter { $0.id != item.id }
        let spawned = changed.completed ? item.nextOccurrence(on: today) : nil
        if spawned != nil { changed.recurrence = nil }
        rest.insert(changed, at: changed.completed ? 0 : rest.count)
        if let spawned { rest.append(spawned) }
        save(rest, operation: .toggle)
    }

    @discardableResult
    func setRecurrence(_ item: Todo, to recurrence: Recurrence?) -> Bool {
        var changed = item
        if var rule = recurrence?.normalized {
            if changed.date == nil { changed.move(to: .today, on: today) }
            if rule.kind == .monthly && rule.anchorDay == nil {
                rule.anchorDay = Calendar.current.component(.day, from: changed.date ?? today)
            }
            changed.recurrence = rule
        } else {
            changed.recurrence = nil
        }
        return edit(item, to: changed)
    }

    func delete(_ item: Todo) {
        save(items.filter { $0.id != item.id }, operation: .delete)
    }

    func edit(_ original: Todo, to changed: Todo) -> Bool {
        guard let index = items.firstIndex(of: original) else {
            error = tr("待办已变更，请重新打开。", "This task has changed. Reopen it to edit.")
            return false
        }
        var updatedItem = changed
        if var rule = updatedItem.recurrence?.normalized {
            if rule.kind == .monthly && rule.anchorDay == nil {
                rule.anchorDay = Calendar.current.component(.day, from: updatedItem.date ?? today)
            }
            updatedItem.recurrence = rule
        }
        var updated = items
        updated[index] = updatedItem
        return save(updated, operation: .edit)
    }
}
