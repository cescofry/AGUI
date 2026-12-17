# AGUI Component Catalogue

**Current Schema Version:** `0.4` (backward-compatible with `0.2` and `0.3`)  
**Status Legend:**
- `Implemented` — Full v0.4 behavior decoded, rendered in SwiftUI, and covered by unit tests.
- `Partial` — Basic support implemented; missing advanced options noted in remarks.
- `Planned` — Tracked in roadmap; not yet supported by the runtime (decodes safely to an unknown placeholder).

---

## 1. Containers & Navigation

| Type (`node.type` / Host) | Status | Properties | Notes |
| :--- | :--- | :--- | :--- |
| `vstack` | `Implemented` | `spacing`, `alignment` (`leading`, `center`, `trailing`), `children` | Vertical stack (`SwiftUI.VStack`) |
| `hstack` | `Implemented` | `spacing`, `alignment` (`top`, `center`, `bottom`), `children` | Horizontal stack (`SwiftUI.HStack`) |
| `zstack` | `Implemented` | `alignment` (`center`, `top`, `bottom`, `leading`, `trailing`, `topLeading`, `topTrailing`, `bottomLeading`, `bottomTrailing`), `children` | Overlay stack (`SwiftUI.ZStack`) |
| `scroll` | `Implemented` | `axis` (`vertical`, `horizontal`), `showsIndicators`, `children` | Scroll container (`SwiftUI.ScrollView`) |
| `spacer` | `Implemented` | `minLength` | Flexible space (`SwiftUI.Spacer`) |
| `list` (alias `table`) | `Implemented` | `itemsBind`, `dataSource` (`cacheKey`, `idKey`, `queryBind`, `filterFields`, `showAllWhenEmpty`, `displayedItemsKey`, `remote`), `itemIdKey`, `itemTemplate`, `emptyState`, `listStyle`, `rowSeparator`, `rowInsets`, `rowBackground`, `onItemTap`, `leadingSwipeActions`, `trailingSwipeActions` | Native `SwiftUI.List` with `$item`/`$index` row scope, synchronous cache-filtered remote search, and leading/trailing swipe actions |
| `drawer` (alias `bottomSheet`) | `Implemented` | `detents` (`small`/`medium`/`large` or fraction `0.15`–`0.95`), `detentBind`, `isPresentedBind`, `dismissible`, `dragIndicator`, `interactiveBackground`, `cornerRadius`, `backgroundColor`, `background`, `footer`, `children` | Interactive multi-detent bottom drawer over a live interactive background (automatically passes snapped bottom inset to child `map`) |
| `screenSlot` (alias `embeddedScreen`) | `Implemented` | `screenId`, `screenIdBind`, `url` (remote mode), `method`, `headers`, `shell`, `cacheBlockId`, `data` | Renders an embedded screen from `document.screens` (or a remote screen via `AGUIRemoteSlotView`) inline with isolated screen state/lifecycle while sharing `$app`, `mockServices`, and `permissions`; targetable by `AGUIServerResponse.slots` via `id` |
| `remoteSlot` | `Implemented` | `url`, `method`, `headers`, `shell`, `cacheBlockId`, `data` | Remote embedded region with 3-tier 0ms resolution (`cacheBlockId` → `$input`-hydrated `shell` → remote fetch) |
| `tabs` (alias `tabView`) | `Implemented` | `selectionBind`, `tabs` (`id`, `title`, `systemImage`, `badge`, `badgeBind`, `screenId` / `url` + `shell` + `cacheBlockId` / `node`, `data`) | Native `SwiftUI.TabView` supporting embedded screens, remote 0ms-shell tabs, and inline nodes |
| `blockRef` (alias `componentRef`) | `Implemented` | `ref`, `props`, `fallback` | Renders a reusable `AGUINode` from `document.blocks` or external `node` blocks with `$props.*` binding and cycle guard |
| `AGUINavigationContainer` | `Implemented` | `document.screens`, `navigationBarDisplayMode`, `overlayOptions`, `navigate` (`push` / `modal` / `overlay`), `pop`, `dismiss`, `popToRoot` | Isolated mini-app `NavigationStack`, modal sheet host, shared-`@Namespace` overlay stack (`matchedGeometryId` hero morphs), toast banner, alert/confirm presenter, and iOS keyboard `Done` toolbar |

All nodes (containers and views) support `id`, `style`, `styles`, `inlineStyle`, `styleWhen`, `visibleWhen`, `disabledWhen`, `onTap`, `onRefresh` (`.refreshable` on `scroll`/`list`), `longPressTooltip`, `contextMenu`, `matchedGeometryId` (alias `transitionId`), `transition`, and `animation`.

---

## 2. Views

| Type (`node.type`) | Status | Properties | Notes |
| :--- | :--- | :--- | :--- |
| `text` | `Implemented` | `text` (supports `{{stateKey}}`, `{{$app.*}}`, `{{$input.*}}`, `{{$item.*}}`, `{{$index}}`, `{{$location.*}}`), `lineLimit`, `multilineAlignment` (`leading`, `center`, `trailing`) | Static or live state-interpolated text |
| `image` | `Implemented` | `artifactId`, `systemName` (interpolated), or `url` (interpolated), `contentMode` (`fit`, `fill`), `renderingMode` (`original`, `template`) | Resolves SF Symbols, bundled assets, base64 inline images, and remote URLs (`AsyncImage`) |
| `button` | `Implemented` | `label`, `systemImage`, `action` / `actions`, `role` (`destructive`, `cancel`) | Executes built-in, navigation, networking, permission, animation, timer, JS, or custom host actions |
| `divider` | `Implemented` | — | Hairline divider (`SwiftUI.Divider`) |
| `progressView` (alias `progress`) | `Implemented` | `label`, `value`, `valueBind`, `total`, `progressStyle` (`automatic`, `linear`, `circular`), `tint` | Determinate or indeterminate `SwiftUI.ProgressView` |
| `skeleton` (alias `shimmer`) | `Implemented` | `shape` (`rect`, `rectangle`, `roundedRectangle`, `capsule`, `circle`, `text`, `lines`), `lines`, `lineSpacing`, `width`, `height`, `cornerRadius` | Native animated shimmer placeholder for 0ms `shell` views, `remoteSlot`, and `blockRef.fallback` |
| `toggle` | `Implemented` | `label`, `bind`, `systemImage`, `toggleStyle` (`automatic`, `switch`, `button`) | Two-way boolean binding (`SwiftUI.Toggle`) |
| `textField` | `Implemented` | `placeholder`, `label`, `bind`, `secure`, `keyboardType`, `autocapitalization`, `autocorrectionDisabled`, `textFieldStyle`, `submitLabel`, `autoFocus`, `clearButton`, `onSubmit` | Two-way single-line string input (`SwiftUI.TextField` / `SecureField`) |
| `textArea` (alias `textarea`) | `Implemented` | `placeholder`, `bind`, `minHeight`, `autocorrectionDisabled` | Multi-line string editor with placeholder overlay (`SwiftUI.TextEditor`) |
| `picker` | `Implemented` | `label`, `options`, `optionsBind`, `placeholder` (omit for `segmented`), `bind`, `pickerStyle` (`automatic`, `menu`, `segmented`, `wheel`, `inline`) | Two-way string selection control (`SwiftUI.Picker`) |
| `datePicker` | `Implemented` | `label`, `bind`, `displayedComponents` (`date`, `hourAndMinute`), `datePickerStyle`, `minDate`, `maxDate` | Two-way date/time selection (`SwiftUI.DatePicker`) |
| `slider` | `Implemented` | `min`, `max`, `step`, `label`, `bind` | Two-way numeric range control (`SwiftUI.Slider`) |
| `link` | `Implemented` | `label`, `url` / `artifactId`, `systemImage` | External URL or URL-artifact link (`SwiftUI.Link`) |
| `map` | `Implemented` | `latitude`, `longitude`, `latitudeDelta`, `longitudeDelta`, `markers`, `markersBind` (supports `subtitle`, `heading`, `style`: `marker`/`pin`/`pill`/`icon`), `polylines`, `polylinesBind`, `cameraMode` (`manual`/`region`/`fitMarkers`/`followUser`), `regionBind`, `showsUserLocation`, `showsUserLocationButton`, `showsCompass`, `bottomInset`, `mapStyle`, `interactionModes` | Native reactive interactive MapKit view with permission-gated user location, route polylines, auto camera fitting, and drawer inset awareness |
| `webView` (alias `webview`) | `Implemented` | `url` / `artifactId`, `allowsBackForwardNavigationGestures` | Native `WKWebView` (inline node or full-screen navigation destination) |

---

## 3. Styling (`document.styles` & `node.style` / `styles` / `inlineStyle` / `styleWhen`)

Views resolve styles in left-to-right precedence: `style` → `styles` → `inlineStyle` → matching `styleWhen` entries → `{{...}}` color token interpolation. Embedded screens in `document.screens` inherit parent `styles` and can override or add screen-local styles.

| Property | Status | Accepted Values | Notes |
| :--- | :--- | :--- | :--- |
| `font` | `Implemented` | `largeTitle`, `title`, `title2`, `title3`, `headline`, `subheadline`, `body`, `callout`, `caption`, `caption2`, `footnote` | Semantic Dynamic Type styles |
| `fontSize` | `Implemented` | Number (points) | Custom system font size (takes precedence over `font`) |
| `fontWeight` | `Implemented` | `ultraLight`, `thin`, `light`, `regular`, `medium`, `semibold`, `bold`, `heavy`, `black` | Applied to both semantic and sized fonts |
| `foregroundColor` | `Implemented` | Semantic color name, `#RGB`/`#RRGGBB`/`#RRGGBBAA` hex, or `{{...}}` | Named: `primary`, `secondary`, `tertiary`, `accent`, `red`, `orange`, `yellow`, `green`, `mint`, `teal`, `cyan`, `blue`, `indigo`, `purple`, `pink`, `brown`, `gray`/`grey`, `white`, `black`, `clear` |
| `backgroundColor` | `Implemented` | Semantic color name, hex, or `{{...}}` | Supports `systemBackground`, `secondarySystemBackground`, `tertiarySystemBackground` |
| `padding` | `Implemented` | Number (uniform) or `{ top, leading, bottom, trailing }` | Applied before background/clip/border/shadow |
| `cornerRadius` | `Implemented` | Number (points) | Clips background and shapes border |
| `clipShape` | `Implemented` | `circle`, `capsule`, `roundedRectangle` | Clips background and shapes border |
| `borderColor` | `Implemented` | Semantic color name, hex, or `{{...}}` | Draws inset `.strokeBorder(...)` so full-width list rows never clip side strokes |
| `borderWidth` | `Implemented` | Number (points, default `1` when `borderColor` is set) | Stroke width |
| `shadow` | `Implemented` | `{ color?, radius?, x?, y? }` | Drop shadow outside clipped shape (`color` supports `{{...}}`) |
| `width` / `height` | `Implemented` | Number (points) | Fixed frame dimensions |
| `maxWidth` / `maxHeight` | `Implemented` | Number or `"infinity"` | Flexible frame expansion |
| `frameAlignment` | `Implemented` | `leading`, `center`, `trailing`, `top`, `bottom`, `topLeading`, `topTrailing`, `bottomLeading`, `bottomTrailing` | Alignment within explicit/max frame |
| `opacity` | `Implemented` | `0.0` – `1.0` | View opacity |
| `buttonStyle` | `Implemented` | `automatic`, `bordered`, `borderedProminent`, `plain` | Applied to `button` nodes |
| `ignoresSafeArea` | `Implemented` | `Bool`, single edge, or array (`all`, `top`, `bottom`, `leading`, `trailing`, `horizontal`, `vertical`) | Full-bleed maps and overlay backdrops |
| `gradient` | `Planned` | Linear/radial gradient stops | Gradient fills |

---

## 4. State, Persistence, Permissions, Networking, Lifecycle & Actions

### State & Namespaces

| Feature | Status | Details |
| :--- | :--- | :--- |
| Screen-local state (`state`) | `Implemented` | Structured `AGUIValue` (`null`, `string`, `int`, `double`, `bool`, `array`, `object`) isolated per screen |
| Shared mini-app state (`appState` / `$app`) | `Implemented` | Observable across all screens and `screenSlot`s in a mini-app; keys in `persistedAppStateKeys` persist to `UserDefaults` scoped to `document.id` |
| Scoped row evaluation (`$item` / `$index`) | `Implemented` | Available inside `list.itemTemplate`, `onItemTap`, swipe actions, tooltips, context menus, and row actions |
| Activation input (`$input`) | `Implemented` | Navigation/`screenSlot`/`remoteSlot`/`tab` `data` injected as `$input` (immediately available in 0ms `shell` views and 3rd JS arg `input`) |
| Reusable block/macro scopes (`$props` / `$params`) | `Implemented` | `$props.*` passed into `blockRef` reusable node blocks; `$params.*` passed into `invokeAction` named action macros |
| External blocks & prefetch (`imports` / `prefetch` / `blocks` / `actions`) | `Implemented` | Blocking `imports` + priority-ordered post-render `prefetch` cached in persistent `AGUIBlockCache` with ETag `304` and `X-AGUI-Cached-Blocks` |
| Declarative polling (`refresh`) | `Implemented` | Lifecycle-scoped `AGUIRefreshController` (`interval`, `endpoint`, `stopWhen`, `onlyWhileActive`), dynamically adjustable or stopped (`"refresh": null`) by server |
| Domain allowlist & Keychain auth (`networkDomains`) | `Implemented` | Enforces allowed hostnames/wildcards (`AGUIDomainGuardNetworkController`) and auto-attaches per-mini-app Keychain bearer tokens (`AGUISecureStore`) |
| Per-mini-app location (`$location`) | `Implemented` | Intersection of per-mini-app consent + OS `CLLocationManager`; redacts coordinates when unauthorized |
| Conditions (`visibleWhen` / `disabledWhen` / `styleWhen`) | `Implemented` | Truthiness checks on local state, `$app.*`, `$input.*`, `$item.*`, `$location.*` with optional `!` negation |

### Mock Services & Permissions

| Feature | Status | Details |
| :--- | :--- | :--- |
| `mockServices` + `mockServerState` | `Implemented` | In-process `AGUIMockServiceNetworkController` matching method/host/`pathPattern` (`:param`, `*`, `**`) with persistent JS `serverState`, simulated `delayMs`, and Network Inspector logging; unmatched URLs pass through to `URLSession` |
| `permissions` | `Implemented` | Top-level manifest (`[{ type: "locationWhenInUse", purpose }]`) enforcing per-mini-app consent alerts and per-app revocation |

### Actions (`AGUIAction`)

| Action (`type`) | Status | Properties | Notes |
| :--- | :--- | :--- | :--- |
| `setState` / `setAppState` / `removeAppState` | `Implemented` | `key`, `value` (`removeAppState`: `key`) | Writes local state or mini-app `$app` state (`setState` with `"$app."` prefix also routes to `$app`) |
| `increment` / `toggle` / `resetState` | `Implemented` | `key`, `amount` (optional) | Numeric increment, boolean flip, or reset screen state |
| `sequence` | `Implemented` | `actions` | Executes actions in order |
| `animate` | `Implemented` | `animation` (curve or `{ type, duration, bounce }`), `action` / `actions` | Wraps actions inside `SwiftUI.withAnimation` |
| `navigate` | `Implemented` | `presentation` (`push` / `modal` / `overlay`), `destination` (`screen` / `inlineScreen` / `remotePayload` + `shell` + `cacheBlockId` / `webView`), `data` | Supports matched geometry hero morphs (`overlay`) and 0ms 3-tier remote shells |
| `pop` / `dismiss` / `popToRoot` | `Implemented` | — | Stack, overlay, and modal dismissal (`popToRoot` clears stack, modals, and overlays) |
| `callback` | `Implemented` | `id`, `event`, `endpoint`/`url`, `method`, `headers`, `data`, `includeAppState`, `loadingKey`, `errorKey`, `cancelPrevious`, `onSuccess`, `onError` | Stateless `AGUICallbackEnvelope` request with `X-AGUI-*` + `Idempotency-Key` headers and automatic `AGUIServerResponse` directive execution |
| `stopRefresh` | `Implemented` | — | Immediately stops the active screen's declarative `refresh` policy |
| `toast` | `Implemented` | `message`, `style` (`info`/`success`/`warning`/`error`), `duration` | Non-blocking animated top banner |
| `alert` / `confirm` (`confirmationDialog`) | `Implemented` | `title`, `message`, `buttons` / `confirmLabel`, `cancelLabel`, `confirmRole`, `onConfirm`, `onCancel` | Native SwiftUI alert and confirmation dialogs |
| `invokeAction` (alias `callAction`) | `Implemented` | `name`, `data` | Runs a named action macro from `document.actions` or external `actions` block with `$params.*` |
| `prefetch` | `Implemented` | `blocks` | Imperatively enqueues background block prefetching |
| `setAuthToken` / `clearAuthToken` | `Implemented` | `tokenKey`, `token` / `fromStateKey` | Stores or clears a Keychain bearer token scoped to `document.id` |
| `startTimer` / `cancelTimer` | `Implemented` | `id`, `interval`/`delay`, `repeats`, `action`/`actions` | Lifecycle-scoped timers auto-cancelled on `willDeactivate` |
| `httpRequest` (alias `fetch`) / `cancelRequest` | `Implemented` | `id`, `url`, `method`, `headers`, `data`, `encoding`, `responseKey`, `statusCodeKey`, `loadingKey`, `errorKey`, `cancelPrevious`, `onSuccess`, `onError` | Lifecycle-scoped async HTTP with stale-response protection and `mockServices` interception |
| `requestPermission` | `Implemented` | `permission`, `statusKey`, `onGranted`, `onDenied` | Prompts per-mini-app consent + OS permission |
| `startLocationUpdates` / `stopLocationUpdates` / `fetchCurrentLocation` | `Implemented` | `targetKey`, `onSuccess`, `onError` | Streams or fetches coordinates into `$location` (auto-stopped on `willDeactivate`) |
| `javascript` (alias `js`) | `Implemented` | `id`, `inputs`, `script`, `output` | Isolated `JavaScriptCore` returning `{ state, appState, action, actions }` (or plain value for `output`) |
| `custom` | `Implemented` | `name`, `payload` | Dispatches to host-registered `AGUIActionRegistry` |

---

## 5. Artifacts (`document.artifacts`)

| Kind (`artifact.kind`) | Source (`artifact.source.type`) | Status | Notes |
| :--- | :--- | :--- | :--- |
| `image` | `sfSymbol` (`name`) | `Implemented` | Native iOS/macOS SF Symbol |
| `image` | `bundle` (`name`) | `Implemented` | Asset catalog or bundled image resource |
| `image` | `base64` (`data`) | `Implemented` | Self-contained inline PNG/JPEG image in JSON |
| `image` | `url` (`url`) | `Implemented` | Remote image loaded via `AsyncImage` (supports `{{...}}` interpolation) |
| `link` | `url` (`url`) | `Implemented` | External URL referenced by `link` or `webView` nodes |
| `pdf` | `url` (`url`) | `Partial` | Opens via `link`/`webView`; native inline PDFKit viewer is planned |
