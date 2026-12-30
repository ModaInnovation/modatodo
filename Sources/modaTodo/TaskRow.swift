import ModaAppCore
import ModaDesign
import SwiftUI

extension Todo {
    func details(on today: Date) -> String {
        var labels = project.isEmpty ? [] : ["#\(project)"]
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
            Button(action: { today && !active ? start() : edit() }) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title).font(.system(size: compact ? 13 : 14, weight: active ? .semibold : .regular))
                        .strikethrough(item.completed).lineLimit(compact ? 2 : 4)
                        .foregroundStyle(item.completed ? ModaTheme.quiet : ModaTheme.ink)
                    let detail = item.details(on: board.today)
                    if !detail.isEmpty {
                        Text(detail).font(.caption).lineLimit(1).foregroundStyle(detailColor)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.help(item.title)
            if active {
                Text("●  " + tr("正在做", "Now")).foregroundStyle(ModaTheme.accentText)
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

    private var detailColor: Color {
        if !item.completed && (item.date ?? board.today) < board.today { return ModaTheme.danger }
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

struct CurrentStrip: View {
    let app: Controller

    var body: some View {
        let current = app.board.current
        HStack(spacing: 9) {
            Image(systemName: "line.3.horizontal").foregroundStyle(.secondary)
                .frame(width: 22, height: 42).overlay { StripGrip() }
            if let current {
                Button(tr("完成待办", "Complete task"), systemImage: "circle") { app.board.toggle(current) }
                    .labelStyle(.iconOnly).font(.system(size: 18)).foregroundStyle(ModaTheme.accentText)
            }
            Button(action: app.showMain) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(current == nil ? Lane.today.label : tr("正在做", "Now"))
                        .font(.caption).foregroundStyle(ModaTheme.accentText)
                    Text(current?.title ?? tr("添加待办", "Add task")).lineLimit(1)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            Button(tr("打开清单", "Open list"), systemImage: "list.bullet", action: app.showMain).labelStyle(.iconOnly)
            Button(tr("收起浮条", "Hide strip"), systemImage: "xmark", action: app.hideStrip).labelStyle(.iconOnly)
        }
        .buttonStyle(.plain).foregroundStyle(ModaTheme.ink).padding(.horizontal, 13)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ModaTheme.canvas.opacity(0.7)).modaAppearance()
    }
}

private struct StripGrip: NSViewRepresentable {
    func makeNSView(context: Context) -> Handle { Handle() }
    func updateNSView(_ view: Handle, context: Context) {}

    final class Handle: NSView {
        private var offset = CGPoint.zero
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { offset = event.locationInWindow }

        override func mouseDragged(with event: NSEvent) {
            guard let window else { return }
            let point = window.convertPoint(toScreen: event.locationInWindow)
            guard let screen = ModaFloatingPanel.activeScreen(for: point) else { return }
            let origin = CGPoint(x: point.x - offset.x, y: point.y - offset.y)
            window.setFrameOrigin(ModaPanelPlacement.clamp(origin, size: window.frame.size, in: screen.visibleFrame).origin)
        }
    }
}
