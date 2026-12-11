# Car Finder Stress-Test Payload — Design & Architecture Choices Report

## Deliverable Files
- **Main Application Payload (Screens A, B, C):** [`car-finder-app.json`](./car-finder-app.json)
- **Remote Confirmation Payload (Screen D, hosted live on GitHub Raw):** [`car-finder-report-received.json`](./car-finder-report-received.json)
  - Live URL used by Screen C: `https://raw.githubusercontent.com/cescofry/AGUI/main/skills/agui-payload-authoring/examples/car-finder-report-received.json`

---

## Choices Made by Screen

### Screen A — Start Form (Root Document)
1. **Top 10 Car Brands & 10 Models per Brand (100 total vehicles):**
   - Selected Toyota, Honda, Ford, Chevrolet, BMW, Mercedes-Benz, Audi, Tesla, Hyundai, and Subaru—each mapped to 10 real-world models in the `populateModelsForBrand` reactive JavaScript binder.
2. **Dependent Model Picker (`optionsBind` + `placeholder`):**
   - Both pickers use `placeholder` with initial state `""` so they start explicitly unselected without SwiftUI picker tag warnings.
   - Changing `selectedBrand` triggers `populateModelsForBrand` to populate `availableCars` (bound to the model picker via `optionsBind`) and clears `selectedCar` if the previous model does not belong to the newly chosen brand.
   - The car model picker sets `"disabledWhen": "!selectedBrand"` so users select a brand first.
3. **Validation & Navigation:**
   - A second reactive binder (`validateCarSelection`) cascades from `["selectedBrand", "selectedCar"]` to compute `canSubmit` (bound to Submit's `"disabledWhen": "!canSubmit"`) and a contextual `selectionHint`.
   - Submit pushes `screens.carDetails` passing `{ brand, car }` via `data.fromState`; the Report button pushes `screens.reportMissing`.

### Screen B — Car Details (`screens.carDetails`)
1. **1-Minute Offer Countdown & Automatic 5-Second Redirect:**
   - `lifecycle.willActivate` runs an imperative `javascript` action (`hydrateCarDetails`) that reads `input.brand` and `input.car`, computes the car details/URLs, resets `secondsRemaining: 60` / `offersExpired: false`, and emits a repeating 1-second `startTimer` (`offerCountdown`) decrementing `secondsRemaining`.
   - A reactive binder (`handleOfferCountdown`) formats `MM:SS` (`01:00` → `00:01`). When `secondsRemaining <= 0 && !state.offersExpired`, it sets `offersExpired: true`, emits `cancelTimer("offerCountdown")`, and schedules a 5-second one-shot `startTimer` (`redirectAfterExpiry`) executing `{ "type": "pop" }`.
   - `lifecycle.willDeactivate` cancels both timers (complementing `AGUIStateStore`'s automatic timer cleanup on screen exit) so timers never fire while browsing Carvana/AutoTrader or after navigating back.
2. **Banner Swap & Control Lockout:**
   - Active countdown banner uses `"visibleWhen": "!offersExpired"`; expired error banner (`"Offers are expired. You will be redirected to car selection shortly"`) uses `"visibleWhen": "offersExpired"`.
   - All remaining Screen B content (including deal buttons) sits inside a container with `"disabledWhen": "offersExpired"` so every interactive control disables atomically when offers expire.
3. **Third-Party Car Image Web Service:**
   - Chose **Imagin Studio CDN** (`https://cdn.imagin.studio/getimage?customer=img&make=<make>&modelFamily=<model>&angle=23&fileType=png`) because it requires zero API key, serves crisp studio PNG renders over HTTPS for every make/model in our 100-car catalog, and works directly with AGUI's `image.url` (`AsyncImage`).
4. **Carvana & AutoTrader In-App Deal Search (`webView`):**
   - `hydrateCarDetails` constructs clean slugified search URLs (`carvana.com/cars/<make>-<model>` and `autotrader.com/cars-for-sale/all-cars/<make>/<model>`) and both deal buttons push native in-app `webView` destinations with contextual navigation titles.

### Screen C — Report Missing Brand or Car (`screens.reportMissing`)
1. **Segmented Mode Switching:**
   - Uses `"type": "picker"` with `"pickerStyle": "segmented"` bound to `reportType` (`"brand"` or `"car"`).
   - Reactive binder `validateReportForm` derives `isBrandMode` and `isCarMode`, toggling the conditional input sections via `visibleWhen` (existing brand picker + missing car text field in `"car"` mode; missing brand text field in `"brand"` mode).
2. **Mode-Aware Submit Gating:**
   - `canSubmitReport` is true only when `missingBrandName` is non-empty (in `"brand"` mode) OR both `reportBrand` and `missingCarName` are non-empty (in `"car"` mode), gating Submit via `"disabledWhen": "!canSubmitReport"`.
3. **Remote Navigation to Screen D:**
   - Uses `"type": "remotePayload"` with `"method": "GET"` pointing at the GitHub Raw URL for `car-finder-report-received.json`. Using `GET` guarantees static GitHub hosting returns `200 OK` immediately (whereas static hosts reject `POST`), while still transmitting `reportType`, `brand`, and `car` as URL query parameters AND delivering them into Screen D's `$input` / `willActivate` context. When a real backend is added later, switching `"method": "POST"` and updating `"url"` is a two-line payload change.

### Screen D — Report Received (`car-finder-report-received.json`, Remote Payload)
1. **Personalized Confirmation Without Backend Rendering:**
   - Even though the static GitHub host ignores query parameters, AGUI passes navigation `data` into the loaded remote document's activation context.
   - `lifecycle.willActivate` runs `formatReportConfirmation`, tailoring the thank-you copy and submission summary card to either a reported missing brand or a reported missing car under a brand, with `popToRoot` (*Back to Car Selection*) and `pop` (*Submit Another Report*).

---

## Validation Results
- Validated with `skills/agui-payload-authoring/scripts/validate_payload.py --strict`: **0 errors, 0 warnings** across both `car-finder-app.json` and `car-finder-report-received.json`.
- Verified via Swift unit tests (`AGUICoder` decoding with 0 unknown nodes/actions/bindings + live `JavaScriptCore` execution of Screens A, B, C, and D).
