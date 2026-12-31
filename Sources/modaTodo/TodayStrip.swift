import ModaAppCore
import ModaDesign
import SwiftUI

struct TodayStrip: View {
    let app: Controller
    private var board: Board { app.board }
    private var mode: StripViewMode { app.workspace.stripMode }
    @State private var revealID: UUID?
    @State private var addedElsewhere: Todo?
    private static let rowHeight: CGFloat = 40
    private static let inset: CGFloat = 10
    private static let headingHeight: CGFloat = 24

    static func height(for count: Int, headings: Int = 0) -> CGFloat {
        let rows = rowHeight * CGFloat(min(max(count, 1), 6))
        let titles = headingHeight * CGFloat(min(headings, 4))
        return 30 + 28 + 36 + 18 + 2 * inset + rows + titles
    }

    var body: some View {
        @Bindable var state = app.workspace
        let list = board.stripList(mode)
        let current = board.current?.id
        VStack(spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: "line.3.horizontal").foregroundStyle(ModaTheme.quiet)
                Text(Lane.today.label).font(ModaTypography.sectionTitle)
                Text("\(list.remaining)").monospacedDigit().foregroundStyle(ModaTheme.accentText)
                Spacer()
            }
            .frame(height: 30)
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
            StripControls(mode: $state.stripMode, projects: board.projects)
            if list.count == 0 {
                Text(mode.selectedProjects == nil ? tr("今天暂无待办", "Nothing planned for today") :
                        tr("所选项目今天暂无待办", "No tasks in this selection today")).foregroundStyle(ModaTheme.quiet)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(list.sections.indices, id: \.self) { index in
                                section(list.sections[index], current: current)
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
                .id(mode)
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
        .onChange(of: mode) {
            addedElsewhere = nil
            revealID = nil
            app.resizeStrip()
        }
        .onChange(of: board.projects, initial: true) {
            let valid = mode.validated(projects: board.projects)
            if mode != valid { app.workspace.stripMode = valid }
        }
    }

    @ViewBuilder private func section(_ group: StripList.Section, current: UUID?) -> some View {
        if let title = group.title {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(ModaTheme.quiet)
                .lineLimit(1).padding(.horizontal, 9)
                .frame(maxWidth: .infinity, minHeight: Self.headingHeight, alignment: .leading)
        }
        ForEach(group.tasks) { item in
            if item.isPendingArchive {
                PendingTaskRow(board: board, item: item) { togglePending(item) }
                    .padding(.horizontal, 5).frame(height: Self.rowHeight)
            } else {
                taskRow(item, current: item.id == current)
            }
        }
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
                    let details = item.details(on: board.today, showProject: mode.layout != .byProject && mode.singleProject == nil)
                    if !details.isEmpty || item.recurrence != nil {
                        let overdue = (item.date ?? board.today) < board.today
                        TaskMetadataLine(
                            detail: details,
                            recurrence: item.recurrence,
                            color: overdue ? ModaTheme.danger : ModaTheme.quiet,
                            recurrenceColor: overdue ? ModaTheme.danger : ModaTheme.accentText
                        )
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
        let entries = board.stripEntries(state.stripDraft, mode: mode)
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
                } else if let item = entries.first, let rule = item.recurrence {
                    HStack(spacing: 3) {
                        Image(systemName: "repeat").font(.system(size: 10, weight: .semibold))
                        Text(rule.shortLabel)
                    }
                    .lineLimit(1)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(rule.accessibilityLabel)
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
        if let addedElsewhere, let item = board.items.first(where: { $0.id == addedElsewhere.id }),
           item.isOpen && !isVisibleToday(item) {
            let detail = item.details(on: board.today)
            let parts = [item.recurrence?.shortLabel, detail.isEmpty ? nil : detail].compactMap { $0 }
            let summary = parts.isEmpty ? StripViewMode.projectTitle(item.project) : parts.joined(separator: " · ")
            return tr("已添加", "Added") + " · " + summary
        }
        if let name = mode.singleProject, !name.isEmpty {
            return tr("添加到「\(name)」…", "Add to \(name)…")
        }
        return tr("添加今天的待办…", "Add a task for today…")
    }

    private func isVisibleToday(_ item: Todo) -> Bool {
        item.section(on: board.today) == .today && mode.includes(item.project)
    }

    private func submit(first: Bool) {
        let entries = board.stripEntries(app.workspace.stripDraft, mode: mode)
        guard let item = entries.first else { return }
        let promote = first && entries.count == 1 && item.section(on: board.today) == .today
        guard board.add(entries, first: promote) else { return }
        app.workspace.stripDraft = ""
        let lastToday = entries.last(where: isVisibleToday)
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
