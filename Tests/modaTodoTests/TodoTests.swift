import AppKit
import Testing
@testable import modaTodo

@MainActor
struct TodoTests {
    let calendar = Calendar.current
    let today = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 30))!

    @Test func batch() {
        let capture = Capture(today: today)
        let tasks = capture.parse("- [ ] 明天下午三点回电话 #客户\r\n\n2. 今日核对清单\n• 后天 09：15 出发\n买牛奶")
        #expect(tasks.map(\.title) == ["回电话", "核对清单", "出发", "买牛奶"])
        #expect(tasks.map(\.project) == ["客户", "", "", ""])
        #expect(tasks.map { $0.section(on: today) } == [.upcoming, .today, .upcoming, .inbox])
        #expect(tasks.map(\.timed) == [true, false, true, false])
        #expect(tasks[0].date == today.addingDays(1).addingTimeInterval(15 * 3600))
        #expect(tasks[0].details(on: today).contains("15:00"))
        #expect(tasks[2].details(on: today).contains("09:15"))
        #expect(tasks[2].date == today.addingDays(2).addingTimeInterval(9 * 3600 + 15 * 60))
    }

    @Test func datesAndLiteralText() {
        let capture = Capture(today: today, project: "工作")
        let tasks = capture.parse("下周一上午九点半开会\n今晚七点一刻散步\n14:30 评审\n周五十点零五分讨论 ＃产品")
        #expect(tasks.map(\.title) == ["开会", "散步", "评审", "讨论"])
        #expect(tasks.map(\.project) == ["工作", "工作", "工作", "产品"])
        #expect(tasks[0].date == calendar.date(from: DateComponents(year: 2027, month: 1, day: 4, hour: 9, minute: 30)))
        #expect(tasks[1].date == today.addingTimeInterval(19 * 3600 + 15 * 60))
        #expect(tasks[2].date == today.addingTimeInterval(14 * 3600 + 30 * 60))
        #expect(tasks[3].date == today.addingDays(2).addingTimeInterval(10 * 3600 + 5 * 60))
        for text in ["明天", "三点建议", "本周一开会", "明天25:00 开会", "09:72 开会", "#独立"] {
            #expect(capture.parse(text).first?.title == text)
        }
        let literal = Capture(today: today, target: .later, literal: true)
        #expect(literal.parse("明天三点开会 #工作").first?.title == "明天三点开会 #工作")
    }

    private func withFile(_ test: (URL, Board) throws -> Void) throws {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "tasks.json")
        try test(file, Board(file: file, now: today))
    }

    @Test func undoAfterClearingDraft() throws {
        _ = NSApplication.shared
        try withFile { file, board in
            let field = CaptureField.InputView()
            let window = NSWindow()
            window.contentView = field
            window.makeFirstResponder(field)
            #expect(field.undoManager !== window.undoManager)
            let saved = Capture(today: today).parse("甲\n乙\n丙")
            try #require(board.add(saved, first: false))
            field.syncDraft("新草稿")
            field.selectAll(nil)
            field.deleteBackward(nil)
            #expect(field.string.isEmpty)
            #expect(!Controller.undoListIfNeeded(board, editing: field))
            #expect(field.tryToPerform(NSSelectorFromString("undo:"), with: nil))
            #expect(field.string == "新草稿")
            #expect(board.items == saved)
            #expect(try Board(file: file).items == saved)
        }
    }

    @Test func undoImmediatelyAfterSubmit() throws {
        _ = NSApplication.shared
        try withFile { file, board in
            let field = CaptureField.InputView()
            field.insertText("新待办", replacementRange: NSRange(location: 0, length: 0))
            #expect(field.undoManager?.canUndo == true)
            let existing = [Todo(title: "已保存")]
            board.add(existing, first: false)
            try #require(board.add([Todo(title: field.string)], first: false))
            field.syncDraft("")
            #expect(field.undoManager?.canUndo == false)
            #expect(Controller.undoListIfNeeded(board, editing: field))
            #expect(board.items == existing)
            #expect(try Board(file: file).items == existing)
        }
    }

    @Test func interruptionsAndRestart() throws {
        try withFile { file, board in
            let capture = Capture(today: today)
            #expect(board.items.isEmpty)
            board.add(capture.parse("明天跟进\n今天写稿\n今天校对"), first: false)
            board.add(capture.parse("买菜"), first: false)
            #expect(board.current?.title == "写稿")
            board.add(capture.parse("来电"), first: true)
            board.add(capture.parse("开门"), first: true)
            let reopened = try Board(file: file, now: today.addingDays(1))
            #expect(reopened.current?.title == "开门")
            reopened.toggle(try #require(reopened.current))
            #expect(reopened.current?.title == "来电")
            reopened.toggle(try #require(reopened.current))
            #expect(reopened.current?.title == "写稿")
            reopened.undo()
            #expect(reopened.current?.title == "来电")
            #expect(try Board(file: file).items == reopened.items)
        }
    }

    @Test func followUpAndUndo() throws {
        try withFile { _, board in
            let row = Todo(title: "等报价")
            board.add([row], first: false)
            board.move(row, to: .waiting)
            #expect(board.current == nil)
            board.refresh(today.addingDays(1))
            let due = try #require(board.current)
            #expect(board.rows(.waiting) == [due])
            #expect(due.isUrgent(on: board.today))
            board.toggle(due)
            #expect(board.rows(.waiting).isEmpty)
            board.toggle(try #require(board.rows(.done).first))
            #expect(board.current == due)
            board.delete(due)
            #expect(board.items.isEmpty)
            board.undo()
            #expect(board.current == due)
        }
    }

    @Test func rapidChangesAndFailedSave() throws {
        try withFile { file, board in
            for i in 1...30 { board.add([Todo(title: "\(i)")], first: false) }
            let original = try #require(board.items.first)
            var edit = original
            edit.project = "清单"
            #expect(board.edit(original, to: edit))
            #expect(try Board(file: file).items == board.items)
            try FileManager.default.removeItem(at: file.deletingLastPathComponent())
            #expect(!board.add([Todo(title: "写入失败")], first: false))
            #expect(board.error != nil)
            #expect(board.items.count == 30)
        }
    }
}
