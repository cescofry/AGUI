# Deploying AGUI v0.4 Backends on Google Cloud Run

Google Cloud Run is the primary recommended target for full custom AGUI services: it handles TLS/HTTPS, scales to zero, serves both static ETag-cached blocks and stateful API callbacks from a single URL, and deploys directly from source with zero infrastructure boilerplate.

---

## 1. Recommended Service Layout

```text
my-agui-service/
├── Dockerfile              # Minimal container listening on $PORT (default 8080)
├── server.py (or index.ts) # HTTP routes: /health, /app, /blocks/<id>.json, /api/*, /callbacks/*
├── blocks/                 # Versioned static block JSON files (styles, artifacts, actions, node, screen)
│   ├── theme.json
│   └── ...
├── journey.json            # Headless contract test script for test_agui_service.py
└── README.md               # Local run + gcloud run deploy command
```

### Zero-Dependency Python 3 Starter (Fastest Local & Cloud Run Build)
A Python 3 stdlib `ThreadingHTTPServer` service builds in seconds, needs zero `pip install` steps, starts cold in <150ms on Cloud Run, and runs identically in local CI sandboxes:

```python
import hashlib, json, os
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse, parse_qs

def compute_etag(raw_bytes: bytes) -> str:
    return f'"{hashlib.sha256(raw_bytes).hexdigest()[:16]}"'

def resolve_base_url(handler: BaseHTTPRequestHandler) -> str:
    override = os.environ.get("PUBLIC_BASE_URL", "").rstrip("/")
    if override:
        return override
    proto = handler.headers.get("X-Forwarded-Proto", "http").split(",")[0].strip()
    host = handler.headers.get("Host", f"127.0.0.1:{os.environ.get('PORT', '8080')}")
    return f"{proto}://{host}"
```

#### Cloud Run `Dockerfile` (Python stdlib)
```dockerfile
FROM python:3.12-slim
WORKDIR /app
COPY . .
ENV PORT=8080
EXPOSE 8080
CMD ["python3", "server.py"]
```

### Node.js / TypeScript Starter (Alternative)
If your service integrates npm SDKs (Firebase/Firestore, Stripe, Google Maps):
- Listen on `Number(process.env.PORT ?? 8080)` bound to `0.0.0.0`.
- Derive `baseUrl` from `process.env.PUBLIC_BASE_URL || \`${req.headers["x-forwarded-proto"] || "http"}://${req.headers.host}\``.
- Serve `ETag` + `304 Not Modified` on `/app` and `/blocks/:id.json`.

---

## 2. ETag `304 Not Modified` & Cache Optimization Pattern

Always implement conditional GET on `/app` and `/blocks/<id>.json`:

```python
def send_json_cached(handler, payload_obj, cache_control="no-cache"):
    body = json.dumps(payload_obj, separators=(",", ":"), sort_keys=True).encode("utf-8")
    etag = compute_etag(body)
    if handler.headers.get("If-None-Match") == etag:
        handler.send_response(304)
        handler.send_header("ETag", etag)
        handler.send_header("Cache-Control", cache_control)
        handler.end_headers()
        return
    handler.send_response(200)
    handler.send_header("Content-Type", "application/json; charset=utf-8")
    handler.send_header("Content-Length", str(len(body)))
    handler.send_header("ETag", etag)
    handler.send_header("Cache-Control", cache_control)
    handler.end_headers()
    handler.wfile.write(body)
```

### Using `X-AGUI-Cached-Blocks` to Shrink Dynamic Responses
Parse the client's `X-AGUI-Cached-Blocks` header on callback/remote-screen requests:
```python
cached_tokens = {
    token.strip()
    for token in handler.headers.get("X-AGUI-Cached-Blocks", "").split(",")
    if token.strip()
}
```
- If `"trip-receipt@1"` is in `cached_tokens`, return `{ "aguiResponse": "0.4", "templateRef": "trip-receipt", "presentation": "modal", "state": { ... } }` (~250 bytes!).
- If it is NOT cached yet, include `"imports": [{ "id": "trip-receipt", "kind": "screen", "url": f"{base}/blocks/trip-receipt.json", "version": "1" }]` or inline `"screen": ...` so the client still renders cleanly on cold cache.

---

## 3. State Management on Cloud Run

- **Prototyping / Simulated Services:** Thread-safe in-memory dict (`threading.Lock()`) with `Idempotency-Key` tracking (set `--max-instances 1` on Cloud Run if using in-memory demo state so all polls hit the same container!).
- **Production Multi-Instance Services:** Store ride/order/user state in **Cloud Firestore** or **Cloud SQL / Redis**, keyed by the ID carried in `$app` (`includeAppState`) or `payload`, keeping Cloud Run containers 100% stateless.

---

## 4. Deploying to Google Cloud Run

```bash
gcloud run deploy my-agui-app \
  --source . \
  --region us-central1 \
  --allow-unauthenticated \
  --max-instances 1
```
*(Omit `--max-instances 1` once backed by Firestore/DB. Note: on a brand-new GCP project, Artifact Registry IAM can take ~45–60 seconds to propagate after `gcloud services enable artifactregistry.googleapis.com`; if the first `gcloud run deploy --source .` returns `PERMISSION_DENIED` on `artifactregistry.repositories.get`, wait ~60s and retry.)*

After deployment:
1. Verify health: `curl https://<service-url>/health`
2. Run the headless contract test against the live URL:
   ```bash
   python3 skills/agui-backend-authoring/scripts/test_agui_service.py \
     --base-url https://<service-url> \
     --journey ./journey.json
   ```
3. Open on iOS in `AGUI-Samples` via **Add App URL** (`https://<service-url>/app`) or deep link `agui://open?url=https%3A%2F%2F<service-url>%2Fapp`.
