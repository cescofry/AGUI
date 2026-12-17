# AGUI v0.4 Component Reference

All nodes (`AGUINode`) share these universal properties:

| Property | Type | Notes |
| :--- | :--- | :--- |
| `type` | `string` (required) | Component type token (exact case). |
| `id` | `string` | Optional stable identifier. |
| `style` | `string` | Single named style from `document.styles` / `screen.styles` / imported style blocks. |
| `styles` | `string[]` | Ordered list of named styles merged left-to-right. |
| `inlineStyle` | `AGUIStyle` | Highest-precedence static style overrides. |
| `styleWhen` | `AGUIConditionalStyle[]` | Array of `{ condition, style?, styles?, inlineStyle? }` merged in order whenever `condition` evaluates truthy (supports `!key`, dot-paths, `$app.*`, `$item.*`). |
| `visibleWhen` | `string` | State/scope path (optional `!` negation). Node is omitted when falsy. |
| `disabledWhen` | `string` | State/scope path (optional `!` negation). Disables interaction when truthy. |
| `onTap` | `AGUIAction \| AGUIAction[]` | Makes any node (containers, cards, text, images) tappable. Automatically dismisses the keyboard. |
| `onRefresh` | `AGUIAction \| AGUIAction[]` | Native SwiftUI `.refreshable` pull-to-refresh gesture (use on `scroll` and `list`/`table`). Awaits async actions such as `callback` or `httpRequest`. |
| `longPressTooltip` | `{ title?: string, actions: AGUIMenuAction[] }` | Opens an anchored popover with quick actions on long press. Each action: `{ label, systemImage?, role?, action?, actions? }`. |
| `contextMenu` | `AGUIMenuAction[]` | Native long-press system context menu actions. |
| `matchedGeometryId` | `string` (alias `transitionId`) | Shared hero geometry identifier for smooth morphs across states or `presentation: "overlay"` screens. |
| `transition` | `string \| { type }` | Insertion/removal transition: `opacity`, `scale`, `slide`, `moveBottom`, `moveTop`, `moveLeading`, `moveTrailing`, `identity`. |
| `animation` | `string \| { type?, duration?, bounce? }` | Implicit animation curve (`spring`, `snappy`, `smooth`, `easeInOut`, `easeOut`, `easeIn`, `linear`) attached to the node. |

---

## 1. Layout & Structural Containers

### `vstack`
Vertical stack (`SwiftUI.VStack`).
- `spacing` (`number`, default `8`)
- `alignment` (`"leading" | "center" | "trailing"`, default `"center"`)
- `children` (`AGUINode[]`)

### `hstack`
Horizontal stack (`SwiftUI.HStack`).
- `spacing` (`number`, default `8`)
- `alignment` (`"top" | "center" | "bottom"`, default `"center"`)
- `children` (`AGUINode[]`)

### `zstack`
Overlay stack (`SwiftUI.ZStack`).
- `alignment` (`"center" | "leading" | "trailing" | "top" | "bottom" | "topLeading" | "topTrailing" | "bottomLeading" | "bottomTrailing"`, default `"center"`)
- `children` (`AGUINode[]`)

### `scroll`
Scrollable container (`SwiftUI.ScrollView`).
- `axis` (`"vertical" | "horizontal"`, default `"vertical"`)
- `showsIndicators` (`boolean`, default `true`)
- `children` (`AGUINode[]`)

### `spacer`
Flexible spacing (`SwiftUI.Spacer`).
- `minLength` (`number`, optional)

### `list` (alias `table`)
Data-driven native SwiftUI `List` with optional cache-backed `dataSource`, swipe actions, and empty state. See [lists-and-datasources.md](lists-and-datasources.md) for full patterns.
- `itemsBind` (`string`, optional): State path to an array of items (use either `itemsBind` or `dataSource`).
- `dataSource` (`AGUIDataSource`, optional): Cache-backed local-filter + optional remote search config.
- `itemIdKey` (`string`, optional, default `"id"`): Property name on each item object used for stable row identity.
- `itemTemplate` (`AGUINode`, **required**): Template rendered per item with `$item` and `$index` in scope.
- `emptyState` (`AGUINode`, optional): Shown when the resolved list is empty.
- `listStyle` (`"automatic" | "plain" | "inset" | "insetGrouped" | "grouped" | "sidebar"`, default `"plain"`)
- `rowSeparator` (`"automatic" | "visible" | "hidden"`)
- `rowInsets` (`number | { top?, leading?, bottom?, trailing? }`)
- `rowBackground` (`string`, optional color token or `"clear"`)
- `onItemTap` (`AGUIAction | AGUIAction[]`, optional): Executed with the tapped row's `$item` and `$index` in scope.
- `leadingSwipeActions` (`AGUISwipeAction[]`, optional): Swipe right-to-reveal actions (`{ label, systemImage?, tint?, role?, allowsFullSwipe?, action?, actions? }`).
- `trailingSwipeActions` (`AGUISwipeAction[]`, optional): Swipe left-to-reveal actions.

### `drawer` (alias `bottomSheet`)
Interactive multi-detent bottom drawer floating over a live background view (commonly a `map`). Automatically exposes its snapped height to any child `map` inside `background` so camera fitting and map controls stay framed above the sheet.
- `detents` (`Array<"small" | "medium" | "large" | number>`, optional, default `["medium", "large"]`): Snap heights (`small` ≈ 0.27, `collapsed`/`peek` aliases; `medium` ≈ 0.50, `half` alias; `large` ≈ 0.86, `expanded`/`full` alias; or explicit fraction `0.15`–`0.95`).
- `detentBind` (`string`, optional): Two-way state path (local or `$app.*`) tracking/controlling the active detent.
- `isPresentedBind` (`string`, optional): Two-way boolean state path controlling whether the sheet is shown.
- `dismissible` (`boolean`, optional, default `false`): Allows dragging below the lowest detent to dismiss when `isPresentedBind` is bound.
- `dragIndicator` (`boolean`, optional, default `true`): Shows the top grab handle capsule with a generous drag zone.
- `interactiveBackground` (`boolean`, optional, default `true`): Keeps the `background` view (e.g., interactive `map`) touchable while the drawer is open.
- `cornerRadius` (`number`, optional, default `24`): Top corner radius of the drawer surface.
- `backgroundColor` (`string`, optional): Drawer surface fill color (defaults to `systemBackground`).
- `background` (`AGUINode`, optional): Full-bleed view rendered behind the drawer (e.g., `map` or `zstack` with `map` + floating back/status chrome).
- `footer` (`AGUINode`, optional): Sticky bottom area pinned at the bottom of the drawer (e.g., primary CTA button).
- `children` (`AGUINode[]`): Drawer body laid out in a non-scrolling `VStack(spacing: 0)` occupying the remaining height above `footer`. Because `drawer` does **not** wrap `children` in a `ScrollView`, you can place a `list` (with `inlineStyle: { maxHeight: "infinity" }`) directly inside `drawer.children` or inside a `screenSlot` without SwiftUI list-height collapse; wrap non-list content that may overflow in a vertical `scroll` container.

### `screenSlot` (alias `embeddedScreen`)
Renders an embedded screen from `document.screens` inline inside another view (for example, inside a `drawer` so multiple workflow stages share a single persistent `map` in `drawer.background`).
- `screenId` (`string`, optional): Static key in `document.screens`.
- `screenIdBind` (`string`, optional): Reactive state path (local or `$app.*`) holding the current `screenId`. Provide at least one of `screenId` or `screenIdBind`.
- `data` (`AGUINavigationData`, optional): `{ fromState?, static? }` injected into the embedded screen as `$input`.
- **Behavior:** Switching `screenIdBind` smoothly swaps the embedded screen with its own fresh `AGUIStateStore`, `lifecycle` (`willDeactivate` on old screen, `willActivate` on new screen), and `bindings`, while sharing the mini-app's `$app` state, `mockServices`, and `permissions`.

---

## 2. Display Views

### `text`
Static or interpolated text (`SwiftUI.Text`).
- `text` (`string`, **required**): Supports `{{key}}`, `{{nested.path}}`, `{{$app.key}}`, `{{$input.key}}`, `{{$item.name}}`, `{{$index}}`, and `{{$location.status}}`.
- `lineLimit` (`integer`, optional, `>= 1`)
- `multilineAlignment` (`"leading" | "center" | "trailing"`, optional)

### `image`
Renders SF Symbols, bundled assets, base64 images, or remote URLs (`AsyncImage`).
- Provide **one** of:
  - `artifactId` (`string`): Key in `document.artifacts` / `screen.artifacts`.
  - `systemName` (`string`): SF Symbol name (supports `{{...}}` interpolation, e.g., `"{{$item.icon}}"`).
  - `url` (`string`): Direct remote URL (supports `{{...}}` interpolation).
- `contentMode` (`"fit" | "fill"`, default `"fit"`)
- `renderingMode` (`"original" | "template"`, optional)

### `divider`
Hairline separator (`SwiftUI.Divider`). No required properties.

### `progressView` (alias `progress`)
Linear or circular determinate/indeterminate progress indicator (`SwiftUI.ProgressView`).
- `label` (`string`, optional, supports `{{...}}` interpolation)
- `value` (`number`, optional): Static numeric progress. Omit both `value` and `valueBind` for an indeterminate spinner.
- `valueBind` (`string`, optional): Reactive state path holding numeric progress (`0...total`).
- `total` (`number`, optional, default `1.0`)
- `progressStyle` (`"automatic" | "linear" | "circular"`, default `"automatic"`)
- `tint` (`string`, optional color token or `{{...}}` interpolated color)

### `link`
External URL link (`SwiftUI.Link`).
- `label` (`string`, **required**)
- `url` (`string`, supports `{{...}}`) **or** `artifactId` (`string`, referencing a `kind: "link"` or `pdf` artifact)
- `systemImage` (`string`, optional SF Symbol)

### `map`
Native reactive interactive MapKit view (`MapKit.Map`).
- Static fallback coordinates: `latitude` (`number`), `longitude` (`number`), `latitudeDelta` (`number`, default `0.05`), `longitudeDelta` (`number`, default `0.05`).
- `markers` (`AGUIMapMarker[]`, optional): Static markers.
- `markersBind` (`string`, optional): State path (local or `$app.*`) to a reactive array of marker objects. Each marker supports:
  - `id` (`string`, optional — set stable IDs for smooth marker updates!)
  - `title` (`string`, required on static markers)
  - `subtitle` (`string`, optional)
  - `latitude` (`number`, required; dynamic items also accept `lat`)
  - `longitude` (`number`, required; dynamic items also accept `lng`/`lon`)
  - `systemImage` (`string`, optional SF Symbol)
  - `tint` (`string`, optional color token)
  - `heading` (`number`, optional degrees `0...360` for directional vehicle/arrow icons)
  - `style` (`"marker" | "pin" | "pill" | "icon"`, optional — `"pill"` renders a callout badge, `"icon"` renders a rotatable circular icon annotation)
- `polylines` (`AGUIMapPolyline[]`, optional) / `polylinesBind` (`string`, optional): Array of route overlays `{ id?, coordinates: [{ latitude, longitude }], color?, lineWidth?, dashed? }`.
- `cameraMode` (`"manual" | "region" | "fitMarkers" | "followUser"`, optional):
  - `"fitMarkers"` automatically frames all visible markers (accounting for any `drawer` bottom inset).
  - `"region"` tracks `regionBind` (`{ latitude, longitude, latitudeDelta, longitudeDelta }`).
  - `"followUser"` follows live `$location` when authorized.
- `regionBind` (`string`, optional): State path to `{ latitude, longitude, latitudeDelta?, longitudeDelta? }`.
- `showsUserLocation` (`boolean`, optional): Displays the live user location dot **only** when the mini-app has declared and been granted `locationWhenInUse`.
- `showsUserLocationButton` (`boolean`, optional): Shows the native MapKit recenter button when authorized.
- `showsCompass` (`boolean`, optional): Shows the MapKit compass control.
- `bottomInset` (`number`, optional): Explicit bottom safe-area padding in points (automatic when placed in `drawer.background`).
- `mapStyle` (`"standard" | "imagery" | "hybrid"`, default `"standard"`)
- `interactionModes` (`Array<"pan" | "zoom" | "rotate" | "pitch" | "all" | "none">`, default `["all"]`)

### `webView` (alias `webview`)
Embedded `WKWebView`.
- `url` (`string`, supports `{{...}}`) **or** `artifactId` (`string`)
- `allowsBackForwardNavigationGestures` (`boolean`, default `true`)

---

## 3. Interactive Controls

### `button`
Interactive button (`SwiftUI.Button`).
- `label` (`string`, **required**, supports `{{...}}` interpolation)
- `systemImage` (`string`, optional SF Symbol)
- `action` (`AGUIAction`, optional) and/or `actions` (`AGUIAction[]`, optional)
- `role` (`"destructive" | "cancel"`, optional)
- Apply `"maxWidth": "infinity"` + `"buttonStyle": "borderedProminent"` in its style for full-width primary CTA pills.

### `toggle`
Two-way boolean switch (`SwiftUI.Toggle`).
- `bind` (`string`, **required** — local or `$app.*`)
- `label` (`string`, default `""`)
- `systemImage` (`string`, optional)
- `toggleStyle` (`"automatic" | "switch" | "button"`, default `"automatic"`)

### `textField`
Two-way single-line text input (`SwiftUI.TextField` / `SecureField`).
- `bind` (`string`, **required**)
- `placeholder` (`string`, default `""`)
- `label` (`string`, optional accessibility/prompt label)
- `secure` (`boolean`, default `false`)
- `keyboardType` (`"default" | "email" | "number" | "decimal" | "url" | "phone"`)
- `autocapitalization` (`"sentences" | "words" | "characters" | "never"`)
- `autocorrectionDisabled` (`boolean`)
- `textFieldStyle` (`"automatic" | "plain" | "roundedBorder"`, default `"roundedBorder"`)
- `submitLabel` (`"done" | "go" | "send" | "search" | "next" | "continue" | "return"`)
- `autoFocus` (`boolean`, optional): Automatically focuses the text field when it appears (great for search overlays).
- `clearButton` (`boolean`, optional): Shows an inline clear (`xmark.circle.fill`) button while text is non-empty.
- `onSubmit` (`AGUIAction | AGUIAction[]`, optional): Actions fired when the user presses the keyboard submit key.

### `textArea` (alias `textarea`)
Two-way multi-line text input (`SwiftUI.TextEditor`).
- `bind` (`string`, **required**)
- `placeholder` (`string`, optional)
- `minHeight` (`number`, default `96`)
- `autocorrectionDisabled` (`boolean`)

### `picker`
Two-way selection control (`SwiftUI.Picker`).
- `bind` (`string`, **required**)
- `label` (`string`, default `""`)
- `options` (`Array<string | { label?, value?, systemImage? }>`, optional)
- `optionsBind` (`string`, optional): State path to a dynamic array of strings or `{ label, value, systemImage }` objects.
- `placeholder` (`string`, optional): **Omit** when `pickerStyle: "segmented"`.
- `pickerStyle` (`"automatic" | "menu" | "segmented" | "wheel" | "inline"`, default `"automatic"`)

### `datePicker`
Two-way date/time picker (`SwiftUI.DatePicker`).
- `bind` (`string`, **required** — stores `"yyyy-MM-dd"`, `"HH:mm"`, or ISO-8601 string)
- `label` (`string`, default `""`)
- `displayedComponents` (`Array<"date" | "hourAndMinute" | "time">`, default `["date", "hourAndMinute"]`)
- `datePickerStyle` (`"automatic" | "compact" | "graphical" | "wheel"`, default `"automatic"`)
- `minDate` / `maxDate` (`string`, optional)

### `slider`
Two-way numeric range slider (`SwiftUI.Slider`).
- `bind` (`string`, **required**)
- `min` (`number`, default `0`)
- `max` (`number`, default `100`)
- `step` (`number`, optional)
- `label` (`string`, optional)

---

## 7. v0.4 Modular, Navigation & Zero-Wait Components

### `tabs` (alias `tabView`)
Native `SwiftUI.TabView` container for top-level multi-tab apps. Each tab can render an embedded `screenId`, a remote `url` (with 0ms `shell` / `cacheBlockId`), or an inline `node`.
- `selectionBind` (`string`, optional): State key (or `$app.<key>`) bound to the active tab `id`.
- `tabs` (`AGUITabItem[]`, required, non-empty): Each tab item supports:
  - `id` (`string`, required): Unique tab identifier.
  - `title` (`string`, required): Tab bar title.
  - `systemImage` (`string`, optional): SF Symbol icon name.
  - `badge` (`string`, optional): Static badge text (supports `{{...}}` interpolation).
  - `badgeBind` (`string`, optional): State path for dynamic badge text.
  - One of:
    - `screenId` (`string`): Embedded or imported/prefetched screen ID.
    - `url` (`string`): Remote endpoint returning `AGUIDocument`, `AGUIScreen`, or `AGUIServerResponse` (supports `method`, `headers`, `shell`, `cacheBlockId`).
    - `node` (`AGUINode`): Inline node tree.
  - `data` (`AGUINavigationData`, optional): Input payload passed into the tab's `$input`.

### `blockRef` (alias `componentRef`)
Instantiates a reusable `AGUINode` defined in `document.blocks` or imported/prefetched via a `kind: "node"` external block, binding `props` into `$props.*`. Guards automatically against recursive cycles.
- `ref` (`string`, required): Block ID (supports `{{...}}` interpolation).
- `props` (`object`, optional): Key-value dictionary interpolated at render time and exposed inside the referenced block as `{{$props.<key>}}`.
- `fallback` (`AGUINode`, optional): Fallback node (e.g. `skeleton`) rendered if the block is not yet resolved.

### `skeleton` (alias `shimmer`)
Native animated shimmer placeholder used inside 0ms `shell` views, `remoteSlot`, and `blockRef.fallback`.
- `shape` (`"rect" | "rectangle" | "roundedRectangle" | "capsule" | "circle" | "text" | "lines"`, default `"rect"`)
- `lines` (`integer >= 1`, optional): Number of shimmer text bars when `shape` is `"text"`/`"lines"`.
- `lineSpacing` (`number >= 0`, optional): Vertical spacing between shimmer text lines.
- `width` (`number >= 0`, optional)
- `height` (`number >= 0`, optional)
- `cornerRadius` (`number >= 0`, optional)

### `remoteSlot` (or `screenSlot` with `url`)
Embedded region that fetches and renders a remote screen, fragment, or `AGUIServerResponse` inline inside a parent screen while showing a 0ms `cacheBlockId` or `shell` immediately. Note: when updating a `screenSlot` from a server `AGUIServerResponse.slots` map, the map key matches the `screenSlot` node's `id` property (overriding `screenId`/`screenIdBind` until cleared).
- `url` (`string`, required): Remote URL (supports `{{...}}` interpolation).
- `method` (`AGUIHTTPMethod`, optional, default `"GET"`).
- `headers` (`object`, optional).
- `data` (`AGUINavigationData`, optional): Passed as `$input` to the `shell` and as query/body params to the endpoint.
- `shell` (`AGUIShellSpecification`, optional): `screenId` string, `{ "screenId": "..." }`, or inline `AGUINode` (e.g. `skeleton` layout) rendered at 0ms while loading.
- `cacheBlockId` (`string`, optional): Cached screen block ID rendered immediately if warm and auto-populated on response.

> **Keyboard UX Note:** `scroll` and `list` automatically apply `.scrollDismissesKeyboard(.interactively)`, and tapping `button`, `onTap`, `onItemTap`, `tabs`, or submitting `textField` automatically dismisses the iOS keyboard (alongside an iOS keyboard toolbar **Done** button).
