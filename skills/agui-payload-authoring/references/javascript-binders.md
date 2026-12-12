# AGUI v0.3 JavaScript Binders, Actions & Mock Handlers Reference

All JavaScript in AGUI executes inside an isolated, strict-mode `JavaScriptCore` sandbox (`'use strict'`).

---

## 1. Execution Model & Sandbox Rules

- **Strictly synchronous:** There is NO event loop, DOM, `window`, `setTimeout`, `setInterval`, `fetch`, `XMLHttpRequest`, or `Promise` resolution.
  - For delays or periodic polling (e.g., every 4 seconds), use the `startTimer` action (`repeats: true`).
  - For HTTP requests, use `httpRequest` (or `list.dataSource.remote`).
- **Diagnostics:** `console.log(...)`, `console.warn(...)`, and `console.error(...)` forward to the host JS Logs inspector.
- **Exception isolation:** Syntax or runtime errors are caught, logged, and never crash the app.

---

## 2. Reactive Binders (`document.bindings` / `screen.bindings`)

```json
{
  "id": "compute-summary",
  "type": "javascript",
  "inputs": ["selectedTierId", "$app.savedHome"],
  "script": "const tier = (state.tiers || []).find(t => t.id === inputs.selectedTierId); const home = inputs['$app.savedHome'] || (state.$app && state.$app.savedHome); return { state: { summaryTitle: tier ? tier.name : (home ? home.name : 'Choose an option') } };"
}
```

- **Function signature:** `(inputs, state, input)`
  - `inputs`: Dictionary mapping each declared key/path in `binding.inputs` (using the exact string key, e.g. `inputs["$app.savedHome"]` for `"$app.savedHome"`) to its resolved current value (`null` if missing).
  - `state`: Current screen-local state dictionary, plus:
    - `state.$app` — mini-app shared app state object (when non-empty; e.g. `state.$app.savedHome`)
    - `state.$location` — current location status & coordinates object (when synced)
  - `input`: Screen activation input dictionary (`$input` from `navigate.data` or `screenSlot.data`).
- **Triggering:**
  - All reactive binders run once on screen activation (after `willActivate`).
  - Thereafter, a binder re-runs whenever any key in `inputs` (or its parent path, or any `$app.*` key when `"$app"` is listed) changes.
  - Up to 16 cascade passes are allowed before cycle protection halts with a warning; no-op writes are suppressed automatically.
- **Shorthand `output` mode:** If `"output": "myKey"` (or `"output": "$app.myKey"`) is set, return a plain value directly (`return true;`) instead of `{ state, appState, actions }`.

---

## 3. Imperative JavaScript Actions (`type: "javascript"` / `"js"`)

```json
{
  "type": "javascript",
  "id": "save-shortcut",
  "inputs": ["$item"],
  "script": "const item = inputs.$item; if (!item) return {}; return { appState: { savedHome: { id: item.id, name: item.name, address: item.address, latitude: item.latitude, longitude: item.longitude } }, actions: [{ type: 'dismiss' }] };"
}
```

- Executed on demand inside `button.action`, `node.onTap`, `list.onItemTap`, `leadingSwipeActions`, `trailingSwipeActions`, `longPressTooltip`, `contextMenu`, `textField.onSubmit`, `httpRequest.onSuccess`/`onError`, `startTimer`, or `lifecycle`.
- **Row Scope (`$item` / `$index`):** When fired from inside a `list` row (tap, swipe action, tooltip, menu, or row button), `state.$item` and `state.$index` are automatically injected into `state` (and can also be requested in `inputs`).
- **Omitting `inputs`:** If `inputs` is omitted on an imperative JS action, `inputs` defaults to the full `state` snapshot (including `$app`, `$location`, `$item`, `$index`).

---

## 4. Structured Return Contract (Binders & JS Actions)

When `output` is **not** set, return either `undefined` (no-op) or a plain object with any subset of:

| Return Key | Type | Effect |
| :--- | :--- | :--- |
| `state` | `object` | Merges key-value pairs into screen-local `AGUIStateStore`. Any key prefixed with `"$app."` also routes to `$app`! |
| `appState` | `object` | Merges key-value pairs directly into mini-app-wide `$app` (`AGUIAppStateStore`, persisting any key in `persistedAppStateKeys`). |
| `action` | `AGUIAction` | Single action to execute after state updates apply. |
| `actions` | `AGUIAction[]` | Ordered array of actions to execute after state updates apply. |

**Tip:** Inside JS actions, you can emit `{ type: "animate", animation: "snappy", actions: [...] }`, `{ type: "httpRequest", ... }`, `{ type: "navigate", ... }`, `{ type: "startTimer", ... }`, `{ type: "dismiss" }`, `{ type: "popToRoot" }`, etc.

---

## 5. Mock Service Handlers (`mockServices`)

Mock endpoints run in their **own dedicated mini-app `JavaScriptCore` context** (separate from screen binders), with persistent in-memory `serverState` initialized from `document.mockServerState`.

- **Function signature:** `(request, serverState)`
  - `request`:
    - `request.method`: `"GET" | "POST" | "PUT" | "PATCH" | "DELETE"`
    - `request.url`: Full resolved URL string
    - `request.path`: URL path (e.g., `"/orders/ord-100/status"`)
    - `request.params`: Captured `:param` path parameters (e.g., `{ orderId: "ord-100" }`)
    - `request.query`: Parsed query string parameters (string, or array if repeated)
    - `request.headers`: Request HTTP headers dictionary
    - `request.body`: Parsed JSON request body (or `{}` if empty)
  - `serverState`: Mutable JSON object persisted across all mock HTTP calls within the mini-app session.

- **Mutating `serverState`:** You may mutate `serverState` directly in place (`serverState.counter += 1;`) **or** return an updated `serverState` inside an explicit response envelope.

- **Return Value:**
  1. **Plain JSON body (status `200`):** Return any JSON object/array/primitive directly—e.g. `return { items: filtered, status: "active" };`.
     *(Note: A plain object containing `"status": "en_route"` alongside other keys is treated as a regular 200 JSON body, NOT an HTTP envelope!)*
  2. **Explicit HTTP envelope:** Return an object whose keys are strictly a subset of `{"status", "headers", "body", "serverState"}` (with numeric HTTP `status` if returning only `status`):
     ```js
     return {
       status: 201,
       headers: { "X-Mock-Source": "local" },
       body: { id: createdId, state: "pending" }
     };
     ```
  - Returning a non-2xx numeric `status` (e.g., `404` or `400`) triggers `httpRequest.onError` and writes `statusCodeKey` / `errorKey`, matching real `URLSession` behavior.
