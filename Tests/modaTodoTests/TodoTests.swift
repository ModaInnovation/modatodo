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

    @Test func todayAndStripShareAllOpenTasks() throws {
        try withFile { file, board in
            let workspace = Workspace()
            #expect(workspace.target == .today)
            for lane in Lane.allCases {
                workspace.select(lane)
                #expect(workspace.target == (lane == .done ? .inbox : lane))
            }
            workspace.select(.inbox, project: "工作")
            workspace.draft = "主窗口草稿"
            workspace.stripDraft = "甲\n乙\n丙\n丁\n戊\n己\n庚\n明天再看"
            let entries = board.stripEntries(workspace.stripDraft)
            try #require(board.add(entries, first: false))
            let due = Todo(title: "跟进", lane: .waiting, date: today.addingDays(-1))
            board.add([due, Todo(title: "收集箱"), Todo(title: "完成", lane: .today, completed: true)], first: false)
            #expect(board.rows(.today) == Array(entries.prefix(7)) + [due])
            #expect(board.rows(.today).allSatisfy { $0.project.isEmpty })
            #expect(board.rows(.upcoming).map(\.title) == ["再看"])
            #expect(workspace.draft == "主窗口草稿")
            #expect(TodayStrip.height(for: 4) > TodayStrip.height(for: 1))
            #expect(TodayStrip.height(for: 8) == TodayStrip.height(for: 7))
            board.toggle(entries[4])
            #expect(!board.rows(.today).contains(entries[4]))
            board.undo()
            #expect(try Board(file: file, now: today).rows(.today) == board.rows(.today))
            board.refresh(today.addingDays(1))
            #expect(board.rows(.today).count == 9)
        }
    }

    @Test func stripChecksStayVisibleUntilManualArchive() throws {
        try withFile { file, board in
            let tasks = board.stripEntries("报销 #差旅\n核对行程\n订车")
            try #require(board.add(tasks, first: false))
            try #require(board.togglePending(tasks[0]))
            #expect(board.todayList.map(\.id) == [tasks[1].id, tasks[2].id, tasks[0].id])
            #expect(board.rows(.today).count == 2 && board.rows(.done).isEmpty)
            #expect(board.current == tasks[1])
            #expect(!board.togglePending(tasks[0]))
            let pending = try #require(board.todayList.last)
            #expect(pending.isPendingArchive && pending.project == "差旅")
            try #require(board.togglePending(pending))
            #expect(board.todayList == tasks)
            for task in tasks { try #require(board.togglePending(task)) }
            #expect(board.current == nil && board.rows(.today).isEmpty)
            let reopened = try Board(file: file, now: today.addingDays(1))
            #expect(reopened.todayList.count == 3 && reopened.todayList.allSatisfy(\.isPendingArchive))
            #expect(reopened.rows(.done).isEmpty)
            try #require(reopened.add(reopened.stripEntries("先处理"), first: true))
            #expect(reopened.todayList.count == 4 && reopened.current?.interrupted == nil)
            reopened.toggle(pending)
            #expect(!reopened.todayList.contains { $0.id == pending.id })
            #expect(reopened.rows(.done).map(\.id) == [pending.id])
            #expect(try Board(file: file).rows(.done).first?.isPendingArchive == false)
            reopened.undo()
            #expect(reopened.todayList.contains(pending))
            #expect(reopened.rows(.done).isEmpty)
        }
    }

    @Test func stripGroupsAndFiltersLeavePriorityAndPendingStateIntact() throws {
        try withFile { _, board in
            let entries = board.stripEntries("整理资料 #B\n下午三点出发 #A\n九点开会 #B\n买菜\n待确认 #A\n明天取件 #A")
            let late = Todo(title: "回电", project: "B", lane: .waiting, date: today.addingDays(-1))
            board.add(entries + [late], first: false)
            try #require(board.togglePending(entries[4]))
            let saved = board.items
            let grouped = board.stripList(.init(layout: .byProject))
            #expect(grouped.count == 6 && grouped.remaining == 5)
            #expect(grouped.sections.map { $0.tasks.map(\.title) } ==
                    [["出发"], ["整理资料", "开会", "回电"], ["买菜"], ["待确认"]])
            let timed = board.stripList(.init(layout: .byTime))
            #expect(timed.sections.map { $0.tasks.map(\.title) } ==
                    [["回电"], ["开会", "出发"], ["整理资料", "买菜"], ["待确认"]])
            let selected = board.stripList(.init(selectedProjects: ["A"]))
            #expect(selected.sections.flatMap(\.tasks).map(\.title) == ["出发", "待确认"])
            #expect(selected.remaining == 1)
            let unassigned = board.stripList(.init(selectedProjects: [""]))
            #expect(unassigned.sections.flatMap(\.tasks).map(\.title) == ["买菜"])
            var mode = StripViewMode(layout: .byProject, selectedProjects: ["A", "B"])
            let choices: Set<String> = ["A", "B", ""]
            #expect(board.stripList(mode).count == 5)
            mode.selectLayout(.byTime)
            #expect(board.stripList(mode).count == 5)
            mode.invert(available: choices)
            #expect(mode.selectedProjects == [""])
            #expect(board.stripList(mode).count == 1)
            mode.invert(available: choices)
            #expect(mode.selectedProjects == ["A", "B"])
            mode.selectLayout(.all)
            #expect(mode == .all)
            mode.invert(available: choices)
            #expect(board.stripList(mode).count == 0)
            mode.invert(available: choices)
            #expect(mode == .all)
            #expect(board.stripList(.all).sections.flatMap(\.tasks) == board.todayList)
            #expect(board.current == entries.first && board.items == saved)
        }
    }

    @Test func stripModePersistsAndProjectCaptureFollowsSelection() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let state = Workspace(defaults: defaults)
        #expect(state.stripMode == .all)
        state.stripMode = .init(selectedProjects: ["差旅"])
        let mode = Workspace(defaults: defaults).stripMode
        #expect(mode.singleProject == "差旅")
        try withFile { _, board in
            #expect(board.createProject("差旅") == "差旅")
            #expect(board.stripList(mode).count == 0)
            let rows = board.stripEntries("报销\n买票 #个人\n明天核对", mode: mode)
            #expect(rows.map(\.project) == ["差旅", "个人", "差旅"])
            #expect(board.removeEmptyProject("差旅"))
            #expect(mode.validated(projects: board.projects) == .all)
            #expect(board.stripEntries("重新录入", mode: mode).first?.project == "")
        }
    }

    @Test func projectsSurviveEmptyListsAndRecognizeExistingTags() throws {
        try withFile { file, board in
            let legacy = Todo(title: "报销", project: "出差")
            board.add([legacy], first: false)
            let data = try Data(contentsOf: file)
            #expect(board.createProject(" #  ") == nil)
            #expect(board.createProject(" ＃Team ") == "Team")
            #expect(board.createProject("team") == "Team")
            #expect(try Data(contentsOf: file) == data)
            let opened = try Board(file: file, now: today)
            #expect(Set(opened.projects) == ["Team", "出差"])
            let task = try #require(opened.stripEntries("提交日报 #team").first)
            #expect(task.project == "Team")
            opened.add([task], first: false)
            #expect(!opened.removeEmptyProject("Team"))
            var changed = task
            changed.project = "出差"
            #expect(opened.edit(task, to: changed))
            #expect(try Board(file: file).projects.contains("Team"))
            #expect(opened.removeEmptyProject("Team"))
            #expect(try Board(file: file).projects == ["出差"])
            #expect(opened.items == [legacy, changed])
            #expect(opened.createProject("出差") == "出差")
            opened.delete(legacy)
            opened.delete(changed)
            #expect(try Board(file: file).projects == ["出差"])
        }
    }

    @Test func projectWriteFailureKeepsSelectionAndTasksAvailable() throws {
        try withFile { file, board in
            let task = Todo(title: "校对", project: "编辑")
            board.add([task], first: false)
            let projects = file.deletingLastPathComponent().appending(path: "projects.json")
            try Data("broken".utf8).write(to: projects)
            let opened = try Board(file: file)
            #expect(opened.createProject("工作") == nil)
            #expect(opened.error != nil)
            #expect(opened.projects == ["编辑"])
            #expect(opened.items == [task])
            #expect(try Data(contentsOf: projects) == Data("broken".utf8))
        }
    }

    @Test func menuTitleModesAndPendingDrafts() {
        let tasks = [Todo(title: "报销")]
        #expect(MenuDisplay.icon.title(for: tasks).isEmpty)
        #expect(MenuDisplay.task.title(for: []).isEmpty)
        #expect(MenuDisplay.task.title(for: tasks) == " 报销")
        #expect(MenuDisplay.count.title(for: tasks) == " 1")
        let workspace = Workspace()
        workspace.stripDraft = "记一笔"
        #expect(workspace.updateBlocker != nil)
        workspace.stripDraft = ""
        workspace.creatingProject = true
        #expect(workspace.updateBlocker != nil)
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
