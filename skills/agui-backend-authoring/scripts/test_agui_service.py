#!/usr/bin/env python3
"""
AGUI v0.4 Headless Backend Contract Runner (stdlib Python 3 only).

Tests a live or local AGUI HTTP/JSON backend service (Cloud Run, n8n, etc.):
1. Fetches and validates the boot document (`schemaVersion: "0.4"`) via validate_payload.py --strict.
2. Verifies ETag -> If-None-Match -> 304 Not Modified caching on the boot document and external blocks.
3. Fetches and validates every `imports` and `prefetch` block referenced by the document/responses
   and populates the simulated `X-AGUI-Cached-Blocks` header.
4. Executes an optional multi-step journey JSON (search endpoints, stateless `callback` envelopes,
   server-controlled `refresh` polling loops, assertions) and validates every returned AGUI payload.
"""

from __future__ import annotations

import argparse
import importlib.util
import json
import re
import sys
import urllib.error
import urllib.request
import uuid
from pathlib import Path
from typing import Any, Dict, List, Optional, Set, Tuple

SAVED_TOKEN_RE = re.compile(r"\{\{\s*saved\.([a-zA-Z0-9_.-]+)\s*\}\}")


def load_validator_module(validator_path: Optional[Path] = None):
    if validator_path is None:
        candidate = (
            Path(__file__).resolve().parents[2]
            / "agui-payload-authoring"
            / "scripts"
            / "validate_payload.py"
        )
    else:
        candidate = validator_path
    if not candidate.is_file():
        raise FileNotFoundError(f"Unable to locate validate_payload.py at {candidate}")
    spec = importlib.util.spec_from_file_location("agui_validate_payload", str(candidate))
    if spec is None or spec.loader is None:
        raise RuntimeError(f"Unable to load validator module from {candidate}")
    mod = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = mod
    spec.loader.exec_module(mod)
    return mod


def resolve_dot_path(obj: Any, path: str) -> Tuple[bool, Any]:
    cur = obj
    for part in path.split("."):
        if isinstance(cur, dict) and part in cur:
            cur = cur[part]
        elif isinstance(cur, list):
            try:
                idx = int(part)
                cur = cur[idx]
            except (ValueError, IndexError):
                return False, None
        else:
            return False, None
    return True, cur


def substitute_saved(value: Any, saved: Dict[str, Any]) -> Any:
    if isinstance(value, str):
        # Full-string exact replacement preserves non-string types when appropriate
        full_match = re.fullmatch(r"\{\{\s*saved\.([a-zA-Z0-9_.-]+)\s*\}\}", value)
        if full_match:
            ok, found = resolve_dot_path(saved, full_match.group(1))
            if ok:
                return found
        def repl(match: re.Match[str]) -> str:
            ok, found = resolve_dot_path(saved, match.group(1))
            return str(found) if ok else match.group(0)
        return SAVED_TOKEN_RE.sub(repl, value)
    if isinstance(value, list):
        return [substitute_saved(item, saved) for item in value]
    if isinstance(value, dict):
        return {k: substitute_saved(v, saved) for k, v in value.items()}
    return value


def http_request(
    url: str,
    method: str = "GET",
    headers: Optional[Dict[str, str]] = None,
    json_body: Optional[Any] = None,
    timeout: float = 15.0,
) -> Tuple[int, Dict[str, str], bytes]:
    req_headers = {"Accept": "application/json"}
    if headers:
        req_headers.update(headers)
    data_bytes: Optional[bytes] = None
    if json_body is not None:
        data_bytes = json.dumps(json_body).encode("utf-8")
        req_headers.setdefault("Content-Type", "application/json")
    req = urllib.request.Request(url, data=data_bytes, headers=req_headers, method=method.upper())
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            resp_headers = {k.lower(): v for k, v in resp.headers.items()}
            return resp.status, resp_headers, resp.read()
    except urllib.error.HTTPError as err:
        resp_headers = {k.lower(): v for k, v in err.headers.items()}
        body = err.read() if err.fp is not None else b""
        return err.code, resp_headers, body


def join_url(base_url: str, path_or_url: str) -> str:
    if path_or_url.startswith("http://") or path_or_url.startswith("https://"):
        return path_or_url
    return base_url.rstrip("/") + "/" + path_or_url.lstrip("/")


def collect_block_refs_from_doc(doc: Dict[str, Any]) -> List[Dict[str, Any]]:
    refs: List[Dict[str, Any]] = []
    for key in ("imports", "prefetch"):
        if isinstance(doc.get(key), list):
            refs.extend(r for r in doc[key] if isinstance(r, dict))
    screens = doc.get("screens")
    if isinstance(screens, dict):
        for scr in screens.values():
            if isinstance(scr, dict):
                for key in ("imports", "prefetch"):
                    if isinstance(scr.get(key), list):
                        refs.extend(r for r in scr[key] if isinstance(r, dict))
    return refs


class ContractRunner:
    def __init__(
        self,
        base_url: str,
        validator_mod: Any,
        strict: bool = True,
        check_etag: bool = True,
        timeout: float = 15.0,
    ) -> None:
        self.base_url = base_url.rstrip("/")
        self.vp = validator_mod
        self.strict = strict
        self.check_etag = check_etag
        self.timeout = timeout
        self.app_id: Optional[str] = None
        self.cached_blocks: Dict[str, str] = {}
        self.validated_block_urls: Set[str] = set()
        self.saved: Dict[str, Any] = {}
        self.failures: List[str] = []
        self.metrics: Dict[str, Any] = {
            "boot_bytes": 0,
            "block_bytes": {},
            "callback_bytes": [],
            "etag_304_hits": 0,
            "steps_passed": 0,
            "steps_failed": 0,
        }

    def _base_headers(self, method: str = "GET") -> Dict[str, str]:
        headers = {
            "X-AGUI-Schema-Version": "0.4",
            "X-AGUI-Platform": "ios",
        }
        if self.app_id:
            headers["X-AGUI-App-Id"] = self.app_id
        if self.cached_blocks:
            headers["X-AGUI-Cached-Blocks"] = ", ".join(sorted(self.cached_blocks.values()))
        if method.upper() in {"POST", "PUT", "PATCH", "DELETE"}:
            headers["Idempotency-Key"] = str(uuid.uuid4())
        return headers

    def _record_validation(self, label: str, report: Any) -> bool:
        has_err = bool(report.errors) or (self.strict and bool(report.warnings))
        if has_err:
            details = "; ".join(report.errors + (report.warnings if self.strict else []))
            self.failures.append(f"[VALIDATION] {label}: {details}")
            return False
        return True

    def _verify_etag_304(self, url: str, etag: Optional[str], label: str) -> None:
        if not self.check_etag or not etag:
            return
        headers = self._base_headers("GET")
        headers["If-None-Match"] = etag
        status, _, _ = http_request(url, "GET", headers=headers, timeout=self.timeout)
        if status == 304:
            self.metrics["etag_304_hits"] += 1
        else:
            self.failures.append(f"[ETAG] {label} ({url}): expected 304 for If-None-Match={etag}, got {status}")

    def validate_and_cache_blocks(self, refs: List[Dict[str, Any]]) -> None:
        for ref in refs:
            bid = ref.get("id")
            kind = ref.get("kind")
            url = ref.get("url")
            if not isinstance(bid, str) or not isinstance(kind, str) or not isinstance(url, str):
                continue
            full_url = join_url(self.base_url, url)
            if full_url in self.validated_block_urls:
                continue
            self.validated_block_urls.add(full_url)
            status, headers, raw = http_request(full_url, "GET", headers=self._base_headers("GET"), timeout=self.timeout)
            if status != 200:
                self.failures.append(f"[BLOCK] {bid} ({full_url}): HTTP {status}")
                continue
            self.metrics["block_bytes"][bid] = len(raw)
            try:
                obj = json.loads(raw.decode("utf-8"))
            except Exception as exc:
                self.failures.append(f"[BLOCK] {bid} ({full_url}): invalid JSON ({exc})")
                continue
            report = self.vp.ValidationReport(f"block:{bid}")
            self.vp.validate_block_payload(obj, kind, report)
            if self._record_validation(f"block:{bid}", report):
                ver = ref.get("hash") or ref.get("version")
                self.cached_blocks[bid] = f"{bid}@{ver}" if ver else bid
                self._verify_etag_304(full_url, headers.get("etag"), f"block:{bid}")

    def run_boot(self, boot_path: str = "/app") -> Optional[Dict[str, Any]]:
        url = join_url(self.base_url, boot_path)
        status, headers, raw = http_request(url, "GET", headers=self._base_headers("GET"), timeout=self.timeout)
        if status != 200:
            self.failures.append(f"[BOOT] GET {url}: expected HTTP 200, got {status}")
            return None
        self.metrics["boot_bytes"] = len(raw)
        try:
            doc = json.loads(raw.decode("utf-8"))
        except Exception as exc:
            self.failures.append(f"[BOOT] GET {url}: invalid JSON ({exc})")
            return None

        if isinstance(doc.get("id"), str):
            self.app_id = doc["id"]
        report = self.vp.ValidationReport(f"boot:{boot_path}")
        self.vp.validate_document(doc, report)
        self._record_validation(f"boot:{boot_path}", report)
        self._verify_etag_304(url, headers.get("etag"), f"boot:{boot_path}")

        refs = collect_block_refs_from_doc(doc)
        self.validate_and_cache_blocks(refs)
        return doc

    def run_step(self, step: Dict[str, Any], index: int) -> bool:
        name = step.get("name", f"step-{index}")
        repeat = int(step.get("repeat", 1))
        ok_all = True
        for iteration in range(repeat):
            label = f"{name}[{iteration + 1}/{repeat}]" if repeat > 1 else name
            if not self._run_single_step(step, label):
                ok_all = False
                self.metrics["steps_failed"] += 1
            else:
                self.metrics["steps_passed"] += 1
        return ok_all

    def _run_single_step(self, step: Dict[str, Any], label: str) -> bool:
        raw_target = step.get("url") or step.get("path")
        if not isinstance(raw_target, str) or not raw_target:
            self.failures.append(f"[STEP] {label}: missing 'path' or 'url'")
            return False
        target = str(substitute_saved(raw_target, self.saved))
        url = join_url(self.base_url, target)

        is_callback = isinstance(step.get("callback"), dict)
        method = str(step.get("method") or ("POST" if (is_callback or "body" in step) else "GET")).upper()
        headers = self._base_headers(method)
        if isinstance(step.get("headers"), dict):
            for hk, hv in step["headers"].items():
                headers[hk] = str(substitute_saved(hv, self.saved))

        body: Optional[Any] = None
        if is_callback:
            cb = substitute_saved(step["callback"], self.saved)
            body = {
                "event": cb.get("event", "client.event"),
                "appId": cb.get("appId", self.app_id),
                "screenId": cb.get("screenId"),
                "schemaVersion": "0.4",
                "payload": cb.get("payload", {}),
                "appState": cb.get("appState"),
                "context": {"platform": "ios", "locale": "en_US", "timezone": "UTC"},
            }
        elif "body" in step:
            body = substitute_saved(step["body"], self.saved)

        status, resp_headers, raw = http_request(url, method, headers=headers, json_body=body, timeout=self.timeout)
        expected_status = int(step.get("expectStatus", 200))
        if status != expected_status:
            self.failures.append(f"[STEP] {label} ({method} {url}): expected HTTP {expected_status}, got {status}")
            return False

        if expected_status == 304 or not raw:
            return True

        try:
            data = json.loads(raw.decode("utf-8"))
        except Exception as exc:
            self.failures.append(f"[STEP] {label}: invalid JSON response ({exc})")
            return False

        validate_as = step.get("validateAs") or ("response" if is_callback else "json")
        if validate_as == "response":
            self.metrics["callback_bytes"].append((label, len(raw)))
            report = self.vp.ValidationReport(label)
            self.vp.validate_server_response(data, report)
            if not self._record_validation(label, report):
                return False
            # Follow any imports/prefetch returned by server directives
            dyn_refs: List[Dict[str, Any]] = []
            for key in ("imports", "prefetch"):
                if isinstance(data.get(key), list):
                    dyn_refs.extend(r for r in data[key] if isinstance(r, dict))
            self.validate_and_cache_blocks(dyn_refs)
        elif validate_as == "document":
            report = self.vp.ValidationReport(label)
            self.vp.validate_document(data, report)
            if not self._record_validation(label, report):
                return False
            self.validate_and_cache_blocks(collect_block_refs_from_doc(data))
        elif validate_as == "screen":
            report = self.vp.ValidationReport(label)
            self.vp.validate_screen_fragment(data, report)
            if not self._record_validation(label, report):
                return False
        elif validate_as == "block":
            report = self.vp.ValidationReport(label)
            self.vp.validate_block_payload(data, str(step.get("blockKind", "auto")), report)
            if not self._record_validation(label, report):
                return False

        # Save variables for downstream steps
        if isinstance(step.get("save"), dict):
            for var_name, dot_path in step["save"].items():
                found, val = resolve_dot_path(data, str(dot_path))
                if not found:
                    self.failures.append(f"[STEP] {label}: save path '{dot_path}' not found in response")
                    return False
                self.saved[var_name] = val

        # Assertions
        step_ok = True
        if isinstance(step.get("assertPresent"), list):
            for dot_path in step["assertPresent"]:
                found, _ = resolve_dot_path(data, str(dot_path))
                if not found:
                    self.failures.append(f"[ASSERT] {label}: expected path '{dot_path}' to be present")
                    step_ok = False
        if isinstance(step.get("assertAbsent"), list):
            for dot_path in step["assertAbsent"]:
                found, _ = resolve_dot_path(data, str(dot_path))
                if found:
                    self.failures.append(f"[ASSERT] {label}: expected path '{dot_path}' to be absent")
                    step_ok = False
        if isinstance(step.get("assertEquals"), dict):
            for dot_path, expected in step["assertEquals"].items():
                expected_sub = substitute_saved(expected, self.saved)
                found, actual = resolve_dot_path(data, str(dot_path))
                if not found or actual != expected_sub:
                    self.failures.append(
                        f"[ASSERT] {label}: path '{dot_path}' expected {expected_sub!r}, got {actual!r} (found={found})"
                    )
                    step_ok = False
        if isinstance(step.get("assertMinLength"), dict):
            for dot_path, min_len in step["assertMinLength"].items():
                found, actual = resolve_dot_path(data, str(dot_path))
                if not found or not isinstance(actual, (list, str, dict)) or len(actual) < int(min_len):
                    self.failures.append(
                        f"[ASSERT] {label}: path '{dot_path}' expected length >= {min_len}, got {type(actual).__name__}"
                    )
                    step_ok = False
        if step.get("expectHeader"):
            for hk, hv in step["expectHeader"].items():
                actual_h = resp_headers.get(hk.lower())
                if actual_h != hv:
                    self.failures.append(f"[ASSERT] {label}: header '{hk}' expected {hv!r}, got {actual_h!r}")
                    step_ok = False
        return step_ok


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="Headless AGUI v0.4 backend contract test runner.")
    parser.add_argument("--base-url", required=True, help="Base URL of the AGUI service (e.g. http://127.0.0.1:8080).")
    parser.add_argument("--boot-path", default="/app", help="Boot AGUIDocument path (default: /app).")
    parser.add_argument("--journey", default=None, help="Optional journey JSON file describing API/callback steps.")
    parser.add_argument("--validator", default=None, help="Optional explicit path to validate_payload.py.")
    parser.add_argument("--no-strict", action="store_true", help="Allow validator warnings.")
    parser.add_argument("--skip-etag-check", action="store_true", help="Skip If-None-Match 304 verification.")
    parser.add_argument("--timeout", type=float, default=15.0, help="HTTP timeout in seconds.")
    args = parser.parse_args(argv)

    vp = load_validator_module(Path(args.validator) if args.validator else None)
    runner = ContractRunner(
        base_url=args.base_url,
        validator_mod=vp,
        strict=not args.no_strict,
        check_etag=not args.skip_etag_check,
        timeout=args.timeout,
    )

    boot_path = args.boot_path
    steps: List[Dict[str, Any]] = []
    if args.journey:
        journey_data = json.loads(Path(args.journey).read_text(encoding="utf-8"))
        boot_path = journey_data.get("bootPath", boot_path)
        steps = journey_data.get("steps", [])

    runner.run_boot(boot_path)
    for idx, step in enumerate(steps):
        runner.run_step(step, idx)

    total_block_bytes = sum(runner.metrics["block_bytes"].values())
    cb_sizes = [sz for _, sz in runner.metrics["callback_bytes"]]
    avg_cb = int(sum(cb_sizes) / len(cb_sizes)) if cb_sizes else 0
    max_cb = max(cb_sizes) if cb_sizes else 0

    status = "PASS" if not runner.failures else "FAIL"
    print(f"[{status}] AGUI Backend Contract Test ({args.base_url})")
    print(f"  Boot document: {runner.metrics['boot_bytes']} bytes")
    print(f"  External blocks validated: {len(runner.metrics['block_bytes'])} ({total_block_bytes} bytes total)")
    print(f"  ETag 304 cache hits verified: {runner.metrics['etag_304_hits']}")
    print(f"  Journey steps: {runner.metrics['steps_passed']} passed, {runner.metrics['steps_failed']} failed")
    if cb_sizes:
        print(f"  Callback responses ({len(cb_sizes)}): avg {avg_cb} bytes, max {max_cb} bytes")
    for failure in runner.failures:
        print(f"  FAIL: {failure}")

    return 0 if not runner.failures else 1


if __name__ == "__main__":
    sys.exit(main())
