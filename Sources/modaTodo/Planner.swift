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
        let projects = Dictionary(grouping: board.items.filter { !$0.project.isEmpty }, by: \.project)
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
                        Button(tr("添加项目待办", "Add a project task"), systemImage: "plus") {
                            state.select(.inbox)
                            state.draft += state.draft.isEmpty ? "#" : " #"
                            app.focusInput()
                        }.labelStyle(.iconOnly)
                    }
                    .foregroundStyle(.secondary).padding(.horizontal, 10).padding(.top, 20).padding(.bottom, 4)
                    if projects.isEmpty {
                        Text(tr("输入 #项目名 自动归类", "Use #project to group tasks"))
                            .font(.caption).foregroundStyle(.secondary).padding(.leading, 10)
                    }
                    ForEach(projects.keys.sorted(), id: \.self) { project in
                        let count = projects[project]?.filter { !$0.completed }.count ?? 0
                        link(project, "number", count, query.isEmpty && state.project == project) {
                            state.select(.today, project: project)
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
            Button(tr("桌面浮条", "Float task"), systemImage: "rectangle.on.rectangle", action: app.showStrip)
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
        } else {
            visible = board.rows(state.lane)
        }
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                if visible.isEmpty {
                    let message = filtering ? tr("没有匹配的待办", "No matching tasks") :
                        tr("这里还没有待办", "No tasks here yet")
                    ContentUnavailableView(message, systemImage: filtering ? "magnifyingglass" : state.lane.symbol)
                        .padding(.top, compact ? 10 : 58)
                } else if filtering {
                    ForEach(Lane.allCases, id: \.self) { lane in
                        let group = visible.filter { $0.section(on: board.today) == lane }
                        if !group.isEmpty {
                            groupTitle(lane.label)
                            rows(group)
                        }
                    }
                } else if state.lane == .today {
                    today(visible)
                } else if [.upcoming, .waiting].contains(state.lane) {
                    rows(sorted(visible))
                } else {
                    rows(visible)
                }
            }
        }
        .id([state.lane.rawValue, state.project, query])
    }

    private func sorted(_ items: [Todo]) -> [Todo] {
        items.sorted { ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) }
    }

    @ViewBuilder private func today(_ items: [Todo]) -> some View {
        let rest = items.dropFirst(3)
        let urgent = rest.filter { $0.isUrgent(on: board.today) }
        let others = rest.filter { !$0.isUrgent(on: board.today) }
        if !compact {
            groupTitle(items.count >= 3 ? tr("先做这三件", "First three") : tr("现在做", "Up next"))
        }
        rows(Array(items.prefix(3)))
        if !urgent.isEmpty {
            groupTitle(tr("定时与跟进", "Timed & follow-ups"))
            rows(sorted(urgent))
        }
        if !others.isEmpty {
            Button("\(tr("其他安排", "More today"))  \(others.count)",
                   systemImage: state.expanded ? "chevron.down" : "chevron.right") {
                state.expanded.toggle()
            }.buttonStyle(.plain).foregroundStyle(.secondary).padding(8)
            if state.expanded { rows(others) }
        }
    }

    private func groupTitle(_ label: String) -> some View {
        Text(label).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary).padding(7)
    }

    private func rows(_ items: [Todo]) -> some View {
        let current = board.current
        return ForEach(items) { item in
            TaskRow(app: app, item: item, current: current, compact: compact)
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
