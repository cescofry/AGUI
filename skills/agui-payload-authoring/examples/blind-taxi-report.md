# Clean-Room Authoring Report: **Taxi** (`blind-taxi-app.json`)

## Clean-Room Compliance Confirmation

I confirm that **zero** Swift source files (`Packages/`, `AGUI-Samples/`), `CATALOGUE.md`, `ARCHITECTURE.md`, git history, or existing files in `skills/agui-payload-authoring/examples/` were read or listed during this task.

The only files consulted were:
- `skills/agui-payload-authoring/SKILL.md`
- `skills/agui-payload-authoring/references/components.md`
- `skills/agui-payload-authoring/references/lists-and-datasources.md`
- `skills/agui-payload-authoring/references/styles-and-artifacts.md`
- `skills/agui-payload-authoring/references/navigation-and-network.md`
- `skills/agui-payload-authoring/references/javascript-binders.md`
- `skills/agui-payload-authoring/schema/agui.schema.json`

The only CLI command executed was:
```bash
python3 skills/agui-payload-authoring/scripts/validate_payload.py --strict skills/agui-payload-authoring/examples/blind-taxi-app.json
```
Result: `[PASS] skills/agui-payload-authoring/examples/blind-taxi-app.json (0 errors, 0 warnings)`.

---

## 1. What Worked Smoothly Using Only the Skill Docs

1. **Cohesive, high-signal skill structure:** `SKILL.md` provides an accurate mental model upfront—built-in namespaces (`$app`, `$input`, `$item`, `$index`, `$location`), permission prerequisites, overlay + `matchedGeometryId` hero morphs, persistent `drawer` + `screenSlot` architecture, cache-backed `list.dataSource`, and lifecycle timer/request auto-cancellation. That prevented almost all classic pitfalls on the first pass.
2. **Exact JSON Schema (`agui.schema.json`):** Having strict `oneOf` action definitions, enum lists (`AGUIStyle`, `AGUIMapMarker.style`, `AGUIAnimationCurve`, `AGUITransitionKind`, `AGUIDrawerDetent`, `AGUIPermissionType`), and `additionalProperties: false` made it straightforward to author a ~1,400-line multi-screen payload that passed `--strict` validation with **0 errors and 0 warnings** on the very first run.
3. **Expressive v0.3 architecture:** All 6 required flows fit natively into AGUI v0.3 without awkward workarounds:
   - Persistent `$app.savedHome` / `$app.savedWork` via `persistedAppStateKeys` + stable `document.id`.
   - `presentation: "overlay"` + shared `matchedGeometryId: "whereToHero"` between Home and Location Editor.
   - Cache-backed `list.dataSource` (`placesCache` pre-seeded + `GET /places/search` debounced `upsert` + synchronous local `filterFields`).
   - Simultaneous `leadingSwipeActions`, `trailingSwipeActions`, and `longPressTooltip` on `itemTemplate` rows paired with `list.onItemTap`.
   - Persistent full-bleed `map` in `drawer.background` + `screenSlot` (`screenIdBind: "$app.rideStage"`) smoothly swapping `productSelection` → `confirmation` → `onTrip`.
   - Expandable product cards via `animate` + reactive `isSelected` projection + `styleWhen` + `visibleWhen: "$item.isSelected"` + `transition: "opacity"`.
   - Stateful `mockServices` (`mockServerState`) handling search, Haversine-based fare quotes, trip creation, 8-step 4-second live driver polling with directional `heading` and dynamic polylines, and feedback submission.
   - Centered `tripComplete` modal overlay with `backdropDimming: 0.55`, `transition: "scale"`, interactive 1–5 star rating, tip selector, and `popToRoot` cleanup.
4. **Smart `--strict` reachability handling:** `validate_payload.py --strict` did not emit false-positive orphan-screen warnings for `productSelection`, `confirmation`, and `onTrip` even though they are referenced dynamically via `screenSlot.screenIdBind: "$app.rideStage"` rather than static `navigate` actions.

---

## 2. Ambiguities, Edge Cases & Gaps Encountered

### A. `drawer.children` Scroll Semantics vs. `list` Inside `screenSlot`
- **Where:** `references/components.md` (`drawer` section, lines 79–80).
- **Ambiguity:** `drawer.footer` states `"Sticky bottom area pinned at the bottom of the drawer (e.g., primary CTA button) while children scroll above it"`, whereas `drawer.children` states `"Drawer body content (often a screenSlot, list, or scroll container)"`.
- **Why it matters:** In SwiftUI, placing a `List` inside a `ScrollView` collapses the `List` height unless an explicit `height` is given, while putting a `scroll` container inside an already-scrolling drawer creates nested scroll views. It is unclear whether `drawer` wraps `children` in a `ScrollView` automatically or simply lays them out in a vertical container expecting `list` or `scroll` children to handle scrolling.
- **Workaround used:** Treated `drawer.children` as a non-scrolling flexible layout container—used `list` with `inlineStyle: { maxHeight: "infinity" }` inside `productSelection`, and wrapped `confirmation` and `onTrip` in vertical `scroll` containers.

### B. `buttonStyle: "borderedProminent"` vs. Custom Brand Background Colors
- **Where:** `references/components.md` (line 168) and `references/styles-and-artifacts.md` (lines 23–25, 35).
- **Ambiguity:** `components.md` recommends `"maxWidth": "infinity"` + `"buttonStyle": "borderedProminent"` for primary CTA pills, but `styles-and-artifacts.md` does not clarify whether `backgroundColor` sets `.tint(...)` on `borderedProminent` buttons or only applies a `.background(...)` behind SwiftUI's default accent fill.
- **Workaround used:** Used `buttonStyle: "plain"` with explicit `padding`, `backgroundColor` (`#111827` or `#F5C400`), `foregroundColor` (`#FFD400` or `#111827`), `cornerRadius: 16`, and `maxWidth: "infinity"` so the Classic Yellow Taxi palette renders identically without risking system-blue tint bleed.

### C. `ignoresSafeArea` on Full-Bleed Screens/Overlays vs. Content Safe Area
- **Where:** `references/styles-and-artifacts.md` (line 36).
- **Ambiguity:** `ignoresSafeArea` is documented as essential for full-bleed maps and dimmed overlay backdrops, but it does not clarify whether setting `ignoresSafeArea: true` on a root `vstack`/`scroll` lets child content collide with the status bar / Dynamic Island, or if it only applies to the background fill.
- **Workaround used:** Wrapped `root` and `locationEditor` in a `zstack` with a dedicated empty background `vstack` carrying `ignoresSafeArea: true`, while keeping the foreground content (`scroll` / header + `list`) inside normal safe areas.

### D. Accessing `$app.*` Keys Inside `inputs` in JavaScript Binders & Actions
- **Where:** `references/javascript-binders.md` (lines 23–31).
- **Ambiguity:** The example declares `"inputs": ["selectedTierId", "$app.savedHome"]`, and explains that `inputs` maps declared keys/paths to resolved values while `state.$app` holds the app state object—but the example script only reads `inputs.selectedTierId` and never demonstrates `inputs["$app.savedHome"]` vs. `state.$app.savedHome`.
- **Workaround used:** Defensively read `inputs['$app.savedHome'] || (state.$app && state.$app.savedHome)` in every script reading `$app` paths. Documenting the canonical idiom (e.g., `inputs["$app.foo"]` vs `state.$app.foo`) would make scripts shorter and clearer.

### E. `startLocationUpdates` Across Pushed Screens & `map.showsUserLocation`
- **Where:** `references/navigation-and-network.md` (lines 201–217, 224) and `references/components.md` (line 146).
- **Ambiguity:** `willDeactivate` cancels active location updates when `root` is covered by a pushed screen (`rideFlow`). The docs do not clarify whether `map.showsUserLocation: true` continues updating independently when `root` deactivates or whether `rideFlow.willActivate` must re-invoke `startLocationUpdates` (and whether `root.willActivate` must restart it on pop-back).
- **Workaround used:** Made both `root.willActivate` and `rideFlow.willActivate` check `state.$location.authorized` and call `startLocationUpdates` idempotently.

### F. Reusable Action Blocks / Side-Effecting Reactive Binders
- **Where:** `references/javascript-binders.md` (Section 4) and `references/navigation-and-network.md` (Section 3).
- **Edge case:** In `onTrip`, both the 4-second `startTimer` and the `"Simulate Next Update"` button execute the exact same `GET /rides/:tripId/status` poll + state/map update + completion overlay navigation. Because AGUI has reusable `styles` and `artifacts` but no reusable named actions, the `onSuccess` JS handler had to be duplicated in both places (alternatively, one could react to `pollResponse` in a reactive binder, but the docs don't explicitly confirm whether triggering `navigate`/`cancelTimer` side effects from a reactive binder is recommended vs. `httpRequest.onSuccess`).

### G. `AGUINode` Schema Granularity & Static Validator Scope
- **Schema:** `schema/agui.schema.json` models `AGUINode` as a single permissive property bag across all 28 node types rather than per-`type` `if/then` rules (e.g., `image` takes `systemName` whereas `button`, `AGUISwipeAction`, `AGUIMenuAction`, and `AGUIMapMarker` take `systemImage`). Authors must cross-check `components.md` carefully.
- **Validator:** Static validation is fast and strict on JSON structure, styles, permissions, and screen references, though JavaScript handler bodies (`mockServices`, `bindings`, `javascript` actions) and dynamic `screenIdBind` values remain opaque strings at validation time.
- **Note on Product Spec Reconciliation:** The prompt referenced setting `$app.rideStage = "select"` in Screen 2 while naming the Stage 3 embedded screen `"productSelection"` in Screen 3 (`screenSlot` with `screenIdBind: "$app.rideStage"`). Because `screenIdBind` must match an actual key in `document.screens`, I standardized `$app.rideStage` to `"productSelection"` across all navigation entry points.

---

## 3. Suggested High-Impact Skill Doc Improvements

1. Explicitly document whether `drawer.children` is wrapped in a `ScrollView` or a `VStack`, and include a short example of placing a `list` inside a `drawer` / `screenSlot`.
2. Clarify how `backgroundColor` and `foregroundColor` interact with `buttonStyle: "borderedProminent"` vs. `"plain"` in `styles-and-artifacts.md`.
3. Show one explicit example of reading `$app.*` inside a JS binder (`inputs["$app.foo"]` vs. `state.$app.foo`) in `javascript-binders.md`.
4. Clarify whether `ignoresSafeArea: true` applies to the whole view frame (requiring a `zstack` background layer for full-bleed screens) or only background fills.
5. Clarify whether `map.showsUserLocation: true` requires an active `startLocationUpdates` call on the currently visible screen after a `push` triggers `willDeactivate` on `root`.

---

## 4. Post-TestFlight Visual Polish Addendum (`2574dc2`)

The initial blind output (`2ea96b0`) compiled, passed `--strict` validation with 0 errors/0 warnings, and passed all end-to-end Swift runtime tests on the first run. Following on-device TestFlight validation, a targeted visual polish pass (`2574dc2`) updated `blind-taxi-app.json` (paired with generic SwiftUI runtime fixes in `AGUIDrawerView`, `AGUIMapView`, `AGUIMatchedGeometry`, and `AGUIControlViews`) to:
- Make Classic Taxi Yellow (`#F5C400`) the bold primary background across Home, Location Editor, the interactive Ride Drawer, and the Trip Completion modal.
- Align `"Where to?"` hero pill dimensions (`height: 58`, `cornerRadius: 18`) between Home and `locationEditor` for a smooth matched-geometry morph.
- Reorganize product cells into a clean 2-column first row with increased horizontal padding across all badge pills.
- Pin the `"Confirm & Dispatch Taxi"` button below a scrollable confirmation body so it remains visible at every drawer detent.
- Upgrade rating stars to high-contrast `44×44` circular toggles switching both SF Symbol (`star.fill` vs `star`) and color, and standardize tip chips (`None`, `$2`, `$5`, `$10`) to single-line equal height.
