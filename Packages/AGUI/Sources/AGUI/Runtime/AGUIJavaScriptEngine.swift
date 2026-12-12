import Foundation
#if canImport(JavaScriptCore)
import JavaScriptCore
#endif

/// Diagnostic log entry produced by a JavaScript binder or action (`console.log/warn/error` or runtime exceptions).
public struct AGUIJavaScriptLogEntry: Equatable, Identifiable, Sendable {
    public enum Level: String, Codable, Equatable, Sendable {
        case log
        case warn
        case error
    }

    public let id: UUID
    public let timestamp: Date
    public let bindingId: String
    public let level: Level
    public let message: String

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        bindingId: String,
        level: Level,
        message: String
    ) {
        self.id = id
        self.timestamp = timestamp
        self.bindingId = bindingId
        self.level = level
        self.message = message
    }
}

/// Structured output returned by evaluating a JavaScript binder or imperative JS action.
public struct AGUIJavaScriptResult: Equatable, Sendable {
    public var stateUpdates: [String: AGUIValue]
    public var appStateUpdates: [String: AGUIValue]
    public var actions: [AGUIAction]
    public var errorMessage: String?

    public init(
        stateUpdates: [String: AGUIValue] = [:],
        appStateUpdates: [String: AGUIValue] = [:],
        actions: [AGUIAction] = [],
        errorMessage: String? = nil
    ) {
        self.stateUpdates = stateUpdates
        self.appStateUpdates = appStateUpdates
        self.actions = actions
        self.errorMessage = errorMessage
    }
}

/// Isolated per-screen `JavaScriptCore` execution engine for AGUI reactive binders and imperative JS actions.
public final class AGUIJavaScriptEngine {
    public var logHandler: ((AGUIJavaScriptLogEntry) -> Void)?

    private let lock = NSLock()
    private var currentBindingId: String = "javascript"

    #if canImport(JavaScriptCore)
    private let context: JSContext?
    private var runner: JSValue? = nil
    private var lastUnhandledException: String?
    #endif

    public init(logHandler: ((AGUIJavaScriptLogEntry) -> Void)? = nil) {
        self.logHandler = logHandler

        #if canImport(JavaScriptCore)
        let vm = JSVirtualMachine()
        let ctx: JSContext? = JSContext(virtualMachine: vm)
        self.context = ctx

        if let ctx {
            ctx.exceptionHandler = { [weak self] _, exception in
                let message = exception?.toString() ?? "Unknown JavaScript exception"
                self?.lastUnhandledException = message
            }

            let emitLogBlock: @convention(block) (String, String) -> Void = { [weak self] levelRaw, message in
                self?.handleJSLog(levelRaw: levelRaw, message: message)
            }
            ctx.setObject(
                unsafeBitCast(emitLogBlock, to: AnyObject.self),
                forKeyedSubscript: "__aguiEmitLog" as NSString
            )

            ctx.evaluateScript(Self.bootstrapScript)
            self.runner = ctx.objectForKeyedSubscript("__aguiRun")
        }
        #endif
    }

    /// Evaluates a JavaScript snippet with `(inputs, state, input)` arguments and returns structured state updates and actions.
    public func evaluate(
        bindingId: String,
        script: String,
        inputs: [String: AGUIValue],
        state: [String: AGUIValue],
        activationInput: [String: AGUIValue] = [:],
        outputKey: String? = nil
    ) -> AGUIJavaScriptResult {
        lock.lock()
        defer { lock.unlock() }

        currentBindingId = bindingId

        #if canImport(JavaScriptCore)
        guard let runner, !runner.isUndefined else {
            let error = "JavaScriptCore runtime failed to initialize."
            emitLog(bindingId: bindingId, level: .error, message: error)
            return AGUIJavaScriptResult(errorMessage: error)
        }

        lastUnhandledException = nil

        guard let inputsJSON = AGUIValue.object(inputs).jsonString(sortedKeys: false),
              let stateJSON = AGUIValue.object(state).jsonString(sortedKeys: false),
              let activationJSON = AGUIValue.object(activationInput).jsonString(sortedKeys: false) else {
            let error = "Failed to serialize state inputs for JavaScript binder '\(bindingId)'."
            emitLog(bindingId: bindingId, level: .error, message: error)
            return AGUIJavaScriptResult(errorMessage: error)
        }

        let rawReturn = runner.call(withArguments: [script, inputsJSON, stateJSON, activationJSON])

        if let exception = lastUnhandledException {
            emitLog(bindingId: bindingId, level: .error, message: exception)
            return AGUIJavaScriptResult(errorMessage: exception)
        }

        guard let envelopeString = rawReturn?.toString(),
              let envelopeData = envelopeString.data(using: .utf8) else {
            let error = "JavaScript binder '\(bindingId)' returned an unreadable envelope."
            emitLog(bindingId: bindingId, level: .error, message: error)
            return AGUIJavaScriptResult(errorMessage: error)
        }

        return decodeEnvelope(data: envelopeData, bindingId: bindingId, outputKey: outputKey)
        #else
        let error = "JavaScriptCore is unavailable on this platform."
        emitLog(bindingId: bindingId, level: .error, message: error)
        return AGUIJavaScriptResult(errorMessage: error)
        #endif
    }

    // MARK: - Private Helpers

    private func handleJSLog(levelRaw: String, message: String) {
        let level = AGUIJavaScriptLogEntry.Level(rawValue: levelRaw) ?? .log
        emitLog(bindingId: currentBindingId, level: level, message: message)
    }

    private func emitLog(bindingId: String, level: AGUIJavaScriptLogEntry.Level, message: String) {
        let entry = AGUIJavaScriptLogEntry(
            bindingId: bindingId,
            level: level,
            message: message
        )
        logHandler?(entry)
    }

    private struct JSEnvelope: Decodable {
        let hasValue: Bool?
        let error: String?
        let value: AGUIValue?
    }

    private struct JSStructuredPayload: Decodable {
        let state: [String: AGUIValue]?
        let appState: [String: AGUIValue]?
        let action: AGUIAction?
        let actions: [AGUIAction]?
    }

    private func decodeEnvelope(
        data: Data,
        bindingId: String,
        outputKey: String?
    ) -> AGUIJavaScriptResult {
        let envelope: JSEnvelope
        do {
            envelope = try JSONDecoder().decode(JSEnvelope.self, from: data)
        } catch {
            let message = "Failed to decode JavaScript return envelope in '\(bindingId)': \(error.localizedDescription)"
            emitLog(bindingId: bindingId, level: .error, message: message)
            return AGUIJavaScriptResult(errorMessage: message)
        }

        if let error = envelope.error {
            emitLog(bindingId: bindingId, level: .error, message: error)
            return AGUIJavaScriptResult(errorMessage: error)
        }

        guard envelope.hasValue == true else {
            return AGUIJavaScriptResult()
        }

        let returnedValue = envelope.value ?? .null

        if let outputKey, !outputKey.isEmpty {
            return AGUIJavaScriptResult(stateUpdates: [outputKey: returnedValue])
        }

        guard case .object = returnedValue else {
            let message = "JavaScript binder '\(bindingId)' must return an object { state?, actions? } or define an 'output' key."
            emitLog(bindingId: bindingId, level: .error, message: message)
            return AGUIJavaScriptResult(errorMessage: message)
        }

        do {
            let valueData = try returnedValue.jsonData(sortedKeys: false)
            let payload = try JSONDecoder().decode(JSStructuredPayload.self, from: valueData)
            var resolvedActions: [AGUIAction] = []
            if let single = payload.action {
                resolvedActions.append(single)
            }
            if let list = payload.actions {
                resolvedActions.append(contentsOf: list)
            }
            return AGUIJavaScriptResult(
                stateUpdates: payload.state ?? [:],
                appStateUpdates: payload.appState ?? [:],
                actions: resolvedActions
            )
        } catch {
            let message = "Failed to decode actions/state from JavaScript binder '\(bindingId)': \(error.localizedDescription)"
            emitLog(bindingId: bindingId, level: .error, message: message)
            return AGUIJavaScriptResult(errorMessage: message)
        }
    }

    private static let bootstrapScript = """
    function __aguiFormatArgs(args) {
      var parts = [];
      for (var i = 0; i < args.length; i++) {
        var v = args[i];
        if (v === null) {
          parts.push("null");
        } else if (typeof v === "undefined") {
          parts.push("undefined");
        } else if (typeof v === "object") {
          try {
            parts.push(JSON.stringify(v));
          } catch (e) {
            parts.push(String(v));
          }
        } else {
          parts.push(String(v));
        }
      }
      return parts.join(" ");
    }

    var console = {
      log: function() { __aguiEmitLog("log", __aguiFormatArgs(arguments)); },
      warn: function() { __aguiEmitLog("warn", __aguiFormatArgs(arguments)); },
      error: function() { __aguiEmitLog("error", __aguiFormatArgs(arguments)); }
    };

    function __aguiRun(scriptSource, inputsJSON, stateJSON, inputJSON) {
      try {
        var inputs = JSON.parse(inputsJSON);
        var state = JSON.parse(stateJSON);
        var input = JSON.parse(inputJSON);
        var fn = new Function("inputs", "state", "input", "'use strict';\\n" + scriptSource);
        var raw = fn(inputs, state, input);
        if (typeof raw === "undefined") {
          return JSON.stringify({ hasValue: false });
        }
        return JSON.stringify({ hasValue: true, value: raw });
      } catch (e) {
        var msg = (e && e.message) ? (e.name ? (e.name + ": " + e.message) : String(e.message)) : String(e);
        return JSON.stringify({ error: msg });
      }
    }
    """
}
