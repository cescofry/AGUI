# AGUI Architecture & Design Decisions

This document captures the architectural structure, key tradeoffs, CI constraints, and planned roadmap hooks for **AGUI (Agent Driven UI) v0.2**.

---

## 1. High-Level Layers

| Layer | Location | Responsibility |
| :--- | :--- | :--- |
| **Model** | `Packages/AGUI/Sources/AGUI/Model/` | Pure `Codable`/`Equatable`/`Sendable` AST for `AGUIDocument`, `AGUIScreen`, `AGUINode`, `AGUIStyle`, `AGUIArtifact`, `AGUIValue`, `AGUIAction`, `AGUIBinding`, `AGUILifecycle`, and `AGUINavigation`. |
| **Runtime** | `Packages/AGUI/Sources/AGUI/Runtime/` | Live execution: `AGUIStateStore` (observable state, dot-path interpolation, reactive binding runner, lifecycle), `AGUITimerScheduler` (lifecycle-scoped `Task` timers), `AGUIJavaScriptEngine` (`JavaScriptCore` sandbox), `AGUINavigationController` (isolated push/modal state), `AGUINetworkController` (`URLSession` + typed requests), `AGUIActionRegistry`, `AGUICoder`, `AGUIDateCodec`. |
| **Renderer** | `Packages/AGUI/Sources/AGUI/Renderer/` | Cross-platform SwiftUI views (iOS 17+ / macOS 14+): `AGUINavigationContainer`, `AGUIRootView`, `AGUIRemotePayloadView`, `AGUINodeView`, `AGUIControlViews`, `AGUIWebView`, `AGUIMapView`, `AGUIArtifactImageView`, `AGUIStyleModifier`. |
| **Host Sample App** | `AGUI-Samples/` | Multi-payload launcher grid (`ContentView`, `PayloadLibraryStore`) hosting each payload as an isolated mini-app with a live `JSON` / `Network` / `JS Logs` inspector. |
| **Portable Agent Skills** | `skills/agui-payload-authoring/` | Self-contained external-agent skill (`SKILL.md`, references, JSON Schema, stdlib Python validator + unit tests, and verified golden examples). |

---

## 2. Key Design Decisions & Tradeoffs

### 2.1 Lossless JSON-Envelope Bridging for `JavaScriptCore`
- **Decision:** `AGUIJavaScriptEngine` serializes `(inputs, state, input)` into JSON strings, parses them inside `JavaScriptCore`, executes strict-mode user code via `new Function(...)`, and serializes the return value back via `JSON.stringify` into `JSONDecoder`.
- **Why:** Objective-C/Swift `JSValue.toObject()` suffers from `NSNumber` ambiguity (`Bool` vs `Int`), awkward error bridging, and manual action mapping. The JSON envelope guarantees exact `AGUIValue` round-tripping, automatic `AGUIAction` decoding via `Codable`, clean `SyntaxError`/runtime exception isolation, and zero retain cycles.
- **Tradeoff:** Small JSON serialization overhead per evaluation, which is negligible for UI form/navigation state and vastly outweighed by correctness and safety.

### 2.2 Isolated Mini-App Hosting (Zero Shared Navigation or State)
- **Decision:** Each payload card in `AGUI-Samples` launches in its own `.fullScreenCover` (`.sheet` on macOS) wrapping `AGUINavigationContainer`. Each screen (`root`, embedded `screens[id]`, and loaded `remotePayload`) owns an isolated `AGUIStateStore`, and each modal sheet wraps a child `AGUINavigationController` in its own `NavigationStack`.
- **Why:** SwiftUI forbids nested `NavigationStack`s, and mini-apps must never leak state or navigation stacks into the launcher grid or sibling payloads.

### 2.3 Dual Delivery of Navigation `data` for `remotePayload`
- **Decision:** Navigating to a `remotePayload` encodes `data` into the HTTP request (`AGUINetworkController`: query items for `GET`/`DELETE`, JSON body for `POST`/`PUT`/`PATCH`) **and** injects the same resolved dictionary into the loaded document's `$input` / `willActivate` `input`.
- **Why:** Allows remote screens hosted on static endpoints (GitHub Raw, CDNs, prototyping stubs) to render personalized data immediately, while seamless backend migration only requires pointing `url`/`method` at an API server.

### 2.4 Instant Navigation with Pluggable Loading Slot
- **Decision:** `remotePayload` navigation pushes/presents `AGUIRemotePayloadView` **immediately** with a loading view while fetching asynchronously in SwiftUI `.task` (auto-cancelling on back/dismiss).
- **Why:** Prevents sluggish taps on slow networks and gives a clean generic `<LoadingView>` seam for future custom waiting previews without rewriting navigation.

### 2.5 UUID-Based `AGUINavigationRoute` Identity
- **Decision:** `AGUINavigationRoute` implements `Equatable` and `Hashable` strictly via `id: UUID`.
- **Why:** Allows pushing the same screen multiple times with different or identical data and avoids forcing `Hashable` across every recursive AST/style/action enum.

### 2.6 Lifecycle Re-Activation & Automatic Timer Cancellation
- **Decision:** `AGUIRootView` triggers `store.activate(...)` on `.onAppear` and `store.deactivate(...)` on `.onDisappear`. `deactivate` runs `willDeactivate` and cancels all active timers via `AGUITimerScheduler` (which also cancels on `deinit`).
- **Tradeoff:** Pushing a child screen (such as a `webView`) fires `willDeactivate` (pausing/cancelling timers so background redirects don't fire while browsing), and popping back fires `willActivate` again. Authors with timers on screens that push children write idempotent `willActivate` scripts (documented in `skills/agui-payload-authoring/references/navigation-and-network.md`).

---

## 3. Build, Test & Xcode Cloud Architecture

- **Linux-first development + Xcode Cloud CI:** Agents develop primarily on Linux without a local Swift compiler; Xcode Cloud provides the authoritative Apple toolchain builds and tests.
- **Dual-platform archiving:** While `Branch Check` builds and tests **iOS**, `Release Publish` archives **both iOS and macOS**. All UIKit/AppKit/iOS-only modifiers must remain guarded with `#if os(iOS)` / `#if canImport(UIKit)` / `#elseif canImport(AppKit)`.
- **Separate build & test containers:** Xcode Cloud executes `Test - iOS` in an isolated test runner container without the source repository mounted at `/Volumes/workspace/repository`. Any fixture files read by tests must be bundled as target resources (e.g., `AGUI-SamplesTests` resources), never accessed via `#filePath`.
- **Unified test suites:**
  - `Packages/AGUI/Tests/AGUITests/` (wired into `AGUI-Samples.xcscheme`) owns pure `AGUI` package unit tests split by subsystem.
  - `AGUI-SamplesTests/` owns host app tests (`PayloadLibraryStore`, bundled `showcase.json`, and bundled skill examples).
  - `ci_scripts/ci_post_clone.sh` runs the Python `unittest` suite for `validate_payload.py` and strict validation on all repository JSON payloads during every Xcode Cloud run.

---

## 4. Planned Future Evolution (Tracked via `// TODO:` in Code)

1. **Composable Native Binders (`AGUIBindingCoordinator`):** Extract reactive binding orchestration out of `AGUIStateStore` once native declarative binders (validators, formatters, HTTP binders) are designed alongside `JavaScriptCore` (`AGUIStateStore.swift`).
2. **Custom Waiting Previews:** Support payload-declared waiting preview nodes/skeletons plugged into `AGUIRemotePayloadView<LoadingView>` (`AGUIRemotePayloadView.swift`).
3. **SwiftUI UI / Snapshot Tests:** Add `UIHostingController` or `XCUITest` coverage once richer layout containers (`list`, `table`, `tabs`) are introduced (`AGUINodeView.swift`).
4. **Library Consumer Skill (`skills/agui-swift-integration/`):** Companion skill for Swift host app developers embedding the `AGUI` package.
