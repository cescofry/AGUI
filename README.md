# ADUI - Agent Driven UI

Swift Agent Driven UI (primary focus **iOS**, with **macOS** support; project `AGUI-Samples.xcodeproj`).

## Architecture & Docs

- **[ARCHITECTURE.md](./ARCHITECTURE.md):** Runtime architecture, design tradeoffs (JSON-envelope `JavaScriptCore` bridge, isolated mini-app hosting, static remote `$input`, Xcode Cloud constraints), and planned roadmap hooks.
- **[Packages/AGUI](./Packages/AGUI/Package.swift):** The standalone `AGUI` Swift package (schema `v0.2`) that decodes JSON application payloads (`AGUIDocument`, `AGUIScreen`), manages structured observable state, lifecycle hooks, timers, and reactive/imperative `JavaScriptCore` binders (`AGUIStateStore`, `AGUIJavaScriptEngine`, `AGUIActionRegistry`), handles typed HTTP requests (`AGUINetworkController`), and renders isolated multi-screen mini-apps in SwiftUI (`AGUINavigationContainer`, `AGUIRootView`, `AGUIWebView`).
- **[AGUI-Samples](./AGUI-Samples):** Host iOS/macOS app displaying a grid of saved payloads (starting with the bundled `showcase.json`) with a `+` menu to import new payloads from a URL or file, isolated `.fullScreenCover` mini-app hosting, and a live Payload Inspector (`JSON`, `Network`, and `JS Logs`).
- **[CATALOGUE.md](./CATALOGUE.md):** Living component catalogue tracking `Implemented`, `Partial`, and `Planned` views, containers, styles, bindings, and artifacts.
- **[skills/](./skills/README.md):** Self-contained portable Agent Skills (`agui-payload-authoring`), JSON Schema (`agui.schema.json`), stdlib-only Python validator (`validate_payload.py` + `unittest` suite), and verified golden example payloads (including the clean-room Car Finder MVP) for external AI agents.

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
