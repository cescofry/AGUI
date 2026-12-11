# AGUI v0.2 Styles & Artifacts Reference

## Style Resolution & Inheritance

1. Named styles live in `document.styles` (and optionally `screen.styles`).
2. Embedded screens in `document.screens` automatically inherit all `document.styles`; any style with the same key in `screen.styles` replaces the parent entry.
3. On any node, styles merge left-to-right: `node.style` → each item in `node.styles` → `node.inlineStyle`. Later non-nil properties override earlier ones.

## `AGUIStyle` Properties

| Property | Accepted Values | Notes |
| :--- | :--- | :--- |
| `font` | `"largeTitle"`, `"title"`, `"title2"`, `"title3"`, `"headline"`, `"subheadline"`, `"body"`, `"callout"`, `"caption"`, `"footnote"` | Dynamic Type semantic font |
| `fontSize` | `number` (points) | Explicit system font size (overrides `font`) |
| `fontWeight` | `"ultraLight"`, `"thin"`, `"light"`, `"regular"`, `"medium"`, `"semibold"`, `"bold"`, `"heavy"`, `"black"` | Applied to both semantic and sized fonts |
| `foregroundColor` | Named color or `#RGB` / `#RRGGBB` / `#RRGGBBAA` | Text/icon tint |
| `backgroundColor` | Named color or hex | Background fill (clipped by `cornerRadius`) |
| `padding` | `number` (all edges) OR `{ "top"?: n, "leading"?: n, "bottom"?: n, "trailing"?: n }` | Applied inside background/border |
| `cornerRadius` | `number` | Clips background and border stroke |
| `borderColor` | Named color or hex | Rounded rectangle border color |
| `borderWidth` | `number` (default `1` when `borderColor` is set) | Stroke width in points |
| `width`, `height` | `number` | Fixed frame size |
| `maxWidth`, `maxHeight` | `number` OR `"infinity"` | Flexible expansion (use `"maxWidth": "infinity"` for full-width cards and banners; on `button` nodes it expands the outer frame rather than stretching the inner `borderedProminent`/`bordered` pill) |
| `frameAlignment` | `"leading"`, `"center"`, `"trailing"`, `"top"`, `"bottom"`, `"topLeading"`, `"topTrailing"`, `"bottomLeading"`, `"bottomTrailing"` | Alignment inside explicit/max frame |
| `opacity` | `number` (`0.0` – `1.0`) | View opacity |
| `buttonStyle` | `"automatic"`, `"bordered"`, `"borderedProminent"`, `"plain"` | SwiftUI button style (applies to `button` nodes) |

### Supported Named Colors
- Semantic: `primary`, `secondary`, `tertiary`, `accent`, `systemBackground`, `secondarySystemBackground`, `tertiarySystemBackground`, `clear`
- Standard: `red`, `orange`, `yellow`, `green`, `mint`, `teal`, `cyan`, `blue`, `indigo`, `purple`, `pink`, `brown`, `gray`, `white`, `black`
- Hex: `#RGB`, `#RRGGBB`, `#RRGGBBAA` (e.g. `"#FF3B301F"` for translucent red banner fills)

---

## Artifacts (`document.artifacts` / `screen.artifacts`)

Artifacts declare reusable media or URL assets referenced via `artifactId`. Embedded screens inherit `document.artifacts` and can override or add keys.

```json
"artifacts": {
  "heroSymbol": {
    "kind": "image",
    "source": { "type": "sfSymbol", "name": "car.fill" }
  },
  "brandBanner": {
    "kind": "image",
    "source": { "type": "url", "url": "https://example.com/banner.png" }
  },
  "inlineIcon": {
    "kind": "image",
    "source": { "type": "base64", "data": "data:image/png;base64,iVBORw0K..." }
  },
  "docsLink": {
    "kind": "link",
    "source": { "type": "url", "url": "https://example.com/docs" }
  }
}
```

- `kind`: `"image"` | `"document"` | `"pdf"` | `"link"`
- `source.type`:
  - `"sfSymbol"` (`"name": string`)
  - `"bundle"` (`"name": string`)
  - `"base64"` (`"data": string` — raw base64 or `data:<mime>;base64,...`)
  - `"url"` (`"url": string` — supports `{{...}}` state interpolation)

> Tip: For dynamic remote images computed in state (such as a selected product or car photo), you can bind `"url": "{{carImageURL}}"` directly on an `"image"` node without declaring a separate artifact.
