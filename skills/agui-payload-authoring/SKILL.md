---
name: agui-payload-authoring
description: Author and validate self-contained AGUI (Agent Driven UI) v0.2 JSON payloads for native SwiftUI iOS/macOS rendering, including layouts, form controls, styles, artifacts, push/modal/remote/WebView navigation, lifecycle hooks, timers, and JavaScriptCore reactive/imperative binders. Use whenever asked to design, generate, edit, or debug an AGUI app or screen JSON payload.
---

# AGUI Payload Authoring (`schemaVersion: "0.2"`)

AGUI (**Agent Driven UI**) renders native SwiftUI mini-apps directly from declarative JSON payloads. Each payload runs inside an isolated `AGUINavigationContainer` with its own `NavigationStack`, isolated per-screen `AGUIStateStore`, `AGUINetworkController`, and sandboxed `JavaScriptCore` engine.

## Workflow (Follow in Order)

1. **Plan the screen graph & state:**
   - Identify the root screen (`root`) and any embedded secondary screens (`screens.<screenId>`), remote screens (`remotePayload`), and external web pages (`webView`).
   - List each screen's isolated `state` keys (using JSON scalars, arrays, objects, or `null`) and what navigation `data` passes between screens.
2. **Consult the bundled references as needed:**
   - Views, containers, controls, and properties → [references/components.md](./references/components.md)
   - Styles, colors, padding, and artifacts → [references/styles-and-artifacts.md](./references/styles-and-artifacts.md)
   - Push/modal navigation, remote payloads, `$input`, `willActivate`/`willDeactivate`, and timers → [references/navigation-and-network.md](./references/navigation-and-network.md)
   - Reactive `bindings` and imperative `javascript` actions (`JavaScriptCore`) → [references/javascript-binders.md](./references/javascript-binders.md)
   - Machine-readable schema → [schema/agui.schema.json](./schema/agui.schema.json)
   - Golden working examples → [examples/validated-form.json](./examples/validated-form.json) and [examples/blind-car-finder-app.json](./examples/blind-car-finder-app.json)
3. **Author the JSON payload(s):**
   - Always set `"schemaVersion": "0.2"`, a unique `"id"`, a user-facing `"title"`, and a `"root"` node (wrap tall forms/screens in `"type": "scroll"`).
   - Define reusable `"styles"` at the document root; embedded `screens` automatically inherit and can override root `styles` and `artifacts`.
4. **Validate before returning:**
   - Run the zero-dependency validator script on every JSON file you produce:
     ```bash
     python3 scripts/validate_payload.py --strict <payload.json>
     ```
   - Fix every reported error and warning before delivering the payload.

## Top-Level Payload Structure

```json
{
  "schemaVersion": "0.2",
  "id": "unique-mini-app-id",
  "title": "App Title",
  "description": "Short summary shown in the launcher card.",
  "icon": "sparkles",
  "state": {},
  "styles": {},
  "artifacts": {},
  "lifecycle": {
    "willActivate": [],
    "willDeactivate": []
  },
  "bindings": [],
  "screens": {},
  "root": { "type": "scroll", "children": [] }
}
```

## Essential Rules & Gotchas

- **State isolation:** Every screen (`root`, each `screens[id]`, and each loaded `remotePayload`) has its own independent `AGUIStateStore`. Pass values explicitly via `navigate.data` (`fromState` + `static`).
- **Reading passed data:** Received navigation data is available immediately as `{{$input.key}}` (and nested `{{$input.obj.field}}`) in templates/conditions, and as the 3rd JS argument `input` in `willActivate`, `bindings`, and `javascript` actions.
- **Template interpolation:** `{{key}}`, `{{nested.path}}`, `{{items.0}}`, and `{{$input.key}}` work in `text`, `button.label`, `toggle.label`, `textField.placeholder`/`label`, `textArea.placeholder`, `picker.label`/`placeholder`/option labels, `image.url`/`systemName`, `link.url`, `webView.url`, `navigate.destination.url`/`title`/`headers`, and `navigate.data.static` strings. Unknown keys stay verbatim as `{{key}}`—always initialize referenced keys in `state` or `willActivate`.
- **Conditions (`visibleWhen` & `disabledWhen`):** Available on **every** node (including containers like `vstack`/`hstack`/`scroll`). Accepts `"stateKey"`, `"nested.path"`, or negated `"!stateKey"`. Truthiness: `false`, `0`, `""`, `null`, `[]`, `{}` are falsy; everything else is truthy.
- **Unselected `picker` state:** If a picker starts unselected (e.g. gating a Submit button), set its initial state to `""` and supply `"placeholder": "Select…"` on the `picker`. For dynamic options computed in JS, bind `"optionsBind": "myOptionsArray"`.
- **JavaScript binder return contract:**
  - Scripts receive `(inputs, state, input)` in `"use strict"` mode inside `JavaScriptCore`.
  - If `"output": "targetKey"` is specified, `return` the plain JSON value for `targetKey`.
  - If `"output"` is omitted, `return { state: { ... }, actions: [ ... ] }` (or `return;` for a no-op).
  - Never perform network I/O or DOM calls inside JS; emit declarative `actions` (`navigate`, `startTimer`, `cancelTimer`, `pop`, `dismiss`, `custom`, etc.) instead.
- **Timers:** Always use `startTimer` / `cancelTimer` actions (not JS `setTimeout`/`setInterval`, which do not exist in `JavaScriptCore`). Timers cancel automatically on `willDeactivate` / screen exit.
- **Remote payloads on static hosts:** If a `remotePayload` URL points to a static JSON host (such as GitHub Raw or CDN), set `"method": "GET"` so the server returns `200 OK`; `data` is sent as query parameters AND still injected into the remote document's `$input` / `willActivate` `input`.
- **No invented types:** Only use node types, action types, style tokens, and enum values listed in `references/` and `schema/agui.schema.json`.
