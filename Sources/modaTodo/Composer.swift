import ModaAppCore
import ModaDesign
import SwiftUI

struct Composer: View {
    let app: Controller
    let compact: Bool
    private var state: Workspace { app.workspace }
    private var board: Board { app.board }

    private var entries: [Todo] {
        Capture(today: board.today, target: state.target, project: state.query.isEmpty ? state.project : "",
                literal: state.literal).parse(state.draft)
    }

    private func canStart(_ rows: [Todo]) -> Bool {
        rows.count == 1 && rows[0].section(on: board.today) != .upcoming
    }

    private func submit(first: Bool) {
        let rows = entries
        let promote = first && canStart(rows)
        guard let item = rows.first, board.add(rows, first: promote) else { return }
        let sections = rows.map { $0.section(on: board.today) }
        let destination = sections.contains(.inbox) ? .inbox : item.section(on: board.today)
        state.draft = ""
        state.batch = false
        state.literal = false
        if promote || !state.query.isEmpty || state.project.isEmpty || !rows.allSatisfy({ $0.project == state.project }) {
            state.select(promote ? .today : destination)
        }
        state.expanded = !promote && rows.count == 1 && destination == .today
        if compact && ![.today, .inbox, .later].contains(state.lane) { app.showMain() }
        app.focusInput()
    }

    var body: some View {
        @Bindable var state = state
        let rows = entries
        let expanded = state.batch || state.draft.contains(where: \.isNewline)
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 7) {
                Image(systemName: "plus").foregroundStyle(ModaTheme.accentText)
                CaptureField(app: app, compact: compact, text: $state.draft, submit: submit)
                    .frame(height: expanded ? 94 : 23)
                    .overlay(alignment: .leading) {
                        if state.draft.isEmpty {
                            Text(compact ? tr("随手记一件事…", "Add a task…") :
                                    tr("随手记，或粘贴多行待办…", "Add a task or paste a list…"))
                                .foregroundStyle(.tertiary).allowsHitTesting(false)
                        }
                    }
                Picker(tr("默认去向", "Default list"), selection: $state.target) {
                    ForEach([Lane.inbox, .today, .upcoming, .later], id: \.self) { lane in
                        Text(lane.destination).tag(lane)
                    }
                }
                .labelsHidden().pickerStyle(.menu).buttonStyle(.borderless).fixedSize()
                if canStart(rows) {
                    Button(tr("先做", "Do first")) { submit(first: true) }
                        .foregroundStyle(ModaTheme.accentText).help(tr("先做这件（⌘ ↩）", "Do first (⌘ ↩)"))
                }
                Button(action: { submit(first: false) }) {
                    if rows.count > 1 {
                        Text(tr("添加 \(rows.count) 件", "Add \(rows.count)"))
                    } else {
                        Label(tr("添加待办", "Add task"), systemImage: "return").labelStyle(.iconOnly)
                    }
                }
                .buttonStyle(.borderedProminent).disabled(rows.isEmpty)
            }
            if let row = rows.first, expanded || row.title != state.draft || state.literal || !row.project.isEmpty {
                HStack {
                    Text(rows.count > 1 ? summary(rows) : preview(row))
                        .foregroundStyle(ModaTheme.accentText).lineLimit(1)
                    Spacer()
                    Button(state.literal ? tr("自动识别", "Parse text") : tr("保留原文", "Keep original")) {
                        state.literal.toggle()
                        app.focusInput()
                    }.buttonStyle(.plain)
                }.font(.caption).padding(.leading, 22)
            } else if expanded {
                Text(tr("每行一件，⇧ ↩ 换行", "One task per line. ⇧ ↩ for a new line."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(9)
        .background(ModaTheme.card, in: RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).stroke(ModaTheme.line))
        .onChange(of: state.draft) { if state.draft.isEmpty { state.literal = false } }
    }

    private func preview(_ item: Todo) -> String {
        let lane = item.section(on: board.today)
        let parts = [lane == .upcoming ? "" : lane.label, item.details(on: board.today)]
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func summary(_ rows: [Todo]) -> String {
        let counts = Dictionary(grouping: rows) { $0.section(on: board.today) }
        return Lane.allCases.compactMap { lane in counts[lane].map { "\(lane.label) \($0.count)" } }
            .joined(separator: " · ")
    }
}

struct CaptureField: NSViewRepresentable {
    let app: Controller
    let compact: Bool
    @Binding var text: String
    let submit: (Bool) -> Void

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        let field = InputView()
        field.isRichText = false
        field.drawsBackground = false
        field.font = .systemFont(ofSize: 14)
        field.textColor = .labelColor
        field.textContainerInset = NSSize(width: 0, height: 2)
        field.textContainer?.lineFragmentPadding = 0
        field.textContainer?.widthTracksTextView = true
        field.autoresizingMask = .width
        field.isVerticallyResizable = true
        field.changed = { text = $0 }
        field.submit = submit
        scroll.documentView = field
        if compact { app.compactInput = field } else { app.mainInput = field }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let field = scroll.documentView as? InputView else { return }
        field.setAccessibilityLabel(tr("添加待办", "Add task"))
        field.syncDraft(text)
    }

    final class InputView: NSTextView, NSTextViewDelegate {
        private let draftUndo = UndoManager()
        var changed: ((String) -> Void)?
        var submit: ((Bool) -> Void)?

        convenience init() {
            self.init(frame: .zero)
            allowsUndo = true
            delegate = self
        }

        func undoManager(for view: NSTextView) -> UndoManager? { draftUndo }

        func syncDraft(_ text: String) {
            guard !hasMarkedText(), string != text else { return }
            // 提交成功或从另一入口同步时，清理本输入框的旧编辑记录。
            breakUndoCoalescing()
            string = text
            setSelectedRange(NSRange(location: text.utf16.count, length: 0))
            draftUndo.removeAllActions()
        }

        override func didChangeText() {
            super.didChangeText()
            changed?(string)
        }

        override func keyDown(with event: NSEvent) {
            // 有预编辑文本时由输入法消费回车，等下一次回车才提交。
            if [36, 76].contains(event.keyCode), !hasMarkedText(), !event.modifierFlags.contains(.shift) {
                submit?(event.modifierFlags.contains(.command))
            } else {
                super.keyDown(with: event)
            }
        }

        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            guard event.modifierFlags.contains(.command), !hasMarkedText() else {
                return super.performKeyEquivalent(with: event)
            }
            switch event.keyCode {
            case 36, 76: submit?(true)
            case 9: paste(nil)
            case 8: copy(nil)
            case 7: cut(nil)
            case 0: selectAll(nil)
            default: return super.performKeyEquivalent(with: event)
            }
            return true
        }
    }
}
