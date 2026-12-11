# AGUI v0.2 Components Reference

Every node object has `"type"` plus optional shared properties:

| Shared Property | Type | Description |
| :--- | :--- | :--- |
| `id` | `string` | Optional identifier for clarity/debugging |
| `style` | `string` | Single named style key from `styles` |
| `styles` | `string[]` | Ordered list of named style keys (merged left-to-right) |
| `inlineStyle` | `AGUIStyle` | Inline style overrides applied last |
| `visibleWhen` | `string` | Condition (`"flag"`, `"!flag"`, `"user.active"`); hides node when false |
| `disabledWhen` | `string` | Condition (`"locked"`, `"!canSubmit"`); disables node and all descendants when true |

---

## Containers

### `vstack`
Vertical stack (`SwiftUI.VStack`).
- `spacing`: `number` (optional)
- `alignment`: `"leading"` | `"center"` | `"trailing"` (default `"center"`)
- `children`: `AGUINode[]`

### `hstack`
Horizontal stack (`SwiftUI.HStack`).
- `spacing`: `number` (optional)
- `alignment`: `"top"` | `"center"` | `"bottom"` (default `"center"`)
- `children`: `AGUINode[]`

### `zstack`
Overlay stack (`SwiftUI.ZStack`).
- `alignment`: `"center"` | `"top"` | `"bottom"` | `"leading"` | `"trailing"` | `"topLeading"` | `"topTrailing"` | `"bottomLeading"` | `"bottomTrailing"`
- `children`: `AGUINode[]`

### `scroll`
Scrollable container (`SwiftUI.ScrollView`). Wrap screen root content in `scroll` for forms and multi-card layouts.
- `axis`: `"vertical"` (default) | `"horizontal"`
- `showsIndicators`: `boolean` (default `true`)
- `children`: `AGUINode[]`

### `spacer`
Flexible spacing (`SwiftUI.Spacer`).
- `minLength`: `number` (optional)

---

## Display Views

### `text`
- `text` **(required)**: `string` (supports `{{stateKey}}`, `{{nested.path}}`, `{{$input.key}}`)
- `lineLimit`: `integer` (optional)
- `multilineAlignment`: `"leading"` | `"center"` | `"trailing"` (default `"leading"`)

### `image`
Provide one of `systemName`, `url`, or `artifactId` (checked in that priority order).
- `systemName`: `string` (SF Symbol name, interpolated)
- `url`: `string` (remote HTTP/HTTPS image URL, interpolated, loaded via `AsyncImage`; renders a `ProgressView` while loading and a missing-photo fallback on invalid/empty URL or network failure — gate dynamic URLs with `"visibleWhen": "myImageURL"` if the initial value is `""`)
- `artifactId`: `string` (key in `document.artifacts` / `screen.artifacts`)
- `contentMode`: `"fit"` (default) | `"fill"`
- `renderingMode`: `"original"` | `"template"`

### `divider`
Hairline separator (`SwiftUI.Divider`). No type-specific properties.

### `map`
Native interactive MapKit view (`MapKit.Map`). Defaults to `minHeight: 220` if no explicit `height`/`maxHeight` style is set.
- `latitude`, `longitude`: `number`
- `latitudeDelta`, `longitudeDelta`: `number` (default `0.05`)
- `mapStyle`: `"standard"` | `"imagery"` | `"hybrid"`
- `interactionModes`: array of `"pan"` | `"zoom"` | `"rotate"` | `"pitch"` | `"all"` | `"none"`
- `markers`: array of `{ "id"?: string, "title": string, "latitude": number, "longitude": number, "systemImage"?: string, "tint"?: string }`

### `webView` (alias: `webview`)
Embedded `WKWebView` with loading bar and error/retry UI. Defaults to `minHeight: 320` if no explicit `height`/`maxHeight` style is set.
- `url`: `string` (HTTP/HTTPS URL, interpolated)
- `artifactId`: `string` (URL artifact key)
- `allowsBackForwardNavigationGestures`: `boolean` (default `true`)

---

## Interactive Controls

### `button`
- `label` **(required)**: `string` (interpolated)
- `systemImage`: `string` (optional SF Symbol)
- `action`: single `AGUIAction` object (optional)
- `actions`: `AGUIAction[]` (optional; if both `action` and `actions` are set, `action` runs first)
- `role`: `"destructive"` | `"cancel"` (optional)

### `toggle`
Two-way boolean binding.
- `bind` **(required)**: `string` (state key)
- `label`: `string` (interpolated, default `""`)
- `systemImage`: `string` (optional)
- `toggleStyle`: `"automatic"` | `"switch"` | `"button"`

### `textField`
Two-way single-line string input (`TextField` or `SecureField`).
- `bind` **(required)**: `string` (state key)
- `placeholder`: `string` (interpolated, default `""`)
- `label`: `string` (optional, interpolated; passed as SwiftUI's accessibility/form title—inside plain `vstack` cards on iOS, use a separate `text` caption node above the field for a visible heading)
- `secure`: `boolean` (default `false`)
- `keyboardType`: `"default"` | `"email"` | `"number"` | `"decimal"` | `"url"` | `"phone"`
- `autocapitalization`: `"sentences"` | `"words"` | `"characters"` | `"never"`
- `autocorrectionDisabled`: `boolean`
- `textFieldStyle`: `"automatic"` | `"plain"` | `"roundedBorder"` (defaults to `roundedBorder`, or `plain` when background/border style is applied)
- `submitLabel`: `"done"` | `"go"` | `"send"` | `"search"` | `"next"` | `"continue"` | `"return"`

### `textArea` (alias: `textarea`)
Two-way multi-line string editor (`TextEditor`) with placeholder overlay.
- `bind` **(required)**: `string` (state key)
- `placeholder`: `string` (interpolated)
- `minHeight`: `number` (default `100`, minimum `36`)
- `autocorrectionDisabled`: `boolean`

### `picker`
Two-way string selection control (`SwiftUI.Picker`).
- `bind` **(required)**: `string` (state key)
- `label`: `string` (interpolated, default `""`)
- `options`: array of plain strings (`"Toyota"`) OR objects `{ "label": string, "value": string, "systemImage"?: string }`
- `optionsBind`: `string` (optional state path pointing to an array of strings or `{ label, value, systemImage }` objects; takes precedence over static `options` when present)
- `placeholder`: `string` (optional; automatically prepends `{ label: placeholder, value: "" }` so initial state `""` represents unselected cleanly without SwiftUI tag warnings. **Omit `placeholder` when `pickerStyle` is `"segmented"`**, otherwise it creates an extra blank segment.)
- `pickerStyle`: `"automatic"` | `"menu"` | `"segmented"` | `"wheel"` | `"inline"`

### `datePicker`
Two-way date/time picker stored as `"yyyy-MM-dd"` (when `["date"]`), `"HH:mm"` (when `["hourAndMinute"]`), or ISO-8601 UTC timestamp.
- `bind` **(required)**: `string` (state key)
- `label`: `string` (interpolated, default `""`)
- `displayedComponents`: array of `"date"` | `"hourAndMinute"` (alias `"time"`)
- `datePickerStyle`: `"automatic"` | `"compact"` | `"graphical"` | `"wheel"`
- `minDate`, `maxDate`: `string` (`"yyyy-MM-dd"`, `"HH:mm"`, or ISO-8601)

### `slider`
Two-way numeric range slider.
- `bind` **(required)**: `string` (state key)
- `min`: `number` (default `0`)
- `max`: `number` (default `1` if `min < 1` else `min + 100`)
- `step`: `number` (optional positive increment)
- `label`: `string` (optional, interpolated)

### `link`
Opens a URL in the system browser (`SwiftUI.Link`). Use `navigate` with `destination.type = "webView"` if you want an in-app browser instead.
- `label` **(required)**: `string` (interpolated)
- `url`: `string` (HTTP/HTTPS URL, interpolated)
- `artifactId`: `string` (URL artifact key)
- `systemImage`: `string` (optional)
