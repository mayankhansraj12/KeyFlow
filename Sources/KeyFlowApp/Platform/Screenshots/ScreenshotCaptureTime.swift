import Foundation

/// Reads the capture time macOS writes into a screenshot's file name, such as
/// "Screenshot 2026-11-03 at 10.15.30.png", "Screenshot 2026-11-03 at 1.15.30 PM (2).png"
/// or "Bildschirmfoto 2026-11-03 um 10.15.30.png".
///
/// The time is the moment of capture, not when the file was written: a file
/// held back by the floating thumbnail is written later but keeps its capture
/// time, so the name identifies which request produced it.
enum ScreenshotCaptureTime {
    /// Every moment the name can denote, in local time (`timeZone`). A 12-hour
    /// name whose day-period marker is localized is ambiguous, so both
    /// readings are returned; they are twelve hours apart. Empty when the name
    /// carries no timestamp (for example after `include-date` was turned off).
    static func candidates(in fileName: String, timeZone: TimeZone = .current) -> [Date] {
        let pattern = #/(\d{4})-(\d{2})-(\d{2})\D{1,24}?(\d{1,2})[.:](\d{2})[.:](\d{2})/#
        guard let match = fileName.firstMatch(of: pattern),
            let year = Int(match.1), let month = Int(match.2), let day = Int(match.3),
            let hour = Int(match.4), let minute = Int(match.5), let second = Int(match.6),
            hour < 24, minute < 60, second < 61
        else { return [] }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let hours: [Int] =
            switch hour {
            case 0: [0]
            case 1..<12: [hour, hour + 12]
            case 12: [12, 0]
            default: [hour]
            }
        return hours.compactMap { candidateHour in
            let components = DateComponents(
                year: year,
                month: month,
                day: day,
                hour: candidateHour,
                minute: minute,
                second: second
            )
            guard let date = calendar.date(from: components),
                calendar.component(.day, from: date) == day
            else { return nil }
            return date
        }
    }
}
