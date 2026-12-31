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

    private func day(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    @Test func recurrenceDateMathAndMonthEndClamping() {
        // Daily (interval 1 and custom interval 3)
        let base = day(2026, 12, 30, hour: 9, minute: 30)
        #expect(Recurrence.daily.nextDate(after: base, today: day(2026, 12, 30), timed: true, calendar: calendar)
                == day(2026, 12, 31, hour: 9, minute: 30))
        #expect(Recurrence(kind: .daily, interval: 3).nextDate(after: base, today: day(2026, 12, 30), timed: false, calendar: calendar)
                == day(2027, 1, 2))

        // Weekdays (Mon–Thu -> next day, Fri/Sat/Sun -> Monday)
        #expect(Recurrence.weekdays.nextDate(after: day(2026, 12, 28), today: day(2026, 12, 28), timed: false, calendar: calendar)
                == day(2026, 12, 29)) // Mon -> Tue
        #expect(Recurrence.weekdays.nextDate(after: day(2026, 12, 31), today: day(2026, 12, 31), timed: false, calendar: calendar)
                == day(2027, 1, 1)) // Thu -> Fri
        #expect(Recurrence.weekdays.nextDate(after: day(2027, 1, 1), today: day(2027, 1, 1), timed: false, calendar: calendar)
                == day(2027, 1, 4)) // Fri -> Mon
        #expect(Recurrence.weekdays.nextDate(after: day(2027, 1, 2), today: day(2027, 1, 2), timed: false, calendar: calendar)
                == day(2027, 1, 4)) // Sat -> Mon
        #expect(Recurrence.weekdays.nextDate(after: day(2027, 1, 3), today: day(2027, 1, 3), timed: false, calendar: calendar)
                == day(2027, 1, 4)) // Sun -> Mon

        // Weekly (interval 1 and interval 2)
        #expect(Recurrence.weekly.nextDate(after: day(2026, 12, 30, hour: 15, minute: 45), today: day(2026, 12, 30), timed: true, calendar: calendar)
                == day(2027, 1, 6, hour: 15, minute: 45))
        #expect(Recurrence(kind: .weekly, interval: 2).nextDate(after: day(2026, 12, 30), today: day(2026, 12, 30), timed: false, calendar: calendar)
                == day(2027, 1, 13))

        // Monthly month-end clamping without drift (non-leap year 2027)
        let rule31 = Recurrence.monthly(anchorDay: 31)
        let feb27 = rule31.nextDate(after: day(2027, 1, 31, hour: 10, minute: 0), today: day(2027, 1, 31), timed: true, calendar: calendar)
        #expect(feb27 == day(2027, 2, 28, hour: 10, minute: 0))
        let mar27 = rule31.nextDate(after: feb27, today: day(2027, 2, 28), timed: true, calendar: calendar)
        #expect(mar27 == day(2027, 3, 31, hour: 10, minute: 0))
        let apr27 = rule31.nextDate(after: mar27, today: day(2027, 3, 31), timed: true, calendar: calendar)
        #expect(apr27 == day(2027, 4, 30, hour: 10, minute: 0))
        let may27 = rule31.nextDate(after: apr27, today: day(2027, 4, 30), timed: true, calendar: calendar)
        #expect(may27 == day(2027, 5, 31, hour: 10, minute: 0))

        // Leap-year clamping (2028)
        let feb28Leap = rule31.nextDate(after: day(2028, 1, 31), today: day(2028, 1, 31), timed: false, calendar: calendar)
        #expect(feb28Leap == day(2028, 2, 29))
        let mar28Leap = rule31.nextDate(after: feb28Leap, today: day(2028, 2, 29), timed: false, calendar: calendar)
        #expect(mar28Leap == day(2028, 3, 31))

        let yearlyLeap = Recurrence(kind: .monthly, interval: 12, anchorDay: 29)
        let y29 = yearlyLeap.nextDate(after: day(2028, 2, 29), today: day(2028, 2, 29), timed: false, calendar: calendar)
        #expect(y29 == day(2029, 2, 28))
        let y30 = yearlyLeap.nextDate(after: y29, today: day(2029, 2, 28), timed: false, calendar: calendar)
        #expect(y30 == day(2030, 2, 28))
        let y31 = yearlyLeap.nextDate(after: y30, today: day(2030, 2, 28), timed: false, calendar: calendar)
        #expect(y31 == day(2031, 2, 28))
        let y32 = yearlyLeap.nextDate(after: y31, today: day(2031, 2, 28), timed: false, calendar: calendar)
        #expect(y32 == day(2032, 2, 29))

        // Early completion advances cleanly by 1 step from scheduled date
        #expect(Recurrence.daily.nextDate(after: day(2026, 12, 31), today: day(2026, 12, 30), timed: false, calendar: calendar)
                == day(2027, 1, 1))
        #expect(Recurrence.weekly.nextDate(after: day(2027, 1, 2), today: day(2026, 12, 30), timed: false, calendar: calendar)
                == day(2027, 1, 9))
    }

    @Test func recurrenceOverdueAvoidsCatchUpStorms() {
        // Daily 10 days overdue -> tomorrow
        #expect(Recurrence.daily.nextDate(after: day(2026, 12, 20), today: day(2026, 12, 30), timed: false, calendar: calendar)
                == day(2026, 12, 31))
        // Every 3 days overdue -> next cadence strictly after today (Dec 20 + 12 = Jan 1)
        #expect(Recurrence(kind: .daily, interval: 3).nextDate(after: day(2026, 12, 20), today: day(2026, 12, 30), timed: false, calendar: calendar)
                == day(2027, 1, 1))
        // Weekdays overdue completed on Saturday -> Monday
        #expect(Recurrence.weekdays.nextDate(after: day(2026, 12, 14), today: day(2027, 1, 2), timed: false, calendar: calendar)
                == day(2027, 1, 4))
        // Weekly Monday 3 weeks overdue completed Wed -> next Monday
        #expect(Recurrence.weekly.nextDate(after: day(2026, 12, 7), today: day(2026, 12, 30), timed: false, calendar: calendar)
                == day(2027, 1, 4))
        // Monthly Jan 31 completed overdue on Apr 15 -> Apr 30; completed on Apr 30 -> May 31
        #expect(Recurrence.monthly(anchorDay: 31).nextDate(after: day(2027, 1, 31), today: day(2027, 4, 15), timed: false, calendar: calendar)
                == day(2027, 4, 30))
        #expect(Recurrence.monthly(anchorDay: 31).nextDate(after: day(2027, 1, 31), today: day(2027, 4, 30), timed: false, calendar: calendar)
                == day(2027, 5, 31))
        // Extreme 10-year overdue -> single next date strictly after today
        let extreme = Recurrence.monthly(anchorDay: 31).nextDate(after: day(2016, 1, 31), today: day(2026, 12, 31), timed: false, calendar: calendar)
        #expect(extreme == day(2027, 1, 31))
        let extremeDaily = Recurrence.daily.nextDate(after: day(2016, 1, 1), today: day(2026, 12, 31), timed: false, calendar: calendar)
        #expect(extremeDaily == day(2027, 1, 1))
    }

    @Test func tasksJsonBackwardCompatibilityAndNormalization() throws {
        // Legacy tasks.json without recurrence or pendingArchive fields
        let legacyJSON = """
        [
          {
            "id": "11111111-1111-1111-1111-111111111111",
            "title": "旧任务",
            "project": "工作",
            "lane": "today",
            "date": null,
            "timed": false,
            "completed": false
          }
        ]
        """
        let legacy = try JSONDecoder().decode([Todo].self, from: Data(legacyJSON.utf8))
        #expect(legacy.count == 1)
        #expect(legacy[0].title == "旧任务")
        #expect(legacy[0].recurrence == nil)
        #expect(legacy[0].pendingArchive == nil)

        // Malformed recurrence values safely normalize on decode
        let malformedJSON = """
        [
          {
            "id": "22222222-2222-2222-2222-222222222222",
            "title": "异常规则",
            "project": "",
            "lane": "upcoming",
            "timed": false,
            "completed": false,
            "recurrence": { "kind": "monthly", "interval": 0, "anchorDay": 45 }
          },
          {
            "id": "33333333-3333-3333-3333-333333333333",
            "title": "工作日异常间隔",
            "project": "",
            "lane": "upcoming",
            "timed": false,
            "completed": false,
            "recurrence": { "kind": "weekdays", "interval": 5, "anchorDay": 15 }
          },
          {
            "id": "44444444-4444-4444-4444-444444444444",
            "title": "缺间隔",
            "project": "",
            "lane": "upcoming",
            "timed": false,
            "completed": false,
            "recurrence": { "kind": "weekly" }
          }
        ]
        """
        let malformed = try JSONDecoder().decode([Todo].self, from: Data(malformedJSON.utf8))
        #expect(malformed[0].recurrence == Recurrence(kind: .monthly, interval: 1, anchorDay: 31))
        #expect(malformed[1].recurrence == Recurrence(kind: .weekdays, interval: 1, anchorDay: nil))
        #expect(malformed[2].recurrence == Recurrence(kind: .weekly, interval: 1, anchorDay: nil))

        // Round-trip persistence through Board across all recurrence kinds
        try withFile { file, board in
            let tasks = [
                Todo(title: "日复盘", project: "习惯", lane: .upcoming, date: day(2026, 12, 30, hour: 21, minute: 0), timed: true, recurrence: .daily),
                Todo(title: "站会", project: "团队", lane: .upcoming, date: day(2026, 12, 30, hour: 9, minute: 30), timed: true, recurrence: .weekdays),
                Todo(title: "双周回顾", project: "团队", lane: .upcoming, date: day(2026, 12, 30), timed: false, recurrence: Recurrence(kind: .weekly, interval: 2)),
                Todo(title: "月结对账", project: "财务", lane: .upcoming, date: day(2027, 1, 31), timed: false, recurrence: .monthly(anchorDay: 31)),
                Todo(title: "普通任务", lane: .inbox),
            ]
            try #require(board.add(tasks, first: false))
            let reopened = try Board(file: file, now: today)
            #expect(reopened.items == tasks)
            let raw = String(decoding: try Data(contentsOf: file), as: UTF8.self)
            #expect(raw.contains("\"anchorDay\":31"))
        }
    }

    @Test func recurrenceCompletionAcrossStoreAndSurfaces() throws {
        try withFile { file, board in
            // Direct completion path (main window & menu bar panel)
            let standup = Todo(
                title: "站会",
                project: "研发",
                lane: .upcoming,
                date: day(2026, 12, 30, hour: 9, minute: 30),
                timed: true,
                recurrence: .daily
            )
            let waitingFollowUp = Todo(
                title: "周报确认",
                project: "管理",
                lane: .waiting,
                date: day(2026, 12, 30, hour: 17, minute: 0),
                timed: true,
                recurrence: .weekly
            )
            try #require(board.add([standup, waitingFollowUp], first: false))
            #expect(board.rows(.today).count == 2)

            board.toggle(standup)
            #expect(board.rows(.done).count == 1)
            let doneStandup = try #require(board.rows(.done).first)
            #expect(doneStandup.id == standup.id)
            #expect(doneStandup.completed)
            #expect(doneStandup.recurrence == nil)

            let spawnedStandup = try #require(board.items.first { $0.title == "站会" && !$0.completed })
            #expect(spawnedStandup.id != standup.id)
            #expect(spawnedStandup.project == "研发")
            #expect(spawnedStandup.lane == .upcoming)
            #expect(spawnedStandup.timed)
            #expect(spawnedStandup.date == day(2026, 12, 31, hour: 9, minute: 30))
            #expect(spawnedStandup.recurrence == .daily)

            // Undo completion atomically reverts both completed record and spawned next occurrence
            board.undo()
            #expect(board.rows(.done).isEmpty)
            #expect(board.items.filter { $0.title == "站会" }.count == 1)
            #expect(board.items.first { $0.id == standup.id }?.recurrence == .daily)

            // Re-completing and restoring historical entry must not fork duplicate recurrence
            board.toggle(standup)
            let completedAgain = try #require(board.rows(.done).first { $0.id == standup.id })
            board.toggle(completedAgain)
            #expect(board.items.filter { $0.title == "站会" && $0.recurrence != nil }.count == 1)
            board.undo()
            let restoredStandup = try #require(board.rows(.done).first { $0.id == standup.id })
            board.delete(restoredStandup)
            if let spawned = board.items.first(where: { $0.title == "站会" && !$0.completed }) {
                board.delete(spawned)
            }
            try #require(board.add([standup], first: false))

            // Complete waiting recurring task -> stays in waiting lane
            board.toggle(waitingFollowUp)
            let spawnedWaiting = try #require(board.rows(.waiting).first)
            #expect(spawnedWaiting.date == day(2027, 1, 6, hour: 17, minute: 0))
            #expect(spawnedWaiting.recurrence == .weekly)

            // Desktop floating strip path: togglePending does NOT spawn until archived via board.toggle
            try #require(board.togglePending(standup))
            #expect(board.items.filter { $0.title == "站会" }.count == 1)
            let pending = try #require(board.todayList.first { $0.id == standup.id })
            #expect(pending.isPendingArchive && pending.recurrence == .daily)
            board.toggle(pending)
            let stripSpawned = try #require(board.items.first { $0.title == "站会" && !$0.completed })
            #expect(stripSpawned.date == day(2026, 12, 31, hour: 9, minute: 30))
            #expect(stripSpawned.recurrence == .daily)

            // Advancing board day surfaces the new occurrence in today and stripList
            board.refresh(day(2026, 12, 31))
            #expect(board.todayList.map(\.id) == [stripSpawned.id])
            #expect(board.stripList(.all).remaining == 1)
            #expect(try Board(file: file, now: day(2026, 12, 31)).todayList.map(\.id) == [stripSpawned.id])

            // Set, edit (preserving anchorDay on title-only edit), and clear recurrence
            let monthlyTask = Todo(title: "账单", lane: .upcoming, date: day(2027, 1, 31))
            try #require(board.add([monthlyTask], first: false))
            #expect(board.setRecurrence(monthlyTask, to: .monthly()))
            let setMonthly = try #require(board.items.first { $0.id == monthlyTask.id })
            #expect(setMonthly.recurrence == .monthly(anchorDay: 31))
            var renamed = setMonthly
            renamed.title = "月度账单"
            #expect(board.edit(setMonthly, to: renamed))
            #expect(board.items.first { $0.id == monthlyTask.id }?.recurrence == .monthly(anchorDay: 31))
            let renamedItem = try #require(board.items.first { $0.id == monthlyTask.id })
            #expect(board.setRecurrence(renamedItem, to: nil))
            #expect(board.items.first { $0.id == monthlyTask.id }?.recurrence == nil)
        }
    }

    @Test func captureParsesChineseAndEnglishRecurrences() throws {
        let capture = Capture(today: today) // 2026-12-30 (Wednesday)
        let zh = capture.parse("每天下午三点复盘 #工作\n每个工作日 09:30 站会\n每周五 17:00 周报\n每月31日对账")
        #expect(zh.map(\.title) == ["复盘", "站会", "周报", "对账"])
        #expect(zh.map(\.project) == ["工作", "", "", ""])
        #expect(zh.map(\.recurrence) == [.daily, .weekdays, .weekly, .monthly(anchorDay: 31)])
        #expect(zh[0].date == day(2026, 12, 30, hour: 15, minute: 0))
        #expect(zh[1].date == day(2026, 12, 30, hour: 9, minute: 30))
        #expect(zh[2].date == day(2027, 1, 1, hour: 17, minute: 0))
        #expect(zh[3].date == day(2026, 12, 31))

        let en = capture.parse("every day 09:00 Standup\nevery weekday Check PRs\nevery week Review\nevery month Pay rent")
        #expect(en.map(\.title) == ["Standup", "Check PRs", "Review", "Pay rent"])
        #expect(en.map(\.recurrence) == [.daily, .weekdays, .weekly, .monthly(anchorDay: 30)])
        #expect(en[0].timed && en[0].date == day(2026, 12, 30, hour: 9, minute: 0))
        #expect(!en[1].timed && en[1].date == day(2026, 12, 30))

        // Ambiguous or bare inputs remain non-recurring literal tasks
        for text in ["每天", "工作日", "每月32号交费", "每天25:00 开会", "Weekly report", "Daily notes"] {
            let parsed = try #require(capture.parse(text).first)
            #expect(parsed.title == text)
            #expect(parsed.recurrence == nil)
        }

        // Literal mode keeps text intact while applying explicit UI recurrence
        let withRule = Capture(today: today, target: .inbox, literal: true, recurrence: .weekly)
        let explicit = try #require(withRule.parse("每天三点开会").first)
        #expect(explicit.title == "每天三点开会")
        #expect(explicit.date == today)
        #expect(explicit.recurrence == .weekly)
    }
}
