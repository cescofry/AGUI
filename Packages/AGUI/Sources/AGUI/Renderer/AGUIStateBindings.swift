import SwiftUI

public extension AGUIStateStore {
    /// Creates a two-way `Bool` binding backed by `key` in this state store.
    func boolBinding(for key: String, default defaultValue: Bool = false) -> Binding<Bool> {
        Binding(
            get: { self[key]?.boolValue ?? defaultValue },
            set: { self.set(key, to: .bool($0)) }
        )
    }

    /// Creates a two-way `String` binding backed by `key` in this state store.
    func stringBinding(for key: String, default defaultValue: String = "") -> Binding<String> {
        Binding(
            get: {
                guard let value = self[key], !value.isNull else {
                    return defaultValue
                }
                return value.stringValue ?? value.displayString
            },
            set: { self.set(key, to: .string($0)) }
        )
    }

    /// Creates a two-way `Double` binding backed by `key` in this state store.
    func doubleBinding(
        for key: String,
        default defaultValue: Double = 0,
        clampedTo range: ClosedRange<Double>? = nil
    ) -> Binding<Double> {
        Binding(
            get: {
                let raw = self[key]?.doubleValue ?? defaultValue
                if let range {
                    return Swift.min(Swift.max(raw, range.lowerBound), range.upperBound)
                }
                return raw
            },
            set: { newValue in
                let resolved: Double
                if let range {
                    resolved = Swift.min(Swift.max(newValue, range.lowerBound), range.upperBound)
                } else {
                    resolved = newValue
                }
                self.set(key, to: .double(resolved))
            }
        )
    }

    /// Creates a two-way `Date` binding backed by `key` in this state store using `AGUIDateCodec`.
    func dateBinding(
        for key: String,
        components: [AGUIDatePickerComponent]? = nil,
        default defaultValue: Date = Date()
    ) -> Binding<Date> {
        Binding(
            get: { AGUIDateCodec.parse(self[key]) ?? defaultValue },
            set: { newDate in
                let formatted = AGUIDateCodec.format(newDate, components: components)
                self.set(key, to: .string(formatted))
            }
        )
    }
}
