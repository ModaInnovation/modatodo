import ModaAppCore
import ModaDesign
import SwiftUI

struct StripControls: View {
    @Binding var mode: StripViewMode
    let projects: [String]
    @State private var showingProjects = false
    @State private var hovered: String?

    private var available: Set<String> { Set(projects).union([""]) }

    private var filterLabel: String {
        guard let selection = mode.selectedProjects else { return tr("项目", "Projects") }
        if let name = mode.singleProject { return StripViewMode.projectTitle(name) }
        return tr("\(selection.count) 项", "\(selection.count) selected")
    }

    var body: some View {
        HStack(spacing: 8) {
            ModaSegmentedPicker(tr("展示方式", "View"), selection: Binding(
                get: { mode.layout }, set: { mode.selectLayout($0) }
            ), options: StripViewMode.Layout.allCases, label: { $0.title })
            Spacer(minLength: 0)
            Button { showingProjects.toggle() } label: {
                HStack(spacing: 5) {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                    Text(filterLabel).lineLimit(1).truncationMode(.middle)
                }
                .font(ModaTypography.caption)
                .padding(.horizontal, 7).frame(height: 26)
                .foregroundStyle(mode.selectedProjects == nil ? ModaTheme.quiet : ModaTheme.accentText)
                .background(mode.selectedProjects == nil ? ModaTheme.well : ModaTheme.selectedFill,
                            in: RoundedRectangle(cornerRadius: ModaRadius.control))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(tr("筛选项目", "Filter projects"))
            .accessibilityLabel(tr("筛选项目", "Filter projects"))
            .accessibilityValue(filterLabel)
            .popover(isPresented: $showingProjects, arrowEdge: .bottom) {
                projectPicker
            }
        }
        .frame(height: 28)
    }

    private var projectPicker: some View {
        let choices = projects + [""]
        return VStack(spacing: 6) {
            HStack {
                ModaCheckbox(tr("全选", "Select all"), isOn: Binding(
                    get: { mode.selectedProjects == nil },
                    set: { mode.selectedProjects = $0 ? nil : [] }
                ), isIndeterminate: mode.selectedProjects?.isEmpty == false)
                Spacer()
                Button(tr("反选", "Invert")) { mode.invert(available: available) }
                    .buttonStyle(.plain).foregroundStyle(ModaTheme.accentText)
            }
            .frame(height: 26)
            Divider()
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(choices, id: \.self) { name in
                        projectRow(name)
                    }
                }
            }
            .frame(height: CGFloat(min(choices.count, 8)) * 28)
        }
        .padding(12).frame(width: 224)
        .background(ModaTheme.card).foregroundStyle(ModaTheme.ink)
    }

    private func projectRow(_ name: String) -> some View {
        let label = StripViewMode.projectTitle(name)
        return HStack {
            ModaCheckbox(isOn: Binding(
                get: { mode.includes(name) },
                set: { selected in
                    var names = mode.selectedProjects ?? available
                    if selected { names.insert(name) } else { names.remove(name) }
                    mode.setProjects(names, available: available)
                }
            )) {
                Text(label).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            Button(tr("只看", "Only")) {
                mode.selectedProjects = [name]
                showingProjects = false
            }
            .buttonStyle(.plain).foregroundStyle(ModaTheme.accentText).font(ModaTypography.caption)
            .accessibilityLabel(tr("只看「\(label)」", "Only \(label)"))
            .opacity(hovered == name ? 1 : 0)
        }
        .frame(height: 28).contentShape(Rectangle())
        .onHover { inside in
            if inside { hovered = name }
            else if hovered == name { hovered = nil }
        }
    }
}
