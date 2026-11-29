import Foundation
import TDLibKit

/// stringAndActivityForUserPresence из PresenceStrings.swift с русскими строками Telegram:
/// «в сети», «был(а) только что», «был(а) 5 минут назад», «был(а) 2 часа назад», «был(а) вчера в 21:10»,
/// «был(а) 12.11.26», «был(а) недавно», «был(а) на этой неделе», «был(а) в этом месяце», «был(а) давно».
enum UserStatusText {
    static func text(_ status: UserStatus?, now: Foundation.Date = Foundation.Date()) -> String? {
        presence(status, now: now)?.0
    }

    /// Текст и «активность» (в сети — подсвечивается акцентом).
    static func presence(_ status: UserStatus?, now: Foundation.Date = Foundation.Date()) -> (String, Bool)? {
        guard let status else { return nil }
        switch status {
        case .userStatusOnline: return ("в сети", true)
        case .userStatusRecently: return ("был(а) недавно", false)
        case .userStatusLastWeek: return ("был(а) на этой неделе", false)
        case .userStatusLastMonth: return ("был(а) в этом месяце", false)
        case .userStatusEmpty: return ("был(а) давно", false)
        case .userStatusOffline(let s):
            let seen = Foundation.Date(timeIntervalSince1970: TimeInterval(s.wasOnline))
            let difference = Int(now.timeIntervalSince(seen))
            if difference < 60 { return ("был(а) только что", false) }
            if difference < 3600 {
                let m = difference / 60
                return ("был(а) \(m) \(Plural.form(m, "минуту", "минуты", "минут")) назад", false)
            }
            let cal = Calendar.current
            if cal.component(.year, from: seen) != cal.component(.year, from: now) { return ("был(а) \(dateText(seen))", false) }
            if cal.isDate(seen, inSameDayAs: now) {
                let h = difference / 3600
                return ("был(а) \(h) \(Plural.form(h, "час", "часа", "часов")) назад", false)
            }
            if let yesterday = cal.date(byAdding: .day, value: -1, to: now), cal.isDate(seen, inSameDayAs: yesterday) {
                let f = DateFormatter()
                f.dateFormat = "HH:mm"
                return ("был(а) вчера в \(f.string(from: seen))", false)
            }
            return ("был(а) \(dateText(seen))", false)
        }
    }

    private static func dateText(_ d: Foundation.Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "dd.MM.yy"
        return f.string(from: d)
    }
}
