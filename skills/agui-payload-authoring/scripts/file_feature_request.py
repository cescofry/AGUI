#!/usr/bin/env python3
"""
AGUI Missing-Feature & Bug GitHub Ticket Helper (stdlib Python 3 only).

Helps external AI agents (and developers) using the AGUI skills report missing
library capabilities, schema gaps, or runtime bugs directly to `cescofry/AGUI`:

1. Searches existing open issues on `cescofry/AGUI` to prevent duplicates.
2. Formats a structured issue body (area, use case, workaround, proposed JSON).
3. Submits via GitHub REST API (using `GITHUB_TOKEN`, `GH_TOKEN`, or `gh auth token`)
   or falls back cleanly to a pre-filled GitHub New Issue URL when unauthenticated.
4. Supports adding a use-case comment to an existing issue (`--comment-issue`).
"""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

DEFAULT_REPO = os.environ.get("AGUI_GITHUB_REPO", "cescofry/AGUI")
GITHUB_API_BASE = "https://api.github.com"
USER_AGENT = "agui-skill-issue-reporter/0.4"

AREAS = (
    "component",
    "style",
    "action",
    "navigation",
    "state-binding",
    "runtime",
    "backend-protocol",
    "validator",
    "docs",
    "other",
)

ISSUE_TYPES = {
    "enhancement": {
        "prefix": "[Feature Request]",
        "label": "enhancement",
    },
    "bug": {
        "prefix": "[Bug]",
        "label": "bug",
    },
    "documentation": {
        "prefix": "[Docs]",
        "label": "documentation",
    },
}

STOPWORDS = {
    "a", "an", "and", "are", "as", "at", "be", "by", "for", "from", "in",
    "into", "is", "it", "missing", "native", "new", "of", "on", "or",
    "request", "feature", "support", "the", "to", "with", "agui", "add",
}


def resolve_github_token() -> Tuple[Optional[str], str]:
    """Return `(token, source)` using standard environment vars or `gh auth token`."""
    for env_name in ("GITHUB_TOKEN", "GH_TOKEN"):
        value = os.environ.get(env_name, "").strip()
        if value:
            return value, env_name

    if shutil.which("gh"):
        try:
            proc = subprocess.run(
                ["gh", "auth", "token"],
                capture_output=True,
                text=True,
                timeout=5,
                check=False,
            )
            token = proc.stdout.strip()
            if proc.returncode == 0 and token:
                return token, "gh-cli"
        except (OSError, subprocess.SubprocessError):
            pass

    return None, "none"


def github_api_request(
    path: str,
    method: str = "GET",
    token: Optional[str] = None,
    payload: Optional[Dict[str, Any]] = None,
    timeout: float = 15.0,
) -> Tuple[int, Dict[str, Any]]:
    url = f"{GITHUB_API_BASE}{path}"
    headers = {
        "Accept": "application/vnd.github+json",
        "User-Agent": USER_AGENT,
        "X-GitHub-Api-Version": "2022-11-28",
    }
    if token:
        headers["Authorization"] = f"Bearer {token}"

    body_bytes: Optional[bytes] = None
    if payload is not None:
        body_bytes = json.dumps(payload).encode("utf-8")
        headers["Content-Type"] = "application/json"

    req = urllib.request.Request(url, data=body_bytes, headers=headers, method=method.upper())
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            raw = resp.read().decode("utf-8", errors="replace")
            return resp.status, json.loads(raw) if raw.strip() else {}
    except urllib.error.HTTPError as err:
        raw = err.read().decode("utf-8", errors="replace")
        try:
            parsed = json.loads(raw) if raw.strip() else {"message": str(err)}
        except json.JSONDecodeError:
            parsed = {"message": raw or str(err)}
        return err.code, parsed


def extract_search_keywords(title: str, max_terms: int = 5) -> str:
    tokens = re.findall(r"[A-Za-z0-9_.-]+", title.lower())
    filtered: List[str] = []
    for tok in tokens:
        if len(tok) < 2 or tok in STOPWORDS:
            continue
        if tok not in filtered:
            filtered.append(tok)
        if len(filtered) >= max_terms:
            break
    if not filtered:
        filtered = tokens[:max_terms]
    return " ".join(filtered)


def search_existing_issues(
    repo: str,
    query: str,
    token: Optional[str] = None,
    include_closed: bool = False,
    limit: int = 8,
) -> Tuple[List[Dict[str, Any]], Optional[str]]:
    state_filter = "" if include_closed else " is:open"
    q = f"repo:{repo} is:issue{state_filter} {query}".strip()
    qs = urllib.parse.urlencode({"q": q, "per_page": str(limit)})
    try:
        status, data = github_api_request(f"/search/issues?{qs}", method="GET", token=token)
    except (urllib.error.URLError, OSError) as exc:
        return [], f"Unable to search GitHub issues: {exc}"

    if status != 200:
        msg = data.get("message", f"HTTP {status}")
        return [], f"GitHub issue search returned HTTP {status}: {msg}"

    items = []
    for item in data.get("items", []):
        items.append(
            {
                "number": item.get("number"),
                "title": item.get("title", ""),
                "state": item.get("state", "open"),
                "url": item.get("html_url", ""),
                "labels": [lbl.get("name", "") for lbl in item.get("labels", []) if isinstance(lbl, dict)],
            }
        )
    return items, None


def format_issue_title(raw_title: str, issue_type: str) -> str:
    cleaned = raw_title.strip()
    if cleaned.startswith("["):
        return cleaned
    prefix = ISSUE_TYPES[issue_type]["prefix"]
    return f"{prefix} {cleaned}"


def format_proposed_json(raw_json: Optional[str]) -> Optional[str]:
    if not raw_json:
        return None
    stripped = raw_json.strip()
    if not stripped:
        return None
    try:
        parsed = json.loads(stripped)
        return json.dumps(parsed, indent=2, ensure_ascii=False)
    except json.JSONDecodeError:
        return stripped


def build_issue_body(
    *,
    area: str,
    summary: str,
    use_case: Optional[str],
    workaround: Optional[str],
    proposed_json: Optional[str],
    schema_version: str,
    platforms: str,
    skill: str,
    extra_notes: Optional[str],
) -> str:
    sections: List[str] = [
        f"**Area:** `{area}`  ",
        f"**AGUI Schema Version:** `{schema_version}`  ",
        f"**Target Platforms:** {platforms}  ",
        f"**Reported From Skill:** `{skill}`",
        "",
        "## Summary",
        summary.strip(),
    ]

    if use_case and use_case.strip():
        sections.extend(["", "## Use Case", use_case.strip()])

    if workaround and workaround.strip():
        sections.extend(["", "## Current Limitation / Workaround Attempted", workaround.strip()])

    formatted_json = format_proposed_json(proposed_json)
    if formatted_json:
        sections.extend(["", "## Proposed AGUI Schema / API Shape", "```json", formatted_json, "```"])

    if extra_notes and extra_notes.strip():
        sections.extend(["", "## Additional Context", extra_notes.strip()])

    return "\n".join(sections).strip() + "\n"


def build_comment_body(
    *,
    summary: str,
    use_case: Optional[str],
    workaround: Optional[str],
    proposed_json: Optional[str],
    schema_version: str,
    skill: str,
) -> str:
    sections: List[str] = [
        f"Additional demand reported via `{skill}` (AGUI `{schema_version}`):",
        "",
        summary.strip(),
    ]
    if use_case and use_case.strip():
        sections.extend(["", "**Use Case:**", use_case.strip()])
    if workaround and workaround.strip():
        sections.extend(["", "**Workaround Attempted:**", workaround.strip()])
    formatted_json = format_proposed_json(proposed_json)
    if formatted_json:
        sections.extend(["", "**Proposed Schema / Payload:**", "```json", formatted_json, "```"])
    return "\n".join(sections).strip() + "\n"


def build_prefilled_issue_url(repo: str, title: str, body: str, labels: List[str]) -> str:
    max_body_chars = 5500
    url_body = body
    if len(url_body) > max_body_chars:
        url_body = url_body[:max_body_chars].rstrip() + "\n\n...(truncated for URL length)"
    params = {
        "title": title,
        "body": url_body,
    }
    if labels:
        params["labels"] = ",".join(labels)
    return f"https://github.com/{repo}/issues/new?{urllib.parse.urlencode(params)}"


def print_result(result: Dict[str, Any], as_json: bool) -> None:
    if as_json:
        print(json.dumps(result, indent=2, ensure_ascii=False))
        return

    status = result.get("status", "")
    if status == "search":
        matches = result.get("matches", [])
        if result.get("warning"):
            print(f"WARNING: {result['warning']}", file=sys.stderr)
        if not matches:
            print(f"No matching issues found in {result.get('repo')}.")
            return
        print(f"Matching issues in {result.get('repo')}:")
        for m in matches:
            lbls = f" [{', '.join(m['labels'])}]" if m.get("labels") else ""
            print(f"  #{m['number']} ({m['state']}){lbls} {m['title']} — {m['url']}")
        return

    if status == "duplicate_found":
        print("Potential duplicate open issue(s) found — aborting creation.")
        for m in result.get("duplicates", []):
            print(f"  #{m['number']}: {m['title']} — {m['url']}")
        print(
            "Re-run with `--comment-issue <number>` to add your use case to an existing ticket, "
            "or pass `--force` if this request is genuinely distinct."
        )
        return

    if status == "created":
        print(f"[CREATED] Issue #{result['issueNumber']}: {result['issueUrl']}")
        return

    if status == "commented":
        print(f"[COMMENTED] Added comment on issue #{result['issueNumber']}: {result['commentUrl']}")
        return

    if status == "dry_run":
        print(f"[DRY RUN] Repo: {result['repo']}")
        if result.get("title"):
            print(f"Title: {result['title']}")
        if result.get("labels"):
            print(f"Labels: {', '.join(result['labels'])}")
        if result.get("duplicates"):
            print("Potential existing open issues:")
            for m in result["duplicates"]:
                print(f"  #{m['number']}: {m['title']} — {m['url']}")
        print("\n--- Body ---\n" + result.get("body", "").rstrip() + "\n--- End Body ---")
        if result.get("prefilledUrl"):
            print(f"\nPre-filled GitHub URL:\n{result['prefilledUrl']}")
        return

    if status == "manual_url_required":
        print(
            "No GitHub authentication found (`GITHUB_TOKEN`, `GH_TOKEN`, or logged-in `gh` CLI). "
            "Issue was NOT submitted automatically."
        )
        if result.get("issueUrl"):
            print(f"Existing issue URL: {result['issueUrl']}")
        if result.get("prefilledUrl"):
            print(f"\nOpen this pre-filled URL to file the ticket:\n{result['prefilledUrl']}")
        print("\n--- Formatted Markdown ---\n" + result.get("body", "").rstrip() + "\n--- End ---")
        return

    print(json.dumps(result, indent=2, ensure_ascii=False))


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="Search or file missing-feature/bug GitHub issues on cescofry/AGUI."
    )
    parser.add_argument("--repo", default=DEFAULT_REPO, help=f"GitHub owner/repo (default: {DEFAULT_REPO})")
    parser.add_argument("--search", metavar="QUERY", help="Search existing GitHub issues and exit.")
    parser.add_argument("--include-closed", action="store_true", help="Include closed issues when using --search.")
    parser.add_argument("--comment-issue", type=int, metavar="NUMBER", help="Add a use-case comment to an existing issue.")
    parser.add_argument("--title", help="Short issue title describing the missing capability or bug.")
    parser.add_argument("--area", choices=AREAS, default="component", help="Affected library area.")
    parser.add_argument("--type", dest="issue_type", choices=tuple(ISSUE_TYPES.keys()), default="enhancement")
    parser.add_argument("--summary", help="Concise description of what is missing or broken.")
    parser.add_argument("--use-case", help="What app, screen, or workflow triggered this request.")
    parser.add_argument("--workaround", help="What was tried in AGUI v0.4 and why it fell short.")
    parser.add_argument("--proposed-json", help="Inline JSON snippet of the desired AGUI schema/payload.")
    parser.add_argument("--proposed-json-file", help="Path to a file containing the proposed JSON snippet.")
    parser.add_argument("--extra-notes", help="Additional implementation notes or references.")
    parser.add_argument("--schema-version", default="0.4", help="AGUI schemaVersion in use (default: 0.4).")
    parser.add_argument("--platforms", default="iOS, macOS", help="Target platforms (default: 'iOS, macOS').")
    parser.add_argument("--skill", default="agui-payload-authoring", help="Skill filing the report.")
    parser.add_argument("--label", action="append", dest="extra_labels", default=[], help="Additional GitHub label(s).")
    parser.add_argument("--skip-search", action="store_true", help="Skip pre-submission duplicate check.")
    parser.add_argument("--force", action="store_true", help="Create issue even if similar open issues exist.")
    parser.add_argument("--dry-run", action="store_true", help="Format and check duplicates without submitting.")
    parser.add_argument("--json", action="store_true", dest="as_json", help="Emit machine-readable JSON output.")
    return parser


def main(argv: Optional[List[str]] = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    token, token_source = resolve_github_token()

    if args.search:
        matches, warning = search_existing_issues(
            repo=args.repo,
            query=args.search,
            token=token,
            include_closed=args.include_closed,
        )
        print_result(
            {
                "status": "search",
                "repo": args.repo,
                "query": args.search,
                "matches": matches,
                "warning": warning,
            },
            args.as_json,
        )
        return 0

    proposed_json = args.proposed_json
    if args.proposed_json_file:
        proposed_json = Path(args.proposed_json_file).read_text(encoding="utf-8")

    # Mode: comment on an existing issue
    if args.comment_issue is not None:
        if not args.summary:
            parser.error("--summary is required when using --comment-issue")
        body = build_comment_body(
            summary=args.summary,
            use_case=args.use_case,
            workaround=args.workaround,
            proposed_json=proposed_json,
            schema_version=args.schema_version,
            skill=args.skill,
        )
        issue_url = f"https://github.com/{args.repo}/issues/{args.comment_issue}"
        if args.dry_run:
            print_result(
                {
                    "status": "dry_run",
                    "repo": args.repo,
                    "issueNumber": args.comment_issue,
                    "issueUrl": issue_url,
                    "body": body,
                    "authSource": token_source,
                },
                args.as_json,
            )
            return 0
        if not token:
            print_result(
                {
                    "status": "manual_url_required",
                    "repo": args.repo,
                    "issueNumber": args.comment_issue,
                    "issueUrl": issue_url,
                    "body": body,
                },
                args.as_json,
            )
            return 0

        status, resp = github_api_request(
            f"/repos/{args.repo}/issues/{args.comment_issue}/comments",
            method="POST",
            token=token,
            payload={"body": body},
        )
        if status not in (200, 201):
            print(f"ERROR: Failed to post comment (HTTP {status}): {resp.get('message', resp)}", file=sys.stderr)
            return 1
        print_result(
            {
                "status": "commented",
                "repo": args.repo,
                "issueNumber": args.comment_issue,
                "commentUrl": resp.get("html_url", issue_url),
                "authSource": token_source,
            },
            args.as_json,
        )
        return 0

    # Mode: create a new issue
    if not args.title or not args.summary:
        parser.error("--title and --summary are required to create an issue (or pass --search / --comment-issue)")

    formatted_title = format_issue_title(args.title, args.issue_type)
    labels = [ISSUE_TYPES[args.issue_type]["label"]]
    for lbl in args.extra_labels:
        if lbl and lbl not in labels:
            labels.append(lbl)

    body = build_issue_body(
        area=args.area,
        summary=args.summary,
        use_case=args.use_case,
        workaround=args.workaround,
        proposed_json=proposed_json,
        schema_version=args.schema_version,
        platforms=args.platforms,
        skill=args.skill,
        extra_notes=args.extra_notes,
    )
    prefilled_url = build_prefilled_issue_url(args.repo, formatted_title, body, labels)

    duplicates: List[Dict[str, Any]] = []
    search_warning: Optional[str] = None
    if not args.skip_search:
        keywords = extract_search_keywords(args.title)
        if keywords:
            duplicates, search_warning = search_existing_issues(
                repo=args.repo,
                query=keywords,
                token=token,
                include_closed=False,
                limit=5,
            )

    if args.dry_run:
        print_result(
            {
                "status": "dry_run",
                "repo": args.repo,
                "title": formatted_title,
                "labels": labels,
                "body": body,
                "duplicates": duplicates,
                "searchWarning": search_warning,
                "prefilledUrl": prefilled_url,
                "authSource": token_source,
            },
            args.as_json,
        )
        return 0

    if duplicates and not args.force:
        print_result(
            {
                "status": "duplicate_found",
                "repo": args.repo,
                "title": formatted_title,
                "duplicates": duplicates,
                "prefilledUrl": prefilled_url,
            },
            args.as_json,
        )
        return 2

    if not token:
        print_result(
            {
                "status": "manual_url_required",
                "repo": args.repo,
                "title": formatted_title,
                "labels": labels,
                "body": body,
                "prefilledUrl": prefilled_url,
                "searchWarning": search_warning,
            },
            args.as_json,
        )
        return 0

    status, resp = github_api_request(
        f"/repos/{args.repo}/issues",
        method="POST",
        token=token,
        payload={
            "title": formatted_title,
            "body": body,
            "labels": labels,
        },
    )
    if status not in (200, 201):
        print(f"ERROR: Failed to create GitHub issue (HTTP {status}): {resp.get('message', resp)}", file=sys.stderr)
        print(f"Fallback pre-filled URL:\n{prefilled_url}", file=sys.stderr)
        return 1

    print_result(
        {
            "status": "created",
            "repo": args.repo,
            "issueNumber": resp.get("number"),
            "issueUrl": resp.get("html_url", ""),
            "title": formatted_title,
            "labels": labels,
            "authSource": token_source,
        },
        args.as_json,
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
