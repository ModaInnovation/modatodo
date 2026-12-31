import Foundation

struct Capture {
    let today: Date
    var target: Lane = .inbox
    var project = ""
    var literal = false
    var projects: [String] = []

    func parse(_ text: String) -> [Todo] {
        let lines = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return lines.map { line in
            var item = Todo(title: line, project: project)
            item.move(to: target, on: today)
            guard !literal else { return item }
            if lines.count > 1 {
                let clean = line.replacing(#/^(?:[-*•]\s+(?:\[ \]\s*)?|\d+[.、)]\s+)/#, with: "")
                if !clean.isEmpty { item.title = clean }
            }
            if let tag = item.title.firstMatch(of: #/(?:^|\s)[#＃]([^\s#＃]{1,60})(?=\s|$)/#) {
                let title = item.title.replacingCharacters(in: tag.range, with: " ").trimmingCharacters(in: .whitespaces)
                if !title.isEmpty {
                    item.title = title
                    let name = String(tag.1)
                    item.project = projects.first { $0.caseInsensitiveCompare(name) == .orderedSame } ?? name
                }
            }
            if let plan = schedule(item.title) {
                item.title = plan.title
                item.lane = target == .waiting ? .waiting : .upcoming
                item.date = plan.date
                item.timed = plan.timed
            }
            return item
        }
    }

    private func dayOffset(_ day: Substring) -> Int? {
        switch day {
        case "今日", "今天", "今晚": return 0
        case "明天", "明早": return 1
        case "后天": return 2
        default:
            let weekday = (Calendar.current.component(.weekday, from: today) + 5) % 7
            let index = Array("一二三四五六日").firstIndex(of: day.last!) ?? 6
            let delta = index - weekday
            if day.hasPrefix("下") { return delta + 7 }
            if delta < 0 && (day.hasPrefix("本") || day.hasPrefix("这")) { return nil }
            return (delta + 7) % 7
        }
    }

    private func schedule(_ text: String) -> (title: String, date: Date, timed: Bool)? {
        var tail = text[...]
        let day = tail.prefixMatch(of: #/^(今日|今天|明天|后天|今晚|明早|[下本这]?(?:周|星期)[一二三四五六日天])\s*/#)
        var date = today
        if let day {
            guard let offset = dayOffset(day.1) else { return nil }
            date = today.addingDays(offset)
            tail = tail[day.range.upperBound...]
        }
        let clock = #/^(上午|早上|早晨|中午|下午|傍晚|晚上)?\s*(\d{1,2}|[零一二三四五六七八九十两]{1,3})(?:[:：](\d{2})|[点时](半|一刻|三刻|钟|(?:\d{1,2}|[零一二三四五六七八九十两]{1,3})分?)?)(?![分秒钟\d零一二三四五六七八九十])/#
        let time = tail.prefixMatch(of: clock)
        if let time {
            if day == nil && time.1 == nil,
               tail.starts(with: #/^[一二三四五六七八九十两\d]+点(?:建议|意见|要求|注意事项|问题|想法)/#) {
                return nil
            }
            let implied: [Substring: Substring] = ["今晚": "晚上", "明早": "早上"]
            let part = time.1 ?? implied[day?.1 ?? ""] ?? ""
            let minuteText = time.3 ?? time.4 ?? "0"
            let minutes: [Substring: Int] = ["半": 30, "一刻": 15, "三刻": 45, "钟": 0]
            guard var hour = number(time.2), hour < 24, part.isEmpty || (1...12).contains(hour),
                  let minute = minutes[minuteText] ?? number(minuteText), minute < 60 else { return nil }
            if ["下午", "傍晚", "晚上"].contains(part) && hour < 12 { hour += 12 }
            if part == "中午" && hour < 6 { hour += 12 }
            if ["早上", "早晨", "上午"].contains(part) && hour == 12 { hour = 0 }
            guard let stamp = Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: date),
                  Calendar.current.isDate(stamp, inSameDayAs: date) else { return nil }
            date = stamp
            tail = tail[time.range.upperBound...]
        } else if day == nil || day?.1 == "今晚" || day?.1 == "明早" {
            return nil
        }
        let title = tail.replacing(#/^[，,：:\s]+/#, with: "")
        return title.isEmpty ? nil : (String(title), date, time != nil)
    }

    private func number(_ input: Substring) -> Int? {
        let value = input.last == "分" ? input.dropLast() : input
        if let n = Int(value) { return n }
        let digits = Array("零一二三四五六七八九")
        let text = value.replacing("两", with: "二")
        if text.count == 1, let index = digits.firstIndex(of: text.first!) { return index }
        if text.wholeMatch(of: #/零[一二三四五六七八九]/#) != nil { return digits.firstIndex(of: text.last!) }
        guard let tens = text.wholeMatch(of: #/([一二三四五])?十([一二三四五六七八九])?/#) else { return nil }
        let high = tens.1?.first.flatMap { digits.firstIndex(of: $0) } ?? 1
        let low = tens.2?.first.flatMap { digits.firstIndex(of: $0) } ?? 0
        return 10 * high + low
    }
}
