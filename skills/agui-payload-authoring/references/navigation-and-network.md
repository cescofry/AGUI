# AGUI v0.4 Navigation, Networking, Mock Services & Permissions Reference

## 1. Shared Mini-App State (`$app`) & Persistence

In addition to per-screen `state`, a document can declare mini-app-wide observable state shared across every screen (`root`, pushed `screens`, `modal`, `overlay`, and `screenSlot`):

```json
{
  "id": "my-mini-app",
  "appState": {
    "savedPrimaryPlace": null,
    "savedSecondaryPlace": null,
    "activeStep": "select"
  },
  "persistedAppStateKeys": ["savedPrimaryPlace", "savedSecondaryPlace"]
}
```

- **Reading `$app`:** Use `{{$app.key}}` / `{{$app.obj.field}}` in text/URLs/colors, `"visibleWhen": "$app.flag"`, `"bind": "$app.key"`, `"itemsBind": "$app.items"`, `"inputs": ["$app.key"]` (or `"$app"` to observe any `$app` change), and `state.$app` inside JS scripts.
- **Writing `$app`:**
  - `{ "type": "setAppState", "key": "activeStep", "value": "confirm" }`
  - `{ "type": "removeAppState", "key": "savedPrimaryPlace" }`
  - Or use `setState` / `increment` / `toggle` with `"key": "$app.someKey"`
  - Or return `{ "appState": { "activeStep": "confirm" } }` from a JS binder/action.
- **Persistence:** Keys listed in `persistedAppStateKeys` are automatically saved to and hydrated from `UserDefaults` under `agui.miniapp.<document.id>.state.<key>`. Always give documents a stable `"id"` when using persistence.

---

## 2. Navigation, Overlays & Matched Geometry

### `navigationBarDisplayMode`
Optional on both top-level `document` and individual `screens[id]`:
- `"automatic"` | `"inline"` | `"large"` | `"hidden"`
- Use `"hidden"` on full-bleed map/drawer screens or full-screen custom chrome layouts. When `"hidden"` is used on the root screen of a hosted mini-app on iOS, the host container automatically reserves a slim translucent escape/inspector strip via safe-area inset so users can always dismiss or inspect the mini-app without overlapping your custom header; pushed screens and overlays remain 100% edge-to-edge.

### `navigate` Action
```json
{
  "type": "navigate",
  "presentation": "push",
  "destination": { "type": "screen", "screenId": "details", "title": "Details" },
  "data": {
    "fromState": { "itemId": "$item.id", "query": "searchText" },
    "static": { "source": "list" }
  }
}
```

- **`presentation`:**
  - `"push"` (default): Pushes onto the mini-app `NavigationStack`.
  - `"modal"`: Presents an isolated modal sheet with its own nested `NavigationStack`.
  - `"overlay"`: Presents a screen on top of the active `NavigationStack` inside the **same shared SwiftUI `@Namespace`**.
    - Configure visual backdrop/animation via `overlayOptions` on the target `AGUIScreen` (or document):
      ```json
      "overlayOptions": {
        "backdropDimming": 0.45,
        "dismissOnBackdropTap": true,
        "transition": "opacity",
        "animation": { "type": "spring", "duration": 0.36, "bounce": 0.12 }
      }
      ```
    - **Hero Morph Pattern (`matchedGeometryId`):** Give the triggering element on the underlying screen (e.g., a search pill) and the corresponding target element on the overlay screen (e.g., the focused search bar) the **same** `"matchedGeometryId": "searchBar"`. When `"presentation": "overlay"` opens or `"dismiss"` closes, SwiftUI smoothly morphs the geometry across screens!
    - Note: Executing a `"push"` navigation automatically clears any active overlays; `"popToRoot"` clears the navigation stack, active modals, and active overlays in one step.

- **`destination`:**
  - `{ "type": "screen", "screenId": "...", "title"?: "..." }`
  - `{ "type": "remotePayload", "url": "...", "method"?: "GET|POST|PUT|PATCH|DELETE", "headers"?: {...}, "encoding"?: "automatic|query|jsonBody", "title"?: "..." }`
  - `{ "type": "webView", "url": "...", "title"?: "..." }`

- **`data` (`AGUINavigationData`):**
  - `fromState`: Array of keys (`["a", "b"]`) or map `{ "targetKey": "sourcePath" }` (supports dot-paths, `$app.*`, `$item.*`, `$index`, `$location.*`).
  - `static`: Dictionary of literal values (string values support `{{...}}` interpolation).
  - Delivered to the destination screen as `$input` (and passed as `input` in JS scripts).

- **Stack Dismissal Actions:**
  - `{ "type": "pop" }`: Pops top pushed screen (or dismisses top overlay/modal if applicable).
  - `{ "type": "dismiss" }`: Dismisses the top overlay if one is active, otherwise dismisses the modal or mini-app.
  - `{ "type": "popToRoot" }`: Returns straight to the root screen, clearing pushed routes, modals, and overlays.

---

## 3. All Supported Actions (`AGUIAction`)

| Action `type` | Required Keys | Optional Keys | Notes |
| :--- | :--- | :--- | :--- |
| `setState` | `key`, `value` | — | Writes local state (or `$app.<key>` if prefixed with `$app.`). |
| `setAppState` | `key`, `value` | — | Writes mini-app `$app.<key>` directly. |
| `removeAppState` | `key` | — | Removes `$app.<key>` (and its persisted entry if persisted). |
| `increment` | `key` | `amount` (default `1`) | Adds numeric `amount` to local or `$app.` state key. |
| `toggle` | `key` | — | Flips boolean local or `$app.` state key. |
| `resetState` | — | — | Resets screen-local state to initial values and re-runs bindings. |
| `sequence` | `actions` | — | Runs an ordered array of actions synchronously. |
| `animate` | — | `animation` (default `"spring"`), `action`, `actions` | Wraps state/navigation changes inside SwiftUI `withAnimation(...)`. |
| `navigate` | `destination` | `presentation` (`push`/`modal`/`overlay`), `data` | Navigates to screen, remote payload, or webView. |
| `pop` / `dismiss` / `popToRoot` | — | — | Stack/overlay/modal navigation dismissal. |
| `startTimer` | `id`, `interval` (or `delay`) | `repeats` (default `false`), `action`, `actions` | Lifecycle-scoped timer auto-cancelled on `willDeactivate`. Great for periodic polling (e.g., `interval: 4, repeats: true`). |
| `cancelTimer` | `id` | — | Cancels a named timer. |
| `httpRequest` (alias `fetch`) | `url` | `id`, `method`, `headers`, `data`, `encoding`, `responseKey`, `statusCodeKey`, `loadingKey`, `errorKey`, `cancelPrevious`, `onSuccess`, `onError` | Lifecycle-scoped async HTTP request updating screen or `$app.` state in place. |
| `cancelRequest` | `id` | — | Cancels an in-flight named `httpRequest`. |
| `requestPermission` | `permission` | `statusKey`, `onGranted`, `onDenied` | Requests per-mini-app + OS permission (`"locationWhenInUse"`). |
| `startLocationUpdates` | — | `targetKey` | Subscribes to continuous `$location` updates (auto-stopped on `willDeactivate`). |
| `stopLocationUpdates` | — | — | Stops active location updates. |
| `fetchCurrentLocation` | — | `targetKey`, `onSuccess`, `onError` | One-shot location fix into `$location` (and optional `targetKey`). |
| `javascript` (alias `js`) | `script` | `id`, `inputs`, `output` | Imperative `JavaScriptCore` execution. |
| `custom` | `name` | `payload` | Dispatches to host-registered `AGUIActionRegistry` handler. |

---

## 4. In-Screen Networking (`httpRequest`)

Use `httpRequest` to fetch/post JSON data without leaving the current screen (e.g., submitting a form, dispatching a request, or polling live status inside a repeating `startTimer`):

```json
{
  "type": "httpRequest",
  "id": "poll-status",
  "url": "https://api.example.local/jobs/{{$app.activeJobId}}/status",
  "method": "GET",
  "responseKey": "latestStatus",
  "loadingKey": "isPolling",
  "errorKey": "pollError",
  "cancelPrevious": true,
  "onSuccess": [
    {
      "type": "javascript",
      "id": "apply-poll",
      "inputs": ["latestStatus"],
      "script": "const s = inputs.latestStatus; if (!s) return {}; return { state: { etaText: s.etaMinutes + ' min', progress: s.progress } };"
    }
  ]
}
```

- **URL & header interpolation:** Both `url` and `headers` resolve `{{...}}` tokens against local state, `$app`, `$input`, `$item`, `$index`, and `$location`.
- **Stale-response protection:** Providing `"id"` cancels any superseded in-flight request with the same ID (`cancelPrevious` defaults to `true` when `id` is set) and drops out-of-order completions.
- **Lifecycle safety:** All in-flight `httpRequest`s are automatically cancelled on `willDeactivate` / deinit.

---

## 5. In-Process Mock Services (`mockServices` & `mockServerState`)

Self-contained mini-apps can declare a stateful simulated backend directly inside the JSON document—no external server required! Matched `httpRequest`, `dataSource.remote`, and `remotePayload` calls are intercepted in-process by `AGUIMockServiceNetworkController`, logged to the host Network Inspector, and evaluated in an isolated `JavaScriptCore` context with persistent per-mini-app `serverState`. Non-matching URLs pass through untouched to `URLSession`.

```json
"mockServerState": {
  "nextOrderId": 100,
  "orders": {}
},
"mockServices": [
  {
    "id": "create-order",
    "method": "POST",
    "host": "api.example.local",
    "pathPattern": "/orders",
    "delayMs": 250,
    "script": "const id = 'ord-' + (serverState.nextOrderId++); serverState.orders[id] = { id: id, item: request.body.item, step: 0 }; return { status: 201, body: serverState.orders[id] };"
  },
  {
    "id": "poll-order",
    "method": "GET",
    "host": "api.example.local",
    "pathPattern": "/orders/:orderId/status",
    "delayMs": 150,
    "script": "const ord = serverState.orders[request.params.orderId]; if (!ord) return { status: 404, body: { error: 'Not found' } }; ord.step += 1; return { id: ord.id, step: ord.step, done: ord.step >= 3 };"
  }
]
```

- **Endpoint Fields:**
  - `id` (`string`, optional): Identifier for diagnostics.
  - `method` (`"GET" | "POST" | "PUT" | "PATCH" | "DELETE"`, optional — omit to match any HTTP method).
  - `host` (`string`, optional — omit to match any host; recommend using a dedicated fake host like `"api.example.local"`).
  - `pathPattern` (`string`, **required**): Supports exact segments, `:param` captures (exposed as `request.params.<param>`), single-segment `*`, and trailing wildcard `**`.
  - `delayMs` (`integer`, optional): Simulated network latency in milliseconds.
  - `script` (`string`, **required**): Synchronous JS handler receiving `(request, serverState)`.
- **Handler Contract:** See [javascript-binders.md](javascript-binders.md#5-mock-service-handlers-mockservices) for exact `request` fields and return envelopes (both in-place `serverState` mutation and explicit `{ status, headers, body, serverState }` envelopes).

---

## 6. Per-Mini-App Permissions & Live `$location`

AGUI enforces **strict per-mini-app permission gating** intersected with iOS/macOS `CLLocationManager` authorization:

1. **Declare in top-level `document.permissions`:**
   ```json
   "permissions": [
     {
       "type": "locationWhenInUse",
       "purpose": "Show your current position on the map and set nearby pickup points."
     }
   ]
   ```
   (Alias `"location"` also decodes to `"locationWhenInUse"`.)

2. **Request at runtime (e.g., on screen `willActivate` or button tap):**
   ```json
   {
     "type": "requestPermission",
     "permission": "locationWhenInUse",
     "statusKey": "locationStatus",
     "onGranted": [
       { "type": "startLocationUpdates" }
     ],
     "onDenied": [
       { "type": "setState", "key": "usingFallbackLocation", "value": true }
     ]
   }
   ```
   - The host displays a native per-mini-app consent alert displaying `document.title` and `purpose` before prompting the OS permission sheet.
   - Grants are stored per `document.id`; revoking one mini-app never affects another.

3. **Read `$location` anywhere in state/interpolation/JS:**
   - `$location.status`: `"notDetermined"` | `"authorized"` | `"denied"` | `"restricted"` (effective intersection of mini-app + OS status)
   - `$location.authorized`: `boolean`
   - `$location.miniAppStatus` / `$location.osStatus`: individual status strings
   - `$location.latitude`, `$location.longitude`, `$location.accuracy`, `$location.heading`, `$location.timestamp`: populated **only** when `$location.authorized === true` (otherwise `null`).
   - Note: `map.showsUserLocation: true` renders MapKit's native user dot whenever the mini-app is authorized, whereas `$location` coordinate streaming (`startLocationUpdates`) is lifecycle-scoped per screen (auto-stopped on `willDeactivate`). If a pushed screen also needs live `$location` coordinates in JS, call `startLocationUpdates` idempotently in that screen's `willActivate` when `state.$location.authorized` is true.
   - Always provide sensible fallback coordinates so the mini-app stays 100% functional if the user denies location access or runs in a simulator without a GPS fix!

---

## 7. Lifecycle Hooks (`onMount` / `willActivate` / `willDeactivate`)

- `onMount` (**v0.4**): Runs **once** when a screen instance is first created (ideal for initial `callback` fetches, `setAuthToken`, or `prefetch` hints without needing an idempotency guard flag).
- `willActivate`: Runs when a screen mounts **and** when it re-appears after a pushed child screen pops back (before the initial reactive binding pass). Keep `willActivate` scripts **idempotent**.
- `willDeactivate`: Runs when a screen disappears (covered by push, popped, dismissed, or swapped out of a `screenSlot`). Automatically pauses `refresh` polling and cancels all screen timers (`startTimer`), in-flight `httpRequest`/`callback` calls, and active location updates (`startLocationUpdates`).

---

## 8. v0.4 Stateless Server Callbacks (`callback`) & `AGUIServerResponse`

Use `callback` instead of raw `httpRequest` + client JS parsing whenever talking to an AGUI-aware backend (Cloud Run, n8n Webhook, etc.).

### `callback` Action
```json
{
  "type": "callback",
  "id": "book-ride",
  "event": "ride.book",
  "endpoint": "https://api.example.com/callbacks/book",
  "method": "POST",
  "data": { "fromState": ["pickup", "destination", "tierId"] },
  "includeAppState": ["riderName", "paymentMethod"],
  "loadingKey": "isBooking",
  "errorKey": "bookingError",
  "cancelPrevious": true,
  "onSuccess": [],
  "onError": [{ "type": "toast", "message": "Booking failed", "style": "error" }]
}
```
The runtime automatically:
1. Sends standard headers: `X-AGUI-Schema-Version: 0.4`, `X-AGUI-App-Id`, `X-AGUI-Platform`, `X-AGUI-Cached-Blocks`, `Idempotency-Key` (on mutating methods), and `Authorization: Bearer <token>` if stored in Keychain.
2. Wraps `data` and `includeAppState` into an `AGUICallbackEnvelope`:
   `{ event, appId, screenId, schemaVersion, payload, appState, context: { platform, locale, timezone } }`.
3. Decodes the server's `AGUIServerResponse` and applies all directives automatically in order:
   - `imports` → resolves blocking external blocks into cache
   - `state` → shallow-merges into the active screen's state (triggers reactive bindings)
   - `appState` → merges into `$app` shared state (persisting configured keys)
   - `slots` → pushes targeted `{ screen?, templateRef?, screenId?, state?, node? }` updates to named `screenSlot`s
   - `refresh` → omitted = unchanged; `{ interval, ... }` = start/update polling cadence; `null` = stop polling immediately
   - `screen` / `templateRef` / `screenId` (+ `presentation`) → navigates or presents a screen/modal/overlay
   - `actions` (or `action`) → executes client actions (`toast`, `alert`, `navigate`, `pop`, `dismiss`, etc.)
   - `prefetch` → enqueues non-blocking background block prefetching after render

---

## 9. v0.4 Payload-Driven `refresh` & `stopRefresh`

Attach `refresh` to an `AGUIDocument` or `AGUIScreen` (or return it inside an `AGUIServerResponse`) for lifecycle-scoped polling without manual timers:
```json
"refresh": {
  "interval": 3,
  "endpoint": "https://api.example.com/rides/{{$app.activeRideId}}/status",
  "method": "POST",
  "event": "ride.poll",
  "data": { "fromState": ["step"] },
  "includeAppState": ["activeRideId"],
  "stopWhen": "$app.rideCompleted",
  "onlyWhileActive": true
}
```
- `stopWhen` uses the standard AGUI boolean condition syntax (state/`$app` dot-path or `!path` negation; e.g. `"$app.rideCompleted"` or `"!isPolling"`).
- Pauses automatically on `willDeactivate` (when `onlyWhileActive` is `true`, the default) and resumes on `willActivate`.
- When swapping stages via `screenSlot.screenIdBind`, the outgoing stage's `willDeactivate` stops its refresh policy—declare `refresh` on the incoming stage's `AGUIScreen` (or emit it from a callback once mounted) so the active stage owns its polling lifecycle cleanly.
- Stops cleanly when `stopWhen` evaluates truthy, when the server returns `"refresh": null`, or when `{ "type": "stopRefresh" }` executes.

---

## 10. v0.4 Native Feedback, Macros, Prefetch & Security Actions

| Action Type | Key Properties | Behavior |
| :--- | :--- | :--- |
| `toast` | `message`, `style` (`info`\|`success`\|`warning`\|`error`), `duration?` | Non-blocking animated banner at the top of the screen. |
| `alert` | `title`, `message?`, `buttons?: [{ label, role?, action?, actions? }]` | Native SwiftUI alert dialog. |
| `confirm` / `confirmationDialog` | `title`, `message?`, `confirmLabel?`, `cancelLabel?`, `confirmRole?`, `onConfirm?`, `onCancel?` | Native confirmation sheet/dialog with confirm/cancel callbacks. |
| `invokeAction` / `callAction` | `name`, `data?` | Runs a named action macro from `document.actions` or imported `actions` block, binding `data` to `$params.*`. |
| `prefetch` | `blocks: AGUIBlockReference[]` | Enqueues background block prefetching imperatively. |
| `stopRefresh` | *(none)* | Immediately cancels the active screen's declarative `refresh` policy. |
| `setAuthToken` | `tokenKey?` (default `"default"`), `token?` (supports `{{...}}`) or `fromStateKey?` | Stores a bearer token in the Keychain scoped to `document.id`; auto-attached as `Authorization: Bearer ...` on requests **only when `document.networkDomains` is declared and matched** (preventing accidental token leaks to third-party domains). |
| `clearAuthToken` | `tokenKey?` | Removes the stored Keychain token for this mini-app. |
| `openUrl` (alias `openURL`) | `url?` (supports `{{...}}`) or `fromStateKey?`; optional `fallbackUrl?`, `onSuccess?`, `onFailure?` | Imperatively hands off an external `https:`/`http:` URL or custom app deep-link scheme (e.g. `t3-thread://v2/...`, `shortcuts://...`, `mailto:`, `tel:`) directly to iOS/macOS with zero extra taps. Works from client triggers AND server-returned `AGUIServerResponse.actions` (including inside modals/drawers). |

### Imperative External URLs & Deep Links (`openUrl`)
Use `openUrl` when tapping a button, running a macro, or completing a backend `callback` should hand off immediately to another app or Safari—without rendering an extra `link` button:

```json
{
  "type": "openUrl",
  "url": "t3-thread://v2/{{threadId}}",
  "fallbackUrl": "https://t3.example.com/threads/{{threadId}}",
  "onSuccess": [{ "type": "setState", "key": "handoffComplete", "value": true }],
  "onFailure": [{ "type": "toast", "message": "Install the target app to open this link.", "style": "error" }]
}
```

- **Dynamic URL sources:** Provide either `url` (supports `{{...}}` interpolation across local state, `$app.*`, `$item.*`, `$params.*`) or `fromStateKey` (reads a URL string directly from state / `$app.*` / `$item.*`, mirroring `setAuthToken.fromStateKey`).
- **Fallback & error handling:** If the OS cannot open the primary custom scheme (e.g., target app not installed), AGUI automatically attempts `fallbackUrl` when declared. If opening still fails (or is rejected), AGUI runs `onFailure` if provided—or surfaces a default native error toast if `onFailure` is omitted.
- **Security guardrails (shared with `link`):**
  - Dangerous schemes (`javascript:`, `vbscript:`, `data:`, `file:`, `blob:`, `about:`, `applewebdata:`), control characters, raw whitespace, and scheme-less strings are **always blocked** deterministically before OS handoff (and blocked primary schemes never fall back to `fallbackUrl`).
  - `openUrl` is an OS handoff—not a `URLSession` fetch—so it **never** reads `AGUISecureStore` or leaks Keychain auth tokens, and is **not** constrained by `document.networkDomains` (allowing custom schemes like `t3-thread://` alongside strict backend `networkDomains`).

### `networkDomains` Security Allowlist
Declare `"networkDomains": ["my-service.run.app", "*.googleapis.com"]` at the document root to restrict all outbound `callback`, `httpRequest`, `remotePayload`, `remoteSlot`, and block fetches to approved hosts (exact match or wildcard subdomain).

### `inlineScreen` Navigation Destination
In addition to `screen`, `remotePayload` (now supporting `shell` and `cacheBlockId`), and `webView`, `navigate.destination` supports `{ "type": "inlineScreen", "screen": { ... }, "title": "..." }` — commonly returned inside `AGUIServerResponse.actions` for server-constructed ephemeral modals/overlays.
