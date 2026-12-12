# AGUI v0.3 Lists, Cache-Backed DataSources & Row Interactions Reference

Use `list` (alias `table`) whenever rendering dynamic collections, searchable directories, selectable options, or rows with swipe/long-press actions.

---

## 1. Simple State-Bound Lists (`itemsBind`)

When your array already lives in local or `$app` state (e.g., a list of selectable options or recent items):

```json
{
  "type": "list",
  "itemsBind": "options",
  "itemIdKey": "id",
  "listStyle": "plain",
  "rowSeparator": "hidden",
  "rowInsets": { "top": 4, "leading": 0, "bottom": 4, "trailing": 0 },
  "rowBackground": "clear",
  "onItemTap": {
    "type": "animate",
    "animation": "snappy",
    "action": {
      "type": "javascript",
      "inputs": ["$item"],
      "script": "return { state: { selectedId: inputs.$item.id } };"
    }
  },
  "itemTemplate": {
    "type": "vstack",
    "alignment": "leading",
    "spacing": 6,
    "style": "optionCard",
    "styleWhen": [
      { "condition": "$item.isSelected", "style": "optionCardSelected" }
    ],
    "children": [
      { "type": "text", "text": "{{$item.title}}", "style": "cardTitle" },
      {
        "type": "text",
        "text": "{{$item.extraInfo}}",
        "style": "cardCaption",
        "visibleWhen": "$item.isSelected",
        "transition": "opacity"
      }
    ]
  }
}
```

### Expandable Row Pattern
Because `itemTemplate` evaluates `styleWhen` and `visibleWhen` against `$item`, keep a reactive JS binder watching `selectedId` (and the raw items array) that maps `isSelected: item.id === inputs.selectedId` onto each item in `options`. Wrap the `onItemTap` update in `{ "type": "animate", "animation": "snappy", ... }` so expanding details and highlighting the border animate smoothly!

---

## 2. Cache-Backed Remote Search (`dataSource`)

When a search field queries a remote (or `mockServices`) endpoint, **always use `dataSource`** instead of manually overwriting an array from `httpRequest`:

```json
{
  "type": "list",
  "itemIdKey": "id",
  "listStyle": "plain",
  "dataSource": {
    "cacheKey": "placesCache",
    "idKey": "id",
    "queryBind": "searchQuery",
    "filterFields": ["name", "address", "category"],
    "showAllWhenEmpty": true,
    "displayedItemsKey": "filteredPlaces",
    "remote": {
      "url": "https://api.example.local/places/search",
      "method": "GET",
      "queryParam": "q",
      "debounceMs": 220,
      "minQueryLength": 1,
      "resultsPath": "items",
      "mergeStrategy": "upsert",
      "loadingKey": "isSearching",
      "errorKey": "searchError"
    }
  },
  "emptyState": {
    "type": "vstack",
    "spacing": 6,
    "children": [
      { "type": "text", "text": "No matching results", "style": "headline" },
      { "type": "text", "text": "Try a different search term.", "style": "caption" }
    ]
  },
  "itemTemplate": {
    "type": "vstack",
    "alignment": "leading",
    "children": [
      { "type": "text", "text": "{{$item.name}}", "style": "rowTitle" },
      { "type": "text", "text": "{{$item.address}}", "style": "rowSubtitle" }
    ]
  }
}
```

### How Out-of-Sync Prevention Works
1. As the user types into a `textField` bound to `queryBind`, `AGUIDataSourceController` **synchronously filters** the local cache array (`cacheKey`) across `filterFields` (case-insensitive substring match) — zero flicker and instant feedback on every keystroke.
2. In parallel, `remote` debounces (`debounceMs`) and calls the search endpoint (`queryParam` or `data`), cancelling superseded in-flight requests automatically.
3. When a remote response arrives, items extracted from `resultsPath` (or the root array if omitted) are **merged into `cacheKey`** (`"upsert"` updates matching `idKey` items and appends new ones; `"replace"` swaps the cache).
4. The visible rows are immediately **re-filtered against the live current `queryBind`**—so even if a slow response for `"air"` arrives after the user already typed `"airport terminal 2"`, non-matching items can never overwrite or flash in the visible list!

### `AGUIDataSource` Properties

| Property | Type | Notes |
| :--- | :--- | :--- |
| `cacheKey` | `string` (**required**) | State key (local or `$app.*`) holding the cached array of items (pre-seed with initial/recent items in `state`!). |
| `idKey` | `string` | Unique property name per item (default `"id"`). |
| `queryBind` | `string` | State key bound to the search `textField`. |
| `filterFields` | `string[]` | Dot-paths on each item matched case-insensitively against `queryBind`. |
| `showAllWhenEmpty` | `boolean` | When `true` (default), shows the full cache when `queryBind` is empty. |
| `displayedItemsKey` | `string` | Optional state key kept synced with the currently filtered array (useful for showing counts or empty indicators). |
| `remote` | `object` | Optional remote fetch config: `url` (**required**), `method`, `headers`, `queryParam` (default `"q"`), `data`, `encoding`, `debounceMs` (default `250`), `minQueryLength` (default `1`), `resultsPath`, `mergeStrategy` (`"upsert"` default \| `"replace"`), `loadingKey`, `errorKey`. |

---

## 3. Row Scope (`$item` and `$index`)

Inside `itemTemplate`, `onItemTap`, `leadingSwipeActions`, `trailingSwipeActions`, `longPressTooltip`, and `contextMenu`:
- Interpolate row fields with `{{$item.name}}`, `{{$item.meta.subtitle}}`, `{{$index}}`.
- Evaluate conditions with `"visibleWhen": "$item.isFeatured"` or `"styleWhen": [{ "condition": "$item.isSelected", "style": "selected" }]`.
- Pass row fields in `navigate.data` / `httpRequest.data`: `"fromState": { "place": "$item", "placeName": "$item.name" }`.
- Read `inputs.$item` / `state.$item` and `state.$index` inside `javascript` actions.

---

## 4. Swipe Actions & Long-Press Tooltip / Context Menu

Rows can expose quick actions via **both** swipe edges and long-press overlays simultaneously:

```json
"leadingSwipeActions": [
  {
    "label": "Save Primary",
    "systemImage": "house.fill",
    "tint": "#2563EB",
    "allowsFullSwipe": true,
    "action": {
      "type": "javascript",
      "inputs": ["$item"],
      "script": "return { appState: { savedPrimary: inputs.$item } };"
    }
  }
],
"trailingSwipeActions": [
  {
    "label": "Save Secondary",
    "systemImage": "briefcase.fill",
    "tint": "#D97706",
    "allowsFullSwipe": true,
    "action": {
      "type": "javascript",
      "inputs": ["$item"],
      "script": "return { appState: { savedSecondary: inputs.$item } };"
    }
  }
]
```

And on the root node of `itemTemplate`, attach a floating `longPressTooltip` (or `contextMenu`):

```json
"longPressTooltip": {
  "title": "Quick Save",
  "actions": [
    {
      "label": "Save as Primary",
      "systemImage": "house.fill",
      "action": {
        "type": "javascript",
        "inputs": ["$item"],
        "script": "return { appState: { savedPrimary: inputs.$item } };"
      }
    },
    {
      "label": "Save as Secondary",
      "systemImage": "briefcase.fill",
      "action": {
        "type": "javascript",
        "inputs": ["$item"],
        "script": "return { appState: { savedSecondary: inputs.$item } };"
      }
    }
  ]
}
```

### Row Interaction Tips
- Prefer `list.onItemTap` for row selection instead of wrapping the entire `itemTemplate` in a `button`—native SwiftUI `List` coordinates `onItemTap`, `leadingSwipeActions`, `trailingSwipeActions`, and `longPressTooltip` cleanly without gesture conflicts.
- `borderColor` renders with `.strokeBorder(...)` (inset inside the cell bounds), so full-width cards with `rowInsets: { top: 4, leading: 0, bottom: 4, trailing: 0 }` keep crisp, even borders on all four sides.
