import Foundation

public enum TurnClockFormatter {
    public static func dateString(from date: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    public static func timeString(from date: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: date)
    }

    /// Formats a human-readable city + timezone code, e.g. `Sydney (AEDT, UTC+11)`.
    public static func cityTimezoneCode(for date: Date, timeZone: TimeZone = .current) -> String {
        let city = timeZone.identifier
            .split(separator: "/")
            .last
            .map { String($0).replacingOccurrences(of: "_", with: " ") } ?? timeZone.identifier

        let abbr = timeZone.abbreviation(for: date) ?? "UTC"
        let offsetSeconds = timeZone.secondsFromGMT(for: date)
        let sign = offsetSeconds >= 0 ? "+" : "-"
        let absSeconds = abs(offsetSeconds)
        let hours = absSeconds / 3600
        let minutes = (absSeconds % 3600) / 60
        let utcOffset = minutes == 0
            ? "UTC\(sign)\(hours)"
            : String(format: "UTC%@%d:%02d", sign, hours, minutes)

        if abbr.uppercased().hasPrefix("GMT") || abbr.uppercased().hasPrefix("UTC") {
            return "\(city) (\(utcOffset))"
        }
        return "\(city) (\(abbr), \(utcOffset))"
    }

    public static func formattedDuration(_ seconds: TimeInterval) -> String {
        let clamped = max(0, seconds)
        let mins = Int(clamped) / 60
        let secs = clamped - Double(mins * 60)
        return String(format: "%02d:%04.1f", mins, secs)
    }
}
