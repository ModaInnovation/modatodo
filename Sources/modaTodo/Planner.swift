import ModaAppCore
import ModaDesign
import ModaUpdate
import SwiftUI

struct Planner: View {
    let app: Controller
    let compact: Bool
    private var board: Board { app.board }
    private var state: Workspace { app.workspace }
    @FocusState private var searching: Bool
    private var query: String { state.query.trimmingCharacters(in: .whitespaces) }
    private var filtering: Bool { !query.isEmpty || !state.project.isEmpty }
    private var heading: String {
        if !query.isEmpty { return tr("搜索结果", "Search results") }
        return state.project.isEmpty ? state.lane.label : state.project
    }

    var body: some View {
        @Bindable var state = state
        Group {
            if compact {
                VStack(spacing: 8) {
                    header
                    CompactLists(app: app)
                    tasks
                    Composer(app: app, compact: true)
                    if board.previous != nil || board.error != nil { feedback }
                }.padding(13).background(ModaTheme.canvas.opacity(0.7))
            } else {
                HStack(spacing: 0) {
                    sidebar
                    Divider()
                    VStack(spacing: 12) {
                        header
                        ModaUpdateBanner(onAction: {
                            app.showUpdates()
                            UpdateCenter.shared.install()
                        })
                        Composer(app: app, compact: false)
                        tasks
                        Divider()
                        footer
                    }
                    .padding(.horizontal, 25).padding(.top, 32).padding(.bottom, 14)
                    .background(ModaTheme.canvas)
                }
                .sheet(item: $state.editing) { item in
                    Editor(board: board, original: item, item: item)
                }
                .sheet(isPresented: $state.creatingProject, onDismiss: app.focusInput) {
                    ProjectEditor(board: board) { name in state.select(.inbox, project: name) }
                }
                .onChange(of: board.projects) {
                    if !state.project.isEmpty && !board.projects.contains(state.project) {
                        state.select(state.lane)
                    }
                }
                .alert(tr("删除待办？", "Delete task?"), isPresented: Binding(
                    get: { state.deleting != nil }, set: { if !$0 { state.deleting = nil } }
                ), presenting: state.deleting) { item in
                    Button(tr("删除", "Delete"), role: .destructive) { board.delete(item) }
                    Button(tr("取消", "Cancel"), role: .cancel) {}
                } message: { item in Text(item.title) }
            }
        }
        .foregroundStyle(ModaTheme.ink)
        .tint(ModaTheme.accent)
        .environment(\.locale, ModaLocale.shared.locale)
        .modaAppearance()
    }

    private var sidebar: some View {
        @Bindable var state = state
        let grouped = Dictionary(grouping: board.items, by: \.project)
        return VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 5) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 37, height: 37)
                BrandName("Todo", size: 20)
            }.padding(.leading, 4)
            HStack {
                Image(systemName: "magnifyingglass")
                TextField(tr("搜索全部待办", "Search all tasks"), text: $state.query)
                    .textFieldStyle(.plain).focused($searching)
                    .onChange(of: state.searchRequest) { searching = true }
                if !state.query.isEmpty {
                    Button(tr("清除", "Clear"), systemImage: "xmark.circle.fill") { state.query = "" }
                        .labelStyle(.iconOnly)
                }
            }
            .padding(8).background(ModaTheme.card, in: RoundedRectangle(cornerRadius: 8))
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Lane.allCases, id: \.self) { lane in
                        link(lane.label, lane.symbol, board.rows(lane).count, !filtering && lane == state.lane) {
                            state.select(lane)
                        }
                    }
                    HStack {
                        Text(tr("项目", "Projects")).fontWeight(.medium)
                        Spacer()
                        IconAction(title: tr("新建项目", "New project"), symbol: "plus") { state.creatingProject = true }
                    }
                    .foregroundStyle(.secondary).padding(.horizontal, 10).padding(.top, 20).padding(.bottom, 4)
                    ForEach(board.projects, id: \.self) { project in
                        let count = grouped[project]?.filter(\.isOpen).count ?? 0
                        link(project, "folder", count, query.isEmpty && state.project == project) {
                            state.select(.inbox, project: project)
                            app.focusInput()
                        }
                        .contextMenu {
                            if grouped[project] == nil {
                                Button(tr("删除空项目", "Delete empty project"), systemImage: "trash", role: .destructive) {
                                    _ = board.removeEmptyProject(project)
                                }
                            }
                        }
                    }
                }
            }
            Button(tr("切到菜单栏", "Switch to menu bar"), systemImage: "menubar.rectangle", action: app.switchToPanel)
                .foregroundStyle(.secondary).padding(.leading, 9)
        }
        .buttonStyle(.plain).padding(.horizontal, 11).padding(.top, 32).padding(.bottom, 18)
        .frame(width: 194).background(.ultraThinMaterial)
    }

    private func link(_ title: String, _ symbol: String, _ count: Int, _ selected: Bool,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: symbol).frame(width: 17)
                Text(title).lineLimit(1)
                Spacer()
                if count > 0 { Text("\(count)").font(.caption).monospacedDigit() }
            }
            .fontWeight(selected ? .semibold : .regular)
            .foregroundStyle(selected ? ModaTheme.accentText : ModaTheme.ink)
            .padding(.horizontal, 10).frame(height: 34).contentShape(Rectangle())
            .background(selected ? ModaTheme.selectedFill : .clear, in: RoundedRectangle(cornerRadius: 7))
        }.accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var header: some View {
        HStack(spacing: 12) {
            if compact {
                BrandName("Todo", size: 19)
                Spacer()
                Button(tr("主窗口", "Open list"), systemImage: "arrow.up.left.and.arrow.down.right", action: app.showMain)
            } else {
                Text(heading).font(.system(size: 23, weight: .semibold)).lineLimit(1)
                if !filtering && state.lane == .today {
                    Text(board.today, format: .dateTime.month().day().weekday()).foregroundStyle(.secondary)
                }
                Spacer()
            }
            Button(tr("桌面浮条", "Today strip"), systemImage: "rectangle.on.rectangle", action: app.showStrip)
                .padding(.horizontal, 8).frame(height: 27)
                .background(ModaTheme.well, in: RoundedRectangle(cornerRadius: 7))
            Button(tr("设置", "Settings"), systemImage: "gearshape", action: app.showSettings)
                .labelStyle(.iconOnly).font(.system(size: 16))
        }.buttonStyle(.plain)
    }

    private var tasks: some View {
        let visible: [Todo]
        if !query.isEmpty {
            visible = board.items.filter { "\($0.title) #\($0.project)".localizedCaseInsensitiveContains(query) }
        } else if !state.project.isEmpty {
            visible = board.items.filter { $0.project == state.project }
        } else if state.lane == .today {
            visible = board.todayList
        } else {
            visible = board.rows(state.lane)
        }
        return Group {
            if visible.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        if filtering {
                            ForEach(Lane.allCases, id: \.self) { lane in
                                let group = visible.filter { $0.section(on: board.today) == lane }
                                if !group.isEmpty {
                                    groupTitle(lane.label)
                                    rows(group)
                                }
                            }
                        } else if [.upcoming, .waiting].contains(state.lane) {
                            rows(sorted(visible))
                        } else {
                            rows(visible)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .id([state.lane.rawValue, state.project, query])
    }

    private func sorted(_ items: [Todo]) -> [Todo] {
        items.sorted { ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) }
    }

    private var emptyState: some View {
        let symbol = !query.isEmpty ? "magnifyingglass" : state.project.isEmpty ? state.lane.symbol : "folder"
        let message: String
        if !query.isEmpty {
            message = tr("没有匹配的待办", "No matching tasks")
        } else if !state.project.isEmpty {
            message = tr("项目里还没有待办", "No tasks in this project yet")
        } else if state.lane == .today {
            message = tr("今天暂无待办", "Nothing planned for today")
        } else if state.lane == .done {
            message = tr("还没有已完成的待办", "No completed tasks yet")
        } else {
            message = tr("这里还没有待办", "No tasks here yet")
        }
        return VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: compact ? 24 : 32, weight: .light))
                .foregroundStyle(ModaTheme.textTertiary)
            Text(message).font(ModaTypography.rowTitle).foregroundStyle(ModaTheme.quiet)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func groupTitle(_ label: String) -> some View {
        Text(label).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary).padding(7)
    }

    private func rows(_ items: [Todo]) -> some View {
        let current = board.current
        return ForEach(items) { item in
            if item.isPendingArchive {
                PendingTaskRow(board: board, item: item) { board.togglePending(item) }
                    .padding(.horizontal, 8).frame(minHeight: 48)
            } else {
                TaskRow(app: app, item: item, current: current, compact: compact)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 16) {
            Button(state.batch ? tr("收起批量输入", "Collapse") : tr("批量添加", "Add multiple"),
                   systemImage: "text.badge.plus") {
                state.batch.toggle()
                app.focusInput()
            }
            Spacer()
            feedback
            let inbox = board.rows(.inbox).count
            if inbox > 0 && (filtering || state.lane != .inbox) {
                Button(tr("整理收集箱 · \(inbox)", "Review inbox · \(inbox)")) { state.select(.inbox) }
                    .foregroundStyle(ModaTheme.accentText)
            }
        }.buttonStyle(.plain).foregroundStyle(.secondary)
    }

    private var feedback: some View {
        HStack {
            if let error = board.error { Text(error).foregroundStyle(ModaTheme.danger) }
            if board.previous != nil {
                Button(tr("撤销", "Undo"), systemImage: "arrow.uturn.backward", action: board.undo)
                    .buttonStyle(.plain)
            }
        }
    }
}

private struct CompactLists: View {
    let app: Controller
    private var state: Workspace { app.workspace }
    private let lanes: [Lane] = [.today, .inbox, .later]
    @State private var hovered: Lane?
    @Namespace private var selection
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let track = RoundedRectangle(cornerRadius: ModaRadius.card, style: .continuous)
        HStack(spacing: 2) {
            ForEach(lanes, id: \.self) { lane in
                tab(lane, count: app.board.rows(lane).count)
                    .matchedGeometryEffect(id: lane, in: selection)
            }
        }
        .background {
            RoundedRectangle(cornerRadius: ModaRadius.control, style: .continuous)
                .fill(colorScheme == .dark ? ModaTheme.ink.opacity(0.12) : ModaTheme.card)
                .shadow(color: .black.opacity(0.10), radius: 1, y: 1)
                .matchedGeometryEffect(id: state.lane, in: selection, isSource: false)
                .animation(ModaMotion.animation(reducedMotion: reduceMotion), value: state.lane)
        }
        .padding(3)
        .background(ModaTheme.well, in: track)
        .contentShape(.focusEffect, track)
        .focusable()
        .onKeyPress(.leftArrow) { move(by: -1) }
        .onKeyPress(.rightArrow) { move(by: 1) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tr("清单", "List"))
    }

    private func tab(_ lane: Lane, count: Int) -> some View {
        let selected = state.lane == lane
        let foreground = hovered == lane ? ModaTheme.ink : ModaTheme.quiet
        return Button {
            state.select(lane)
            app.focusInput()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: lane.symbol).frame(width: 16)
                Text(lane.label)
                    .foregroundStyle(selected ? ModaTheme.selectedText : foreground)
                if count > 0 {
                    Text("\(count)")
                        .font(.system(size: 11, weight: .medium, design: .rounded).monospacedDigit())
                        .foregroundStyle(selected ? ModaTheme.accentText : ModaTheme.quiet)
                }
            }
            .font(.system(size: 13, weight: selected ? .semibold : .medium))
            .foregroundStyle(selected ? ModaTheme.accentText : foreground)
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .onHover { inside in
            if inside { hovered = lane }
            else if hovered == lane { hovered = nil }
        }
        .accessibilityLabel(lane.label)
        .accessibilityValue("\(count)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func move(by offset: Int) -> KeyPress.Result {
        guard let index = lanes.firstIndex(of: state.lane), lanes.indices.contains(index + offset) else { return .ignored }
        state.select(lanes[index + offset])
        return .handled
    }
}
