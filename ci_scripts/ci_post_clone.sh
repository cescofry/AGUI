#!/bin/bash
set -euo pipefail

REPO_ROOT="${CI_PRIMARY_REPOSITORY_PATH:-$(cd "$(dirname "$0")/.." && pwd)}"
PAYLOAD_SCRIPTS="$REPO_ROOT/skills/agui-payload-authoring/scripts"
BACKEND_SCRIPTS="$REPO_ROOT/skills/agui-backend-authoring/scripts"
TAXI_V04_DIR="$REPO_ROOT/skills/agui-backend-authoring/examples/taxi-v04-cloud-run"

echo "==> Running AGUI payload validator unit tests..."
python3 -B -m unittest discover -s "$PAYLOAD_SCRIPTS" -p "test_*.py" -v

echo "==> Running AGUI backend contract runner unit tests..."
python3 -B -m unittest discover -s "$BACKEND_SCRIPTS" -p "test_*.py" -v

echo "==> Running strict payload validation across repository JSON documents..."
python3 -B "$PAYLOAD_SCRIPTS/validate_payload.py" --strict \
  "$REPO_ROOT/AGUI-Samples/Samples/showcase.json" \
  "$REPO_ROOT/AGUI-Samples/Samples/v03-feature-lab.json" \
  "$REPO_ROOT/AGUI-Samples/Samples/v04-feature-lab.json" \
  "$REPO_ROOT/AGUI-Samples/Samples/remote-demo.json" \
  "$REPO_ROOT/skills/agui-payload-authoring/examples/validated-form.json" \
  "$REPO_ROOT/skills/agui-payload-authoring/examples/blind-car-finder-app.json" \
  "$REPO_ROOT/skills/agui-payload-authoring/examples/blind-car-finder-report-received.json" \
  "$REPO_ROOT/skills/agui-payload-authoring/examples/blind-taxi-app.json" \
  "$TAXI_V04_DIR/taxi-v04-app.json"

echo "==> Running strict block validation across Taxi v0.4 external blocks..."
python3 -B "$PAYLOAD_SCRIPTS/validate_payload.py" --strict --block auto \
  "$TAXI_V04_DIR/blocks/taxi-theme.json" \
  "$TAXI_V04_DIR/blocks/taxi-macros.json" \
  "$TAXI_V04_DIR/blocks/driver-badge.json" \
  "$TAXI_V04_DIR/blocks/trip-receipt.json"

echo "==> Running end-to-end headless contract test against CityCab v0.4 Cloud Run service..."
python3 -B - "$TAXI_V04_DIR/server.py" "$BACKEND_SCRIPTS/test_agui_service.py" "$TAXI_V04_DIR/journey.json" <<'PY'
import importlib.util
import sys
import threading
from http.server import ThreadingHTTPServer
from pathlib import Path

server_path, runner_path, journey_path = map(Path, sys.argv[1:4])

srv_spec = importlib.util.spec_from_file_location("citycab_v04_server", str(server_path))
srv_mod = importlib.util.module_from_spec(srv_spec)
srv_spec.loader.exec_module(srv_mod)

run_spec = importlib.util.spec_from_file_location("agui_contract_runner", str(runner_path))
run_mod = importlib.util.module_from_spec(run_spec)
run_spec.loader.exec_module(run_mod)

httpd = ThreadingHTTPServer(("127.0.0.1", 0), srv_mod.CityCabHandler)
port = httpd.server_address[1]
t = threading.Thread(target=httpd.serve_forever, daemon=True)
t.start()
try:
    code = run_mod.main(["--base-url", f"http://127.0.0.1:{port}", "--journey", str(journey_path)])
    sys.exit(code)
finally:
    httpd.shutdown()
    httpd.server_close()
PY
