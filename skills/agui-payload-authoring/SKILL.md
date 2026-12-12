---
name: agui-payload-authoring
description: Author, review, and validate Agent Driven UI (AGUI) v0.3 JSON payloads for iOS and macOS mini-apps (backward-compatible with v0.2). Use whenever creating or editing AGUI documents, screens, styles, artifacts, lists/dataSources, drawers, screenSlots, overlays, matched geometry transitions, permissions, mockServices, reactive JavaScript binders, or running payload validation.
---

# AGUI Payload Authoring Skill (`v0.3`)

## When to Use
Use this skill whenever you need to:
- Author a new AGUI mini-app JSON payload (`schemaVersion: "0.3"` or legacy `"0.2"`) for the AGUI SwiftUI runtime (iOS 17+ / macOS 14+).
- Add or modify embedded `screens`, shared persisted `$app` state, `list`/`table` views with cache-backed `dataSource`, interactive `drawer` + `screenSlot` flows, dimmed `overlay` presentations with `matchedGeometryId` hero morphs, live reactive `map` views, per-mini-app `permissions`, `httpRequest` polling, `mockServices` simulated backends, or reactive `JavaScriptCore` binders.
- Audit or fix an existing AGUI payload before shipping or deploying.

## Authoring Workflow

1. **Design the Document Structure (`schemaVersion: "0.3"`):**
   - Required top-level fields: `"schemaVersion": "0.3"`, `"title"`, and `"root"`.
   - Strongly recommended top-level metadata: `"id"` (stable slug used to namespace persisted `$app` keys and per-mini-app permissions), `"description"`, and `"icon"` (SF Symbol name).
   - Optional top-level sections:
     - `"navigationBarDisplayMode"`: `"automatic"` | `"inline"` | `"large"` | `"hidden"`
     - `"overlayOptions"`: `{ backdropDimming?, dismissOnBackdropTap?, transition?, animation? }`
     - `"state"`: initial screen-local state dictionary
     - `"appState"` + `"persistedAppStateKeys"`: mini-app-wide shared state (`$app.*`) optionally persisted to `UserDefaults` per `document.id`
     - `"styles"`: reusable named styles (inherited and overridable by embedded `screens`)
     - `"artifacts"`: named images/links/documents (inherited and overridable by embedded `screens`)
     - `"lifecycle"`: `{ willActivate?, willDeactivate? }`
     - `"bindings"`: reactive `JavaScriptCore` binders
     - `"screens"`: embedded screens (each has isolated `state`, inherits parent `styles`, `artifacts`, `appState`, `mockServices`, and `permissions`)
     - `"mockServices"` + `"mockServerState"`: in-process HTTP route interceptors for self-contained apps & prototyping
     - `"permissions"`: manifest declarations (e.g. `{ "type": "locationWhenInUse", "purpose": "..." }`) required before requesting OS/mini-app capabilities

2. **Use Only Supported Components, Styles, Actions, and Namespaces:**
   - Never invent unsupported node types (`grid`, `tabs`, `card`, `badge`, etc.)—compose cards and badges with `vstack`/`hstack`/`zstack`, `style`/`styleWhen`, `padding`, `backgroundColor`, `cornerRadius`, `borderColor`, `clipShape`, and `shadow`.
   - Consult the reference sheets before writing complex payloads:
     - [references/components.md](references/components.md) — all containers, interactive drawers, `screenSlot`, views, reactive `map`, `progressView`, universal modifiers (`onTap`, `styleWhen`, `matchedGeometryId`, `transition`, `animation`, `longPressTooltip`, `contextMenu`).
     - [references/lists-and-datasources.md](references/lists-and-datasources.md) — `list`/`table`, cache-backed `AGUIDataSource`, `$item`/`$index` scoping, leading/trailing swipe actions, tooltips, and expandable rows.
     - [references/styles-and-artifacts.md](references/styles-and-artifacts.md) — typography (`caption2`–`largeTitle`), colors & `{{...}}` color interpolation, `shadow`, `clipShape`, `ignoresSafeArea`, `styleWhen`, borders, and artifacts.
     - [references/navigation-and-network.md](references/navigation-and-network.md) — `$app` state, `navigate` (`push`/`modal`/`overlay`), `httpRequest`, `mockServices`, `permissions` & `$location`, `animate`, timers, and lifecycle.
     - [references/javascript-binders.md](references/javascript-binders.md) — reactive binders, imperative JS actions, `$app`/`$item`/`$index`/`$location` access, `{ state, appState, actions }` returns, and `mockServices` handler contract.

3. **Validate Every Payload Before Delivering:**
   Run the bundled stdlib Python validator against your payload(s):
   ```bash
   python3 skills/agui-payload-authoring/scripts/validate_payload.py path/to/payload.json --strict
   ```
   Fix all errors and review every warning until exit code is `0`.

## Built-in Namespaces

| Namespace | Scope | Writable? | Notes |
| :--- | :--- | :--- | :--- |
| `<key>` | Screen-local (`AGUIStateStore`) | Yes (`setState`, `bind`, JS `state`) | Isolated per screen instance (`root`, pushed `screen`, `modal`, `overlay`, `screenSlot`). |
| `$app.<key>` | Mini-app-wide (`AGUIAppStateStore`) | Yes (`setAppState`, `removeAppState`, `setState` with `$app.`, `bind`, JS `appState`) | Shared reactively across every screen and `screenSlot` in the mini-app; keys in `persistedAppStateKeys` persist in `UserDefaults` scoped to `document.id`. |
| `$input.<key>` | Screen activation input | Read-only | Populated from `navigate.data` or `screenSlot.data`. Passed as `input` (3rd arg) in JS scripts. |
| `$item` / `$index` | Current `list` row scope | Read-only | Available inside `list.itemTemplate`, `onItemTap`, `leadingSwipeActions`, `trailingSwipeActions`, `longPressTooltip`, `contextMenu`, and row actions/bindings/interpolation. |
| `$location.<field>` | Live mini-app location | Read-only | Exposes `status`, `authorized`, `miniAppStatus`, `osStatus`, `latitude`, `longitude`, `accuracy`, `heading`, `timestamp`. Coordinates are `null` unless both per-mini-app and OS grants are `authorized`. |

## Critical Runtime Gotchas & Best Practices

- **Strict `id` hygiene:** Always give your document a stable, URL-safe `"id"` (e.g., `"my-mini-app"`). Persisted `$app` keys and per-mini-app permission grants are namespaced by `document.id`.
- **Declare permissions upfront:** Never use `requestPermission`, `startLocationUpdates`, `fetchCurrentLocation`, or `map.showsUserLocation: true` without declaring `{ "type": "locationWhenInUse", "purpose": "..." }` in top-level `document.permissions`.
- **Overlay + Matched Geometry Hero Morphs:** To smoothly morph an element (e.g., a search pill) from Screen A into Screen B, present Screen B with `"presentation": "overlay"` and assign the **exact same** `"matchedGeometryId"` string to the source node on Screen A and destination node on Screen B (both live inside the same shared `@Namespace`). Use `"navigationBarDisplayMode": "hidden"` on full-bleed map/drawer screens.
- **Persistent Map + Multi-Stage Drawer Pattern:** To keep a live interactive `map` continuously mounted while switching steps (e.g., selection → confirmation → live tracking), place the `map` in `drawer.background` and render a `screenSlot` (bound via `screenIdBind` to `$app.activeStep` or local state) inside `drawer.children`. Note: a `screenSlot` renders an embedded screen's `root` inline and runs its own `state`, `lifecycle`, and `bindings` while sharing `$app`, `mockServices`, and `permissions`.
- **SwiftUI `List` Row Styling:** Borders use `.strokeBorder(...)` (inset inside the frame), so full-bleed rows with `rowInsets: { top: 4, leading: 0, bottom: 4, trailing: 0 }` won't clip side borders. For clickable rows with swipe actions or long-press tooltips, prefer `list.onItemTap` over nesting a full-row `button` inside `itemTemplate`.
- **Cache-Backed Search (`dataSource`):** Always use `list.dataSource` when calling a remote search endpoint for a list: incoming responses upsert into `cacheKey` while displayed rows filter synchronously against `queryBind`, guaranteeing fast typing or slow responses never show stale results.
- **Lifecycle Re-Activation & Timers:** `willActivate` runs on mount **and** re-appear after a pushed child pops back; `willDeactivate` cancels all timers, in-flight `httpRequest`s, and active location updates automatically. Write idempotent `willActivate` scripts!
- **JavaScript Sandbox Rules:** `JavaScriptCore` is synchronous—never use `setTimeout`, `setInterval`, `fetch`, `Promise`, or `async/await`. Use `startTimer` for delays/polling (e.g. 4-second status polls) and `httpRequest` for networking.
- **Static `picker` with `segmented` style:** Omit `"placeholder"` on segmented pickers so no extra blank segment appears.
- **Hex Colors:** Always use `#RGB`, `#RRGGBB`, or `#RRGGBBAA` (or named SwiftUI semantic tokens). Dynamic color tokens support `{{...}}` interpolation (e.g., `"foregroundColor": "{{$item.badgeColor}}"`).
