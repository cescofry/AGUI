# AGUI v0.2 Navigation, Network, Lifecycle & Timers Reference

## Embedded Screens (`document.screens`)

Define secondary screens in the top-level `"screens"` dictionary keyed by `screenId`:

```json
"screens": {
  "details": {
    "title": "Car Details",
    "state": { "secondsRemaining": 60, "offersExpired": false },
    "styles": {},
    "artifacts": {},
    "lifecycle": {
      "willActivate": [],
      "willDeactivate": []
    },
    "bindings": [],
    "root": { "type": "scroll", "children": [] }
  }
}
```

- Each screen owns an **isolated `AGUIStateStore`** (parent state is never implicitly shared).
- Each screen inherits `document.styles`, `document.artifacts`, and `document.screens` (so a pushed or modal screen can navigate to any other screen in the payload).

---

## Navigation Actions

### `navigate`
```json
{
  "type": "navigate",
  "presentation": "push",
  "destination": { "type": "screen", "screenId": "details", "title": "Optional Title Override" },
  "data": {
    "fromState": ["brand", "car"],
    "static": { "origin": "startForm" }
  }
}
```

- `presentation`: `"push"` (default) | `"modal"` (sheet wrapped in its own `NavigationStack` with a Close button)
- `data` (optional):
  - `fromState`: either a string array `["brand", "car"]` (copies keys with same names) OR an object map `{ "targetKey": "sourceStatePath" }` (supports dot-paths like `"submission.email"`).
  - `static`: object of literal `AGUIValue`s (string values containing `{{...}}` are interpolated against the source screen's state). `fromState` overrides `static` on key collision.

### Destinations (`destination.type`)

1. **Embedded screen (`"screen"`):**
   ```json
   { "type": "screen", "screenId": "details", "title": "Optional Override" }
   ```
2. **Remote payload (`"remotePayload"`):**
   Navigates **immediately** to a loading view (`ProgressView`), fetches the JSON document asynchronously via `AGUINetworkController`, and displays an error + Retry view on failure.
   ```json
   {
     "type": "remotePayload",
     "url": "https://example.com/screens/report-received.json",
     "method": "GET",
     "headers": { "X-Client": "AGUI" },
     "encoding": "automatic",
     "title": "Report Received"
   }
   ```
   - `url`: absolute `http`/`https` URL or relative path (resolved against the parent payload's source URL). Supports `{{...}}` interpolation.
   - `method`: `"GET"` (default), `"POST"`, `"PUT"`, `"PATCH"`, `"DELETE"`.
   - `encoding`: `"automatic"` (query params for `GET`/`DELETE`, JSON body for `POST`/`PUT`/`PATCH`), `"query"`, or `"jsonBody"`.
   - **Query parameter serialization (`GET` / `encoding: "query"`):** scalars serialize via `displayString`, `null` values are omitted, arrays emit repeated query items (`key=a&key=b`), and objects serialize as compact sorted-key JSON strings.
   - `data` is **both** encoded into the HTTP request **and** injected into the loaded remote document's `$input` / `willActivate` `input`.
   - **Important for static JSON hosts (e.g., GitHub Raw, S3, CDN):** Use `"method": "GET"` because static hosts reject `POST`.
3. **In-app WebView (`"webView"`):**
   Pushes or presents a native `WKWebView` with loading progress bar, reload, error/retry, and Open in Safari toolbar button.
   ```json
   {
     "type": "webView",
     "url": "{{carvanaURL}}",
     "title": "Carvana Deals"
   }
   ```
   - Supports `{{...}}` interpolation in `url` and `title`. Any `data` provided is safely appended as URL query items via `URLComponents`.

### Stack & Modal Dismissal Actions
- `{ "type": "pop" }` — Pops the top pushed screen (or dismisses the modal if at the modal's root).
- `{ "type": "dismiss" }` — Dismisses the active modal (or pops / closes the mini-app root).
- `{ "type": "popToRoot" }` — Pops all pushed screens back to the root of the current stack.

---

## Passing Data (`$input`) & Lifecycle (`willActivate` / `willDeactivate`)

When a screen appears (both on initial mount **and** whenever it re-appears after a pushed child screen such as a `webView` pops back):
1. Received navigation `data` is seeded immediately into `state["$input"]` (so `{{$input.brand}}` renders on frame 1 with no flicker).
2. `lifecycle.willActivate` runs (accepts either a single `AGUIAction` object or an `[AGUIAction]` array). Inside JS actions, received data is passed as the 3rd argument `input`.
   - **Tip for screens with timers that also push child screens:** Because `willDeactivate` cancels timers when pushing a child screen and `willActivate` runs again upon returning, write `willActivate` JS idempotently (e.g. preserve `state.secondsRemaining` instead of blindly resetting to `60` if already initialized).
3. All reactive `bindings` evaluate once to compute initial derived state.

When a screen disappears (popped, dismissed, or covered by a pushed screen):
1. `lifecycle.willDeactivate` runs.
2. **All active timers** on that screen are automatically cancelled so they never leak or fire in the background.

---

## Built-In State & Timer Actions

| Action `type` | Properties | Behavior |
| :--- | :--- | :--- |
| `setState` | `key`, `value` | Sets `state[key] = value` (any `AGUIValue`) |
| `increment` | `key`, `amount?` (default `1`) | Adds `amount` (can be negative, e.g. `-1` for countdowns) |
| `toggle` | `key` | Flips boolean `state[key]` |
| `resetState` | — | Restores initial screen state (preserving `$input`) and re-evaluates bindings |
| `sequence` | `actions` | Executes actions sequentially |
| `startTimer` | `id`, `interval` (or `delay`), `repeats?` (default `false`), `action` or `actions` | Starts/replaces named timer; minimum interval `0.01s`; auto-cancelled on `willDeactivate` |
| `cancelTimer` | `id` | Cancels named timer |
| `javascript` | `id?`, `inputs?`, `script`, `output?` | Executes imperative JS (see [javascript-binders.md](./javascript-binders.md)) |
| `custom` | `name`, `payload?` | Dispatches to host-registered Swift `AGUIActionRegistry` handler |
