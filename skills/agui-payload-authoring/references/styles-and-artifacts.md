# AGUI v0.3 Styles & Artifacts Reference

## 1. Style Resolution & Precedence

Each node resolves styles in deterministic left-to-right order (later properties override earlier ones):
1. `node.style` (named entry in `screen.styles` or inherited `document.styles`)
2. `node.styles` (array of named styles merged in order)
3. `node.inlineStyle` (inline `AGUIStyle` object)
4. `node.styleWhen` (array of `{ "condition": "...", "style"?, "styles"?, "inlineStyle"? }` — every entry whose `condition` evaluates truthy is merged on top in order)
5. Dynamic color interpolation: `foregroundColor`, `backgroundColor`, `borderColor`, and `shadow.color` support `{{...}}` templates (including `{{$app.*}}` and `{{$item.*}}`), resolved live after style merging.

Embedded screens in `document.screens` inherit all `document.styles` and `document.artifacts`, and can add or override entries locally in `screen.styles` / `screen.artifacts`.

---

## 2. `AGUIStyle` Properties

| Property | Type | Accepted Values & Notes |
| :--- | :--- | :--- |
| `font` | `string` | `largeTitle`, `title`, `title2`, `title3`, `headline`, `subheadline`, `body`, `callout`, `caption`, `caption2`, `footnote` |
| `fontSize` | `number` | Custom point size (`> 0`). Takes precedence over `font`. |
| `fontWeight` | `string` | `ultraLight`, `thin`, `light`, `regular`, `medium`, `semibold`, `bold`, `heavy`, `black` |
| `foregroundColor` | `string` | Color token, hex (`#RGB`, `#RRGGBB`, `#RRGGBBAA`), or `{{...}}` interpolation. |
| `backgroundColor` | `string` | Color token, hex, or `{{...}}` interpolation. |
| `padding` | `number \| object` | Uniform number or `{ "top": 12, "leading": 16, "bottom": 12, "trailing": 16 }`. Applied **before** background, clip, border, and shadow. |
| `cornerRadius` | `number` | Points (`>= 0`). Clips background and rounds border. |
| `clipShape` | `string` | `circle`, `capsule`, `roundedRectangle`. Overrides default clipping shape (also shapes `borderColor` stroke). |
| `borderColor` | `string` | Color token, hex, or `{{...}}`. Draws an inset `.strokeBorder(...)` so full-width rows inside `list` never clip side borders! |
| `borderWidth` | `number` | Stroke width in points (default `1` when `borderColor` is set). |
| `shadow` | `object` | `{ "color"?: string, "radius"?: number (default 8), "x"?: number, "y"?: number }`. Applied outside the clipped shape. |
| `width` / `height` | `number` | Fixed frame dimensions in points (`>= 0`). |
| `maxWidth` / `maxHeight` | `number \| "infinity"` | Flexible frame expansion. Applying `"maxWidth": "infinity"` to a `button` expands `bordered`/`borderedProminent` pills edge-to-edge. |
| `frameAlignment` | `string` | `leading`, `center`, `trailing`, `top`, `bottom`, `topLeading`, `topTrailing`, `bottomLeading`, `bottomTrailing` |
| `opacity` | `number` | `0.0` – `1.0` |
| `buttonStyle` | `string` | `automatic`, `bordered`, `borderedProminent`, `plain`. Use `"plain"` with explicit `backgroundColor`, `foregroundColor`, `padding`, `cornerRadius`, and `maxWidth: "infinity"` for custom brand-colored full-width CTA pills (styles apply inside the tappable button bounds); `"borderedProminent"` uses the native system accent pill. |
| `ignoresSafeArea` | `boolean \| string \| string[]` | `true` (all edges), `false`, a single edge (`all`, `top`, `bottom`, `leading`, `trailing`, `horizontal`, `vertical`), or an array of edges. Expands the node's own frame into safe areas—use directly on full-bleed `map` views, or on a dedicated empty background `vstack` inside a `zstack` so foreground content stays inside safe areas. |

---

## 3. Supported Color Tokens

- **Hex:** `#RGB`, `#RRGGBB`, `#RRGGBBAA` (e.g., `"#FFD400"`, `"#111827"`, `"#00000026"`).
- **Semantic foreground / accent:** `primary`, `secondary`, `tertiary`, `accent`.
- **Standard SwiftUI colors:** `red`, `orange`, `yellow`, `green`, `mint`, `teal`, `cyan`, `blue`, `indigo`, `purple`, `pink`, `brown`, `gray` (or `grey`), `white`, `black`, `clear`.
- **Adaptive system surfaces:** `systemBackground`, `secondarySystemBackground`, `tertiarySystemBackground` (adapt automatically on iOS and macOS light/dark mode).

---

## 4. `styleWhen` Example (Selected Card / Expandable Row)

```json
{
  "type": "vstack",
  "style": "optionCard",
  "styleWhen": [
    {
      "condition": "$item.isSelected",
      "style": "optionCardSelected"
    }
  ],
  "children": [
    { "type": "text", "text": "{{$item.title}}", "style": "headline" },
    {
      "type": "text",
      "text": "{{$item.details}}",
      "visibleWhen": "$item.isSelected",
      "transition": "opacity"
    }
  ]
}
```

Pair `styleWhen` and `visibleWhen` toggles with an `"animate"` action (e.g. `{ "type": "animate", "animation": "snappy", "action": ... }`) so border highlights and detail expansions animate smoothly.

---

## 5. Artifacts (`document.artifacts` / `screen.artifacts`)

Artifacts declare reusable media or external resources referenced by `artifactId` on `image`, `link`, or `webView` nodes.

```json
"artifacts": {
  "heroIcon": {
    "kind": "image",
    "source": { "type": "sfSymbol", "name": "sparkles" }
  },
  "banner": {
    "kind": "image",
    "source": { "type": "url", "url": "https://example.com/banner.png" }
  },
  "inlineThumb": {
    "kind": "image",
    "source": { "type": "base64", "data": "<base64-png-or-jpeg>" }
  },
  "bundledLogo": {
    "kind": "image",
    "source": { "type": "bundle", "name": "AppLogo" }
  },
  "termsLink": {
    "kind": "link",
    "source": { "type": "url", "url": "https://example.com/terms" }
  }
}
```

- Supported `kind`: `"image"`, `"document"`, `"pdf"`, `"link"`.
- Supported `source.type`:
  - `"sfSymbol"` (`name`)
  - `"bundle"` (`name`)
  - `"base64"` (`data`)
  - `"url"` (`url` — supports `{{...}}` interpolation when rendered in `image`)
