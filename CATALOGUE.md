# AGUI Component Catalogue

**Current Schema Version:** `0.1`  
**Status Legend:**
- `Implemented` — Full v0.1 behavior decoded, rendered in SwiftUI, and covered by unit tests.
- `Partial` — Basic support implemented; missing advanced options noted in remarks.
- `Planned` — Tracked in roadmap; not yet supported by the runtime (decodes safely to an unknown placeholder).

---

## 1. Containers

| Type (`node.type`) | Status | Properties | Notes |
| :--- | :--- | :--- | :--- |
| `vstack` | `Implemented` | `spacing`, `alignment` (`leading`, `center`, `trailing`), `children` | Vertical stack (`SwiftUI.VStack`) |
| `hstack` | `Implemented` | `spacing`, `alignment` (`top`, `center`, `bottom`), `children` | Horizontal stack (`SwiftUI.HStack`) |
| `zstack` | `Implemented` | `alignment` (`center`, `top`, `bottom`, `leading`, `trailing`, `topLeading`, `topTrailing`, `bottomLeading`, `bottomTrailing`), `children` | Overlay stack (`SwiftUI.ZStack`) |
| `scroll` | `Implemented` | `axis` (`vertical`, `horizontal`), `showsIndicators`, `children` | Scroll container (`SwiftUI.ScrollView`) |
| `spacer` | `Implemented` | `minLength` | Flexible space (`SwiftUI.Spacer`) |
| `list` / `table` | `Planned` | — | Data-bound lists and tables |
| `navigation` | `Planned` | — | Multi-screen navigation stack |
| `tabs` | `Planned` | — | Tab bar container |
| `drawer` / `sheet` | `Planned` | — | Modal sheet / side drawer presentation |

---

## 2. Views

| Type (`node.type`) | Status | Properties | Notes |
| :--- | :--- | :--- | :--- |
| `text` | `Implemented` | `text` (supports `{{stateKey}}` interpolation), `lineLimit`, `multilineAlignment` (`leading`, `center`, `trailing`) | Static or state-interpolated text |
| `image` | `Implemented` | `artifactId` or `systemName`, `contentMode` (`fit`, `fill`), `renderingMode` (`original`, `template`) | Resolves SF Symbols, bundled assets, base64 inline images, and remote URLs |
| `button` | `Implemented` | `label`, `systemImage`, `action` / `actions`, `role` (`destructive`, `cancel`), `disabledWhen` | Executes built-in or custom registered actions |
| `divider` | `Implemented` | — | Hairline divider (`SwiftUI.Divider`) |
| `toggle` | `Implemented` | `label`, `bind`, `systemImage`, `toggleStyle` (`automatic`, `switch`, `button`), `disabledWhen` | Two-way boolean binding (`SwiftUI.Toggle`) |
| `textField` | `Implemented` | `placeholder`, `label`, `bind`, `secure`, `keyboardType` (`default`, `email`, `number`, `decimal`, `url`, `phone`), `autocapitalization` (`sentences`, `words`, `characters`, `never`), `autocorrectionDisabled`, `textFieldStyle` (`automatic`, `plain`, `roundedBorder`), `submitLabel` (`done`, `go`, `send`, `search`, `next`, `continue`, `return`), `disabledWhen` | Two-way single-line string input (`SwiftUI.TextField` / `SecureField`) |
| `textArea` | `Implemented` | `placeholder`, `bind`, `minHeight`, `autocorrectionDisabled`, `disabledWhen` | Multi-line string editor with placeholder overlay (`SwiftUI.TextEditor`; also decodes alias `textarea`) |
| `picker` | `Implemented` | `label`, `options` (array of strings or `{ label, value, systemImage }`), `bind`, `pickerStyle` (`automatic`, `menu`, `segmented`, `wheel`, `inline`), `disabledWhen` | Two-way string selection control (`SwiftUI.Picker`) |
| `datePicker` | `Implemented` | `label`, `bind`, `displayedComponents` (`date`, `hourAndMinute`), `datePickerStyle` (`automatic`, `compact`, `graphical`, `wheel`), `minDate`, `maxDate`, `disabledWhen` | Two-way date/time selection (`SwiftUI.DatePicker`, stored as `yyyy-MM-dd`, `HH:mm`, or ISO-8601 string) |
| `slider` | `Implemented` | `min`, `max`, `step`, `label`, `bind`, `disabledWhen` | Two-way numeric range control (`SwiftUI.Slider`) |
| `link` | `Implemented` | `label`, `url` / `artifactId`, `systemImage`, `disabledWhen` | External URL or URL-artifact link (`SwiftUI.Link`) |
| `map` | `Implemented` | `latitude`, `longitude`, `latitudeDelta`, `longitudeDelta`, `markers` (`[{ id, title, latitude, longitude, systemImage, tint }]`), `mapStyle` (`standard`, `imagery`, `hybrid`), `interactionModes` (`pan`, `zoom`, `rotate`, `pitch`, `all`, `none`) | Native interactive MapKit view (`MapKit.Map` with `Marker` annotations) |

---

## 3. Styling (`document.styles` & `node.style` / `node.styles` / `node.inlineStyle`)

Views can reference a single named style (`"style": "title"`), an ordered list of named styles (`"styles": ["card", "highlighted"]`), and/or an inline override (`"inlineStyle": { ... }`). Styles merge left-to-right so later entries override earlier ones.

| Property | Status | Accepted Values | Notes |
| :--- | :--- | :--- | :--- |
| `font` | `Implemented` | `largeTitle`, `title`, `title2`, `title3`, `headline`, `subheadline`, `body`, `callout`, `caption`, `footnote` | Semantic Dynamic Type styles |
| `fontSize` | `Implemented` | Number (points) | Custom system font size (takes precedence over `font`) |
| `fontWeight` | `Implemented` | `ultraLight`, `thin`, `light`, `regular`, `medium`, `semibold`, `bold`, `heavy`, `black` | Applied to both semantic and sized fonts |
| `foregroundColor` | `Implemented` | Semantic color name or `#RRGGBB` / `#RRGGBBAA` hex | Named: `primary`, `secondary`, `tertiary`, `accent`, `red`, `orange`, `yellow`, `green`, `mint`, `teal`, `cyan`, `blue`, `indigo`, `purple`, `pink`, `brown`, `gray`, `white`, `black`, `clear` |
| `backgroundColor` | `Implemented` | Semantic color name or hex | Supports `systemBackground`, `secondarySystemBackground`, `tertiarySystemBackground` |
| `padding` | `Implemented` | Number (uniform) or `{ top, leading, bottom, trailing }` | Applied before background/border/cornerRadius |
| `cornerRadius` | `Implemented` | Number (points) | Clips background and shapes border |
| `borderColor` | `Implemented` | Semantic color name or hex | Draws rounded rect stroke using `cornerRadius` |
| `borderWidth` | `Implemented` | Number (points, default `1` when `borderColor` is set) | Stroke width |
| `width` / `height` | `Implemented` | Number (points) | Fixed frame dimensions |
| `maxWidth` / `maxHeight` | `Implemented` | Number or `"infinity"` | Flexible frame expansion |
| `frameAlignment` | `Implemented` | `leading`, `center`, `trailing`, `top`, `bottom`, `topLeading`, `topTrailing`, `bottomLeading`, `bottomTrailing` | Alignment within explicit/max frame |
| `opacity` | `Implemented` | `0.0` – `1.0` | View opacity |
| `buttonStyle` | `Implemented` | `automatic`, `bordered`, `borderedProminent`, `plain` | Applied to `button` nodes |
| `shadow` | `Planned` | `{ color, radius, x, y }` | Drop shadow modifier |
| `gradient` | `Planned` | Linear/radial gradient stops | Gradient fills |

---

## 4. Bindings: State & Actions

### State (`document.state`)

| Feature | Status | Details |
| :--- | :--- | :--- |
| Typed values | `Implemented` | `string`, `int`, `double`, `bool` |
| Template interpolation | `Implemented` | `{{key}}` tokens inside `text` nodes resolve live from `AGUIStateStore` |
| Conditional visibility (`visibleWhen`) | `Partial` | Truthiness check on a boolean state key (with optional `!key` negation) on any node |
| Two-way input bindings | `Implemented` | Two-way `AGUIStateStore` bindings backing `toggle`, `textField`, `textArea`, `picker`, `datePicker`, and `slider` |

### Actions (`button.action` / `button.actions`)

| Action (`type`) | Status | Properties | Notes |
| :--- | :--- | :--- | :--- |
| `setState` | `Implemented` | `key`, `value` | Sets a state key to a literal value |
| `increment` | `Implemented` | `key`, `amount` (optional, default `1`) | Increments an `int` or `double` state value |
| `toggle` | `Implemented` | `key` | Flips a `bool` state value |
| `resetState` | `Implemented` | — | Resets all state back to initial `document.state` |
| `sequence` | `Implemented` | `actions` | Runs multiple actions in order |
| `custom` | `Implemented` | `name`, `payload` (optional dictionary) | Dispatches to host-registered `AGUIActionRegistry` handlers |
| `openURL` | `Planned` | `url` | Opens an external URL |
| `openArtifact` | `Planned` | `artifactId` | Opens document/media artifacts (e.g. PDF) |

---

## 5. Artifacts (`document.artifacts`)

| Kind (`artifact.kind`) | Source (`artifact.source.type`) | Status | Notes |
| :--- | :--- | :--- | :--- |
| `image` | `sfSymbol` (`name`) | `Implemented` | Native iOS/macOS SF Symbol |
| `image` | `bundle` (`name`) | `Implemented` | Asset catalog or bundled image resource |
| `image` | `base64` (`data`) | `Implemented` | Self-contained inline PNG/JPEG image in JSON |
| `image` | `url` (`url`) | `Implemented` | Remote image loaded asynchronously via `AsyncImage` |
| `pdf` | `bundle` / `url` / `base64` | `Planned` | Deferred past v0.1 |

---

## 6. Payload Envelope Structure (`v0.1`)

```json
{
  "schemaVersion": "0.1",
  "id": "unique-app-id",
  "title": "Sample App",
  "description": "Short summary shown in the sample grid.",
  "icon": "sparkles",
  "state": {
    "tapCount": 0,
    "showBanner": true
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
  "root": {
    "type": "vstack",
    "spacing": 16,
    "children": [
      { "type": "text", "text": "Tapped {{tapCount}} times", "style": "title" },
      { "type": "button", "label": "Increment", "action": { "type": "increment", "key": "tapCount", "amount": 1 } }
    ]
  }
}
```
