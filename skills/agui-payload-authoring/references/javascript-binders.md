# AGUI v0.2 JavaScript Binders & Actions Reference

AGUI embeds an isolated per-screen `JavaScriptCore` (`ES6+`, `"use strict"`) engine. Use it for validation, dependent option catalogs, formatting, countdown state machines, payload preparation, and dynamic action dispatch.

## Two Execution Modes

### 1. Reactive Binders (`document.bindings` / `screen.bindings`)
Declared at the document or screen root. Evaluated automatically **once after `willActivate`**, after `resetState`, and **whenever any key listed in `inputs` changes value**.

```json
{
  "id": "validateForm",
  "type": "javascript",
  "inputs": ["username", "email", "country"],
  "script": "const ok = Boolean((inputs.username || '').trim() && /^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$/.test(inputs.email || '') && inputs.country); return { state: { canSubmit: ok } };"
}
```

**Single-output shorthand (`output`):**
When computing a single state key, specify `"output"` and return the plain value directly:
```json
{
  "id": "canSubmitBinder",
  "type": "javascript",
  "inputs": ["brand", "car"],
  "output": "canSubmit",
  "script": "return Boolean(inputs.brand && inputs.car);"
}
```

### 2. Imperative JS Action (`"type": "javascript"`)
Used inside `button.action`, `sequence`, `lifecycle.willActivate`, `lifecycle.willDeactivate`, or `startTimer.actions`:

```json
{
  "type": "javascript",
  "id": "hydrateDetails",
  "script": "const brand = input.brand || ''; const car = input.car || ''; return { state: { headline: brand + ' ' + car }, actions: [{ type: 'startTimer', id: 'countdown', interval: 1, repeats: true, action: { type: 'increment', key: 'secondsLeft', amount: -1 } }] };"
}
```

- `inputs` is optional on imperative actions; when omitted, `inputs` mirrors the full current screen state (excluding `$input`).

---

## Script Execution Contract

Every script runs inside:
```javascript
function(inputs, state, input) {
  'use strict';
  // your script body
}
```

- **`inputs`**: Object containing the resolved values for `binding.inputs` (missing keys are `null`). Supports dot-path entries too.
- **`state`**: Full snapshot of the current screen's state (excluding `$input`), useful for reading guard flags without subscribing to them.
- **`input`**: The navigation activation data (`$input`) passed into this screen.
- **Return value:**
  - If `"output"` is set: return any JSON-compatible value (`boolean`, `number`, `string`, `array`, `object`, `null`), written to `state[output]`.
  - If `"output"` is omitted: return `{ state?: { ... }, actions?: [ ... ], action?: { ... } }` or return `undefined` for a no-op.
- **Diagnostics:** `console.log(...)`, `console.warn(...)`, and `console.error(...)` are captured into the runtime log store (visible in `AGUI-Samples` → Inspect → **JS Logs**).
- **Error isolation:** Syntax or runtime exceptions never crash the app; they are caught and logged as `.error` diagnostics.

---

## Safety & Best-Practice Patterns

1. **No-op suppression & cycle guard:** Unchanged state values do not re-trigger bindings, and cascades stop after **16 passes** with a warning. Still, always guard one-shot transitions so they fire once:
   ```javascript
   if (inputs.secondsRemaining <= 0 && !state.offersExpired) {
     return {
       state: { offersExpired: true },
       actions: [
         { type: "cancelTimer", id: "offerCountdown" },
         { type: "startTimer", id: "redirect", delay: 5, repeats: false, action: { type: "pop" } }
       ]
     };
   }
   ```
2. **Dependent pickers (Brand → Models):**
   When `brand` changes, return both `availableCars` (bound via `optionsBind`) AND reset `car` to `""` if the previous `car` is not in the new list.
3. **No `setTimeout` / `fetch` / DOM:** `JavaScriptCore` is pure ECMAScript. Use `startTimer` / `cancelTimer` actions for delays/intervals and `navigate` (`remotePayload` / `webView`) for networking and web pages.
4. **JSON string escaping:** Remember that `script` lives inside a JSON string—escape backslashes in regex literals (`\\s`, `\\.`) and use single quotes `'...'` inside JS to keep JSON readable.
5. **Immutable snapshots:** Mutating `inputs.x = ...` or `state.x = ...` has no effect; always return `{ state: { ... } }` (or a value with `"output"`).
