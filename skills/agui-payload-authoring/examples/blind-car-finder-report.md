# Blind Car Finder — AGUI v0.2 Authoring Report

## Deliverables

1. **Main App Payload (Screens A, B, C):**
   - `/home/t3/.t3/userdata/providers/antigravity/ac0a3dfd6dddb20962cecff6ee5fe65e19d3923be20e52c5ab52ff877f7e4c32/antigravity-acp/brain/9813a6d1-0a7e-4b7d-b8ef-503cb7851698/scratch/clean-room-skill-test/output/blind-car-finder-app.json`
2. **Remote Screen D Payload (`report received`):**
   - `/home/t3/.t3/userdata/providers/antigravity/ac0a3dfd6dddb20962cecff6ee5fe65e19d3923be20e52c5ab52ff877f7e4c32/antigravity-acp/brain/9813a6d1-0a7e-4b7d-b8ef-503cb7851698/scratch/clean-room-skill-test/output/blind-car-finder-report-received.json`
3. **Authoring Report:**
   - `/home/t3/.t3/userdata/providers/antigravity/ac0a3dfd6dddb20962cecff6ee5fe65e19d3923be20e52c5ab52ff877f7e4c32/antigravity-acp/brain/9813a6d1-0a7e-4b7d-b8ef-503cb7851698/scratch/clean-room-skill-test/output/blind-car-finder-report.md`

---

## Design & Implementation Choices

### Screen A — Start Form (`root`)
- **Top 10 Car Brands:** Toyota, Honda, Ford, Chevrolet, BMW, Mercedes-Benz, Tesla, Hyundai, Nissan, Audi.
- **Up to 10 Cars per Brand (95 total models):**
  - 10 models each for Toyota, Honda, Ford, Chevrolet, BMW, Mercedes-Benz, Hyundai, Nissan, and Audi.
  - 5 real production models for Tesla (`Model 3`, `Model Y`, `Model S`, `Model X`, `Cybertruck`), fitting the "up to 10 car per brand" requirement realistically.
- **Catalog Placement:** Stored declaratively under Screen A's `state.catalog` so each model carries real specifications (`year`, `category`, `msrp`, `powertrain`, `horsepower`, `efficiency`, `seating`, `summary`) without embedding a large JSON blob inside a JavaScript string.
- **Dependent Pickers (`optionsBind` + `placeholder`):**
  - `carBrandPicker` starts unselected (`selectedBrand: ""`) with `"placeholder": "Select a brand…"` and `"pickerStyle": "menu"`.
  - `carNamePicker` starts unselected (`selectedCar: ""`), binds dynamically to `"optionsBind": "availableCars"`, supplies `"placeholder": "Select a car…"` (preventing empty-tag SwiftUI warnings when `availableCars` is `[]`), and uses `"disabledWhen": "!selectedBrand"`.
  - Reactive binder `syncBrandAndCar` watches `["selectedBrand", "selectedCar"]`. Whenever `selectedBrand` changes, it populates `availableCars`, resets `selectedCar` to `""` if the previous model does not belong to the new brand, looks up `selectedCarDetails`, updates `selectionSummary`, and computes `canSubmit`.
- **Navigation Buttons:**
  - **View Car Details (Submit):** Gated by `"disabledWhen": "!canSubmit"`. Pushes to embedded screen `carDetails` (with interpolated title `"{{selectedBrand}} {{selectedCar}}"`) passing `brand`, `car`, and `details` via `navigate.data.fromState`.
  - **Report Missing Car or Brand:** Always active; pushes to embedded screen `reportMissing` and forwards `selectedBrand` so Screen C can pre-select the brand if one was already chosen.

### Screen B — Car Details (`screens.carDetails`)
- **1-Minute Offer Countdown & Expiry Flow:**
  - Initial state starts at `secondsRemaining: 60`, `timerText: "01:00"`, `offersExpired: false`.
  - `lifecycle.willActivate` runs imperative JS action `hydrateCarDetailsAndStartTimer` to populate specs/URLs from `input` and start repeating 1-second timer `offerCountdown` (`{ "type": "increment", "key": "secondsRemaining", "amount": -1 }`).
  - `lifecycle.willDeactivate` explicitly cancels both `offerCountdown` and `expiredRedirect` (in addition to AGUI's automatic timer cleanup).
  - Reactive binder `watchOfferCountdown` watches `["secondsRemaining"]`, formats `MM:SS` into `timerText`, and on the one-shot transition `clamped <= 0 && !state.offersExpired`:
    1. Sets `offersExpired: true`, `secondsRemaining: 0`, `timerText: "00:00"`.
    2. Emits `cancelTimer` (`offerCountdown`) and one-shot `startTimer` (`expiredRedirect`, `delay: 5`, `repeats: false`, `action: { "type": "pop" }`).
  - **Banner Swap:**
    - Active blue countdown banner has `"visibleWhen": "!offersExpired"`.
    - Expired red error banner has `"visibleWhen": "offersExpired"` and displays the exact required message verbatim:
      `Offers are expired. You will be redirected to car selection shortly`
  - **Disabling Remaining Controls:**
    - The entire content container below the banner (`detailsBodyContainer`) has `"disabledWhen": "offersExpired"`, and both deal search buttons (`carvanaSearchButton`, `autotraderSearchButton`) also carry `"disabledWhen": "offersExpired"` directly for defense in depth.
  - **WebView Re-Activation Safety:** Because returning from a pushed Carvana/Autotrader WebView may re-invoke `willActivate` after `willDeactivate` cancelled timers, `hydrateCarDetailsAndStartTimer` preserves the existing `state.secondsRemaining` instead of resetting to 60, and resumes either `offerCountdown` or `expiredRedirect` appropriately.
- **Third-Party Car Image Web Service:**
  - Selected **IMAGIN.studio CDN**:
    ```
    https://cdn.imagin.studio/getimage?customer=img&make=<makeSlug>&modelFamily=<modelSlug>&zoomType=fullscreen&fileType=png&width=800
    ```
  - Chose `fileType=png` for universal compatibility with SwiftUI `AsyncImage` across iOS and macOS, with `width=800` for crisp mobile rendering and modest bandwidth.
  - **Live Verification:** Executed HTTP `HEAD` checks against all **95** generated car URLs in the catalog; **95/95** returned `HTTP 200`, `content-type: image/png`, and `x-imaginstudio-request-found: true`.
  - Rendered inside a framed `zstack` (`heroImageBox`) with `visibleWhen: "carImageURL"` on the remote `image` node and a `car.fill` SF Symbol placeholder (`visibleWhen: "!carImageURL"`) so `AsyncImage` never attempts to load an empty string on frame 0.
- **Carvana & Autotrader Deal Search Buttons:**
  - **Carvana:** Pushes an in-app `webView` to `https://www.carvana.com/cars/<makeSlug>-<modelSlug>` with title `"Carvana: {{brand}} {{car}}"`.
  - **Autotrader:** Pushes an in-app `webView` to `https://www.autotrader.com/cars-for-sale/<makeSlug>/<modelSlug>` with title `"Autotrader: {{brand}} {{car}}"`.
  - Slugs are normalized in JS (`toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '')`), handling spaces and hyphens cleanly (e.g., `Mercedes-Benz` + `C-Class` -> `mercedes-benz` / `c-class`, `Ford` + `F-150` -> `ford` / `f-150`, `Audi` + `e-tron GT` -> `audi` / `e-tron-gt`).

### Screen C — Report Missing Car or Brand (`screens.reportMissing`)
- **Segmented Control:** `picker` with `"pickerStyle": "segmented"`, `"bind": "reportType"`, default `"car"`, and two options: `"Missing Car"` (`"car"`) and `"Missing Brand"` (`"brand"`). Intentionally omits `placeholder` so no empty third segment is added.
- **Conditional Input Sections:**
  - When `"car"` is active (`visibleWhen: "isMissingCar"`): shows the top-10 brand `picker` (`selectedBrand`, with `"placeholder": "Select a brand…"`) and a `textField` (`missingCarName`) for the missing car model.
  - When `"brand"` is active (`visibleWhen: "isMissingBrand"`): shows a `textField` (`missingBrandName`) for the missing car brand.
- **Context-Aware Validation:**
  - Reactive binder `validateReportForm` watches `["reportType", "selectedBrand", "missingCarName", "missingBrandName"]`.
  - Requires both `selectedBrand` and trimmed `missingCarName` when `reportType === "car"`, or trimmed `missingBrandName` when `reportType === "brand"`.
  - Displays a concise `validationMessage` hint when incomplete and gates `submitReportButton` via `"disabledWhen": "!canSubmitReport"`.
- **Remote Push Navigation to Screen D:**
  - Navigates via `"presentation": "push"` to `"type": "remotePayload"` with:
    - `"url": "https://raw.githubusercontent.com/cescofry/AGUI/main/skills/agui-payload-authoring/examples/blind-car-finder-report-received.json"`
    - `"method": "GET"` and `"encoding": "query"` (required so GitHub Raw serves `200 OK` instead of rejecting `POST`).
    - Flattened string `data.fromState`: `reportType`, `reportTypeLabel`, `brand`, `car`.

### Screen D — Report Received (`blind-car-finder-report-received.json`)
- Authored as a complete, standalone AGUI v0.2 document with its own `styles` (since remote payloads do not inherit styles from the caller).
- `lifecycle.willActivate` (`hydrateReportConfirmation`) reads `input.reportType`, `input.reportTypeLabel`, `input.brand`, and `input.car`, producing tailored thank-you copy and conditional display flags (`hasCarName`), with graceful fallbacks if opened standalone without `$input`.
- Displays:
  - Green confirmation hero card thanking the user for the specific brand or brand + car model.
  - Report Details card showing Report Type, Brand, conditional Car Model row (`visibleWhen: "hasCarName"`), and an explicit note that backend persistence will be implemented later.
  - Vertical button stack with **Back to Car Finder** (`popToRoot`) and **Report Another** (`pop`).

---

## Validation Output (`validate_payload.py --strict`)

Command executed:
```bash
python3 .../skill/scripts/validate_payload.py --strict \
  .../output/blind-car-finder-app.json \
  .../output/blind-car-finder-report-received.json
```

Exact output (exit code `0`):
```text
[PASS] /home/t3/.t3/userdata/providers/antigravity/ac0a3dfd6dddb20962cecff6ee5fe65e19d3923be20e52c5ab52ff877f7e4c32/antigravity-acp/brain/9813a6d1-0a7e-4b7d-b8ef-503cb7851698/scratch/clean-room-skill-test/output/blind-car-finder-app.json (0 errors, 0 warnings)
[PASS] /home/t3/.t3/userdata/providers/antigravity/ac0a3dfd6dddb20962cecff6ee5fe65e19d3923be20e52c5ab52ff877f7e4c32/antigravity-acp/brain/9813a6d1-0a7e-4b7d-b8ef-503cb7851698/scratch/clean-room-skill-test/output/blind-car-finder-report-received.json (0 errors, 0 warnings)
```

---

## Skill Gaps / Friction Encountered

Overall, the `agui-payload-authoring` skill is clear, well-structured, and covered almost every mechanism needed for this 4-screen app. Below are the specific areas where the documentation was ambiguous or forced defensive assumptions:

1. **Re-activation semantics of `lifecycle.willActivate` after a pushed child screen pops back:**
   - `references/navigation-and-network.md` explicitly states that when a screen is *"popped, dismissed, or covered by a pushed screen"*, `willDeactivate` runs and **all active timers are automatically cancelled**.
   - However, `willActivate` is only documented under *"When a screen mounts"*. It does not state whether `willActivate` fires **again** when the user pops back from a pushed child screen (e.g., Screen B -> Carvana WebView -> Back to Screen B).
   - **Impact:** On Screen B, if a user views Carvana and returns, it is unclear whether `offerCountdown` resumes via `willActivate` or stays permanently cancelled. I wrote `hydrateCarDetailsAndStartTimer` to be idempotent and preserve `state.secondsRemaining` so it handles re-activation properly if `willActivate` is tied to SwiftUI `.onAppear`. Clarifying mount-only vs. every-appear semantics in `navigation-and-network.md` would remove this guesswork.

2. **How `maxWidth: "infinity"` interacts with `button` nodes and `buttonStyle`:**
   - `references/styles-and-artifacts.md` recommends `"maxWidth": "infinity"` for *"full-width cards and banners"*, while `examples/validated-form.json` does **not** set `maxWidth` on its `primaryButton`.
   - The skill does not document whether setting `maxWidth: "infinity"` on a `button` stretches the button's background pill/tap target (SwiftUI label frame) or only centers a small button inside a full-width outer frame. I conservatively omitted `maxWidth: "infinity"` on buttons to stay aligned with the golden example.

3. **Remote `image` (`url`) loading / empty-URL / error placeholder behavior:**
   - `references/components.md` states `image.url` uses `AsyncImage`, and `references/styles-and-artifacts.md` suggests binding `"url": "{{carImageURL}}"`, but the skill does not describe what renders while loading, on network error, or if `carImageURL` is initially `""` before `willActivate` completes.
   - **Workaround:** I gated the remote `image` node with `"visibleWhen": "carImageURL"` and added a sibling SF Symbol fallback with `"visibleWhen": "!carImageURL"`.

4. **Segmented `picker` and `placeholder` caveat:**
   - `references/components.md` explains that `placeholder` prepends `{ label: placeholder, value: "" }`, which is great for `menu` pickers, but does not explicitly note that `placeholder` should be omitted for `pickerStyle: "segmented"` (where it would create an unwanted blank segment).

5. **Serialization of non-string values in `navigate.data` for `GET` `remotePayload`:**
   - `references/navigation-and-network.md` notes that `data` is encoded into query parameters for `GET` and injected into `$input`, which is clear for scalar strings, but does not specify how nested objects/arrays/booleans are query-encoded (or whether they fail/stringify). I deliberately kept all `data.fromState` fields passed from Screen C to Screen D as flat strings.

6. **Rendering difference between `textField.label` and a separate caption `text` node:**
   - `references/components.md` documents an optional `label` property on `textField`, yet `examples/validated-form.json` omits `textField.label` and places separate `fieldLabel`-styled `text` nodes above each field. It was unclear how `textField.label` renders visually on iOS, so I followed `validated-form.json` for predictable layout.

7. **Validator (`validate_payload.py`) static-analysis blind spots:**
   - `validate_payload.py` is fast and zero-dependency, but:
     - When a screen has *any* JS binder/action without `"output"`, `has_dynamic_js` becomes `True` and suppresses undeclared-key warnings across the entire screen (so typos in `{{template}}` or `visibleWhen` on JS-heavy screens are not flagged).
     - Unknown properties on `AGUINode` objects are not checked (unlike `AGUIStyle`), even though `agui.schema.json` defines the exact allowed property set.
     - Embedded JS `script` strings are not syntax-checked beyond basic substring checks (`return`, `setTimeout`/`setInterval`, `fetch(`).
