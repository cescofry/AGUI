# AGUI v0.4 External Blocks, Prefetch & Zero-Wait Shells

AGUI v0.4 minimizes payload sizes and eliminates cold-screen waiting spinners by separating **immutable/versioned UI structure** (cached on device in `AGUIBlockCache`) from **live screen state & directives** (small JSON responses).

---

## 1. External Block References (`imports` & `prefetch`)

Both `AGUIDocument` and `AGUIScreen` accept:
- `"imports"`: blocking external blocks fetched (or read from `AGUIBlockCache`) **before** rendering. Use for styles, icons, shared action macros, and `blockRef` components needed on first paint.
- `"prefetch"`: non-blocking hints fetched in the background **after** initial render, ordered by `priority` (`"high"` → `"normal"` → `"low"`). Use to warm secondary screens and card blocks before the user taps.

### `AGUIBlockReference` Schema
```json
{
  "id": "taxi-theme",
  "kind": "styles",
  "url": "https://api.example.com/blocks/taxi-theme.json",
  "version": "1",
  "hash": "sha256:...",
  "priority": "high",
  "headers": { "X-Custom": "value" }
}
```
- `id` (`string`, required): Logical block identifier. For `kind: "node"`, this is the `blockRef.ref` ID. For `kind: "screen"`, this is the `screenId` / `cacheBlockId`.
- `kind` (`"styles"` | `"artifacts"` | `"actions"` | `"node"` | `"screen"`, required).
- `url` (`string`, required): HTTP(S) URL serving the block JSON.
- `version` (`string`, optional): Semantic/revision tag for immutable cache keying (`id@version`).
- `hash` (`string`, optional): Integrity hash (`sha256:<hex>`). When provided, takes precedence over `version` for cache keying and is verified on fetch.
- `priority` (`"high"` | `"normal"` | `"low"`, optional): Prefetch queue order (defaults to `"normal"`).
- `headers` (`object`, optional): Extra HTTP headers.

### Caching & HTTP Validation Behavior
- **Immutable hit:** If `(id, hash/version)` already exists in `AGUIBlockCache`, the runtime loads it from memory/disk with **0 network requests**.
- **Conditional revalidation:** Unversioned blocks send `If-None-Match: <stored-ETag>`; a `304 Not Modified` reuses the cached bytes immediately.
- **Merge precedence:** Document-local `styles`, `artifacts`, `actions`, `blocks`, and `screens` **always override** imported blocks of the same name/ID.
- **Cache advertisement:** Every outgoing `callback`, `remotePayload`, and `remoteSlot` request automatically includes `X-AGUI-Cached-Blocks: id1@v1, id2@v2` so stateless servers know which templates are already cached on the device.

---

## 2. Standalone Block Payload Formats

Each external block URL can serve either a **wrapped envelope** (recommended — enables `--block auto` validation and kind verification) or **direct unwrapped** JSON:

### `styles` block
```json
{
  "kind": "styles",
  "id": "taxi-theme",
  "version": "1",
  "styles": {
    "card": { "backgroundColor": "secondarySystemBackground", "cornerRadius": 14, "padding": 14 },
    "primaryBtn": { "buttonStyle": "borderedProminent", "maxWidth": "infinity" }
  }
}
```

### `artifacts` block
```json
{
  "kind": "artifacts",
  "id": "taxi-icons",
  "version": "1",
  "artifacts": {
    "carIcon": { "kind": "image", "source": { "type": "sfSymbol", "name": "car.fill" } }
  }
}
```

### `actions` block (Reusable Action Macros)
```json
{
  "kind": "actions",
  "id": "taxi-macros",
  "version": "1",
  "actions": {
    "notifySuccess": [
      { "type": "toast", "message": "{{$params.text}}", "style": "success", "duration": 2.5 }
    ]
  }
}
```
Invoke from any action trigger (`{{$params.<key>}}` performs string template interpolation inside macro action fields):
```json
{ "type": "invokeAction", "name": "notifySuccess", "data": { "static": { "text": "Ride booked!" } } }
```

### `node` block (Reusable UI Component for `blockRef`)
```json
{
  "kind": "node",
  "id": "driver-pill",
  "version": "1",
  "node": {
    "type": "hstack",
    "style": "card",
    "children": [
      { "type": "image", "systemName": "person.crop.circle.fill" },
      { "type": "text", "text": "{{$props.driverName}} • {{$props.rating}}★" },
      { "type": "spacer" },
      { "type": "text", "text": "{{$props.eta}}" }
    ]
  }
}
```
Instantiate anywhere via `blockRef`:
```json
{
  "type": "blockRef",
  "ref": "driver-pill",
  "props": {
    "driverName": "{{driverName}}",
    "rating": "{{driverRating}}",
    "eta": "{{etaText}}"
  },
  "fallback": { "type": "skeleton", "shape": "roundedRectangle", "height": 54, "cornerRadius": 12 }
}
```
- `blockRef` also supports document-local `document.blocks.<id>` definitions and automatically guards against recursive cycles.

### `screen` block (Reusable Screen Template)
```json
{
  "kind": "screen",
  "id": "trip-receipt",
  "version": "1",
  "screen": {
    "title": "Trip Receipt",
    "state": { "total": "$0.00", "driverName": "" },
    "root": {
      "type": "vstack",
      "children": [
        { "type": "text", "text": "Total: {{total}}", "style": "title" }
      ]
    }
  }
}
```

---

## 3. Zero-Wait 3-Tier Remote Navigation (`shell` + `cacheBlockId`)

When navigating to a `remotePayload` (or rendering a `remoteSlot` / remote `tab`), the runtime resolves content in 3 tiers so the user **never** sees a blank spinner on transitions:

1. **Tier 1 (0ms Warm Cache):** If `cacheBlockId` matches a screen already in `AGUIBlockCache` (warmed via `prefetch` or prior visit), it renders **immediately** with `$input` and hydrates in the background when the remote endpoint responds (supporting state-only `AGUIServerResponse` hydration!).
2. **Tier 2 (0ms Instant Minimal `shell`):** If cold, `shell` renders **immediately** at 0ms with `$input` already bound (e.g., show the tapped item's title/destination immediately while `skeleton` shimmer placeholders stand in for dynamic data).
3. **Tier 3 (Fallback):** Only if neither `cacheBlockId` nor `shell` is provided does the runtime show a native loading spinner (the v0.4 validator emits a warning for this).

### Example: Instant `$input`-Hydrated Shell
```json
{
  "type": "navigate",
  "presentation": "push",
  "data": {
    "fromState": { "destinationName": "selectedPlace.name", "fareEstimate": "selectedTier.price" }
  },
  "destination": {
    "type": "remotePayload",
    "url": "https://api.example.com/trips/{{tripId}}",
    "cacheBlockId": "trip-detail-screen",
    "shell": {
      "type": "vstack",
      "spacing": 14,
      "inlineStyle": { "padding": 16 },
      "children": [
        { "type": "text", "text": "Trip to {{$input.destinationName}}", "inlineStyle": { "font": "title2", "fontWeight": "bold" } },
        { "type": "text", "text": "Estimated fare: {{$input.fareEstimate}}", "inlineStyle": { "foregroundColor": "secondary" } },
        { "type": "skeleton", "shape": "roundedRectangle", "height": 140, "cornerRadius": 14 },
        { "type": "skeleton", "shape": "text", "lines": 3, "lineSpacing": 8 }
      ]
    }
  }
}
```
`shell` can be:
- A `screenId` string (e.g., `"shell": "tripShell"`) referencing a local screen in `document.screens`
- An object `{ "screenId": "tripShell" }`
- An inline `AGUINode` tree (as shown above)

When the remote endpoint responds:
- If it returns a full `AGUIDocument` or `AGUIScreen` fragment, the runtime smoothly swaps in the hydrated view (and auto-caches it under `cacheBlockId` if present).
- If it returns an `AGUIServerResponse` (`{ "aguiResponse": "0.4", "state": {...}, "templateRef": "trip-detail-screen", ... }`), the runtime resolves `templateRef` from `AGUIBlockCache` / `document.screens`, merges `state`/`appState`, applies any `refresh` policy, and executes `actions`!
