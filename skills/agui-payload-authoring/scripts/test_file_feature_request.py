import io
import json
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest import mock

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

import file_feature_request as ffr


class FileFeatureRequestTests(unittest.TestCase):
    def test_backend_skill_copy_is_identical(self):
        payload_copy = SCRIPT_DIR / "file_feature_request.py"
        backend_copy = (
            SCRIPT_DIR.parents[1]
            / "agui-backend-authoring"
            / "scripts"
            / "file_feature_request.py"
        )
        self.assertTrue(backend_copy.is_file(), f"Expected mirrored script at {backend_copy}")
        self.assertEqual(
            payload_copy.read_bytes(),
            backend_copy.read_bytes(),
            "file_feature_request.py copies in payload and backend skills must stay identical",
        )

    def test_format_title_prefixes_unless_bracketed(self):
        self.assertEqual(
            ffr.format_issue_title("Native videoPlayer component", "enhancement"),
            "[Feature Request] Native videoPlayer component",
        )
        self.assertEqual(
            ffr.format_issue_title("Crash on empty tabs", "bug"),
            "[Bug] Crash on empty tabs",
        )
        self.assertEqual(
            ffr.format_issue_title("[Custom] Keep existing prefix", "enhancement"),
            "[Custom] Keep existing prefix",
        )

    def test_extract_search_keywords_filters_stopwords(self):
        self.assertEqual(
            ffr.extract_search_keywords("Add native support for a videoPlayer component in AGUI"),
            "videoplayer component",
        )

    def test_build_issue_body_formats_json_and_metadata(self):
        body = ffr.build_issue_body(
            area="component",
            summary="Need inline chart rendering.",
            use_case="Expense tracker summary tab.",
            workaround="Using text rows instead of bars.",
            proposed_json='{"type":"chart","seriesBind":"monthlyTotals"}',
            schema_version="0.4",
            platforms="iOS, macOS",
            skill="agui-payload-authoring",
            extra_notes="Swift Charts is built into iOS 17+.",
        )
        self.assertIn("**Area:** `component`", body)
        self.assertIn("## Summary\nNeed inline chart rendering.", body)
        self.assertIn("## Use Case\nExpense tracker summary tab.", body)
        self.assertIn("## Current Limitation / Workaround Attempted", body)
        self.assertIn('  "type": "chart",', body)
        self.assertIn("Swift Charts is built into iOS 17+.", body)

    def test_dry_run_emits_prefilled_url_and_no_post(self):
        buf = io.StringIO()
        with mock.patch.object(ffr, "resolve_github_token", return_value=(None, "none")), \
             mock.patch.object(ffr, "search_existing_issues", return_value=([], None)), \
             mock.patch.object(ffr, "github_api_request") as api_mock, \
             redirect_stdout(buf):
            code = ffr.main(
                [
                    "--title", "Native chart component",
                    "--area", "component",
                    "--summary", "Need bar and line charts.",
                    "--proposed-json", '{"type":"chart"}',
                    "--dry-run",
                    "--json",
                ]
            )
        self.assertEqual(code, 0)
        api_mock.assert_not_called()
        out = json.loads(buf.getvalue())
        self.assertEqual(out["status"], "dry_run")
        self.assertEqual(out["title"], "[Feature Request] Native chart component")
        self.assertEqual(out["labels"], ["enhancement"])
        self.assertIn("https://github.com/cescofry/AGUI/issues/new?", out["prefilledUrl"])

    def test_duplicate_detection_blocks_without_force(self):
        dup = [{"number": 7, "title": "[Feature Request] Native chart view", "state": "open", "url": "https://github.com/cescofry/AGUI/issues/7", "labels": ["enhancement"]}]
        buf = io.StringIO()
        with mock.patch.object(ffr, "resolve_github_token", return_value=("tok", "GITHUB_TOKEN")), \
             mock.patch.object(ffr, "search_existing_issues", return_value=(dup, None)), \
             mock.patch.object(ffr, "github_api_request") as api_mock, \
             redirect_stdout(buf):
            code = ffr.main(
                [
                    "--title", "Native chart component",
                    "--summary", "Need bar charts.",
                    "--json",
                ]
            )
        self.assertEqual(code, 2)
        api_mock.assert_not_called()
        out = json.loads(buf.getvalue())
        self.assertEqual(out["status"], "duplicate_found")
        self.assertEqual(out["duplicates"][0]["number"], 7)

    def test_authenticated_submission_creates_issue(self):
        buf = io.StringIO()
        with mock.patch.object(ffr, "resolve_github_token", return_value=("secret-tok", "GITHUB_TOKEN")), \
             mock.patch.object(ffr, "search_existing_issues", return_value=([], None)), \
             mock.patch.object(
                 ffr,
                 "github_api_request",
                 return_value=(201, {"number": 42, "html_url": "https://github.com/cescofry/AGUI/issues/42"}),
             ) as api_mock, \
             redirect_stdout(buf):
            code = ffr.main(
                [
                    "--title", "Native shareSheet action",
                    "--area", "action",
                    "--summary", "Need native share sheet action.",
                    "--skill", "agui-payload-authoring",
                    "--json",
                ]
            )
        self.assertEqual(code, 0)
        out = json.loads(buf.getvalue())
        self.assertEqual(out["status"], "created")
        self.assertEqual(out["issueNumber"], 42)
        self.assertEqual(out["issueUrl"], "https://github.com/cescofry/AGUI/issues/42")
        api_mock.assert_called_once()
        call_args = api_mock.call_args
        self.assertEqual(call_args.args[0], "/repos/cescofry/AGUI/issues")
        self.assertEqual(call_args.kwargs["method"], "POST")
        self.assertEqual(call_args.kwargs["payload"]["labels"], ["enhancement"])

    def test_unauthenticated_submission_falls_back_to_manual_url(self):
        buf = io.StringIO()
        with mock.patch.object(ffr, "resolve_github_token", return_value=(None, "none")), \
             mock.patch.object(ffr, "search_existing_issues", return_value=([], None)), \
             mock.patch.object(ffr, "github_api_request") as api_mock, \
             redirect_stdout(buf):
            code = ffr.main(
                [
                    "--title", "Multipart file upload callback",
                    "--area", "backend-protocol",
                    "--summary", "Need binary/photo uploads from camera/photo picker.",
                    "--skill", "agui-backend-authoring",
                    "--json",
                ]
            )
        self.assertEqual(code, 0)
        api_mock.assert_not_called()
        out = json.loads(buf.getvalue())
        self.assertEqual(out["status"], "manual_url_required")
        self.assertIn("https://github.com/cescofry/AGUI/issues/new?", out["prefilledUrl"])

    def test_comment_existing_issue_authenticated(self):
        buf = io.StringIO()
        with tempfile.TemporaryDirectory() as tmp:
            snippet = Path(tmp) / "proposed.json"
            snippet.write_text('{"type":"hapticFeedback","style":"light"}', encoding="utf-8")
            with mock.patch.object(ffr, "resolve_github_token", return_value=("tok", "gh-cli")), \
                 mock.patch.object(
                     ffr,
                     "github_api_request",
                     return_value=(201, {"html_url": "https://github.com/cescofry/AGUI/issues/9#issuecomment-123"}),
                 ) as api_mock, \
                 redirect_stdout(buf):
                code = ffr.main(
                    [
                        "--comment-issue", "9",
                        "--summary", "Also needed for workout timer confirmation.",
                        "--proposed-json-file", str(snippet),
                        "--json",
                    ]
                )
        self.assertEqual(code, 0)
        out = json.loads(buf.getvalue())
        self.assertEqual(out["status"], "commented")
        self.assertEqual(out["issueNumber"], 9)
        api_mock.assert_called_once()
        self.assertEqual(api_mock.call_args.args[0], "/repos/cescofry/AGUI/issues/9/comments")


if __name__ == "__main__":
    unittest.main()
