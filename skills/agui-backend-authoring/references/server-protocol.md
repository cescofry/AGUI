# AGUI v0.4 Stateless Server Protocol

This specification defines the complete HTTP/JSON contract between the AGUI Swift client and any backend service (Google Cloud Run, n8n Webhooks, etc.).

---

## 1. Standard Client → Server HTTP Headers

Every AGUI `callback`, `remotePayload`, `remoteSlot`, and block request sends:

| Header | Example | Purpose |
| :--- | :--- | :--- |
| `X-AGUI-Schema-Version` | `0.4` | Client protocol version. |
| `X-AGUI-App-Id` | `city-cab-v04` | Stable `document.id` of the running mini-app. |
| `X-AGUI-Platform` | `ios` \| `macos` | Runtime platform. |
| `X-AGUI-Cached-Blocks` | `taxi-theme@1, driver-card@2` | Comma-separated `id@version` tokens currently resident in the device's `AGUIBlockCache`. Servers can inspect this to avoid resending cached screens/blocks and instead return `templateRef` + `state`. |
| `Idempotency-Key` | `<UUID>` | Sent on mutating callbacks (`POST`/`PUT`/`PATCH`/`DELETE`) so backends can safely deduplicate retries. |
| `If-None-Match` | `"sha256-abc123"` | Sent when revalidating cached boot documents or unversioned blocks. Return `304 Not Modified` with an empty body if unchanged. |
| `Authorization` | `Bearer <token>` | Attached automatically when a token was stored via `setAuthToken` for this `document.id` **and** the target host matches `document.networkDomains`. |

---

## 2. Client → Server Request Body (`AGUICallbackEnvelope`)

Triggered by `AGUIAction.callback` or a screen/document `refresh` policy (`POST` by default):

```json
{
  "event": "ride.book",
  "appId": "city-cab-v04",
  "screenId": "confirm_ride",
  "schemaVersion": "0.4",
  "payload": {
    "pickup": "Market St & 4th",
    "destinationId": "sfo",
    "tierId": "comfort"
  },
  "appState": {
    "riderName": "Alex",
    "paymentMethod": "Apple Pay"
  },
  "context": {
    "platform": "ios",
    "locale": "en_US",
    "timezone": "America/Los_Angeles"
  }
}
```
- `payload` contains the resolved `data` (`fromState` + `static`).
- `appState` contains only the keys explicitly listed in `includeAppState` (minimizing wire size and protecting privacy).

---

## 3. Server → Client Response Body (`AGUIServerResponse`)

Every `callback` and `refresh` endpoint returns HTTP `200 OK` with `Content-Type: application/json`:

```json
{
  "aguiResponse": "0.4",
  "state": {
    "rideStatus": "en_route",
    "etaMinutes": 4,
    "driverLat": 37.7812,
    "driverLng": -122.4089
  },
  "appState": {
    "activeRideId": "ride_9f21",
    "activeStage": "tracking"
  },
  "slots": {
    "drawer_stage": {
      "screenId": "tracking_stage",
      "state": { "etaMinutes": 4 }
    }
  },
  "refresh": {
    "interval": 2,
    "endpoint": "https://service.run.app/callbacks/ride-status",
    "method": "POST",
    "event": "ride.poll",
    "includeAppState": ["activeRideId"],
    "onlyWhileActive": true
  },
  "actions": [
    { "type": "toast", "message": "Driver Marcus is 4 min away", "style": "info", "duration": 2.5 }
  ],
  "prefetch": [
    { "id": "trip-receipt-screen", "kind": "screen", "url": "https://service.run.app/blocks/trip-receipt-screen.json", "version": "1", "priority": "low" }
  ]
}
```

### Directive Semantics (Applied in Order)
1. `imports` (`AGUIBlockReference[]`, optional): Blocking external blocks resolved before rendering any returned screens/slots.
2. `state` (`object`, optional): Shallow-merged into the active screen's state store (triggers reactive bindings and SwiftUI re-render).
3. `appState` (`object`, optional): Merged into `$app` shared state (persisting any keys listed in `persistedAppStateKeys`).
4. `slots` (`map<slotKey, AGUISlotUpdate>`, optional): Updates named `screenSlot`s (`{ screen?, templateRef?, screenId?, state?, node? }`).
5. `refresh` (`AGUIRefreshPolicy | null | omitted`):
   - **Omitted:** Keep existing refresh policy running unchanged.
   - **Object:** Start or replace the active screen's polling cadence.
   - **`null`:** Stop the active screen's refresh timer immediately! (Use this when a ride arrives, a payment finishes, or a job completes.)
6. `screen` / `templateRef` / `screenId` (+ `presentation`: `"push" | "modal" | "overlay"`):
   - Present or push a screen immediately. When `templateRef` is returned and matches a block in `AGUIBlockCache` (advertised in `X-AGUI-Cached-Blocks`), the client hydrates it at **0ms** using the response's `state`!
   - `screens` (`map<screenId, AGUIScreen>`, optional): Registers additional screens into the runtime before executing navigation/actions.
7. `actions` (`AGUIAction[]`, or single `action`): Executes client actions (`toast`, `alert`, `confirm`, `openUrl`, `navigate`, `pop`, `dismiss`, `setAuthToken`, `invokeAction`, etc.).
8. `prefetch` (`AGUIBlockReference[]`, optional): Enqueues non-blocking background block downloads after the response finishes applying.

### Zero-Tap External App / Deep-Link Handoff (`openUrl`)
A `callback` endpoint can immediately hand off to another iOS/macOS app (e.g., `t3-thread://v2/...`, `shortcuts://...`, `mailto:`, `tel:`) or an external HTTPS URL by returning an `openUrl` action inside `AGUIServerResponse.actions`:

```json
{
  "aguiResponse": "0.4",
  "state": { "lastThreadId": "7bf55578" },
  "actions": [
    {
      "type": "openUrl",
      "url": "t3-thread://v2/7bf55578",
      "fallbackUrl": "https://t3.example.com/threads/7bf55578",
      "onFailure": [
        { "type": "toast", "message": "Could not open T3 on this device", "style": "error" }
      ]
    }
  ]
}
```
- Because `state` and `appState` are applied before `actions`, the server can also pass `"fromStateKey": "lastThreadUrl"` (or interpolate `{{...}}` templates).
- If the target app scheme isn't installed, the client automatically tries `fallbackUrl`, then runs `onFailure` (or displays a default error toast if `onFailure` is omitted).
- Security: Dangerous schemes (`javascript:`, `vbscript:`, `data:`, `file:`, `blob:`, `about:`, `applewebdata:`) are always blocked by both `validate_payload.py` and the Swift runtime. `openUrl` never attaches Keychain `Authorization` tokens and is not blocked by `document.networkDomains`.

---

## 4. Boot Document & Static Block Hosting Contract

### Boot Document (`GET /app`)
- Returns a valid `schemaVersion: "0.4"` `AGUIDocument`.
- **Must** emit a strong or weak `ETag` header (e.g. `ETag: "app-<sha256-prefix>"`) and `Cache-Control: no-cache` (so the loader's stale-while-revalidate opens the cached app at 0ms and validates with `If-None-Match` in the background, receiving `304 Not Modified` when unchanged).
- **Dynamic Base URL Rule:** Never hardcode `http://localhost:8080` in served JSON! Derive `base_url` per request from `PUBLIC_BASE_URL` (if set) or `X-Forwarded-Proto` + `Host` headers so the exact same code works locally and behind Cloud Run's HTTPS proxy.

### External Blocks (`GET /blocks/<id>.json`)
- Return wrapped block envelopes (`{ "kind": "styles"|"artifacts"|"actions"|"node"|"screen", "id": "...", "version": "...", "<kind>": ... }`).
- Emit `ETag` + `Cache-Control: public, max-age=31536000, immutable` (when versioned) and respond `304 Not Modified` when `If-None-Match` matches.

### `list.dataSource.remote` Endpoints (Search / Autocomplete)
- Standard `GET` (with `?q=...` matching `queryParam`) or `POST` JSON endpoint returning `{ "items": [ ... ] }` (matching `resultsPath: "items"`). Each item must contain the `idKey` field (default `"id"`).

### Error Handling
- Return `4xx`/`5xx` with JSON `{ "error": "Human-readable message" }` or return `200 OK` with an `AGUIServerResponse` containing `{ "aguiResponse": "0.4", "actions": [{ "type": "toast", "message": "...", "style": "error" }] }` for user-facing validation errors.

---

## 5. Deep Link & QR Onboarding (`agui://`)

Any HTTPS boot document URL can be opened directly in `AGUI-Samples` via:
```
agui://open?url=<URL-encoded https://.../app>
```
Or scanned directly as a QR code containing either the raw `https://.../app` URL or the `agui://open?url=...` deep link.
