# ADUI - Agent Driven UI

Swift Agent Driven UI (primary focus **iOS**, with **macOS** support; project `AGUI-Samples.xcodeproj`).

## Architecture & Docs

- **[ARCHITECTURE.md](./ARCHITECTURE.md):** Runtime architecture, design tradeoffs (JSON-envelope `JavaScriptCore` bridge, isolated mini-app hosting + `$app`, in-process `mockServices`, cache-backed `AGUIDataSource`, per-mini-app location permissions, SwiftUI layout/motion lessons, Xcode Cloud constraints), and planned roadmap hooks.
- **[Packages/AGUI](./Packages/AGUI/Package.swift):** The standalone `AGUI` Swift package (schema `v0.3`, backward-compatible with `v0.2`) that decodes JSON application payloads (`AGUIDocument`, `AGUIScreen`, `AGUINode`), manages screen-local and persisted `$app` state, cache-backed `list` data sources, lifecycle hooks, timers, in-screen `httpRequest` / `mockServices`, per-mini-app location permissions, and reactive/imperative `JavaScriptCore` binders, and renders isolated multi-screen mini-apps in SwiftUI (`AGUINavigationContainer`, `AGUIRootView`, `AGUIDrawerView`, `AGUIScreenSlotView`, `AGUIMapView`, `AGUIListView`, `AGUIWebView`).
- **[AGUI-Samples](./AGUI-Samples):** Host iOS/macOS app displaying a grid of saved payloads (starting with bundled `showcase.json` and `v03-feature-lab.json`) with `+` URL/file import, multi-select bulk deletion for imported payloads, isolated `.fullScreenCover` mini-app hosting, and a live Payload Inspector (`JSON`, `Network`, `JS Logs`, and `Perms`).
- **[CATALOGUE.md](./CATALOGUE.md):** Living component catalogue tracking `Implemented`, `Partial`, and `Planned` views, containers, styles, bindings, actions, and artifacts.
- **[skills/](./skills/README.md):** Self-contained portable Agent Skills (`agui-payload-authoring`), v0.3 JSON Schema (`agui.schema.json`), stdlib-only Python validator (`validate_payload.py` + `unittest` suite), and verified golden examples (including the clean-room v0.2 Car Finder and v0.3 Taxi mini-apps) for external AI agents.

## Official Development & Release Workflow

### Xcode Cloud Workflows

| Workflow | Trigger | Actions |
| :--- | :--- | :--- |
| **`ci_scripts/ci_post_clone.sh`** | All Xcode Cloud runs | Runs Python `unittest` suite for `validate_payload.py` and `--strict` payload checks |
| **Branch Check** | Any branch push | Builds **iOS** and runs `AGUITests` + `AGUI-SamplesTests` (`AGUI-Samples` scheme) |
| **Release Publish** | Branches starting with `release` (e.g. `release-1.0`) | Archives **iOS** and **macOS**, and distributes to **TestFlight** |

### How We Operate

1. **Develop on a branch:** Do all feature, bugfix, and experiment work on a dedicated branch rather than committing directly to `main`.
2. **Build occasionally to verify:** Push the branch at meaningful checkpoints to trigger **Branch Check** on Xcode Cloud and verify that the iOS build and unit tests pass (check status via GitHub Checks / Commit Statuses). Avoid pushing every tiny edit so Xcode Cloud compute time is conserved.
3. **Merge to `main`:** Once changes are verified on the branch, merge them into `main`.
4. **Cut a release only when explicitly instructed:** When specifically told to release, cut or fast-forward a branch named `release-<current_version>` (matching `MARKETING_VERSION` in `AGUI-Samples.xcodeproj/project.pbxproj`, e.g. `release-1.0`) and push it to trigger **Release Publish** and send the build to TestFlight. Never create or push a `release*` branch unasked.

See [AGENTS.md](./AGENTS.md) for agent-specific operational instructions.
