import Foundation
import Observation

/// Live observable state container for a running AGUI document.
@Observable
public final class AGUIStateStore {
    public private(set) var values: [String: AGUIValue]
    private let initialValues: [String: AGUIValue]

    public init(initialValues: [String: AGUIValue] = [:]) {
        self.values = initialValues
        self.initialValues = initialValues
    }

    public subscript(key: String) -> AGUIValue? {
        get { values[key] }
        set { values[key] = newValue }
    }

    public func set(_ key: String, to value: AGUIValue) {
        values[key] = value
    }

    public func increment(_ key: String, by amount: AGUIValue? = nil) {
        let delta = amount ?? .int(1)
        switch (values[key], delta) {
        case (.int(let current), .int(let step)):
            values[key] = .int(current + step)
        case (.none, .int(let step)):
            values[key] = .int(step)
        case (let current, let step):
            let currentDouble = current?.doubleValue ?? 0
            let stepDouble = step.doubleValue ?? 1
            values[key] = .double(currentDouble + stepDouble)
        }
    }

    public func toggle(_ key: String) {
        let current = values[key]?.boolValue ?? false
        values[key] = .bool(!current)
    }

    public func reset() {
        values = initialValues
    }

    /// Evaluates a simple state condition such as `"isExpanded"` or `"!isLocked"`.
    public func evaluateCondition(_ expression: String) -> Bool {
        let trimmed = expression.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        if trimmed.hasPrefix("!") {
            let key = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
            return !(values[key]?.isTruthy ?? false)
        }
        return values[trimmed]?.isTruthy ?? false
    }

    /// Resolves `{{stateKey}}` placeholders against the live state store.
    /// Unknown keys are preserved verbatim to make template typos visible.
    public func interpolate(_ template: String) -> String {
        guard template.contains("{{") else { return template }

        var result = ""
        var cursor = template.startIndex

        while cursor < template.endIndex {
            guard let openRange = template.range(of: "{{", range: cursor..<template.endIndex),
                  let closeRange = template.range(of: "}}", range: openRange.upperBound..<template.endIndex)
            else {
                result.append(contentsOf: template[cursor..<template.endIndex])
                break
            }

            result.append(contentsOf: template[cursor..<openRange.lowerBound])
            let rawKey = template[openRange.upperBound..<closeRange.lowerBound]
            let key = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)

            if let value = values[key] {
                result.append(value.displayString)
            } else {
                result.append(contentsOf: template[openRange.lowerBound..<closeRange.upperBound])
            }

            cursor = closeRange.upperBound
        }

        return result
    }

    /// Executes a single action against this state store and optional custom action registry.
    public func execute(_ action: AGUIAction, registry: AGUIActionRegistry? = nil) {
        switch action {
        case .setState(let key, let value):
            set(key, to: value)
        case .increment(let key, let amount):
            increment(key, by: amount)
        case .toggle(let key):
            toggle(key)
        case .resetState:
            reset()
        case .sequence(let actions):
            execute(actions, registry: registry)
        case .custom(let name, let payload):
            let context = AGUIActionContext(
                actionName: name,
                payload: payload ?? [:],
                state: self
            )
            registry?.dispatch(context)
        case .unknown:
            break
        }
    }

    /// Executes an ordered list of actions.
    public func execute(_ actions: [AGUIAction], registry: AGUIActionRegistry? = nil) {
        for action in actions {
            execute(action, registry: registry)
        }
    }
}
