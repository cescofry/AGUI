# AGUI Portable Agent Skills

This directory contains **self-contained Agent Skills** following the open `SKILL.md` convention so external AI coding agents (that know nothing about this repository) can author valid **AGUI (Agent Driven UI) v0.3** payloads (backward-compatible with `v0.2`) for iOS/macOS apps powered by the `AGUI` Swift package and `AGUI-Samples`.

## Available Skills

| Skill | Directory | Purpose |
| :--- | :--- | :--- |
| **`agui-payload-authoring`** | [agui-payload-authoring/](./agui-payload-authoring/SKILL.md) | Author, structure, and validate multi-screen AGUI v0.3 JSON payloads (views, styles, artifacts, `list`/`dataSource`, `drawer`/`screenSlot`, `overlay` + `matchedGeometryId`, `mockServices`, per-mini-app `permissions`, `httpRequest`, lifecycle timers, and `JavaScriptCore` binders). |

## Installing in External Agents

Copy or symlink `skills/agui-payload-authoring/` into your agent's skills directory:

- **Antigravity / Gemini CLI / Codex / Claude Code (project-local):**
  ```bash
  mkdir -p .agents/skills
  cp -R skills/agui-payload-authoring .agents/skills/agui-payload-authoring
  ```
- **User-global (example):**
  ```bash
  mkdir -p ~/.agents/skills
  cp -R skills/agui-payload-authoring ~/.agents/skills/agui-payload-authoring
  ```
- **Direct archive / copy:** Every file inside `skills/agui-payload-authoring/` is self-contained (`SKILL.md`, `references/`, `schema/agui.schema.json`, `scripts/validate_payload.py`, and `examples/`). No Swift toolchain or external Python packages are required to author and validate payloads.

## Quick Validation

Any external agent or developer can validate generated payloads with Python 3 (stdlib only):

```bash
python3 skills/agui-payload-authoring/scripts/validate_payload.py --strict path/to/payload.json
```
