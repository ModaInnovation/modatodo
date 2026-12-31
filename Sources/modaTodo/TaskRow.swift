import ModaAppCore
import ModaDesign
import SwiftUI

extension Todo {
    func details(on today: Date, showProject: Bool = true) -> String {
        var labels = project.isEmpty || !showProject ? [] : ["#\(project)"]
        if let date, !completed {
            let future = section(on: today) != .today
            if date < today { labels.append(tr("已逾期", "Overdue")) }
            if lane == .waiting {
                labels.append(future ? tr("跟进", "Follow up") : tr("该跟进了", "Follow up now"))
            }
            if date < today || future {
                let format = Date.FormatStyle.dateTime.month().day().weekday().locale(ModaLocale.shared.locale)
                labels.append(date.formatted(format))
            }
            if timed {
                let calendar = Calendar.current
                let hour = calendar.component(.hour, from: date)
                let minute = calendar.component(.minute, from: date)
                labels.append(String(format: "%02d:%02d", hour, minute))
            }
        }
        return labels.joined(separator: " · ")
    }
}

struct TaskMetadataLine: View {
    let detail: String
    let recurrence: Recurrence?
    var color: Color = ModaTheme.quiet
    var recurrenceColor: Color = ModaTheme.accentText

    var body: some View {
        HStack(spacing: 4) {
            if let recurrence {
                HStack(spacing: 2) {
                    Image(systemName: "repeat")
                        .font(.system(size: 10, weight: .semibold))
                    Text(recurrence.shortLabel)
                }
                .foregroundStyle(recurrenceColor)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(recurrence.accessibilityLabel)
            }
            if recurrence != nil && !detail.isEmpty {
                Text("·").foregroundStyle(color)
            }
            if !detail.isEmpty {
                Text(detail).foregroundStyle(color)
            }
        }
        .font(.caption)
        .lineLimit(1)
    }
}

struct PendingTaskRow: View {
    let board: Board
    let item: Todo
    let restore: () -> Void

    var body: some View {
        HStack(spacing: 7) {
            Button(action: restore) {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 16)).frame(width: 24, height: 30)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(tr("恢复", "Restore") + " " + item.title)
            .help(tr("取消勾选", "Uncheck"))
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).strikethrough().help(item.title)
                if !item.project.isEmpty || item.recurrence != nil {
                    TaskMetadataLine(
                        detail: item.project.isEmpty ? "" : "#\(item.project)",
                        recurrence: item.recurrence,
                        color: ModaTheme.quiet,
                        recurrenceColor: ModaTheme.quiet
                    )
                }
            }
            .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            IconAction(
                title: item.recurrence != nil
                    ? tr("归档并生成下一次", "Archive and schedule next")
                    : tr("归档到已完成", "Archive to Completed"),
                symbol: "archivebox"
            ) {
                board.toggle(item)
            }
        }
        .buttonStyle(.plain).font(ModaTypography.body).foregroundStyle(ModaTheme.quiet)
    }
}

struct TaskRow: View {
    let app: Controller
    let item: Todo
    let current: Todo?
    let compact: Bool
    @State private var hover = false
    private var board: Board { app.board }
    private var active: Bool { item.id == current?.id }
    private var today: Bool { item.section(on: board.today) == .today }
    private var accent: Color { active || item.completed ? ModaTheme.accentText : ModaTheme.quiet }

    var body: some View {
        HStack(spacing: 8) {
            Button(item.completed ? tr("恢复待办", "Restore task") : tr("完成待办", "Complete task"),
                   systemImage: item.completed ? "checkmark.circle.fill" : "circle") {
                board.toggle(item)
            }.labelStyle(.iconOnly).font(.system(size: 18)).foregroundStyle(accent).frame(width: 28)
            Button(action: edit) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title).font(.system(size: compact ? 13 : 14, weight: active ? .semibold : .regular))
                        .strikethrough(item.completed).lineLimit(compact ? 2 : 4)
                        .foregroundStyle(item.completed ? ModaTheme.quiet : ModaTheme.ink)
                    let detail = item.details(on: board.today)
                    let shownRecurrence = item.completed ? nil : item.recurrence
                    if !detail.isEmpty || shownRecurrence != nil {
                        TaskMetadataLine(
                            detail: detail,
                            recurrence: shownRecurrence,
                            color: detailColor,
                            recurrenceColor: isOverdue ? ModaTheme.danger : ModaTheme.accentText
                        )
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.help(item.title)
            if active {
                Label(tr("正在做", "Now"), systemImage: "play.fill").foregroundStyle(ModaTheme.accentText)
            } else if today {
                if hover { Button(tr("先做", "Do first"), action: start).foregroundStyle(ModaTheme.accentText) }
                else if current?.interrupted == item.id { Text(tr("接着做", "Resume")).foregroundStyle(.secondary) }
            } else if !item.completed {
                quick(.today)
                if !compact && [.later, .inbox].contains(item.lane) { quick(.upcoming) }
            }
            Menu {
                if !item.completed {
                    if !active { Button(tr("先做这件", "Do first"), action: start) }
                    ForEach([Lane.today, .upcoming, .waiting, .later, .inbox], id: \.self) { lane in
                        let label = lane == .waiting ? tr("等回复，明天跟进", "Follow up tomorrow") : lane.destination
                        Button(label, systemImage: lane.symbol) { board.move(item, to: lane) }
                    }
                    Menu(tr("重复", "Repeat"), systemImage: "repeat") {
                        Button(tr("不重复", "None")) { board.setRecurrence(item, to: nil) }
                        Divider()
                        ForEach(Recurrence.Kind.allCases, id: \.self) { kind in
                            Button(kind.label) {
                                board.setRecurrence(item, to: Recurrence(kind: kind))
                            }
                        }
                    }
                    Divider()
                } else {
                    Button(tr("恢复待办", "Restore task")) { board.toggle(item) }
                }
                Button(tr("编辑与排期", "Edit & schedule"), systemImage: "pencil", action: edit)
                Button(tr("删除", "Delete"), systemImage: "trash", role: .destructive) {
                    app.showMain()
                    app.workspace.deleting = item
                }
            } label: {
                Label(tr("管理待办", "Manage task"), systemImage: "ellipsis").labelStyle(.iconOnly)
                    .font(.system(size: 15)).frame(width: 24, height: 28)
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        }
        .buttonStyle(.plain).font(.system(size: 12, weight: .medium))
        .padding(.horizontal, 6).padding(.vertical, 6).frame(minHeight: 48)
        .background(active ? ModaTheme.selectedFill : hover ? ModaTheme.well : .clear,
                    in: RoundedRectangle(cornerRadius: 10))
        .onHover { hover = $0 }
    }

    private var isOverdue: Bool {
        !item.completed && (item.date ?? board.today) < board.today
    }

    private var detailColor: Color {
        if isOverdue { return ModaTheme.danger }
        return today && item.isUrgent(on: board.today) ? ModaTheme.accentText : ModaTheme.quiet
    }

    private func quick(_ lane: Lane) -> some View {
        Button(lane.destination) { board.move(item, to: lane) }
            .foregroundStyle(ModaTheme.accentText).padding(.horizontal, 7).padding(.vertical, 4)
            .background(ModaTheme.selectedFill, in: RoundedRectangle(cornerRadius: 6))
    }

    private func start() {
        if board.start(item) { app.workspace.select(.today) }
    }

    private func edit() {
        app.showMain()
        app.workspace.editing = item
    }
}
