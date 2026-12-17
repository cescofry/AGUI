# ADUI - Agent Driven UI

Swift Agent Driven UI (primary focus **iOS**, with **macOS** support; project `AGUI-Samples.xcodeproj`).

## Architecture & Docs

- **[ARCHITECTURE.md](./ARCHITECTURE.md):** Runtime architecture, design tradeoffs (externalized `AGUIBlockCache` + post-render `prefetch`, stateless HTTP/JSON `AGUIServerResponse` protocol, 3-tier 0ms `shell`s, JSON-envelope `JavaScriptCore` bridge, isolated mini-app hosting + `$app`, in-process `mockServices`, cache-backed `AGUIDataSource`, per-mini-app location permissions, SwiftUI layout/motion lessons, Xcode Cloud constraints), and roadmap.
- **[Packages/AGUI](./Packages/AGUI/Package.swift):** The standalone `AGUI` Swift package (schema `v0.4`, backward-compatible with `v0.2` and `v0.3`) that decodes JSON application payloads (`AGUIDocument`, `AGUIScreen`, `AGUINode`, `AGUIBlock`, `AGUIServerResponse`), manages external block caching/prefetch, stateless `callback` + `refresh` polling, `networkDomains` + Keychain auth, screen-local and persisted `$app` state, cache-backed `list` data sources, lifecycle hooks (`onMount`/`willActivate`/`willDeactivate`), timers, `httpRequest` / `mockServices`, per-mini-app location permissions, and reactive/imperative `JavaScriptCore` binders, and renders isolated multi-screen mini-apps in SwiftUI (`AGUINavigationContainer`, `AGUIRootView`, `AGUITabView`, `AGUISkeletonView`, `AGUIDrawerView`, `AGUIScreenSlotView`, `AGUIMapView`, `AGUIListView`, `AGUIWebView`).
- **[AGUI-Samples](./AGUI-Samples):** Generic iOS/macOS AGUI App Loader hosting live URL mini-apps (with ETag `304`/`200` stale-while-revalidate refresh, `agui://open?url=...` deep links, native iOS QR code scanner, and pull-to-refresh) alongside built-in samples (`showcase.json`, `v03-feature-lab.json`, `v04-feature-lab.json`) and a live Payload Inspector (`JSON`, `Network`, `JS Logs`, `Perms`, and `Cache`).
- **[CATALOGUE.md](./CATALOGUE.md):** Living component catalogue tracking `Implemented`, `Partial`, and `Planned` views, containers, styles, bindings, actions, and artifacts.
- **[skills/](./skills/README.md):** Self-contained portable Agent Skills (`agui-payload-authoring` and `agui-backend-authoring`), v0.4 JSON Schema (`agui.schema.json`), stdlib Python validator (`validate_payload.py` with `--block`/`--response`/`--screen` modes), headless backend contract runner (`test_agui_service.py`), and verified clean-room examples (v0.2 Car Finder, v0.3 Taxi, and v0.4 CityCab Cloud Run service).

## Official Development & Release Workflow

### Xcode Cloud Workflows

| Workflow | Trigger | Actions |
| :--- | :--- | :--- |
| **`ci_scripts/ci_post_clone.sh`** | All Xcode Cloud runs | Runs Python `unittest` suites (`validate_payload.py` + `test_agui_service.py`), `--strict` document & block checks, and live local CityCab v0.4 backend contract tests |
| **Branch Check** | Any branch push | Builds **iOS** and runs `AGUITests` + `AGUI-SamplesTests` (`AGUI-Samples` scheme) |
| **Release Publish** | Branches starting with `release` (e.g. `release-1.0`) | Archives **iOS** and **macOS**, and distributes to **TestFlight** |

### How We Operate

1. **Develop on a branch:** Do all feature, bugfix, and experiment work on a dedicated branch rather than committing directly to `main`.
2. **Build occasionally to verify:** Push the branch at meaningful checkpoints to trigger **Branch Check** on Xcode Cloud and verify that the iOS build and unit tests pass (check status via GitHub Checks / Commit Statuses). Avoid pushing every tiny edit so Xcode Cloud compute time is conserved.
3. **Merge to `main`:** Once changes are verified on the branch, merge them into `main`.
4. **Cut a release only when explicitly instructed:** When specifically told to release, cut or fast-forward a branch named `release-<current_version>` (matching `MARKETING_VERSION` in `AGUI-Samples.xcodeproj/project.pbxproj`, e.g. `release-1.0`) and push it to trigger **Release Publish** and send the build to TestFlight. Never create or push a `release*` branch unasked.

See [AGENTS.md](./AGENTS.md) for agent-specific operational instructions.
