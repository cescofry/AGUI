import Foundation

/// Composable actions triggered by interactive views, lifecycle hooks, timers, or JavaScript binders.
public indirect enum AGUIAction: Codable, Equatable, Sendable {
    case setState(key: String, value: AGUIValue)
    case setAppState(key: String, value: AGUIValue)
    case removeAppState(key: String)
    case increment(key: String, amount: AGUIValue?)
    case toggle(key: String)
    case resetState
    case sequence(actions: [AGUIAction])
    case animate(animation: AGUIAnimation, actions: [AGUIAction])
    case navigate(
        presentation: AGUINavigationPresentation,
        destination: AGUINavigationDestination,
        data: AGUINavigationData?
    )
    case pop
    case dismiss
    case popToRoot
    case startTimer(id: String, interval: Double, repeats: Bool, actions: [AGUIAction])
    case cancelTimer(id: String)
    case httpRequest(
        id: String?,
        url: String,
        method: AGUIHTTPMethod?,
        headers: [String: String]?,
        data: AGUINavigationData?,
        encoding: AGUIParameterEncoding?,
        responseKey: String?,
        statusCodeKey: String?,
        loadingKey: String?,
        errorKey: String?,
        cancelPrevious: Bool?,
        onSuccess: [AGUIAction]?,
        onError: [AGUIAction]?
    )
    case cancelRequest(id: String)
    case callback(
        id: String?,
        event: String?,
        endpoint: String,
        method: AGUIHTTPMethod?,
        headers: [String: String]?,
        data: AGUINavigationData?,
        includeAppState: [String]?,
        loadingKey: String?,
        errorKey: String?,
        cancelPrevious: Bool?,
        onSuccess: [AGUIAction]?,
        onError: [AGUIAction]?
    )
    case stopRefresh
    case toast(message: String, style: AGUIToastStyle?, duration: Double?)
    case alert(title: String, message: String?, buttons: [AGUIAlertButton]?)
    case confirm(
        title: String,
        message: String?,
        confirmLabel: String?,
        cancelLabel: String?,
        confirmRole: AGUIButtonRole?,
        onConfirm: [AGUIAction],
        onCancel: [AGUIAction]?
    )
    case setAuthToken(token: String?, tokenKey: String?, fromStateKey: String? = nil)
    case clearAuthToken(tokenKey: String?)
    case openUrl(
        url: String?,
        fromStateKey: String? = nil,
        fallbackUrl: String? = nil,
        onSuccess: [AGUIAction]? = nil,
        onFailure: [AGUIAction]? = nil
    )
    case requestPermission(
        permission: AGUIPermissionType,
        statusKey: String?,
        onGranted: [AGUIAction]?,
        onDenied: [AGUIAction]?
    )
    case startLocationUpdates(targetKey: String?)
    case stopLocationUpdates
    case fetchCurrentLocation(
        targetKey: String?,
        onSuccess: [AGUIAction]?,
        onError: [AGUIAction]?
    )
    case javascript(id: String?, inputs: [String]?, script: String, output: String?)
    case invokeAction(name: String, data: AGUINavigationData?)
    case prefetch(blocks: [AGUIBlockReference])
    case custom(name: String, payload: [String: AGUIValue]?)
    case unknown(type: String)

    private enum CodingKeys: String, CodingKey {
        case type
        case key
        case value
        case amount
        case action
        case actions
        case name
        case payload
        case presentation
        case destination
        case data
        case id
        case interval
        case delay
        case repeats
        case inputs
        case script
        case output
        case url
        case method
        case headers
        case encoding
        case responseKey
        case statusCodeKey
        case loadingKey
        case errorKey
        case cancelPrevious
        case onSuccess
        case onError
        case permission
        case statusKey
        case onGranted
        case onDenied
        case targetKey
        case animation
        case blocks
        case event
        case endpoint
        case includeAppState
        case message
        case style
        case duration
        case title
        case buttons
        case confirmLabel
        case cancelLabel
        case confirmRole
        case onConfirm
        case onCancel
        case token
        case tokenKey
        case fromStateKey
        case fallbackUrl
        case onFailure
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)

        switch type {
        case "setState":
            let key = try container.decode(String.self, forKey: .key)
            let value = try container.decode(AGUIValue.self, forKey: .value)
            self = .setState(key: key, value: value)

        case "setAppState":
            let key = try container.decode(String.self, forKey: .key)
            let value = try container.decode(AGUIValue.self, forKey: .value)
            self = .setAppState(key: key, value: value)

        case "removeAppState":
            let key = try container.decode(String.self, forKey: .key)
            self = .removeAppState(key: key)

        case "increment":
            let key = try container.decode(String.self, forKey: .key)
            let amount = try container.decodeIfPresent(AGUIValue.self, forKey: .amount)
            self = .increment(key: key, amount: amount)

        case "toggle":
            let key = try container.decode(String.self, forKey: .key)
            self = .toggle(key: key)

        case "resetState":
            self = .resetState

        case "sequence":
            let actions = try container.decode([AGUIAction].self, forKey: .actions)
            self = .sequence(actions: actions)

        case "animate":
            let animation = try container.decodeIfPresent(AGUIAnimation.self, forKey: .animation) ?? AGUIAnimation(type: .spring)
            var resolved: [AGUIAction] = []
            if let single = try container.decodeIfPresent(AGUIAction.self, forKey: .action) {
                resolved.append(single)
            }
            if let multiple = try container.decodeIfPresent([AGUIAction].self, forKey: .actions) {
                resolved.append(contentsOf: multiple)
            }
            self = .animate(animation: animation, actions: resolved)

        case "navigate":
            let presentation = try container.decodeIfPresent(AGUINavigationPresentation.self, forKey: .presentation) ?? .push
            let destination = try container.decode(AGUINavigationDestination.self, forKey: .destination)
            let data = try container.decodeIfPresent(AGUINavigationData.self, forKey: .data)
            self = .navigate(presentation: presentation, destination: destination, data: data)

        case "pop":
            self = .pop

        case "dismiss":
            self = .dismiss

        case "popToRoot":
            self = .popToRoot

        case "startTimer":
            let id = try container.decode(String.self, forKey: .id)
            let intervalValue = try container.decodeIfPresent(Double.self, forKey: .interval)
                ?? container.decodeIfPresent(Double.self, forKey: .delay)
            guard let interval = intervalValue else {
                throw DecodingError.keyNotFound(
                    CodingKeys.interval,
                    DecodingError.Context(
                        codingPath: decoder.codingPath,
                        debugDescription: "startTimer action requires 'interval' or 'delay'."
                    )
                )
            }
            let repeats = try container.decodeIfPresent(Bool.self, forKey: .repeats) ?? false
            var resolvedActions: [AGUIAction] = []
            if let single = try container.decodeIfPresent(AGUIAction.self, forKey: .action) {
                resolvedActions.append(single)
            }
            if let multiple = try container.decodeIfPresent([AGUIAction].self, forKey: .actions) {
                resolvedActions.append(contentsOf: multiple)
            }
            self = .startTimer(id: id, interval: interval, repeats: repeats, actions: resolvedActions)

        case "cancelTimer":
            let id = try container.decode(String.self, forKey: .id)
            self = .cancelTimer(id: id)

        case "httpRequest", "fetch":
            let id = try container.decodeIfPresent(String.self, forKey: .id)
            let url = try container.decode(String.self, forKey: .url)
            let method = try container.decodeIfPresent(AGUIHTTPMethod.self, forKey: .method)
            let headers = try container.decodeIfPresent([String: String].self, forKey: .headers)
            let data = try container.decodeIfPresent(AGUINavigationData.self, forKey: .data)
            let encoding = try container.decodeIfPresent(AGUIParameterEncoding.self, forKey: .encoding)
            let responseKey = try container.decodeIfPresent(String.self, forKey: .responseKey)
            let statusCodeKey = try container.decodeIfPresent(String.self, forKey: .statusCodeKey)
            let loadingKey = try container.decodeIfPresent(String.self, forKey: .loadingKey)
            let errorKey = try container.decodeIfPresent(String.self, forKey: .errorKey)
            let cancelPrevious = try container.decodeIfPresent(Bool.self, forKey: .cancelPrevious)
            let onSuccess = try Self.decodeOptionalActions(from: container, forKey: .onSuccess)
            let onError = try Self.decodeOptionalActions(from: container, forKey: .onError)
            self = .httpRequest(
                id: id,
                url: url,
                method: method,
                headers: headers,
                data: data,
                encoding: encoding,
                responseKey: responseKey,
                statusCodeKey: statusCodeKey,
                loadingKey: loadingKey,
                errorKey: errorKey,
                cancelPrevious: cancelPrevious,
                onSuccess: onSuccess,
                onError: onError
            )

        case "cancelRequest":
            let id = try container.decode(String.self, forKey: .id)
            self = .cancelRequest(id: id)

        case "callback":
            let id = try container.decodeIfPresent(String.self, forKey: .id)
            let event = try container.decodeIfPresent(String.self, forKey: .event)
            let endpointValue = try container.decodeIfPresent(String.self, forKey: .endpoint)
                ?? container.decodeIfPresent(String.self, forKey: .url)
            guard let endpoint = endpointValue else {
                throw DecodingError.keyNotFound(
                    CodingKeys.endpoint,
                    DecodingError.Context(
                        codingPath: decoder.codingPath,
                        debugDescription: "callback action requires 'endpoint' or 'url'."
                    )
                )
            }
            let method = try container.decodeIfPresent(AGUIHTTPMethod.self, forKey: .method)
            let headers = try container.decodeIfPresent([String: String].self, forKey: .headers)
            let data = try container.decodeIfPresent(AGUINavigationData.self, forKey: .data)
            let includeAppState = try container.decodeIfPresent([String].self, forKey: .includeAppState)
            let loadingKey = try container.decodeIfPresent(String.self, forKey: .loadingKey)
            let errorKey = try container.decodeIfPresent(String.self, forKey: .errorKey)
            let cancelPrevious = try container.decodeIfPresent(Bool.self, forKey: .cancelPrevious)
            let onSuccess = try Self.decodeOptionalActions(from: container, forKey: .onSuccess)
            let onError = try Self.decodeOptionalActions(from: container, forKey: .onError)
            self = .callback(
                id: id,
                event: event,
                endpoint: endpoint,
                method: method,
                headers: headers,
                data: data,
                includeAppState: includeAppState,
                loadingKey: loadingKey,
                errorKey: errorKey,
                cancelPrevious: cancelPrevious,
                onSuccess: onSuccess,
                onError: onError
            )

        case "stopRefresh":
            self = .stopRefresh

        case "toast":
            let message = try container.decode(String.self, forKey: .message)
            let style = try container.decodeIfPresent(AGUIToastStyle.self, forKey: .style)
            let duration = try container.decodeIfPresent(Double.self, forKey: .duration)
            self = .toast(message: message, style: style, duration: duration)

        case "alert":
            let title = try container.decode(String.self, forKey: .title)
            let message = try container.decodeIfPresent(String.self, forKey: .message)
            let buttons = try container.decodeIfPresent([AGUIAlertButton].self, forKey: .buttons)
            self = .alert(title: title, message: message, buttons: buttons)

        case "confirm", "confirmationDialog":
            let title = try container.decode(String.self, forKey: .title)
            let message = try container.decodeIfPresent(String.self, forKey: .message)
            let confirmLabel = try container.decodeIfPresent(String.self, forKey: .confirmLabel)
            let cancelLabel = try container.decodeIfPresent(String.self, forKey: .cancelLabel)
            let confirmRole = try container.decodeIfPresent(AGUIButtonRole.self, forKey: .confirmRole)
            let onConfirm = try Self.decodeOptionalActions(from: container, forKey: .onConfirm) ?? []
            let onCancel = try Self.decodeOptionalActions(from: container, forKey: .onCancel)
            self = .confirm(
                title: title,
                message: message,
                confirmLabel: confirmLabel,
                cancelLabel: cancelLabel,
                confirmRole: confirmRole,
                onConfirm: onConfirm,
                onCancel: onCancel
            )

        case "setAuthToken":
            let token = try container.decodeIfPresent(String.self, forKey: .token)
            let tokenKey = try container.decodeIfPresent(String.self, forKey: .tokenKey)
            let fromStateKey = try container.decodeIfPresent(String.self, forKey: .fromStateKey)
            self = .setAuthToken(token: token, tokenKey: tokenKey, fromStateKey: fromStateKey)

        case "clearAuthToken":
            let tokenKey = try container.decodeIfPresent(String.self, forKey: .tokenKey)
            self = .clearAuthToken(tokenKey: tokenKey)

        case "openUrl", "openURL":
            let url = try container.decodeIfPresent(String.self, forKey: .url)
            let fromStateKey = try container.decodeIfPresent(String.self, forKey: .fromStateKey)
            let fallbackUrl = try container.decodeIfPresent(String.self, forKey: .fallbackUrl)
            let onSuccess = try Self.decodeOptionalActions(from: container, forKey: .onSuccess)
            let onFailure = try Self.decodeOptionalActions(from: container, forKey: .onFailure)
                ?? Self.decodeOptionalActions(from: container, forKey: .onError)
            self = .openUrl(
                url: url,
                fromStateKey: fromStateKey,
                fallbackUrl: fallbackUrl,
                onSuccess: onSuccess,
                onFailure: onFailure
            )

        case "requestPermission":
            let permission = try container.decode(AGUIPermissionType.self, forKey: .permission)
            let statusKey = try container.decodeIfPresent(String.self, forKey: .statusKey)
            let onGranted = try Self.decodeOptionalActions(from: container, forKey: .onGranted)
            let onDenied = try Self.decodeOptionalActions(from: container, forKey: .onDenied)
            self = .requestPermission(
                permission: permission,
                statusKey: statusKey,
                onGranted: onGranted,
                onDenied: onDenied
            )

        case "startLocationUpdates":
            let targetKey = try container.decodeIfPresent(String.self, forKey: .targetKey)
            self = .startLocationUpdates(targetKey: targetKey)

        case "stopLocationUpdates":
            self = .stopLocationUpdates

        case "fetchCurrentLocation":
            let targetKey = try container.decodeIfPresent(String.self, forKey: .targetKey)
            let onSuccess = try Self.decodeOptionalActions(from: container, forKey: .onSuccess)
            let onError = try Self.decodeOptionalActions(from: container, forKey: .onError)
            self = .fetchCurrentLocation(
                targetKey: targetKey,
                onSuccess: onSuccess,
                onError: onError
            )

        case "javascript", "js":
            let id = try container.decodeIfPresent(String.self, forKey: .id)
            let inputs = try container.decodeIfPresent([String].self, forKey: .inputs)
            let script = try container.decode(String.self, forKey: .script)
            let output = try container.decodeIfPresent(String.self, forKey: .output)
            self = .javascript(id: id, inputs: inputs, script: script, output: output)

        case "invokeAction", "callAction":
            let name = try container.decode(String.self, forKey: .name)
            let data = try container.decodeIfPresent(AGUINavigationData.self, forKey: .data)
            self = .invokeAction(name: name, data: data)

        case "prefetch":
            let blocks = try container.decodeIfPresent([AGUIBlockReference].self, forKey: .blocks) ?? []
            self = .prefetch(blocks: blocks)

        case "custom":
            let name = try container.decode(String.self, forKey: .name)
            let payload = try container.decodeIfPresent([String: AGUIValue].self, forKey: .payload)
            self = .custom(name: name, payload: payload)

        default:
            self = .unknown(type: type)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .setState(let key, let value):
            try container.encode("setState", forKey: .type)
            try container.encode(key, forKey: .key)
            try container.encode(value, forKey: .value)

        case .setAppState(let key, let value):
            try container.encode("setAppState", forKey: .type)
            try container.encode(key, forKey: .key)
            try container.encode(value, forKey: .value)

        case .removeAppState(let key):
            try container.encode("removeAppState", forKey: .type)
            try container.encode(key, forKey: .key)

        case .increment(let key, let amount):
            try container.encode("increment", forKey: .type)
            try container.encode(key, forKey: .key)
            try container.encodeIfPresent(amount, forKey: .amount)

        case .toggle(let key):
            try container.encode("toggle", forKey: .type)
            try container.encode(key, forKey: .key)

        case .resetState:
            try container.encode("resetState", forKey: .type)

        case .sequence(let actions):
            try container.encode("sequence", forKey: .type)
            try container.encode(actions, forKey: .actions)

        case .animate(let animation, let actions):
            try container.encode("animate", forKey: .type)
            try container.encode(animation, forKey: .animation)
            if actions.count == 1, let first = actions.first {
                try container.encode(first, forKey: .action)
            } else {
                try container.encode(actions, forKey: .actions)
            }

        case .navigate(let presentation, let destination, let data):
            try container.encode("navigate", forKey: .type)
            try container.encode(presentation, forKey: .presentation)
            try container.encode(destination, forKey: .destination)
            try container.encodeIfPresent(data, forKey: .data)

        case .pop:
            try container.encode("pop", forKey: .type)

        case .dismiss:
            try container.encode("dismiss", forKey: .type)

        case .popToRoot:
            try container.encode("popToRoot", forKey: .type)

        case .startTimer(let id, let interval, let repeats, let actions):
            try container.encode("startTimer", forKey: .type)
            try container.encode(id, forKey: .id)
            try container.encode(interval, forKey: .interval)
            try container.encode(repeats, forKey: .repeats)
            if actions.count == 1, let first = actions.first {
                try container.encode(first, forKey: .action)
            } else {
                try container.encode(actions, forKey: .actions)
            }

        case .cancelTimer(let id):
            try container.encode("cancelTimer", forKey: .type)
            try container.encode(id, forKey: .id)

        case .httpRequest(
            let id,
            let url,
            let method,
            let headers,
            let data,
            let encoding,
            let responseKey,
            let statusCodeKey,
            let loadingKey,
            let errorKey,
            let cancelPrevious,
            let onSuccess,
            let onError
        ):
            try container.encode("httpRequest", forKey: .type)
            try container.encodeIfPresent(id, forKey: .id)
            try container.encode(url, forKey: .url)
            try container.encodeIfPresent(method, forKey: .method)
            try container.encodeIfPresent(headers, forKey: .headers)
            try container.encodeIfPresent(data, forKey: .data)
            try container.encodeIfPresent(encoding, forKey: .encoding)
            try container.encodeIfPresent(responseKey, forKey: .responseKey)
            try container.encodeIfPresent(statusCodeKey, forKey: .statusCodeKey)
            try container.encodeIfPresent(loadingKey, forKey: .loadingKey)
            try container.encodeIfPresent(errorKey, forKey: .errorKey)
            try container.encodeIfPresent(cancelPrevious, forKey: .cancelPrevious)
            try Self.encodeOptionalActions(onSuccess, to: &container, forKey: .onSuccess)
            try Self.encodeOptionalActions(onError, to: &container, forKey: .onError)

        case .cancelRequest(let id):
            try container.encode("cancelRequest", forKey: .type)
            try container.encode(id, forKey: .id)

        case .callback(
            let id,
            let event,
            let endpoint,
            let method,
            let headers,
            let data,
            let includeAppState,
            let loadingKey,
            let errorKey,
            let cancelPrevious,
            let onSuccess,
            let onError
        ):
            try container.encode("callback", forKey: .type)
            try container.encodeIfPresent(id, forKey: .id)
            try container.encodeIfPresent(event, forKey: .event)
            try container.encode(endpoint, forKey: .endpoint)
            try container.encodeIfPresent(method, forKey: .method)
            try container.encodeIfPresent(headers, forKey: .headers)
            try container.encodeIfPresent(data, forKey: .data)
            try container.encodeIfPresent(includeAppState, forKey: .includeAppState)
            try container.encodeIfPresent(loadingKey, forKey: .loadingKey)
            try container.encodeIfPresent(errorKey, forKey: .errorKey)
            try container.encodeIfPresent(cancelPrevious, forKey: .cancelPrevious)
            try Self.encodeOptionalActions(onSuccess, to: &container, forKey: .onSuccess)
            try Self.encodeOptionalActions(onError, to: &container, forKey: .onError)

        case .stopRefresh:
            try container.encode("stopRefresh", forKey: .type)

        case .toast(let message, let style, let duration):
            try container.encode("toast", forKey: .type)
            try container.encode(message, forKey: .message)
            try container.encodeIfPresent(style, forKey: .style)
            try container.encodeIfPresent(duration, forKey: .duration)

        case .alert(let title, let message, let buttons):
            try container.encode("alert", forKey: .type)
            try container.encode(title, forKey: .title)
            try container.encodeIfPresent(message, forKey: .message)
            try container.encodeIfPresent(buttons, forKey: .buttons)

        case .confirm(let title, let message, let confirmLabel, let cancelLabel, let confirmRole, let onConfirm, let onCancel):
            try container.encode("confirm", forKey: .type)
            try container.encode(title, forKey: .title)
            try container.encodeIfPresent(message, forKey: .message)
            try container.encodeIfPresent(confirmLabel, forKey: .confirmLabel)
            try container.encodeIfPresent(cancelLabel, forKey: .cancelLabel)
            try container.encodeIfPresent(confirmRole, forKey: .confirmRole)
            try Self.encodeOptionalActions(onConfirm, to: &container, forKey: .onConfirm)
            try Self.encodeOptionalActions(onCancel, to: &container, forKey: .onCancel)

        case .setAuthToken(let token, let tokenKey, let fromStateKey):
            try container.encode("setAuthToken", forKey: .type)
            try container.encodeIfPresent(token, forKey: .token)
            try container.encodeIfPresent(tokenKey, forKey: .tokenKey)
            try container.encodeIfPresent(fromStateKey, forKey: .fromStateKey)

        case .clearAuthToken(let tokenKey):
            try container.encode("clearAuthToken", forKey: .type)
            try container.encodeIfPresent(tokenKey, forKey: .tokenKey)

        case .openUrl(let url, let fromStateKey, let fallbackUrl, let onSuccess, let onFailure):
            try container.encode("openUrl", forKey: .type)
            try container.encodeIfPresent(url, forKey: .url)
            try container.encodeIfPresent(fromStateKey, forKey: .fromStateKey)
            try container.encodeIfPresent(fallbackUrl, forKey: .fallbackUrl)
            try Self.encodeOptionalActions(onSuccess, to: &container, forKey: .onSuccess)
            try Self.encodeOptionalActions(onFailure, to: &container, forKey: .onFailure)

        case .requestPermission(let permission, let statusKey, let onGranted, let onDenied):
            try container.encode("requestPermission", forKey: .type)
            try container.encode(permission, forKey: .permission)
            try container.encodeIfPresent(statusKey, forKey: .statusKey)
            try Self.encodeOptionalActions(onGranted, to: &container, forKey: .onGranted)
            try Self.encodeOptionalActions(onDenied, to: &container, forKey: .onDenied)

        case .startLocationUpdates(let targetKey):
            try container.encode("startLocationUpdates", forKey: .type)
            try container.encodeIfPresent(targetKey, forKey: .targetKey)

        case .stopLocationUpdates:
            try container.encode("stopLocationUpdates", forKey: .type)

        case .fetchCurrentLocation(let targetKey, let onSuccess, let onError):
            try container.encode("fetchCurrentLocation", forKey: .type)
            try container.encodeIfPresent(targetKey, forKey: .targetKey)
            try Self.encodeOptionalActions(onSuccess, to: &container, forKey: .onSuccess)
            try Self.encodeOptionalActions(onError, to: &container, forKey: .onError)

        case .javascript(let id, let inputs, let script, let output):
            try container.encode("javascript", forKey: .type)
            try container.encodeIfPresent(id, forKey: .id)
            try container.encodeIfPresent(inputs, forKey: .inputs)
            try container.encode(script, forKey: .script)
            try container.encodeIfPresent(output, forKey: .output)

        case .invokeAction(let name, let data):
            try container.encode("invokeAction", forKey: .type)
            try container.encode(name, forKey: .name)
            try container.encodeIfPresent(data, forKey: .data)

        case .prefetch(let blocks):
            try container.encode("prefetch", forKey: .type)
            try container.encode(blocks, forKey: .blocks)

        case .custom(let name, let payload):
            try container.encode("custom", forKey: .type)
            try container.encode(name, forKey: .name)
            try container.encodeIfPresent(payload, forKey: .payload)

        case .unknown(let type):
            try container.encode(type, forKey: .type)
        }
    }

    private static func decodeOptionalActions(
        from container: KeyedDecodingContainer<CodingKeys>,
        forKey key: CodingKeys
    ) throws -> [AGUIAction]? {
        guard container.contains(key) else { return nil }
        if let list = try? container.decode([AGUIAction].self, forKey: key) {
            return list
        }
        if let single = try? container.decode(AGUIAction.self, forKey: key) {
            return [single]
        }
        return try container.decode([AGUIAction].self, forKey: key)
    }

    private static func encodeOptionalActions(
        _ actions: [AGUIAction]?,
        to container: inout KeyedEncodingContainer<CodingKeys>,
        forKey key: CodingKeys
    ) throws {
        guard let actions, !actions.isEmpty else { return }
        if actions.count == 1, let first = actions.first {
            try container.encode(first, forKey: key)
        } else {
            try container.encode(actions, forKey: key)
        }
    }
}
