# AGUI Component Catalogue

**Current Schema Version:** `0.2`  
**Status Legend:**
- `Implemented` — Full v0.2 behavior decoded, rendered in SwiftUI, and covered by unit tests.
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
| `AGUINavigationContainer` | `Implemented` | `document.screens`, `navigate` (`push` / `modal`), `pop`, `dismiss`, `popToRoot` | Isolated mini-app `NavigationStack` + modal sheet host with instant remote loading UI |
| `list` / `table` | `Planned` | — | Data-bound lists and tables |
| `tabs` | `Planned` | — | Tab bar container |

All nodes (containers and views) support `id`, `style`, `styles`, `inlineStyle`, `visibleWhen`, and `disabledWhen`.

---

## 2. Views

| Type (`node.type`) | Status | Properties | Notes |
| :--- | :--- | :--- | :--- |
| `text` | `Implemented` | `text` (supports `{{stateKey}}` & `{{nested.path}}` interpolation), `lineLimit`, `multilineAlignment` (`leading`, `center`, `trailing`) | Static or live state-interpolated text |
| `image` | `Implemented` | `artifactId`, `systemName`, or `url` (interpolated), `contentMode` (`fit`, `fill`), `renderingMode` (`original`, `template`) | Resolves SF Symbols, bundled assets, base64 inline images, and remote URLs (`AsyncImage`) |
| `button` | `Implemented` | `label`, `systemImage`, `action` / `actions`, `role` (`destructive`, `cancel`) | Executes built-in, navigation, timer, JS, or custom host actions |
| `divider` | `Implemented` | — | Hairline divider (`SwiftUI.Divider`) |
| `toggle` | `Implemented` | `label`, `bind`, `systemImage`, `toggleStyle` (`automatic`, `switch`, `button`) | Two-way boolean binding (`SwiftUI.Toggle`) |
| `textField` | `Implemented` | `placeholder`, `label`, `bind`, `secure`, `keyboardType` (`default`, `email`, `number`, `decimal`, `url`, `phone`), `autocapitalization` (`sentences`, `words`, `characters`, `never`), `autocorrectionDisabled`, `textFieldStyle` (`automatic`, `plain`, `roundedBorder`), `submitLabel` (`done`, `go`, `send`, `search`, `next`, `continue`, `return`) | Two-way single-line string input (`SwiftUI.TextField` / `SecureField`) |
| `textArea` | `Implemented` | `placeholder`, `bind`, `minHeight`, `autocorrectionDisabled` | Multi-line string editor with placeholder overlay (`SwiftUI.TextEditor`; also decodes alias `textarea`) |
| `picker` | `Implemented` | `label`, `options` (array of strings or `{ label, value, systemImage }`), `optionsBind` (state path to dynamic array), `placeholder` (omit for `segmented`), `bind`, `pickerStyle` (`automatic`, `menu`, `segmented`, `wheel`, `inline`) | Two-way string selection control (`SwiftUI.Picker`) with static or reactive state-bound options |
| `datePicker` | `Implemented` | `label`, `bind`, `displayedComponents` (`date`, `hourAndMinute`), `datePickerStyle` (`automatic`, `compact`, `graphical`, `wheel`), `minDate`, `maxDate` | Two-way date/time selection (`SwiftUI.DatePicker`, stored as `yyyy-MM-dd`, `HH:mm`, or ISO-8601 string) |
| `slider` | `Implemented` | `min`, `max`, `step`, `label`, `bind` | Two-way numeric range control (`SwiftUI.Slider`) |
| `link` | `Implemented` | `label`, `url` / `artifactId`, `systemImage` | External URL or URL-artifact link (`SwiftUI.Link`) |
| `map` | `Implemented` | `latitude`, `longitude`, `latitudeDelta`, `longitudeDelta`, `markers` (`[{ id, title, latitude, longitude, systemImage, tint }]`), `mapStyle` (`standard`, `imagery`, `hybrid`), `interactionModes` (`pan`, `zoom`, `rotate`, `pitch`, `all`, `none`) | Native interactive MapKit view (`MapKit.Map` with `Marker` annotations) |
| `webView` | `Implemented` | `url` / `artifactId`, `allowsBackForwardNavigationGestures` | Native `WKWebView` (inline node or full-screen navigation destination with loading progress, reload, error/retry, and Safari link) |

---

## 3. Styling (`document.styles` & `node.style` / `node.styles` / `node.inlineStyle`)

Views can reference a single named style (`"style": "title"`), an ordered list of named styles (`"styles": ["card", "highlighted"]`), and/or an inline override (`"inlineStyle": { ... }`). Embedded screens in `document.screens` inherit parent `styles` and can override or add screen-local styles.

| Property | Status | Accepted Values | Notes |
| :--- | :--- | :--- | :--- |
| `font` | `Implemented` | `largeTitle`, `title`, `title2`, `title3`, `headline`, `subheadline`, `body`, `callout`, `caption`, `footnote` | Semantic Dynamic Type styles |
| `fontSize` | `Implemented` | Number (points) | Custom system font size (takes precedence over `font`) |
| `fontWeight` | `Implemented` | `ultraLight`, `thin`, `light`, `regular`, `medium`, `semibold`, `bold`, `heavy`, `black` | Applied to both semantic and sized fonts |
| `foregroundColor` | `Implemented` | Semantic color name or `#RGB` / `#RRGGBB` / `#RRGGBBAA` hex | Named: `primary`, `secondary`, `tertiary`, `accent`, `red`, `orange`, `yellow`, `green`, `mint`, `teal`, `cyan`, `blue`, `indigo`, `purple`, `pink`, `brown`, `gray`, `white`, `black`, `clear` |
| `backgroundColor` | `Implemented` | Semantic color name or hex | Supports `systemBackground`, `secondarySystemBackground`, `tertiarySystemBackground` |
| `padding` | `Implemented` | Number (uniform) or `{ top, leading, bottom, trailing }` | Applied before background/border/cornerRadius |
| `cornerRadius` | `Implemented` | Number (points) | Clips background and shapes border |
| `borderColor` | `Implemented` | Semantic color name or hex | Draws rounded rect stroke using `cornerRadius` |
| `borderWidth` | `Implemented` | Number (points, default `1` when `borderColor` is set) | Stroke width |
| `width` / `height` | `Implemented` | Number (points) | Fixed frame dimensions |
| `maxWidth` / `maxHeight` | `Implemented` | Number or `"infinity"` | Flexible frame expansion (also stretches `bordered`/`borderedProminent` button pills when applied to `button`) |
| `frameAlignment` | `Implemented` | `leading`, `center`, `trailing`, `top`, `bottom`, `topLeading`, `topTrailing`, `bottomLeading`, `bottomTrailing` | Alignment within explicit/max frame |
| `opacity` | `Implemented` | `0.0` – `1.0` | View opacity |
| `buttonStyle` | `Implemented` | `automatic`, `bordered`, `borderedProminent`, `plain` | Applied to `button` nodes |
| `shadow` | `Planned` | `{ color, radius, x, y }` | Drop shadow modifier |
| `gradient` | `Planned` | Linear/radial gradient stops | Gradient fills |

---

## 4. State, Lifecycle, Reactive JavaScript Binders & Actions

### State (`document.state` / `screen.state`)

| Feature | Status | Details |
| :--- | :--- | :--- |
| Structured `AGUIValue` | `Implemented` | `null`, `string`, `int`, `double`, `bool`, `array`, and `object` |
| Dot-path interpolation | `Implemented` | `{{key}}`, `{{nested.path}}`, `{{items.0.name}}`, and `{{$input.key}}` resolve live from `AGUIStateStore` |
| Conditions (`visibleWhen` / `disabledWhen`) | `Implemented` | Truthiness check on any top-level or dot-path state key (with optional `!key` negation) on any node |
| Two-way input bindings | `Implemented` | Two-way `AGUIStateStore` bindings backing `toggle`, `textField`, `textArea`, `picker`, `datePicker`, and `slider` |
| Activation input (`$input`) | `Implemented` | Navigation `data` is passed into embedded screens and loaded remote payloads as `$input` (and `input` inside JS scripts) |

### Lifecycle (`document.lifecycle` / `screen.lifecycle`)

| Hook | Status | Details |
| :--- | :--- | :--- |
| `willActivate` | `Implemented` | Action or action array executed whenever the screen appears (initial mount and re-appear after a pushed child screen pops back), before initial reactive binding evaluation |
| `willDeactivate` | `Implemented` | Action or action array executed whenever the screen disappears (popped, dismissed, or covered by a pushed screen); automatically cancels all active screen timers |

### Reactive Binders (`document.bindings` / `screen.bindings`)

| Type | Status | Properties | Notes |
| :--- | :--- | :--- | :--- |
| `javascript` | `Implemented` | `id`, `inputs` (state keys/paths to observe), `script`, `output` (optional shorthand key) | Runs in an isolated `JavaScriptCore` context with `(inputs, state, input)` args. Return `{ state, actions }` (or a plain value when `output` is set). Includes no-op suppression, 16-pass cascade cycle protection, `console.log/warn/error` diagnostics, and exception isolation. |

### Actions (`button.action` / `button.actions` / `lifecycle` / JS-emitted)

| Action (`type`) | Status | Properties | Notes |
| :--- | :--- | :--- | :--- |
| `setState` | `Implemented` | `key`, `value` | Sets a state key to any `AGUIValue` |
| `increment` | `Implemented` | `key`, `amount` (optional, default `1`) | Increments an `int` or `double` state value |
| `toggle` | `Implemented` | `key` | Flips a `bool` state value |
| `resetState` | `Implemented` | — | Resets screen state to initial values and re-evaluates reactive bindings |
| `sequence` | `Implemented` | `actions` | Runs multiple actions in order |
| `navigate` | `Implemented` | `presentation` (`push` / `modal`), `destination` (`screen` / `remotePayload` / `webView`), `data` (`{ fromState, static }`) | Navigates immediately; `remotePayload` shows a loading view while fetching via `AGUINetworkController` (for `GET`/`query`, scalars stringify, `null` is omitted, arrays repeat keys, objects serialize as compact JSON; `data` is also injected into `$input`) |
| `pop` | `Implemented` | — | Pops the top pushed screen (or dismisses modal if at modal root) |
| `dismiss` | `Implemented` | — | Dismisses the active modal (or pops / dismisses root mini-app) |
| `popToRoot` | `Implemented` | — | Pops all pushed screens back to the root of the current stack |
| `startTimer` | `Implemented` | `id`, `interval` (or `delay`), `repeats` (default `false`), `action` / `actions` | Lifecycle-scoped timer automatically cancelled on `willDeactivate` |
| `cancelTimer` | `Implemented` | `id` | Cancels a running named timer |
| `javascript` | `Implemented` | `id`, `inputs` (optional), `script`, `output` (optional) | Imperative `JavaScriptCore` execution returning `{ state, actions }` (or plain value for `output`) |
| `custom` | `Implemented` | `name`, `payload` (optional dictionary) | Dispatches to host-registered `AGUIActionRegistry` handlers |

---

## 5. Artifacts (`document.artifacts`)

| Kind (`artifact.kind`) | Source (`artifact.source.type`) | Status | Notes |
| :--- | :--- | :--- | :--- |
| `image` | `sfSymbol` (`name`) | `Implemented` | Native iOS/macOS SF Symbol |
| `image` | `bundle` (`name`) | `Implemented` | Asset catalog or bundled image resource |
| `image` | `base64` (`data`) | `Implemented` | Self-contained inline PNG/JPEG image in JSON |
| `image` | `url` (`url`) | `Implemented` | Remote image loaded asynchronously via `AsyncImage` (supports `{{...}}` interpolation) |
| `link` | `url` (`url`) | `Implemented` | External URL referenced by `link` or `webView` nodes |
| `pdf` | `url` (`url`) | `Partial` | Decodes cleanly and opens via `link`/`webView`; native inline PDFKit viewer is planned |

---

## 6. Payload Envelope Structure (`v0.2`)

```json
{
  "schemaVersion": "0.2",
  "id": "unique-app-id",
  "title": "Sample App",
  "description": "Short summary shown in the sample grid.",
  "icon": "sparkles",
  "state": {
    "username": "",
    "canSubmit": false
  },
  "styles": {
    "title": {
      "font": "title2",
      "fontWeight": "bold",
      "foregroundColor": "#D93829"
    }
  },
  "artifacts": {
    "hero": {
      "kind": "image",
      "source": { "type": "sfSymbol", "name": "sparkles" }
    }
  },
  "lifecycle": {
    "willActivate": [],
    "willDeactivate": []
  },
  "bindings": [
    {
      "id": "validate",
      "type": "javascript",
      "inputs": ["username"],
      "output": "canSubmit",
      "script": "return (inputs.username || '').trim().length > 0;"
    }
  ],
  "screens": {
    "welcome": {
      "title": "Welcome",
      "root": {
        "type": "text",
        "text": "Hello {{$input.username}}!"
      }
    }
  },
  "root": {
    "type": "vstack",
    "spacing": 16,
    "children": [
      { "type": "textField", "placeholder": "Name", "bind": "username" },
      {
        "type": "button",
        "label": "Continue",
        "disabledWhen": "!canSubmit",
        "action": {
          "type": "navigate",
          "presentation": "push",
          "destination": { "type": "screen", "screenId": "welcome" },
          "data": { "fromState": ["username"] }
        }
      }
    ]
  }
}
```
