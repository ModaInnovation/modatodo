import Foundation
import ModaAppCore

struct StripViewMode: Hashable, Codable {
    enum Layout: String, Codable, CaseIterable {
        case all, byProject, byTime

        var title: String {
            switch self {
            case .all: tr("全部", "All")
            case .byProject: tr("按项目", "By project")
            case .byTime: tr("按时间", "By time")
            }
        }
    }

    static let all = Self()
    var layout: Layout = .all
    // nil 跟随所有项目，空集合表示用户刚取消了所有勾选。
    var selectedProjects: Set<String>?

    var singleProject: String? { selectedProjects?.count == 1 ? selectedProjects?.first : nil }

    static func projectTitle(_ name: String) -> String {
        name.isEmpty ? tr("无项目", "No project") : name
    }

    func includes(_ name: String) -> Bool { selectedProjects?.contains(name) ?? true }

    mutating func selectLayout(_ value: Layout) {
        layout = value
        if value == .all { selectedProjects = nil }
    }

    mutating func setProjects(_ names: Set<String>, available: Set<String>) {
        selectedProjects = names == available ? nil : names
    }

    mutating func invert(available: Set<String>) {
        setProjects(available.subtracting(selectedProjects ?? available), available: available)
    }

    func validated(projects: [String]) -> Self {
        guard let selectedProjects, !selectedProjects.isEmpty else { return self }
        let available = Set(projects).union([""])
        let names = selectedProjects.intersection(available)
        return Self(layout: layout, selectedProjects: names.isEmpty || names == available ? nil : names)
    }
}

struct StripList {
    struct Section {
        let title: String?
        let tasks: [Todo]
    }

    let sections: [Section]
    let remaining: Int
    let count: Int
    var headings: Int { sections.filter { $0.title != nil }.count }

    init(tasks: [Todo], today: Date, mode: StripViewMode) {
        let visible = tasks.filter { mode.includes($0.project) }
        let open = visible.filter(\.isOpen)
        let pending = visible.filter(\.isPendingArchive)
        remaining = open.count
        count = visible.count
        var groups: [Section] = []
        func add(_ title: String?, _ rows: [Todo]) {
            if !rows.isEmpty { groups.append(Section(title: title, tasks: rows)) }
        }
        switch mode.layout {
        case .all:
            add(nil, open)
        case .byProject:
            let projects = Dictionary(grouping: open, by: \.project)
            let names = projects.keys.filter { !$0.isEmpty }.sorted {
                $0.localizedStandardCompare($1) == .orderedAscending
            }
            for name in names { add(name, projects[name] ?? []) }
            add(StripViewMode.projectTitle(""), projects[""] ?? [])
        case .byTime:
            let chronological = open.sorted { ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) }
            let overdue = chronological.prefix { ($0.date ?? today) < today }
            let current = chronological.dropFirst(overdue.count)
            add(tr("已逾期", "Overdue"), Array(overdue))
            add(tr("已定时", "Timed"), current.filter(\.timed))
            add(tr("未定时", "Any time"), current.filter { !$0.timed })
        }
        // 勾选项始终集中在底部，切换分组不会改变待办本身的优先顺序。
        add(mode.layout == .all ? nil : tr("待归档", "To archive"), pending)
        sections = groups
    }
}
