import ModaAppCore
import ModaDesign
import SwiftUI

struct Editor: View {
    let board: Board
    let original: Todo
    @State var item: Todo
    @State private var creatingProject = false
    @Environment(\.dismiss) private var dismiss

    private var title: String { item.title.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func save() {
        guard !title.isEmpty else { return }
        item.title = title
        if !item.timed, let date = item.date { item.date = Calendar.current.startOfDay(for: date) }
        item.recurrence = item.recurrence?.normalized
        if board.edit(original, to: item) { dismiss() }
    }

    private var schedule: Binding<Lane> {
        Binding(get: {
            if item.lane == .waiting { return .waiting }
            guard let date = item.date else { return item.lane }
            return Calendar.current.isDate(date, inSameDayAs: board.today) ? .today : .upcoming
        }, set: { target in
            item.move(to: target, on: board.today)
            if item.recurrence?.kind == .monthly, let date = item.date {
                item.recurrence?.anchorDay = Calendar.current.component(.day, from: date)
            }
        })
    }

    private var repeatKind: Binding<Recurrence.Kind?> {
        Binding(get: { item.recurrence?.kind }, set: { kind in
            guard let kind else {
                item.recurrence = nil
                return
            }
            if item.date == nil { item.move(to: .today, on: board.today) }
            let existing = item.recurrence
            let keepInterval = existing != nil && existing?.kind != .weekdays && kind != .weekdays
            let interval = keepInterval ? (existing?.interval ?? 1) : 1
            let anchor = kind == .monthly
                ? Calendar.current.component(.day, from: item.date ?? board.today)
                : nil
            item.recurrence = Recurrence(kind: kind, interval: interval, anchorDay: anchor)
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(tr("编辑待办", "Edit task")).font(ModaTypography.pageTitle)
            TextField(tr("待办内容", "Task"), text: $item.title, axis: .vertical)
                .lineLimit(1...4).editorField().onSubmit(save)
            VStack(spacing: 0) {
                row(tr("项目", "Project"), "folder") {
                    ModaMenuPicker(tr("项目", "Project"), selection: $item.project,
                                   options: [""] + board.projects, maxLabelWidth: 175) {
                        $0.isEmpty ? tr("无项目", "No project") : $0
                    }
                    IconAction(title: tr("新建项目", "New project"), symbol: "plus") { creatingProject = true }
                }
                Divider()
                row(tr("安排", "Schedule"), "calendar") {
                    ModaMenuPicker(tr("安排", "Schedule"), selection: schedule,
                                   options: [.today, .upcoming, .inbox, .waiting, .later]) {
                        $0 == .upcoming ? tr("指定日期", "Choose date") : $0.label
                    }
                }
                if item.date != nil {
                    let date = Binding(get: { item.date ?? board.today }, set: { newDate in
                        let oldDate = item.date ?? board.today
                        item.date = newDate
                        if item.recurrence?.kind == .monthly && !Calendar.current.isDate(oldDate, inSameDayAs: newDate) {
                            item.recurrence?.anchorDay = Calendar.current.component(.day, from: newDate)
                        }
                    })
                    let label = item.lane == .waiting ? tr("跟进日期", "Follow-up date") : tr("计划日期", "Date")
                    Divider()
                    row(label, "calendar.badge.clock") {
                        DatePicker(label, selection: date, displayedComponents: .date)
                            .labelsHidden().datePickerStyle(.compact)
                    }
                    Divider()
                    let time = tr("指定时间", "Set time")
                    row(time, "clock") {
                        if item.timed {
                            DatePicker(time, selection: date, displayedComponents: .hourAndMinute)
                                .labelsHidden().datePickerStyle(.compact)
                        }
                        Toggle(time, isOn: $item.timed).labelsHidden().toggleStyle(.modaSwitch)
                    }
                }
                Divider()
                row(tr("重复", "Repeat"), "repeat") {
                    ModaMenuPicker(tr("重复", "Repeat"), selection: repeatKind,
                                   options: [nil, .daily, .weekdays, .weekly, .monthly]) {
                        $0?.label ?? tr("不重复", "None")
                    }
                }
                if let rule = item.recurrence, rule.kind != .weekdays {
                    Divider()
                    row(tr("间隔", "Interval"), "number") {
                        HStack(spacing: 4) {
                            IconAction(title: tr("减少间隔", "Decrease interval"), symbol: "minus") {
                                item.recurrence = Recurrence(kind: rule.kind, interval: rule.interval - 1, anchorDay: rule.anchorDay)
                            }
                            .disabled(rule.interval <= 1)
                            .opacity(rule.interval <= 1 ? 0.4 : 1)
                            Text(rule.intervalLabel)
                                .font(ModaTypography.body)
                                .monospacedDigit()
                                .frame(minWidth: 96, alignment: .center)
                            IconAction(title: tr("增加间隔", "Increase interval"), symbol: "plus") {
                                item.recurrence = Recurrence(kind: rule.kind, interval: rule.interval + 1, anchorDay: rule.anchorDay)
                            }
                            .disabled(rule.interval >= Recurrence.maxInterval)
                            .opacity(rule.interval >= Recurrence.maxInterval ? 0.4 : 1)
                        }
                    }
                }
            }
            .padding(.horizontal, 12)
            .background(ModaTheme.card, in: RoundedRectangle(cornerRadius: ModaRadius.card))
            .overlay(RoundedRectangle(cornerRadius: ModaRadius.card).strokeBorder(ModaTheme.line))
            if let hint = item.recurrence?.monthEndHint {
                Text(hint).font(ModaTypography.caption).foregroundStyle(ModaTheme.quiet)
            }
            if let error = board.error { Text(error).foregroundStyle(ModaTheme.danger) }
            HStack {
                Spacer()
                Button(tr("取消", "Cancel")) { dismiss() }.buttonStyle(ActionStyle()).keyboardShortcut(.cancelAction)
                Button(tr("保存", "Save"), action: save)
                    .buttonStyle(ActionStyle(prominent: true)).keyboardShortcut(.defaultAction).disabled(title.isEmpty)
            }
        }
        .padding(22).frame(width: 420).background(ModaTheme.canvas).foregroundStyle(ModaTheme.ink)
        .sheet(isPresented: $creatingProject) {
            ProjectEditor(board: board) { item.project = $0 }
        }
    }

    private func row(_ title: String, _ symbol: String, @ViewBuilder controls: () -> some View) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).foregroundStyle(ModaTheme.quiet).frame(width: 16)
            Text(title).font(ModaTypography.body)
            Spacer()
            controls()
        }.frame(minHeight: 40)
    }
}

struct ProjectEditor: View {
    let board: Board
    let select: (String) -> Void
    @State private var name = ""
    @Environment(\.dismiss) private var dismiss

    private func create() {
        guard let project = board.createProject(name) else { return }
        select(project)
        dismiss()
    }

    var body: some View {
        let trimmed = Board.projectName(name)
        let existing = board.projects.contains { $0.caseInsensitiveCompare(trimmed) == .orderedSame }
        VStack(alignment: .leading, spacing: 16) {
            Text(tr("新建项目", "New project")).font(ModaTypography.pageTitle)
            TextField(tr("项目名称", "Project name"), text: $name).editorField().onSubmit(create)
            if let error = board.error { Text(error).foregroundStyle(ModaTheme.danger) }
            HStack {
                Spacer()
                Button(tr("取消", "Cancel")) { dismiss() }.buttonStyle(ActionStyle()).keyboardShortcut(.cancelAction)
                Button(existing ? tr("选择已有项目", "Use existing") : tr("创建", "Create"), action: create)
                    .buttonStyle(ActionStyle(prominent: true)).keyboardShortcut(.defaultAction).disabled(trimmed.isEmpty)
            }
        }
        .padding(22).frame(width: 360).background(ModaTheme.canvas).foregroundStyle(ModaTheme.ink)
    }
}

private extension View {
    func editorField() -> some View {
        textFieldStyle(.plain).font(.system(size: 14))
            .padding(10)
            .background(ModaTheme.card, in: RoundedRectangle(cornerRadius: ModaRadius.row))
            .overlay(RoundedRectangle(cornerRadius: ModaRadius.row).strokeBorder(ModaTheme.selectedBorder))
    }
}
