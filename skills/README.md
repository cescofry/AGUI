# AGUI Portable Agent Skills

This directory contains **self-contained Agent Skills** following the open `SKILL.md` convention so external AI coding agents (that know nothing about this repository) can author and validate both **AGUI v0.4 native client payloads** and **stateless HTTP/JSON backend services** (Google Cloud Run, n8n, or any HTTP server) powered by the `AGUI` Swift package and `AGUI-Samples`.

## Available Skills

| Skill | Directory | Purpose |
| :--- | :--- | :--- |
| **`agui-payload-authoring`** | [agui-payload-authoring/](./agui-payload-authoring/SKILL.md) | Author, structure, and validate multi-screen AGUI v0.4 JSON payloads (backward-compatible with v0.2/v0.3): externalized cacheable `imports`/`prefetch` blocks, `blockRef` components, `invokeAction` macros, instant `$input` + `skeleton` shells, `tabs`, `remoteSlot`, `callback`, payload-driven `refresh`, `toast`/`alert`/`confirm`, `networkDomains`, `list`/`dataSource`, `drawer`/`screenSlot`, `overlay` + `matchedGeometryId`, `permissions`, `mockServices`, `JavaScriptCore` binders, and GitHub feature-request filing (`file_feature_request.py`). |
| **`agui-backend-authoring`** | [agui-backend-authoring/](./agui-backend-authoring/SKILL.md) | Design, build, deploy, and contract-test stateless HTTP/JSON AGUI v0.4 backend services (Google Cloud Run, n8n webhooks, or any HTTP server): `AGUICallbackEnvelope` handling, `AGUIServerResponse` directives, ETag `304` static block hosting, `X-AGUI-Cached-Blocks` delta optimization, server-controlled `refresh` cadence, headless journey testing (`test_agui_service.py`), and GitHub feature-request filing (`file_feature_request.py`). |

## Public Import Links

- **Skills repository root:** `https://github.com/cescofry/AGUI/tree/main/skills`
- **`agui-payload-authoring` folder:** `https://github.com/cescofry/AGUI/tree/main/skills/agui-payload-authoring`
- **`agui-backend-authoring` folder:** `https://github.com/cescofry/AGUI/tree/main/skills/agui-backend-authoring`
- **Via open `skills` CLI:**
  ```bash
  npx skills add cescofry/AGUI
  ```

## Installing in External Agents

Copy or symlink both skills into your agent's skills directory:

- **Antigravity / Gemini CLI / Codex / Claude Code (project-local):**
  ```bash
  mkdir -p .agents/skills
  cp -R skills/agui-payload-authoring .agents/skills/agui-payload-authoring
  cp -R skills/agui-backend-authoring .agents/skills/agui-backend-authoring
  ```
- **User-global (example):**
  ```bash
  mkdir -p ~/.agents/skills
  cp -R skills/agui-payload-authoring ~/.agents/skills/agui-payload-authoring
  cp -R skills/agui-backend-authoring ~/.agents/skills/agui-backend-authoring
  ```
- **Direct archive / copy:** Every file inside `skills/agui-payload-authoring/` and `skills/agui-backend-authoring/` is self-contained (Python 3 stdlib only — no Swift toolchain or third-party packages required to validate payloads or contract-test a live backend).

## Quick Validation & Backend Contract Testing

```bash
# Validate a full AGUI document
python3 skills/agui-payload-authoring/scripts/validate_payload.py --strict path/to/payload.json

# Validate a standalone external block, screen fragment, or server response
python3 skills/agui-payload-authoring/scripts/validate_payload.py --strict --block auto path/to/block.json
python3 skills/agui-payload-authoring/scripts/validate_payload.py --strict --response path/to/response.json
python3 skills/agui-payload-authoring/scripts/validate_payload.py --strict --screen path/to/screen.json

# Run a headless contract journey against a live/local AGUI backend service
python3 skills/agui-backend-authoring/scripts/test_agui_service.py --base-url http://127.0.0.1:8080 --journey path/to/journey.json

# Search or file a missing-feature ticket on cescofry/AGUI
python3 skills/agui-payload-authoring/scripts/file_feature_request.py --search "chart"
python3 skills/agui-payload-authoring/scripts/file_feature_request.py \
  --title "Native chart component" --area component \
  --summary "Need native bar/line charts." --dry-run
```
