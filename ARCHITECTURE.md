# AGUI Architecture & Design Decisions

This document captures the architectural structure, key tradeoffs, CI constraints, and planned roadmap hooks for **AGUI (Agent Driven UI) v0.3**.

---

## 1. High-Level Layers

| Layer | Location | Responsibility |
| :--- | :--- | :--- |
| **Model** | `Packages/AGUI/Sources/AGUI/Model/` | Pure `Codable`/`Equatable`/`Sendable` AST split by domain: `AGUIDocument`, `AGUIScreen`, `AGUINode`, `AGUIControlModels`, `AGUIMapModels`, `AGUIStyle`, `AGUIAnimation`, `AGUIArtifact`, `AGUIValue`, `AGUIAction`, `AGUIBinding`, `AGUILifecycle`, `AGUINavigation`, `AGUIDataSource`, `AGUIMockService`, and `AGUIPermission`. |
| **Runtime** | `Packages/AGUI/Sources/AGUI/Runtime/` | Live execution: `AGUIStateStore` (split across `+Actions`, `+Location`, `+Bindings`), `AGUIAppStateStore` (`$app` + namespaced `UserDefaults`), `AGUIEvaluationScope` (`$item`/`$index`), `AGUIDataSourceController`, `AGUIRequestScheduler`, `AGUIMockServiceNetworkController` (`wrapIfNeeded`), `AGUIPermissionManager` & `AGUILocationService`, `AGUITimerScheduler`, `AGUIJavaScriptEngine`, `AGUINavigationController`, `AGUINetworkController`, `AGUIActionRegistry`, `AGUICoder`, `AGUIDateCodec`. |
| **Renderer** | `Packages/AGUI/Sources/AGUI/Renderer/` | Cross-platform SwiftUI views (iOS 17+ / macOS 14+): `AGUINavigationContainer`, `AGUIRootView`, `AGUIRemotePayloadView`, `AGUINodeView`, `AGUIListView`, `AGUIDrawerView`, `AGUIScreenSlotView`, `AGUIMatchedGeometry`, `AGUIControlViews`, `AGUIWebView`, `AGUIMapView`, `AGUIArtifactImageView`, `AGUIStyleModifier`. |
| **Host Sample App** | `AGUI-Samples/` | Multi-payload launcher grid (`ContentView`, `PayloadLibraryStore`, `PayloadInspectorSheet`, `ImportPayloadURLSheet`) hosting each payload as an isolated mini-app with multi-select bulk deletion, a live `JSON` / `Network` / `JS Logs` / `Perms` inspector, and per-card permission reset. |
| **Portable Agent Skills** | `skills/agui-payload-authoring/` | Self-contained external-agent skill (`SKILL.md`, references, v0.3 JSON Schema, stdlib Python validator + unit tests, and verified golden examples). |

---

## 2. Key Design Decisions & Tradeoffs

### 2.1 Lossless JSON-Envelope Bridging for `JavaScriptCore`
- **Decision:** `AGUIJavaScriptEngine` serializes `(inputs, state, input)` into JSON strings, parses them inside `JavaScriptCore`, executes strict-mode user code via `new Function(...)`, and serializes the return value back via `JSON.stringify` into `JSONDecoder`.
- **Why:** Objective-C/Swift `JSValue.toObject()` suffers from `NSNumber` ambiguity (`Bool` vs `Int`), awkward error bridging, and manual action mapping. The JSON envelope guarantees exact `AGUIValue` round-tripping, automatic `AGUIAction` decoding via `Codable`, clean `SyntaxError`/runtime exception isolation, and zero retain cycles.

### 2.2 Isolated Mini-App Hosting + Shared `$app` Store
- **Decision:** Each payload card in `AGUI-Samples` launches in its own `.fullScreenCover` (`.sheet` on macOS) wrapping `AGUINavigationContainer`. Within one mini-app container, every screen (`root`, pushed `screens[id]`, `modal`, `overlay`, `screenSlot`, and loaded `remotePayload`) owns an isolated `AGUIStateStore` while sharing one mini-app-scoped `AGUIAppStateStore` (`$app`), one `AGUIMockServiceNetworkController` (if `mockServices` is declared), and one `AGUIPermissionManager` identity (`document.id`).
- **Why:** Prevents state or navigation leakage between mini-apps while enabling multi-screen workflows and persistent per-mini-app preferences (`persistedAppStateKeys`) without boilerplate data plumbing.

### 2.3 In-Process Stateful Mock Services (`AGUIMockServiceNetworkController`)
- **Decision:** Instead of spawning a local TCP/HTTP server inside the iOS sandbox, `AGUIMockServiceNetworkController` conforms to `AGUINetworkControlling`, intercepts requests whose method/host/`pathPattern` match `document.mockServices`, evaluates handlers in an isolated `JavaScriptCore` context with persistent `serverState`, logs entries to the host Network Inspector, and forwards unmatched URLs straight to `URLSession`.
- **Why:** Zero App Transport Security or local-network entitlement headaches, instant deterministic unit testing, full visibility in the Network Inspector, and effortless swap to real production APIs by removing `mockServices`.

### 2.4 Cache-Backed Local-Filter `AGUIDataSource`
- **Decision:** `list`/`table` views backed by `AGUIDataSource` synchronously filter `cacheKey` against `queryBind` on every keystroke, while debounced remote searches merge (`upsert` or `replace`) incoming results into `cacheKey` and re-filter against the *live* query.
- **Why:** Guarantees zero UI flicker and prevents slow or out-of-order network responses from overwriting or desynchronizing the displayed rows.

### 2.5 Per-Mini-App Permission Isolation
- **Decision:** Capabilities such as `locationWhenInUse` must be declared in `document.permissions` with a `purpose` string. `AGUIPermissionManager` persists grants per normalized `document.id` and intersects them with OS `CLLocationManager` authorization. Unauthorized mini-apps receive redacted `$location` coordinates (`null`) and cannot render `UserAnnotation` on maps.
- **Why:** Mirrors multi-tenant mini-app sandboxing: granting location to one mini-app never leaks live GPS data to another mini-app hosted in the same shell.

### 2.6 Interactive Drawer, `screenSlot`, Overlays & Shared `@Namespace`
- **Decision:** `AGUINavigationContainer` owns a shared SwiftUI `@Namespace` spanning the `NavigationStack` and its `overlayStack`. Screens presented with `presentation: "overlay"` share that namespace so nodes with matching `matchedGeometryId` morph seamlessly across screens. For persistent-map multi-step drawers, `drawer` hosts a `background` node (receiving snapped `aguiDrawerBottomInset`) while `children` host a `screenSlot` bound to the active step. `AGUIDrawerView` reads drag translations in a stationary container coordinate space and resolves targets via velocity + directional stepping (`AGUIDrawerDetentResolver`) to prevent drag feedback jitter.
- **Why:** SwiftUI `NavigationStack` transitions do not share geometry across pushed views, and native `.sheet` detents restrict interactive map backgrounds and custom sticky footers; combining `drawer`, `screenSlot`, and `overlay` provides fluid native motion across both iOS and macOS.

### 2.7 Lifecycle Re-Activation & Automatic Resource Cleanup
- **Decision:** `AGUIRootView` triggers `store.activate(...)` on `.onAppear` and `store.deactivate(...)` on `.onDisappear`. `deactivate` runs `willDeactivate` and automatically cancels all screen timers (`AGUITimerScheduler`), in-flight HTTP requests (`AGUIRequestScheduler`), and active location update subscriptions (`AGUIPermissionManager`).
- **Tradeoff:** Pushing a child screen fires `willDeactivate` and popping back fires `willActivate` again; authors write idempotent `willActivate` scripts.

### 2.8 Hard-Won SwiftUI & iOS Runtime Lessons (v0.3 Milestone)
- **Inset borders inside `List` (`AGUIStyleModifier.swift`):** `BorderModifier` uses `.strokeBorder(...)` instead of `.stroke(...)` so full-width cards inside `List` (`rowInsets` leading/trailing `0`) never clip side strokes.
- **Jitter-free `drawer` dragging (`AGUIDrawerView.swift`):** Reading `DragGesture` in a stationary container `.coordinateSpace(name:)` (not the moving handle's `.local` space) and propagating the *snapped* detent height (not per-frame drag height) to `Map`'s bottom safe-area inset prevents drag feedback jitter. Pairing `.highPriorityGesture` on the 58pt handle zone with a plain `.gesture` on the drawer body lets non-scrollable headers drag the drawer while inner `List`/`ScrollView` scrolling still takes priority.
- **Full-bleed `Map` control insets (`AGUIMapView.swift`):** Applying `.ignoresSafeArea(.all)` on SwiftUI `Map` pushes `MapUserLocationButton` and `MapCompass` underneath the iOS status bar / Dynamic Island unless compensated via `.safeAreaPadding(.top, ...)` from the container's `proxy.safeAreaInsets.top` (`aguiTopSafeAreaInset`).
- **Smooth cross-layer hero morphs (`AGUIMatchedGeometry.swift` & `AGUIControlViews.swift`):** `AGUIMatchedGeometryModifier` keeps a single structural SwiftUI branch (`matchedGeometryEffect(..., properties: .frame, isSource: !isHiddenUnderlying)` + `.opacity`) rather than swapping to an `if/else` `.hidden()` branch (which destroys geometry identity), and `textField.autoFocus` delays focus by `360ms` so keyboard presentation never cancels an in-flight hero spring transition.
- **Custom `plain` button hit targets (`AGUINodeView.swift`):** When `buttonStyle == .plain`, `.aguiStyle(resolvedStyle)` + `.contentShape(Rectangle())` is applied *inside* `Button`'s `label:` so the entire padded pill is clickable with native press feedback.
- **Root hidden-nav-bar escape hatch (`AGUINavigationContainer.swift`):** On iOS, when a hosted root screen sets `navigationBarDisplayMode: "hidden"` and `onDismiss != nil`, `HiddenRootHostBarModifier` reserves a slim safe-area strip (`Close` + `rootAccessory`) so no mini-app can ever trap the user without overlapping custom headers, while pushed screens and overlays stay 100% edge-to-edge.

---

## 3. Build, Test & Xcode Cloud Architecture

- **Linux-first development + Xcode Cloud CI:** Agents develop primarily on Linux without a local Swift compiler; Xcode Cloud provides the authoritative Apple toolchain builds and tests.
- **Dual-platform archiving:** While `Branch Check` builds and tests **iOS**, `Release Publish` archives **both iOS and macOS**. All UIKit/AppKit/iOS-only modifiers must remain guarded with `#if os(iOS)` / `#if canImport(UIKit)` / `#elseif canImport(AppKit)`.
- **Separate build & test containers:** Xcode Cloud executes `Test - iOS` in an isolated test runner container without the source repository mounted at `/Volumes/workspace/repository`. Any fixture files read by tests must be bundled as target resources (e.g., `AGUI-SamplesTests` resources), never accessed via `#filePath`.
- **Unified test suites:**
  - `Packages/AGUI/Tests/AGUITests/` (wired into `AGUI-Samples.xcscheme`) owns pure `AGUI` package unit tests split by subsystem and milestone phase.
  - `AGUI-SamplesTests/` owns host app tests (`PayloadLibraryStore`, bundled `showcase.json`, `v03-feature-lab.json`, and bundled skill examples).
  - `ci_scripts/ci_post_clone.sh` runs the Python `unittest` suite for `validate_payload.py` and strict validation on all repository JSON payloads during every Xcode Cloud run.

---

## 4. Planned Future Evolution (Tracked via `// TODO:` in Code)

1. **Reusable Named Action Macros (`document.actions`):** Support named multi-step action definitions invoked via `{ "type": "invokeAction", "name": "..." }` to eliminate duplicated `httpRequest`/`onSuccess` blocks across timers and buttons (`AGUIDocument.swift`).
2. **Composable Native Binders (`AGUIBindingCoordinator`):** Extract reactive binding orchestration out of `AGUIStateStore+Bindings.swift` once native declarative binders (validators, formatters, HTTP binders) are designed alongside `JavaScriptCore`.
3. **Custom Waiting Previews:** Support payload-declared waiting preview nodes/skeletons plugged into `AGUIRemotePayloadView<LoadingView>` (`AGUIRemotePayloadView.swift`).
4. **SwiftUI UI / Snapshot Tests:** Add `UIHostingController` or `XCUITest` coverage for interactive containers (`list`, `drawer`, `screenSlot`, `overlay`) and future containers (`tabs`) (`AGUINodeView.swift`).
5. **Per-Node-Type JSON Schema `if/then` Constraints & Library Consumer Skill (`skills/agui-swift-integration/`):** Tighten per-`type` property validation in `agui.schema.json` and add a companion skill for Swift host developers embedding `AGUI`.
