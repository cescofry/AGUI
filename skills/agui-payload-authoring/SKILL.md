---
name: agui-payload-authoring
description: Author, review, and validate Agent Driven UI (AGUI) v0.4 JSON payloads, externalized blocks, and server responses for iOS and macOS mini-apps (backward-compatible with v0.2 and v0.3), and file GitHub feature-request or bug tickets to cescofry/AGUI when required library functionality is missing. Use whenever creating or editing AGUI documents, screens, external blocks (imports/prefetch), reusable blockRef components, action macros, instant skeleton shells, tabs, remoteSlot, callback directives, payload-driven refresh, styles, artifacts, lists/dataSources, drawers, screenSlots, overlays, permissions, mockServices, or reactive JavaScript binders.
---

# AGUI Payload Authoring Skill (`v0.4`)

## When to Use
Use this skill whenever you need to:
- Author a new AGUI mini-app JSON payload (`schemaVersion: "0.4"`, or legacy `"0.3"` / `"0.2"`) for the AGUI SwiftUI runtime (iOS 17+ / macOS 14+).
- Build **native-first, zero-wait** client apps powered by a real backend (Cloud Run, n8n, or any HTTP/JSON server) using externalized cacheable `imports` + post-render `prefetch`, instant `$input`-hydrated `shell` views with `skeleton` shimmer, stateless `callback` actions, server-controlled `refresh`, and `tabs`.
- Add or modify embedded `screens`, reusable `blocks` (`blockRef`), named `actions` macros (`invokeAction`), `remoteSlot`, pull-to-refresh (`onRefresh`), `toast`/`alert`/`confirm` feedback, imperative `openUrl` deep-link/HTTPS handoffs, `networkDomains` & Keychain auth tokens, `list`/`table` with `dataSource`, `drawer` + `screenSlot`, `overlay` + `matchedGeometryId`, live `map`, `permissions`, `mockServices`, or `JavaScriptCore` binders.
- Audit or validate documents, standalone blocks (`--block`), screen fragments (`--screen`), or server directive responses (`--response`).
- Report missing native components, style modifiers, actions, bindings, or runtime bugs directly to `https://github.com/cescofry/AGUI/issues` so the AGUI library can be expanded.

> **Building a live backend alongside the app?** Pair this skill with [`agui-backend-authoring`](../agui-backend-authoring/SKILL.md) for the wire protocol, Cloud Run & n8n patterns, ETag `304` block hosting, and headless contract testing.

## Authoring Workflow

1. **Design Native-First (`schemaVersion: "0.4"`):**
   - Required top-level fields: `"schemaVersion": "0.4"`, `"title"`, and `"root"`.
   - Strongly recommended top-level metadata: `"id"` (stable slug used to namespace persisted `$app` keys, Keychain auth tokens, block caches, and per-mini-app permissions), `"description"`, and `"icon"` (SF Symbol name).
   - **Native-First Rule:** Keep the boot screen and hot navigation shells local or warmed via `prefetch` so the UI opens at **0ms**. Never let a v0.4 `remotePayload` navigation fall back to a generic spinner—always provide a minimal `shell` (pre-populated with `{{$input.*}}` + `skeleton` nodes) and/or a pre-cached `cacheBlockId`.
   - Optional top-level sections:
     - `"navigationBarDisplayMode"`: `"automatic"` | `"inline"` | `"large"` | `"hidden"`
     - `"overlayOptions"`: `{ backdropDimming?, dismissOnBackdropTap?, transition?, animation? }`
     - `"networkDomains"`: allowlist of hostnames (supports `*.example.com` wildcards) for runtime network enforcement
     - `"imports"`: array of blocking external `AGUIBlockReference`s (`styles`, `artifacts`, `actions`, `node`, `screen`) resolved before render and cached persistently in `AGUIBlockCache`
     - `"prefetch"`: array of non-blocking post-render `AGUIBlockReference`s (`high` | `normal` | `low` priority) warmed in the background after initial render
     - `"blocks"`: document-local reusable `AGUINode` map rendered via `blockRef` (with `$props.*`)
     - `"actions"`: document-local named action macro map invoked via `invokeAction` (with `$params.*`)
     - `"refresh"`: declarative polling policy (`interval`, `endpoint`, `stopWhen`, `onlyWhileActive`) controllable by the server (`"refresh": null` stops polling)
     - `"state"`: initial screen-local state dictionary
     - `"appState"` + `"persistedAppStateKeys"`: mini-app-wide shared state (`$app.*`) optionally persisted to `UserDefaults` per `document.id`
     - `"styles"`: reusable named styles (local declarations override imported style blocks)
     - `"artifacts"`: named images/links/documents (local declarations override imported artifact blocks)
     - `"lifecycle"`: `{ onMount?, willActivate?, willDeactivate? }`
     - `"bindings"`: reactive `JavaScriptCore` binders
     - `"screens"`: embedded screens (each may also declare its own `imports`, `prefetch`, `refresh`, `state`, `styles`, `artifacts`, `lifecycle`, `bindings`)
     - `"mockServices"` + `"mockServerState"`: in-process HTTP route interceptors for offline prototyping (omit when backed by a real Cloud Run / n8n backend)
     - `"permissions"`: manifest declarations (e.g. `{ "type": "locationWhenInUse", "purpose": "..." }`)

2. **Use Only Supported Components, Styles, Actions, and Namespaces:**
   - Supported node types include all v0.3 primitives **plus** v0.4 additions: `tabs` (`tabView`), `skeleton` (`shimmer`), `blockRef` (`componentRef`), and `remoteSlot` (or `screenSlot` with `url`). Never invent unsupported types (`grid`, `card`, `badge`, etc.)—compose cards and badges with `vstack`/`hstack`/`zstack` (or externalize them as reusable `blocks` referenced via `blockRef`).
   - Consult the reference sheets before writing complex payloads:
     - [references/blocks-and-shells.md](references/blocks-and-shells.md) — externalized `imports`, post-render `prefetch`, `blocks`/`blockRef`, `actions`/`invokeAction`, 3-tier zero-wait `shell`s, and `AGUIBlockCache` / ETag semantics.
     - [references/components.md](references/components.md) — all containers, `tabs`, `skeleton`, `blockRef`, `remoteSlot`, `drawer`, `screenSlot`, `onRefresh`, reactive `map`, `progressView`, and universal modifiers.
     - [references/lists-and-datasources.md](references/lists-and-datasources.md) — `list`/`table`, cache-backed `AGUIDataSource`, `$item`/`$index` scoping, pull-to-refresh, swipe actions, tooltips, and expandable rows.
     - [references/styles-and-artifacts.md](references/styles-and-artifacts.md) — typography (`caption2`–`largeTitle`), colors & `{{...}}` color interpolation, `shadow`, `clipShape`, `ignoresSafeArea`, `styleWhen`, borders, and artifacts.
     - [references/navigation-and-network.md](references/navigation-and-network.md) — `$app` state, `navigate` (`push`/`modal`/`overlay`, `screen`/`inlineScreen`/`remotePayload`/`webView`), stateless `callback` + `AGUIServerResponse`, `refresh`/`stopRefresh`, `toast`/`alert`/`confirm`, `openUrl` external links & custom app deep links, `networkDomains` & Keychain auth tokens, `httpRequest`, `mockServices`, `permissions` & `$location`, `animate`, timers, and lifecycle (`onMount`/`willActivate`/`willDeactivate`).
     - [references/javascript-binders.md](references/javascript-binders.md) — reactive binders, imperative JS actions, `$app`/`$item`/`$index`/`$location` access, `{ state, appState, actions }` returns, and `mockServices` handler contract.

3. **Validate Every Payload, Block, and Server Response Before Delivering:**
   Run the bundled stdlib Python validator:
   ```bash
   # Full AGUI document (v0.2 / v0.3 / v0.4)
   python3 skills/agui-payload-authoring/scripts/validate_payload.py --strict path/to/payload.json

   # Standalone external block JSON (auto-detect or styles|artifacts|actions|node|screen)
   python3 skills/agui-payload-authoring/scripts/validate_payload.py --strict --block auto path/to/block.json

   # Standalone AGUIServerResponse directive JSON
   python3 skills/agui-payload-authoring/scripts/validate_payload.py --strict --response path/to/response.json

   # Standalone AGUIScreen fragment JSON
   python3 skills/agui-payload-authoring/scripts/validate_payload.py --strict --screen path/to/screen.json
   ```
   Fix all errors and warnings until exit code is `0`.

## Built-in Namespaces

| Namespace | Scope | Writable? | Notes |
| :--- | :--- | :--- | :--- |
| `<key>` | Screen-local (`AGUIStateStore`) | Yes (`setState`, `bind`, JS `state`, server `response.state`) | Isolated per screen instance (`root`, pushed `screen`, `modal`, `overlay`, `screenSlot`, `remoteSlot`). |
| `$app.<key>` | Mini-app-wide (`AGUIAppStateStore`) | Yes (`setAppState`, `removeAppState`, `setState` with `$app.`, `bind`, JS `appState`, server `response.appState`) | Shared reactively across every screen and slot; keys in `persistedAppStateKeys` persist in `UserDefaults` scoped to `document.id`. |
| `$input.<key>` | Screen activation input | Read-only | Populated from `navigate.data`, `screenSlot.data`, `remoteSlot.data`, or `tab.data`. Available immediately inside 0ms `shell` views! Passed as `input` (3rd arg) in JS scripts. |
| `$props.<key>` | `blockRef` component props | Read-only | Passed via `blockRef.props` (values are interpolated before binding into the referenced node block). |
| `$params.<key>` | `invokeAction` macro params | Read-only | Passed via `invokeAction.data` into named action macros defined in `document.actions` or imported `actions` blocks. |
| `$item` / `$index` | Current `list` row scope | Read-only | Available inside `list.itemTemplate`, `onItemTap`, `leadingSwipeActions`, `trailingSwipeActions`, `longPressTooltip`, `contextMenu`, and row actions/bindings/interpolation. |
| `$location.<field>` | Live mini-app location | Read-only | Exposes `status`, `authorized`, `miniAppStatus`, `osStatus`, `latitude`, `longitude`, `accuracy`, `heading`, `timestamp`. Coordinates are `null` unless both per-mini-app and OS grants are `authorized`. |

## Critical Runtime Gotchas & Best Practices

- **Strict `id` hygiene:** Always give your document a stable, URL-safe `"id"` (e.g., `"city-cab-v04"`). Persisted `$app` keys, Keychain auth tokens, block cache namespaces, and per-mini-app permissions are scoped by `document.id`.
- **Minimize over-the-wire JSON:** Externalize shared `styles`, `artifacts`, `actions`, repeated `node` cards, and secondary `screen` templates into versioned blocks (`imports` for critical first-paint blocks, `prefetch` for next-step blocks). On dynamic `callback` / `refresh` turns, return state-only `AGUIServerResponse` deltas (`{ "aguiResponse": "0.4", "state": {...} }`) instead of re-sending UI trees.
- **Zero-Wait Remote Transitions:** On every v0.4 `remotePayload` navigation (or `remoteSlot` / remote `tab`), always attach a `shell` (referencing a local screen or inline `skeleton` tree pre-filled with `{{$input.*}}`) and/or a `cacheBlockId` warmed via `prefetch`. The validator warns on v0.4 `remotePayload` destinations missing both `shell` and `cacheBlockId`.
- **`onMount` vs `willActivate`:** Use `lifecycle.onMount` for one-time screen bootstrap (runs once per screen instance, e.g. initial `callback` load or `prefetch`); use `willActivate` for idempotent logic that should also re-run when returning from a pushed child screen. `willDeactivate` automatically pauses `refresh` timers, cancels `startTimer`, in-flight `httpRequest`/`callback` calls, and stops location updates.
- **No Polling Loops in JS — Use `refresh`:** For live status updates (driver ETA, order tracking), prefer declarative `refresh: { interval, endpoint, stopWhen, onlyWhileActive }` over manual `startTimer` + `httpRequest` loops. The server can dynamically adjust cadence (`"refresh": { "interval": 15, ... }`) or halt polling cleanly with `"refresh": null`.
- **Declare permissions upfront:** Never use `requestPermission`, `startLocationUpdates`, `fetchCurrentLocation`, or `map.showsUserLocation: true` without declaring `{ "type": "locationWhenInUse", "purpose": "..." }` in top-level `document.permissions`.
- **Overlay + Matched Geometry Hero Morphs:** Present Screen B with `"presentation": "overlay"` and assign the exact same `"matchedGeometryId"` string to source and destination nodes. Use `"navigationBarDisplayMode": "hidden"` on full-bleed map/drawer screens.
- **Persistent Map + Multi-Stage Drawer Pattern:** Place the `map` in `drawer.background` and render a `screenSlot` (bound via `screenIdBind`) inside `drawer.children` so the map stays mounted across stages while each step has isolated state/lifecycle/refresh.
- **SwiftUI `List` Row Styling & Keyboard Dismissal:** Prefer `list.onItemTap` over nesting a full-row `button` inside `itemTemplate`. Scrolling (`scroll`/`list`), tapping buttons/tabs/rows, or submitting `textField` automatically dismisses the iOS keyboard.
- **Cache-Backed Search (`dataSource`):** Use `list.dataSource` for live search so incoming remote results upsert into `cacheKey` while displayed rows filter synchronously against `queryBind`.
- **JavaScript Sandbox Rules:** `JavaScriptCore` is synchronous—never use `setTimeout`, `setInterval`, `fetch`, `Promise`, or `async/await`.
- **Static `picker` with `segmented` style:** Omit `"placeholder"` on segmented pickers so no extra blank segment appears.
- **Hex Colors:** Always use `#RGB`, `#RRGGBB`, or `#RRGGBBAA` (or named SwiftUI semantic tokens). Dynamic color tokens support `{{...}}` interpolation.

## Requesting Missing Library Features (GitHub Tickets)

When building an AGUI app and you encounter a genuine capability gap in the AGUI library (for example: a missing native component like `chart`, `camera`, `videoPlayer`, or `grid`; a missing style modifier like `blur` or `gradient`; a missing action like `shareSheet`, `hapticFeedback`, or `biometricAuth`; or a runtime/validator bug), **file a feature-request ticket to `cescofry/AGUI`** rather than silently dropping the requirement or inventing invalid node types.

### Ticket-Filing Rules
1. **Verify it is genuinely missing first:** Check `references/*.md` and `schema/agui.schema.json` to make sure the feature does not already exist under another name (e.g., `toggle` vs `switch`, `drawer` vs `bottomSheet`, `blockRef` vs `component`, `tabs` vs `tabBar`).
2. **Never block the user's app:** Deliver the best working AGUI v0.4 workaround (such as composing `vstack`/`hstack`/`zstack`, using `blockRef`, or embedding `webView`) alongside filing the ticket, and note the workaround in the ticket.
3. **Avoid duplicates:** Always search existing open issues on `cescofry/AGUI` first. If an open ticket already covers the gap, add your use case as a comment (`--comment-issue <number>`) instead of opening a duplicate.
4. **Never include secrets or private data:** Strip API keys, tokens, customer data, and internal URLs before submitting.
5. **Report back clearly:** Include the created GitHub issue URL (or the pre-filled submission URL if running without GitHub credentials) in your final response to the user.

### Using the Bundled Ticket Helper (`scripts/file_feature_request.py`)
The script uses Python 3 stdlib only, searches open issues automatically before creating, authenticates via `GITHUB_TOKEN`, `GH_TOKEN`, or an authenticated `gh` CLI (`gh auth token`), and falls back cleanly to a pre-filled GitHub web URL when unauthenticated:

```bash
# 1. Search existing open issues on cescofry/AGUI
python3 scripts/file_feature_request.py --search "videoPlayer"

# 2. Preview / dry-run a structured feature request
python3 scripts/file_feature_request.py \
  --title "Native videoPlayer component" \
  --area component \
  --summary "Need inline native video playback with play/pause state binding." \
  --use-case "Building a fitness workout mini-app with exercise demo clips." \
  --workaround "Currently opening a modal webView, which breaks inline layout." \
  --proposed-json '{"type":"videoPlayer","url":"https://...","autoplay":false,"isPlayingBind":"playing"}' \
  --skill agui-payload-authoring \
  --dry-run

# 3. File the ticket (drop --dry-run; automatically blocks with exit code 2 if duplicates exist)
python3 scripts/file_feature_request.py \
  --title "Native videoPlayer component" \
  --area component \
  --summary "Need inline native video playback with play/pause state binding." \
  --use-case "Building a fitness workout mini-app with exercise demo clips." \
  --workaround "Currently opening a modal webView, which breaks inline layout." \
  --proposed-json '{"type":"videoPlayer","url":"https://...","autoplay":false,"isPlayingBind":"playing"}' \
  --skill agui-payload-authoring

# 4. If a matching open issue already exists (e.g. #12), add a +1 use-case comment instead
python3 scripts/file_feature_request.py \
  --comment-issue 12 \
  --summary "Also needed for an inline workout demo player." \
  --skill agui-payload-authoring
```

- Valid `--area` values: `component`, `style`, `action`, `navigation`, `state-binding`, `runtime`, `backend-protocol`, `validator`, `docs`, `other`.
- Valid `--type` values: `enhancement` (default), `bug`, `documentation`.
- If your agent harness provides a native GitHub MCP tool instead of shell credentials, follow the exact same template and deduplication rules targeting repository `cescofry/AGUI`.
