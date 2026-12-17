# CityCab v0.4 — Native-First AGUI Cloud Run Service

A complete, zero-dependency Python 3 (`ThreadingHTTPServer`) backend serving a realistic **CityCab** ride-hailing mini-app built on **AGUI `schemaVersion: "0.4"`**.

## Architecture

- **Zero `mockServices`:** All place search, Haversine fare quoting, ride booking (with `Idempotency-Key` deduplication), live driver waypoint simulation, cancellation, rating/tipping, and trip receipts are served from `server.py`.
- **Dynamic Base URL:** Derives `base_url` per request from `PUBLIC_BASE_URL` or `X-Forwarded-Proto` + `Host`, so the exact same container runs on `http://127.0.0.1:8080` locally and `https://<service>.run.app` on Google Cloud Run.
- **Persistent Map + Multi-Stage Drawer:** Full-bleed MapKit `map` in `drawer.background` (with reactive `markersBind` & `polylinesBind` and `locationWhenInUse` GPS pickup) paired with a `screenSlot` cycling smoothly through `home_stage` → `quote_stage` → `tracking_stage` → `completed_stage`.
- **Externalized ETag-Cached Blocks (`/blocks/<id>.json`):**
  - `taxi-theme.json` (`kind: "styles"`, imported) — shared design tokens.
  - `taxi-macros.json` (`kind: "actions"`, imported) — reusable macros invoked via `invokeAction`.
  - `driver-badge.json` (`kind: "node"`, imported) — reusable driver card instantiated via `blockRef` with `$props.*` and a `skeleton` fallback.
  - `trip-receipt.json` (`kind: "screen"`, prefetched post-render) — opened via `remotePayload` with `cacheBlockId: "trip-receipt"` and an instant `$input`-hydrated `shell` with `skeleton` placeholders (zero generic spinner).
- **Cache-Aware Receipt Hydration (`GET /trips/<rideId>`):** Inspects `X-AGUI-Cached-Blocks` — returns a tiny `AGUIServerResponse` (`templateRef: "trip-receipt"` + `state`) when `trip-receipt@1` is cached, or a full `AGUIScreen` fragment on cold cache.
- **Server-Controlled Polling (`refresh`):** `POST /callbacks/book` starts polling `POST /callbacks/ride-status`; polls advance the driver across 6 realistic waypoints (`assigned` → `en_route` → `arriving` → `arrived` → `in_trip` → `completed`), tightening refresh cadence to `1.5s` when arriving and returning `"refresh": null` on completion or cancellation.

## Endpoints

| Method & Path | Purpose |
| :--- | :--- |
| `GET /health` | Cloud Run health check (`{"ok": true}`) |
| `GET /app` | Boot `AGUIDocument` (`schemaVersion: "0.4"`, `ETag` + `304`) |
| `GET /blocks/<id>.json` | Versioned external blocks (`ETag`, `Cache-Control: immutable`, `304`) |
| `GET /api/places/search?q=...` | Place search backing `list.dataSource.remote` (`{"items": [...]}`) |
| `POST /callbacks/quote` | Haversine distance/ETA & 3 tiers (`economy`, `comfort`, `executive`) |
| `POST /callbacks/book` | Idempotent ride creation, driver dispatch, `refresh` start, receipt `prefetch` |
| `POST /callbacks/ride-status` | Step-by-step waypoint progression, cadence adjustment, `"refresh": null` on completion |
| `POST /callbacks/rate` | Persists rating & tip, appends to trip history, resets to `home_stage` |
| `POST /callbacks/cancel` | Cancels active ride, stops polling (`"refresh": null`), resets to `home_stage` |
| `GET /trips/<rideId>` | Warm-cache `templateRef` response or cold-cache `AGUIScreen` fragment |

## Run Locally

```bash
python3 server.py
# Listening on http://0.0.0.0:8080 (override with PORT=8090)
```

## Validate Blocks & Run End-to-End Contract Test

```bash
# 1. Validate all external blocks strictly
for f in blocks/*.json; do
  python3 ../../../agui-payload-authoring/scripts/validate_payload.py --strict --block auto "$f"
done

# 2. With server.py running locally on port 8080:
python3 ../../scripts/test_agui_service.py \
  --base-url http://127.0.0.1:8080 \
  --journey ./journey.json
```

## Deploy to Google Cloud Run

```bash
gcloud run deploy citycab-v04 \
  --source . \
  --region us-central1 \
  --allow-unauthenticated \
  --max-instances 1
```

*(Keep `--max-instances 1` while using the in-memory `TaxiStore`; omit once backed by Cloud Firestore or Redis.)*

Once deployed, open in `AGUI-Samples` via `https://<service-url>/app` or deep link:
```text
agui://open?url=https%3A%2F%2F<service-url>%2Fapp
```

> **Snapshot Fixture Sync:** `taxi-v04-app.json` is generated from `server.py`'s `build_boot_document("https://citycab-v04.run.app")`, bundled into `AGUI-SamplesTests`, and checked for drift in `ci_scripts/ci_post_clone.sh`. Regenerate it whenever changing the boot document in `server.py`.
