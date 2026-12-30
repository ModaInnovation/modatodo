import ModaAppCore
import ModaDesign
import SwiftUI

struct Editor: View {
    let board: Board
    let original: Todo
    @State var item: Todo
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(tr("编辑待办", "Edit task")).font(.title3.bold())
            TextField(tr("待办内容", "Task"), text: $item.title, axis: .vertical).lineLimit(1...4)
            Form {
                TextField(tr("项目", "Project"), text: $item.project)
                Picker(tr("去向", "List"), selection: Binding(
                    get: { item.lane == .today ? .upcoming : item.lane },
                    set: { item.move(to: $0, on: board.today) }
                )) {
                    ForEach([Lane.inbox, .upcoming, .waiting, .later], id: \.self) { lane in
                        Text(lane == .upcoming ? tr("按日期安排", "Scheduled") : lane.label).tag(lane)
                    }
                }.pickerStyle(.segmented)
                if item.date != nil {
                    let date = Binding(get: { item.date ?? board.today }, set: { item.date = $0 })
                    DatePicker(item.lane == .waiting ? tr("跟进日期", "Follow-up date") : tr("计划日期", "Date"),
                               selection: date, displayedComponents: .date)
                    Toggle(tr("指定时间", "Set time"), isOn: $item.timed)
                    if item.timed {
                        DatePicker(tr("时间", "Time"), selection: date, displayedComponents: .hourAndMinute)
                    }
                }
            }
            if let error = board.error { Text(error).foregroundStyle(ModaTheme.danger) }
            HStack {
                Spacer()
                Button(tr("取消", "Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(tr("保存", "Save")) {
                    item.title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
                    item.project = item.project.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !item.timed, let date = item.date { item.date = Calendar.current.startOfDay(for: date) }
                    if board.edit(original, to: item) { dismiss() }
                }.keyboardShortcut(.defaultAction)
                    .disabled(item.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.textFieldStyle(.roundedBorder).padding(22).frame(width: 410)
    }
}
