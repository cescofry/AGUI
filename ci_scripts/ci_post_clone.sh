#!/bin/bash
set -euo pipefail

REPO_ROOT="${CI_PRIMARY_REPOSITORY_PATH:-$(cd "$(dirname "$0")/.." && pwd)}"
SCRIPTS_DIR="$REPO_ROOT/skills/agui-payload-authoring/scripts"

echo "==> Running AGUI Python validator unit tests..."
python3 -B -m unittest discover -s "$SCRIPTS_DIR" -p "test_*.py" -v

echo "==> Running strict payload validation across repository JSON payloads..."
python3 -B "$SCRIPTS_DIR/validate_payload.py" --strict \
  "$REPO_ROOT/AGUI-Samples/Samples/showcase.json" \
  "$REPO_ROOT/AGUI-Samples/Samples/v03-feature-lab.json" \
  "$REPO_ROOT/AGUI-Samples/Samples/remote-demo.json" \
  "$REPO_ROOT/skills/agui-payload-authoring/examples/validated-form.json" \
  "$REPO_ROOT/skills/agui-payload-authoring/examples/blind-car-finder-app.json" \
  "$REPO_ROOT/skills/agui-payload-authoring/examples/blind-car-finder-report-received.json" \
  "$REPO_ROOT/skills/agui-payload-authoring/examples/blind-taxi-app.json"
