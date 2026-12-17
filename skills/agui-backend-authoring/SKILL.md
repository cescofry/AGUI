---
name: agui-backend-authoring
description: Design, build, deploy, and contract-test stateless HTTP/JSON backend services for Agent Driven UI (AGUI) v0.4 mobile apps across Google Cloud Run, n8n Webhooks, or any HTTP server. Use whenever creating AGUI app endpoints, externalized ETag-cached block hosting, callback handlers returning AGUIServerResponse directives, server-controlled refresh loops, or running headless contract tests with test_agui_service.py.
---

# AGUI Backend Authoring Skill (`v0.4`)

## When to Use
Use this skill whenever you need to:
- Build a real HTTP/JSON backend for an AGUI v0.4 mini-app (replacing in-client `mockServices` with real server logic).
- Deploy an AGUI service to **Google Cloud Run** (Node/TypeScript or Python) or orchestrate flows in **n8n** Webhooks.
- Serve externalized, versioned AGUI blocks (`styles`, `artifacts`, `actions`, `node`, `screen`) with `ETag` + `304 Not Modified` caching so mobile clients render natively at **0ms**.
- Implement stateless `callback` and `refresh` endpoints returning lightweight `AGUIServerResponse` state/directive deltas.
- Verify an AGUI backend end-to-end before deployment using the bundled stdlib Python contract runner (`scripts/test_agui_service.py`).

> **Authoring the client JSON structure?** Pair this skill with [`agui-payload-authoring`](../agui-payload-authoring/SKILL.md) for all v0.4 components, styles, actions, and `validate_payload.py`.

## Core Architectural Principles

1. **Runtime-Agnostic Pure HTTP + JSON:**
   - The AGUI client speaks plain HTTP/JSON—never require custom SDKs, WebSockets, or Server-Sent Events (SSE).
   - Anything that can receive HTTP `GET`/`POST` JSON and emit HTTP JSON + `ETag` headers works identically (Google Cloud Run, n8n, Cloudflare Workers, FastAPI, Express, Python `http.server`).
2. **Native-First, 0ms Client Experience:**
   - **Boot document (`GET /app`):** Small, fast JSON document (`schemaVersion: "0.4"`) with the primary screen immediately renderable, blocking `imports` only for first-paint styles/icons/cards, and non-blocking `prefetch` hints for next-step screens.
   - **Static Versioned Blocks (`GET /blocks/<id>.json`):** Serve `styles`, `artifacts`, `actions`, reusable `node` components, and secondary `screen` templates as cacheable JSON with `ETag` + `Cache-Control`. Honor `If-None-Match` with HTTP `304 Not Modified`.
   - **Tiny Dynamic Responses (`POST /callbacks/...`, `POST /refresh/...`):** Return `AGUIServerResponse` state deltas (`{ "aguiResponse": "0.4", "state": {...}, "actions": [...] }`) rather than resending UI trees. Inspect `X-AGUI-Cached-Blocks` to skip sending templates the client already caches!
   - **Zero-Wait Cold Transitions:** Every `remotePayload` destination, `remoteSlot`, or remote `tab` emitted by the server MUST include a `shell` (pre-filled with `{{$input.*}}` + `skeleton` placeholders) and/or a `cacheBlockId` warmed via `prefetch`.
3. **Declarative Polling Over Streaming:**
   - Never keep long-lived sockets open. For live updates (driver tracking, job status, order progress), emit a `refresh` policy (`{ "interval": 3, "endpoint": "...", "onlyWhileActive": true }`).
   - Adjust cadence dynamically on any poll response (`"refresh": { "interval": 10, ... }`) and halt polling cleanly when finished by returning `"refresh": null`.

## Build & Verification Workflow

1. **Choose the Backend Target:**
   - Read [references/server-protocol.md](references/server-protocol.md) for the exact HTTP headers, `AGUICallbackEnvelope` request format, `AGUIServerResponse` directive contract, and `agui://` onboarding URLs.
   - For **Google Cloud Run** (full custom services, stateful/DB APIs, block hosting): read [references/cloud-run.md](references/cloud-run.md).
   - For **n8n** (low-code workflow automation, webhooks + static block CDN): read [references/n8n.md](references/n8n.md).

2. **Implement Endpoints:**
   - `GET /health` → `200 OK` (`{"ok": true}`) for Cloud Run health checks.
   - `GET /app` (or `GET /`) → Boot `AGUIDocument` (`schemaVersion: "0.4"`, `ETag` supported). Derive absolute block/callback URLs dynamically from the incoming `Host` / `X-Forwarded-Proto` header (or `PUBLIC_BASE_URL` env var) so the exact same service works on `http://127.0.0.1:8080` locally and `https://<service>.run.app` in Cloud Run!
   - `GET /blocks/<block-id>.json` → Standalone wrapped block JSON (`kind`, `id`, `version`, `<kind>: ...`) with `ETag`, `Cache-Control`, and `If-None-Match` → `304 Not Modified`.
   - `GET` / `POST` data endpoints (e.g., `/api/places/search` for `list.dataSource.remote`) → Plain JSON `{ "items": [...] }` matching `resultsPath`.
   - `POST /callbacks/<action>` and `POST /refresh/<resource>` → Accept `AGUICallbackEnvelope`, return `AGUIServerResponse` (`"aguiResponse": "0.4"`).

3. **Contract-Test Locally Before Deploying:**
   Boot your server locally and run the headless contract runner, which validates every returned document, external block (including ETag `304`), screen fragment, and `AGUIServerResponse` via `validate_payload.py --strict`:
   ```bash
   python3 skills/agui-backend-authoring/scripts/test_agui_service.py \
     --base-url http://127.0.0.1:8080 \
     --journey path/to/journey.json
   ```
   Fix every validation error, warning, or assertion failure until exit code is `0`.

4. **Deliver Live App URL + Deep Link:**
   Once deployed to HTTPS (e.g. `https://my-app-xyz.run.app/app`), users load it directly in `AGUI-Samples` via URL or QR code:
   ```
   agui://open?url=https%3A%2F%2Fmy-app-xyz.run.app%2Fapp
   ```
