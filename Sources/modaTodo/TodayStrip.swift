import ModaAppCore
import ModaDesign
import SwiftUI

struct TodayStrip: View {
    let app: Controller
    private var board: Board { app.board }
    @State private var revealID: UUID?
    @State private var addedElsewhere: Todo?
    private static let rowHeight: CGFloat = 40
    private static let inset: CGFloat = 10

    static func height(for count: Int) -> CGFloat {
        34 + 36 + 12 + 2 * inset + rowHeight * CGFloat(min(max(count, 1), 6))
    }

    var body: some View {
        let tasks = board.todayList
        let remaining = tasks.filter(\.isOpen).count
        VStack(spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: "line.3.horizontal").foregroundStyle(ModaTheme.quiet)
                Text(Lane.today.label).font(ModaTypography.sectionTitle)
                Text("\(remaining)").monospacedDigit().foregroundStyle(ModaTheme.accentText)
                Spacer()
            }
            .frame(height: 34)
            .overlay { StripGrip() }
            .overlay(alignment: .trailing) {
                HStack(spacing: 2) {
                    if board.previous != nil {
                        IconAction(title: tr("撤销", "Undo"), symbol: "arrow.uturn.backward", action: board.undo)
                    }
                    IconAction(title: tr("打开今天", "Open today"), symbol: "list.bullet") {
                        app.workspace.select(.today)
                        app.showMain()
                    }
                    IconAction(title: tr("收起浮条", "Hide strip"), symbol: "xmark", action: app.hideStrip)
                }
            }
            if tasks.isEmpty {
                Text(tr("今天暂无待办", "Nothing planned for today")).foregroundStyle(ModaTheme.quiet)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(tasks) { item in
                                if item.isPendingArchive {
                                    PendingTaskRow(board: board, item: item) { togglePending(item) }
                                        .padding(.horizontal, 5).frame(height: Self.rowHeight)
                                } else {
                                    taskRow(item, current: item.id == tasks.first?.id)
                                }
                            }
                        }
                    }
                    .onChange(of: revealID) {
                        if let revealID {
                            proxy.scrollTo(revealID)
                            self.revealID = nil
                        }
                    }
                }
            }
            capture
        }
        .padding(Self.inset)
        .buttonStyle(.plain).foregroundStyle(ModaTheme.ink)
        .background(ModaTheme.canvas.opacity(0.93))
        .overlay(alignment: .leading) { StripGrip().frame(width: Self.inset) }
        .overlay(alignment: .trailing) { StripGrip().frame(width: Self.inset) }
        .overlay(alignment: .top) { StripGrip().frame(height: Self.inset) }
        .overlay(alignment: .bottom) { StripGrip().frame(height: Self.inset) }
        .environment(\.locale, ModaLocale.shared.locale)
        .modaAppearance()
    }

    private func togglePending(_ item: Todo) {
        if board.togglePending(item) { revealID = item.id }
    }

    private func taskRow(_ item: Todo, current: Bool) -> some View {
        HStack(spacing: 7) {
            Button {
                togglePending(item)
            } label: {
                Image(systemName: "circle").font(.system(size: 16)).frame(width: 24, height: 30)
                    .contentShape(Rectangle()).foregroundStyle(current ? ModaTheme.accentText : ModaTheme.quiet)
            }.accessibilityLabel(tr("勾选", "Check") + " " + item.title)
            Button {
                app.workspace.select(.today)
                app.showMain()
                app.workspace.editing = item
            } label: {
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title).font(current ? ModaTypography.rowTitle : ModaTypography.body)
                    let details = item.details(on: board.today)
                    if !details.isEmpty {
                        Text(details).font(.caption)
                            .foregroundStyle((item.date ?? board.today) < board.today ? ModaTheme.danger : ModaTheme.quiet)
                    }
                }
                .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.help(item.title)
        }
        .padding(.horizontal, 5).frame(height: Self.rowHeight)
        .background(current ? ModaTheme.well : .clear, in: RoundedRectangle(cornerRadius: ModaRadius.row))
    }

    private var capture: some View {
        @Bindable var state = app.workspace
        let entries = board.stripEntries(state.stripDraft)
        return HStack(spacing: 6) {
            Image(systemName: "plus").foregroundStyle(ModaTheme.accentText)
            CaptureField(text: $state.stripDraft, submit: submit, register: { app.stripInput = $0 })
                .frame(height: 23)
                .overlay(alignment: .leading) {
                    if state.stripDraft.isEmpty {
                        Text(placeholder).foregroundStyle(ModaTheme.quiet).lineLimit(1).allowsHitTesting(false)
                    }
                }
            if let error = board.error {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(ModaTheme.danger)
                    .help(error).accessibilityLabel(error)
            }
            Button(action: { submit(first: false) }) {
                if entries.count > 1 {
                    Text(tr("添加 \(entries.count) 件", "Add \(entries.count)"))
                } else if let item = entries.first, item.section(on: board.today) == .upcoming {
                    Text(item.details(on: board.today)).lineLimit(1).frame(maxWidth: 128)
                } else {
                    Label(tr("添加待办", "Add task"), systemImage: "return").labelStyle(.iconOnly)
                }
            }
            .buttonStyle(ActionStyle(prominent: true, size: .small)).disabled(entries.isEmpty)
        }
        .padding(.horizontal, 8).frame(height: 36)
        .background(ModaTheme.card, in: RoundedRectangle(cornerRadius: ModaRadius.row))
        .overlay(RoundedRectangle(cornerRadius: ModaRadius.row).strokeBorder(ModaTheme.line))
    }

    private var placeholder: String {
        if let item = addedElsewhere, board.items.contains(item), item.section(on: board.today) == .upcoming {
            return tr("已安排", "Scheduled") + " · " + item.details(on: board.today)
        }
        return tr("添加今天的待办…", "Add a task for today…")
    }

    private func submit(first: Bool) {
        let entries = board.stripEntries(app.workspace.stripDraft)
        guard let item = entries.first else { return }
        let promote = first && entries.count == 1 && item.section(on: board.today) == .today
        guard board.add(entries, first: promote) else { return }
        app.workspace.stripDraft = ""
        let lastToday = entries.last { $0.section(on: board.today) == .today }
        revealID = lastToday?.id
        addedElsewhere = lastToday == nil ? item : nil
        app.stripInput?.window?.makeFirstResponder(app.stripInput)
    }
}

private struct StripGrip: NSViewRepresentable {
    func makeNSView(context: Context) -> Handle { Handle() }
    func updateNSView(_ view: Handle, context: Context) {}

    final class Handle: NSView {
        private var offset = CGPoint.zero
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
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
