# Serving AGUI v0.4 Backends with n8n Webhooks

Because AGUI v0.4 uses pure stateless HTTP + JSON, **n8n** workflows can directly power AGUI mini-apps without writing server boilerplate.

---

## 1. Hybrid Architecture: Static Blocks + n8n Webhooks

Do **not** embed giant UI trees inside n8n workflow nodes on every request. Instead:
1. **Host static blocks (`styles`, `artifacts`, `actions`, `node`, `screen`)** on a static host/CDN (Google Cloud Storage, Cloudflare R2, GitHub Pages, or a lightweight static route) with `ETag` caching.
2. **Use n8n `Webhook` → Logic/Integrations (Slack, Notion, Postgres, OpenAI, Stripe) → `Respond to Webhook`** to return tiny `AGUIServerResponse` JSON deltas (`state`, `appState`, `actions`, `refresh`, `prefetch`).

---

## 2. n8n Webhook Configuration

1. Add a **Webhook** trigger node:
   - **HTTP Method:** `POST` (for `callback` / `refresh`) or `GET` (for `/app` boot document or `list.dataSource.remote` search).
   - **Path:** e.g. `agui/orders/approve`
   - **Respond:** `Using 'Respond to Webhook' Node`
2. Read the `AGUICallbackEnvelope` in downstream n8n expressions:
   - Event name: `{{ $json.body.event }}`
   - Payload fields: `{{ $json.body.payload.orderId }}`
   - Shared app state: `{{ $json.body.appState.userEmail }}`
   - Client cached blocks: `{{ $json.headers['x-agui-cached-blocks'] }}`
   - Idempotency key: `{{ $json.headers['idempotency-key'] }}`
3. End the workflow with a **Respond to Webhook** node (`Respond With: JSON`, `Response Code: 200`):

### Example: State + Toast + Stop Polling Response
```json
{
  "aguiResponse": "0.4",
  "state": {
    "orderStatus": "Approved",
    "approvedBy": "={{ $json.reviewerName }}"
  },
  "actions": [
    {
      "type": "toast",
      "message": "Order #{{ $json.orderId }} approved",
      "style": "success",
      "duration": 2.5
    }
  ],
  "refresh": null
}
```

### Example: Presenting a Cached Screen Template from n8n
If the boot document prefetched `"order-receipt"` (`kind: "screen"`), n8n only returns data + `templateRef`:
```json
{
  "aguiResponse": "0.4",
  "templateRef": "order-receipt",
  "presentation": "modal",
  "state": {
    "orderId": "={{ $json.id }}",
    "total": "={{ $json.formattedTotal }}",
    "status": "Confirmed"
  }
}
```

### Example: Returning a Polling `refresh` Policy for Async AI/Workflow Jobs
When kicking off a long-running n8n workflow (e.g., generating a report or awaiting human approval):
1. Trigger webhook stores job status in n8n Data Table / Postgres and responds immediately:
```json
{
  "aguiResponse": "0.4",
  "state": { "jobId": "job_42", "jobStatus": "Processing..." },
  "refresh": {
    "interval": 3,
    "endpoint": "https://n8n.example.com/webhook/agui/job-status",
    "method": "POST",
    "event": "job.poll",
    "data": { "fromState": ["jobId"] },
    "onlyWhileActive": true
  }
}
```
2. Poll webhook checks status; while running, omits `"refresh"` (keeps polling) or slows cadence (`"refresh": { "interval": 8, ... }`); once done, returns final `state` + `"refresh": null` + `"actions": [{ "type": "toast", ... }]`.

---

## 3. Validating n8n Responses

Before activating an n8n workflow:
- Validate any boot document or static blocks with `validate_payload.py --strict` / `--block`.
- Validate exported sample `Respond to Webhook` JSON bodies with `validate_payload.py --strict --response`.
- Run `test_agui_service.py --base-url https://n8n.example.com/webhook/agui --journey journey.json` against the live webhook URL.
