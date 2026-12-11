#!/usr/bin/env python3
"""Stdlib-only unit test suite for validate_payload.py."""

import json
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPTS_DIR = Path(__file__).resolve().parent
REPO_ROOT = SCRIPTS_DIR.parents[2]
sys.path.insert(0, str(SCRIPTS_DIR))

import validate_payload as vp  # noqa: E402


class ValidatePayloadTests(unittest.TestCase):
    def validate_dict(self, payload: dict) -> vp.ValidationReport:
        report = vp.ValidationReport("<in-memory>")
        vp.validate_document(payload, report)
        return report

    def test_all_repository_payloads_pass_strict(self) -> None:
        targets = [
            REPO_ROOT / "AGUI-Samples" / "Samples" / "showcase.json",
            REPO_ROOT / "AGUI-Samples" / "Samples" / "remote-demo.json",
            REPO_ROOT / "skills" / "agui-payload-authoring" / "examples" / "validated-form.json",
            REPO_ROOT / "skills" / "agui-payload-authoring" / "examples" / "blind-car-finder-app.json",
            REPO_ROOT / "skills" / "agui-payload-authoring" / "examples" / "blind-car-finder-report-received.json",
        ]
        for path in targets:
            with self.subTest(payload=path.name):
                self.assertTrue(path.exists(), f"Missing payload: {path}")
                report = vp.validate_file(path)
                self.assertEqual(report.errors, [], f"Errors in {path.name}: {report.errors}")
                self.assertEqual(report.warnings, [], f"Warnings in {path.name}: {report.warnings}")

    def test_rejects_wrong_schema_version_and_unknown_node_type(self) -> None:
        report = self.validate_dict({
            "schemaVersion": "0.1",
            "title": "Bad",
            "root": {"type": "hologram"},
        })
        self.assertTrue(any("schemaVersion" in e for e in report.errors))
        self.assertTrue(any("hologram" in e for e in report.errors))

    def test_rejects_unknown_node_property(self) -> None:
        report = self.validate_dict({
            "schemaVersion": "0.2",
            "title": "Bad Prop",
            "root": {"type": "text", "text": "Hi", "fontColor": "red"},
        })
        self.assertTrue(any("fontColor" in e for e in report.errors))

    def test_rejects_broken_style_artifact_and_screen_references(self) -> None:
        report = self.validate_dict({
            "schemaVersion": "0.2",
            "title": "Broken Refs",
            "root": {
                "type": "vstack",
                "style": "missingStyle",
                "children": [
                    {"type": "image", "artifactId": "missingArtifact"},
                    {
                        "type": "button",
                        "label": "Go",
                        "action": {
                            "type": "navigate",
                            "destination": {"type": "screen", "screenId": "nonexistent"},
                        },
                    },
                ],
            },
        })
        self.assertTrue(any("missingStyle" in e for e in report.errors))
        self.assertTrue(any("missingArtifact" in e for e in report.errors))
        self.assertTrue(any("nonexistent" in e for e in report.errors))

    def test_rejects_forbidden_js_apis_and_warns_missing_return(self) -> None:
        report = self.validate_dict({
            "schemaVersion": "0.2",
            "title": "Bad JS",
            "state": {"x": 0},
            "bindings": [
                {"inputs": ["x"], "script": "setTimeout(function(){}, 100); fetch('https://example.com');"},
            ],
            "root": {"type": "text", "text": "{{x}}"},
        })
        self.assertTrue(any("setTimeout" in e for e in report.errors))
        self.assertTrue(any("fetch()" in e for e in report.errors))
        self.assertTrue(any("no 'return'" in w for w in report.warnings))

    def test_warns_placeholder_on_segmented_picker_and_validates_hex_colors(self) -> None:
        report = self.validate_dict({
            "schemaVersion": "0.2",
            "title": "Picker & Colors",
            "state": {"mode": "a"},
            "styles": {
                "ok3": {"foregroundColor": "#F80"},
                "ok6": {"foregroundColor": "#FF8800"},
                "ok8": {"foregroundColor": "#FF8800AA"},
                "bad": {"foregroundColor": "#1234"},
            },
            "root": {
                "type": "picker",
                "label": "Mode",
                "pickerStyle": "segmented",
                "placeholder": "Pick one",
                "options": ["a", "b"],
                "bind": "mode",
                "style": "ok3",
            },
        })
        self.assertEqual(report.errors, [])
        self.assertTrue(any("segmented" in w for w in report.warnings))
        self.assertTrue(any("#1234" in w for w in report.warnings))
        self.assertFalse(any("#F80" in w for w in report.warnings))

    def test_cli_exit_codes_and_strict_mode(self) -> None:
        with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False) as tmp:
            json.dump({
                "schemaVersion": "0.2",
                "title": "Warn Only",
                "state": {"x": "a"},
                "root": {
                    "type": "picker",
                    "pickerStyle": "segmented",
                    "placeholder": "Oops",
                    "options": ["a"],
                    "bind": "x",
                },
            }, tmp)
            tmp_path = tmp.name

        try:
            self.assertEqual(vp.main([tmp_path]), 0)
            self.assertEqual(vp.main(["--strict", tmp_path]), 1)
        finally:
            Path(tmp_path).unlink(missing_ok=True)


if __name__ == "__main__":
    unittest.main()
