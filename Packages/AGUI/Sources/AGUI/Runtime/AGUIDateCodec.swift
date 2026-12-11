import Foundation

/// Parses and formats date values stored in `AGUIStateStore` for `datePicker` views.
public enum AGUIDateCodec {
    /// Parses an `AGUIValue` (ISO-8601 timestamp, `yyyy-MM-dd`, `HH:mm`, `HH:mm:ss`, or Unix seconds) into a `Date`.
    public static func parse(_ value: AGUIValue?, timeZone: TimeZone = .current) -> Date? {
        guard let value else { return nil }
        switch value {
        case .string(let raw):
            return parse(raw, timeZone: timeZone)
        case .double(let timestamp):
            return Date(timeIntervalSince1970: timestamp)
        case .int(let timestamp):
            return Date(timeIntervalSince1970: Double(timestamp))
        case .bool, .null, .array, .object:
            return nil
        }
    }

    /// Parses a date or time string into a `Date`.
    public static func parse(_ raw: String, timeZone: TimeZone = .current) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let fractionalISO = ISO8601DateFormatter()
        fractionalISO.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractionalISO.date(from: trimmed) {
            return date
        }

        let standardISO = ISO8601DateFormatter()
        standardISO.formatOptions = [.withInternetDateTime]
        if let date = standardISO.date(from: trimmed) {
            return date
        }

        let dateOnlyFormatter = makeFormatter(format: "yyyy-MM-dd", timeZone: timeZone)
        if let date = dateOnlyFormatter.date(from: trimmed) {
            return date
        }

        for timeFormat in ["HH:mm:ss", "HH:mm"] {
            let timeFormatter = makeFormatter(format: timeFormat, timeZone: timeZone)
            if let parsedTime = timeFormatter.date(from: trimmed) {
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = timeZone
                let timeParts = calendar.dateComponents([.hour, .minute, .second], from: parsedTime)
                var todayParts = calendar.dateComponents([.year, .month, .day], from: Date())
                todayParts.hour = timeParts.hour
                todayParts.minute = timeParts.minute
                todayParts.second = timeParts.second
                if let combined = calendar.date(from: todayParts) {
                    return combined
                }
                return parsedTime
            }
        }

        return nil
    }

    /// Formats a `Date` for state storage based on the active `datePicker` displayed components.
    public static func format(
        _ date: Date,
        components: [AGUIDatePickerComponent]? = nil,
        timeZone: TimeZone = .current
    ) -> String {
        let componentSet = Set(components ?? [])
        if componentSet == [.date] {
            return makeFormatter(format: "yyyy-MM-dd", timeZone: timeZone).string(from: date)
        }
        if componentSet == [.hourAndMinute] {
            return makeFormatter(format: "HH:mm", timeZone: timeZone).string(from: date)
        }

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        iso.timeZone = TimeZone(secondsFromGMT: 0)
        return iso.string(from: date)
    }

    private static func makeFormatter(format: String, timeZone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = format
        return formatter
    }
}
