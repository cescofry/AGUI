#!/usr/bin/env python3
"""Stdlib-only unit test suite for validate_payload.py (v0.2 and v0.3)."""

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
            REPO_ROOT / "AGUI-Samples" / "Samples" / "v03-feature-lab.json",
            REPO_ROOT / "AGUI-Samples" / "Samples" / "v04-feature-lab.json",
            REPO_ROOT / "skills" / "agui-backend-authoring" / "examples" / "taxi-v04-cloud-run" / "taxi-v04-app.json",
            REPO_ROOT / "skills" / "agui-payload-authoring" / "examples" / "validated-form.json",
            REPO_ROOT / "skills" / "agui-payload-authoring" / "examples" / "blind-car-finder-app.json",
            REPO_ROOT / "skills" / "agui-payload-authoring" / "examples" / "blind-car-finder-report-received.json",
            REPO_ROOT / "skills" / "agui-payload-authoring" / "examples" / "blind-taxi-app.json",
        ]
        for path in targets:
            with self.subTest(payload=path.name):
                self.assertTrue(path.exists(), f"Missing payload: {path}")
                report = vp.validate_file(path)
                self.assertEqual(report.errors, [], f"Errors in {path.name}: {report.errors}")
                self.assertEqual(report.warnings, [], f"Warnings in {path.name}: {report.warnings}")

    def test_valid_v03_full_feature_document_passes_strict(self) -> None:
        report = self.validate_dict({
            "schemaVersion": "0.3",
            "id": "v03-smoke-test",
            "title": "v0.3 Smoke Test",
            "navigationBarDisplayMode": "hidden",
            "appState": {"step": "search", "savedPrimary": None},
            "persistedAppStateKeys": ["savedPrimary"],
            "permissions": [
                {"type": "locationWhenInUse", "purpose": "Show user position on the live map."}
            ],
            "mockServerState": {"counter": 0},
            "mockServices": [
                {
                    "id": "search",
                    "method": "GET",
                    "host": "api.example.local",
                    "pathPattern": "/places/search",
                    "delayMs": 100,
                    "script": "serverState.counter += 1; return { items: [{ id: '1', name: 'Central Park', color: '#2563EB' }] };",
                }
            ],
            "styles": {
                "badge": {
                    "font": "caption2",
                    "fontWeight": "semibold",
                    "foregroundColor": "{{$item.color}}",
                    "backgroundColor": "secondarySystemBackground",
                    "clipShape": "capsule",
                    "shadow": {"color": "#00000022", "radius": 6, "x": 0, "y": 2},
                },
                "selected": {"borderColor": "#111827", "borderWidth": 2},
                "fullBleed": {"ignoresSafeArea": ["top", "bottom"]},
            },
            "lifecycle": {
                "willActivate": [
                    {
                        "type": "requestPermission",
                        "permission": "locationWhenInUse",
                        "statusKey": "permStatus",
                        "onGranted": {"type": "startLocationUpdates"},
                    }
                ],
                "willDeactivate": {"type": "stopLocationUpdates"},
            },
            "state": {
                "query": "",
                "placesCache": [],
                "markers": [],
                "polylines": [],
                "detent": "medium",
                "progress": 0.4,
            },
            "screens": {
                "stepPanel": {
                    "title": "Step Panel",
                    "overlayOptions": {
                        "backdropDimming": 0.4,
                        "dismissOnBackdropTap": True,
                        "transition": "opacity",
                        "animation": {"type": "spring", "duration": 0.35, "bounce": 0.1},
                    },
                    "state": {"q": "", "cache": []},
                    "root": {
                        "type": "vstack",
                        "children": [
                            {
                                "type": "textField",
                                "placeholder": "Search",
                                "bind": "q",
                                "autoFocus": True,
                                "clearButton": True,
                                "matchedGeometryId": "searchHero",
                                "onSubmit": {
                                    "type": "httpRequest",
                                    "id": "manual-search",
                                    "url": "https://api.example.local/places/search",
                                    "method": "GET",
                                    "data": {"fromState": {"q": "q"}},
                                    "responseKey": "lastResponse",
                                },
                            },
                            {
                                "type": "list",
                                "itemIdKey": "id",
                                "listStyle": "plain",
                                "rowSeparator": "hidden",
                                "rowInsets": {"top": 4, "leading": 0, "bottom": 4, "trailing": 0},
                                "rowBackground": "clear",
                                "dataSource": {
                                    "cacheKey": "cache",
                                    "idKey": "id",
                                    "queryBind": "q",
                                    "filterFields": ["name"],
                                    "showAllWhenEmpty": True,
                                    "remote": {
                                        "url": "https://api.example.local/places/search",
                                        "queryParam": "q",
                                        "debounceMs": 200,
                                        "minQueryLength": 1,
                                        "resultsPath": "items",
                                        "mergeStrategy": "upsert",
                                    },
                                },
                                "onItemTap": {
                                    "type": "animate",
                                    "animation": "snappy",
                                    "action": {"type": "setAppState", "key": "savedPrimary", "value": "ok"},
                                },
                                "leadingSwipeActions": [
                                    {
                                        "label": "Save",
                                        "systemImage": "house.fill",
                                        "tint": "#2563EB",
                                        "allowsFullSwipe": True,
                                        "action": {"type": "setAppState", "key": "savedPrimary", "value": "home"},
                                    }
                                ],
                                "trailingSwipeActions": [
                                    {
                                        "label": "Clear",
                                        "role": "destructive",
                                        "action": {"type": "removeAppState", "key": "savedPrimary"},
                                    }
                                ],
                                "itemTemplate": {
                                    "type": "hstack",
                                    "style": "badge",
                                    "styleWhen": [{"condition": "$item.isSelected", "style": "selected"}],
                                    "longPressTooltip": {
                                        "title": "Options for {{$item.name}}",
                                        "actions": [
                                            {
                                                "label": "Save Primary",
                                                "systemImage": "star.fill",
                                                "action": {"type": "dismiss"},
                                            }
                                        ],
                                    },
                                    "children": [
                                        {"type": "text", "text": "{{$index}}: {{$item.name}}"},
                                    ],
                                },
                            },
                        ],
                    },
                }
            },
            "root": {
                "type": "drawer",
                "detents": ["small", "medium", 0.85],
                "detentBind": "detent",
                "dragIndicator": True,
                "interactiveBackground": True,
                "background": {
                    "type": "map",
                    "style": "fullBleed",
                    "markersBind": "markers",
                    "polylinesBind": "polylines",
                    "cameraMode": "fitMarkers",
                    "showsUserLocation": True,
                    "showsUserLocationButton": True,
                    "showsCompass": True,
                },
                "footer": {
                    "type": "progressView",
                    "label": "Progress ({{$location.status}})",
                    "valueBind": "progress",
                    "total": 1.0,
                    "progressStyle": "linear",
                    "tint": "#2563EB",
                },
                "children": [
                    {
                        "type": "screenSlot",
                        "screenId": "stepPanel",
                        "data": {"fromState": ["query"]},
                    }
                ],
            },
        })
        self.assertEqual(report.errors, [])
        self.assertEqual(report.warnings, [])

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
            "schemaVersion": "0.3",
            "title": "Broken Refs",
            "root": {
                "type": "vstack",
                "style": "missingStyle",
                "styleWhen": [{"condition": "flag", "style": "missingCondStyle"}],
                "children": [
                    {"type": "image", "artifactId": "missingArtifact"},
                    {"type": "screenSlot", "screenId": "missingSlotScreen"},
                    {
                        "type": "button",
                        "label": "Go",
                        "action": {
                            "type": "navigate",
                            "presentation": "overlay",
                            "destination": {"type": "screen", "screenId": "nonexistent"},
                        },
                    },
                ],
            },
        })
        self.assertTrue(any("missingStyle" in e for e in report.errors))
        self.assertTrue(any("missingCondStyle" in e for e in report.errors))
        self.assertTrue(any("missingArtifact" in e for e in report.errors))
        self.assertTrue(any("missingSlotScreen" in e for e in report.errors))
        self.assertTrue(any("nonexistent" in e for e in report.errors))

    def test_rejects_undeclared_location_permission_usage(self) -> None:
        report = self.validate_dict({
            "schemaVersion": "0.3",
            "id": "no-perms",
            "title": "Missing Perms",
            "lifecycle": {
                "willActivate": [
                    {"type": "requestPermission", "permission": "locationWhenInUse"},
                    {"type": "startLocationUpdates"},
                ]
            },
            "root": {
                "type": "map",
                "showsUserLocation": True,
                "cameraMode": "followUser",
            },
        })
        self.assertGreaterEqual(len(report.errors), 3)
        self.assertTrue(any("requestPermission" in e or "not declared" in e for e in report.errors))
        self.assertTrue(any("startLocationUpdates" in e for e in report.errors))
        self.assertTrue(any("showsUserLocation" in e for e in report.errors))

    def test_rejects_invalid_drawer_list_and_mock_service_configs(self) -> None:
        report = self.validate_dict({
            "schemaVersion": "0.3",
            "id": "bad-v03",
            "title": "Bad v0.3",
            "overlayOptions": {"backdropDimming": 1.5, "transition": "warp"},
            "mockServices": [
                {"pathPattern": "/test", "delayMs": -5, "script": "setTimeout(() => {}, 10); fetch('/x');"}
            ],
            "root": {
                "type": "drawer",
                "detents": ["giant", 0.05],
                "children": [
                    {
                        "type": "list",
                        "dataSource": {"cacheKey": "c", "remote": {"url": "https://a.local", "mergeStrategy": "append"}},
                    }
                ],
            },
        })
        self.assertTrue(any("backdropDimming" in e for e in report.errors))
        self.assertTrue(any("warp" in e for e in report.errors))
        self.assertTrue(any("delayMs" in e for e in report.errors))
        self.assertTrue(any("setTimeout" in e for e in report.errors))
        self.assertTrue(any("fetch()" in e for e in report.errors))
        self.assertTrue(any("giant" in e for e in report.errors))
        self.assertTrue(any("0.05" in e for e in report.errors))
        self.assertTrue(any("itemTemplate" in e for e in report.errors))
        self.assertTrue(any("mergeStrategy" in e for e in report.errors))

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

    def test_schema_and_validator_enums_stay_in_sync(self) -> None:
        schema_path = REPO_ROOT / "skills" / "agui-payload-authoring" / "schema" / "agui.schema.json"
        schema = json.loads(schema_path.read_text(encoding="utf-8"))
        defs = schema["$defs"]

        self.assertEqual(set(schema["properties"]["schemaVersion"]["enum"]), vp.SUPPORTED_SCHEMA_VERSIONS)
        self.assertEqual(set(defs["AGUIAlignment"]["enum"]), vp.ALIGNMENTS)
        self.assertEqual(set(defs["AGUIStyle"]["properties"]["font"]["enum"]), vp.FONTS)
        self.assertEqual(set(defs["AGUIStyle"]["properties"]["fontWeight"]["enum"]), vp.FONT_WEIGHTS)
        self.assertEqual(set(defs["AGUIStyle"]["properties"]["buttonStyle"]["enum"]), vp.BUTTON_STYLES)
        self.assertEqual(set(defs["AGUIStyle"]["properties"]["clipShape"]["enum"]), vp.CLIP_SHAPES)
        self.assertEqual(set(defs["AGUISafeAreaEdge"]["enum"]), vp.SAFE_AREA_EDGES)
        self.assertEqual(set(defs["AGUIStyle"]["properties"].keys()), vp.STYLE_KEYS)
        self.assertEqual(set(defs["AGUINavigationBarDisplayMode"]["enum"]), vp.NAV_BAR_DISPLAY_MODES)
        self.assertEqual(set(defs["AGUIAnimationCurve"]["enum"]), vp.ANIMATION_CURVES)
        self.assertEqual(set(defs["AGUITransitionKind"]["enum"]), vp.TRANSITION_KINDS)
        self.assertEqual(set(defs["AGUIDrawerDetent"]["oneOf"][0]["enum"]), vp.DRAWER_DETENT_NAMES)
        self.assertEqual(set(defs["AGUINode"]["properties"]["type"]["enum"]), vp.NODE_TYPES)
        self.assertEqual(set(defs["AGUINode"]["properties"]["listStyle"]["enum"]), vp.LIST_STYLES)
        self.assertEqual(set(defs["AGUINode"]["properties"]["rowSeparator"]["enum"]), vp.ROW_SEPARATORS)
        self.assertEqual(set(defs["AGUIRemoteDataSourceConfig"]["properties"]["mergeStrategy"]["enum"]), vp.MERGE_STRATEGIES)
        self.assertEqual(set(defs["AGUINode"]["properties"]["progressStyle"]["enum"]), vp.PROGRESS_STYLES)
        self.assertEqual(set(defs["AGUIMapMarker"]["properties"]["style"]["enum"]), vp.MAP_MARKER_STYLES)
        self.assertEqual(set(defs["AGUINode"]["properties"]["cameraMode"]["enum"]), vp.MAP_CAMERA_MODES)
        self.assertEqual(set(defs["AGUIPermissionType"]["enum"]), vp.PERMISSION_TYPES)
        self.assertEqual(set(defs["AGUIBlockKind"]["enum"]), vp.BLOCK_KINDS)
        self.assertEqual(set(defs["AGUIBlockPriority"]["enum"]), vp.BLOCK_PRIORITIES)
        self.assertEqual(set(defs["AGUISkeletonShape"]["enum"]), vp.SKELETON_SHAPES)
        self.assertEqual(set(defs["AGUIToastStyle"]["enum"]), vp.TOAST_STYLES)
        schema_action_types = set()
        for variant in defs["AGUIAction"]["oneOf"]:
            t_prop = variant["properties"]["type"]
            if "const" in t_prop:
                schema_action_types.add(t_prop["const"])
            elif "enum" in t_prop:
                schema_action_types.update(t_prop["enum"])
        self.assertEqual(schema_action_types, vp.ACTION_TYPES)

    def test_valid_v04_full_feature_document_passes_strict(self) -> None:
        doc = {
            "schemaVersion": "0.4",
            "id": "v04-unit-test",
            "title": "v0.4 Full Feature Test",
            "networkDomains": ["api.example.com"],
            "imports": [
                {"id": "theme", "kind": "styles", "url": "https://api.example.com/blocks/theme.json", "version": "1"}
            ],
            "prefetch": [
                {"id": "receipt", "kind": "screen", "url": "https://api.example.com/blocks/receipt.json", "priority": "low"}
            ],
            "state": {"activeTab": "home", "status": "Ready", "loading": False},
            "blocks": {
                "metricCard": {
                    "type": "vstack",
                    "style": "card",
                    "children": [
                        {"type": "text", "text": "{{$props.title}}"},
                        {"type": "text", "text": "{{$props.value}}"},
                    ],
                }
            },
            "actions": {
                "notify": [
                    {"type": "toast", "message": "Done: {{$params.label}}", "style": "success", "duration": 2.5}
                ]
            },
            "refresh": {
                "interval": 4,
                "endpoint": "https://api.example.com/status",
                "stopWhen": "status == 'Arrived'",
                "onlyWhileActive": True,
            },
            "lifecycle": {
                "onMount": {"type": "setAuthToken", "tokenKey": "session", "token": "tok_123"}
            },
            "screens": {
                "home": {
                    "root": {
                        "type": "scroll",
                        "onRefresh": {
                            "type": "callback",
                            "event": "manual_refresh",
                            "endpoint": "https://api.example.com/callback",
                            "includeAppState": ["token"],
                            "loadingKey": "loading",
                        },
                        "children": [
                            {"type": "blockRef", "ref": "metricCard", "props": {"title": "Status", "value": "{{status}}"}},
                            {"type": "skeleton", "shape": "roundedRectangle", "height": 48, "cornerRadius": 12},
                            {
                                "type": "button",
                                "label": "Notify",
                                "actions": [
                                    {"type": "invokeAction", "name": "notify", "data": {"static": {"label": "Saved"}}},
                                    {"type": "stopRefresh"},
                                ],
                            },
                            {
                                "type": "button",
                                "label": "Open Remote",
                                "action": {
                                    "type": "navigate",
                                    "destination": {
                                        "type": "remotePayload",
                                        "url": "https://api.example.com/detail",
                                        "shell": {"type": "skeleton", "shape": "text", "lines": 3},
                                    },
                                },
                            },
                            {
                                "type": "button",
                                "label": "Confirm Sign Out",
                                "action": {
                                    "type": "confirm",
                                    "title": "Sign out?",
                                    "confirmRole": "destructive",
                                    "onConfirm": {"type": "clearAuthToken", "tokenKey": "session"},
                                },
                            },
                        ],
                    }
                }
            },
            "root": {
                "type": "tabs",
                "selectionBind": "activeTab",
                "tabs": [
                    {"id": "home", "title": "Home", "systemImage": "house", "screenId": "home"},
                    {"id": "receipt", "title": "Receipt", "systemImage": "doc.text", "screenId": "receipt"},
                    {
                        "id": "feed",
                        "title": "Feed",
                        "url": "https://api.example.com/feed",
                        "shell": {"type": "skeleton", "shape": "rect", "height": 120},
                    },
                ],
            },
        }
        report = self.validate_dict(doc)
        self.assertEqual(report.errors, [])
        self.assertEqual(report.warnings, [])

    def test_v04_rejects_broken_blocks_macros_refresh_and_warns_missing_shell(self) -> None:
        doc = {
            "schemaVersion": "0.4",
            "title": "Bad v0.4",
            "refresh": {"interval": 0},
            "root": {
                "type": "vstack",
                "children": [
                    {"type": "blockRef", "ref": "missingCard"},
                    {"type": "skeleton", "shape": "triangle", "lines": 0},
                    {
                        "type": "button",
                        "label": "Go",
                        "actions": [
                            {"type": "invokeAction", "name": "missingMacro"},
                            {"type": "toast", "message": "hi", "style": "loud"},
                            {
                                "type": "navigate",
                                "destination": {"type": "remotePayload", "url": "https://api.example.com/slow"},
                            },
                        ],
                    },
                ],
            },
        }
        report = self.validate_dict(doc)
        self.assertTrue(any("refresh" in e and "interval" in e for e in report.errors))
        self.assertTrue(any("missingCard" in e for e in report.errors))
        self.assertTrue(any("triangle" in e for e in report.errors))
        self.assertTrue(any("missingMacro" in e for e in report.errors))
        self.assertTrue(any("loud" in e for e in report.errors))
        self.assertTrue(any("shell" in w for w in report.warnings))

    def test_standalone_block_response_and_screen_cli_modes(self) -> None:
        samples = [
            (
                ["--strict", "--block", "styles"],
                {"kind": "styles", "id": "theme", "version": "1", "styles": {"card": {"cornerRadius": 12, "padding": 16}}},
                0,
            ),
            (
                ["--strict", "--block", "auto"],
                {"kind": "node", "id": "badge", "node": {"type": "text", "text": "{{$props.label}}", "style": "pill"}},
                0,
            ),
            (
                ["--strict", "--block", "styles"],
                {"kind": "node", "node": {"type": "text", "text": "wrong kind"}},
                1,
            ),
            (
                ["--strict", "--response"],
                {
                    "aguiResponse": "0.4",
                    "state": {"etaMinutes": 2},
                    "actions": [{"type": "toast", "message": "Driver arrived", "style": "success"}],
                    "refresh": None,
                    "prefetch": [{"id": "rating", "kind": "screen", "url": "https://api.example.com/blocks/rating.json"}],
                },
                0,
            ),
            (
                ["--strict", "--response"],
                {"aguiResponse": "0.4", "refresh": {"interval": -1}},
                1,
            ),
            (
                ["--strict", "--screen"],
                {
                    "title": "Fragment",
                    "state": {"eta": "3 min"},
                    "root": {"type": "text", "text": "ETA {{eta}}", "style": "headline"},
                },
                0,
            ),
        ]
        for flags, payload, expected_exit in samples:
            with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False) as tmp:
                json.dump(payload, tmp)
                tmp_path = tmp.name
            try:
                self.assertEqual(vp.main(flags + [tmp_path]), expected_exit, f"Failed for {flags} with {payload}")
            finally:
                Path(tmp_path).unlink(missing_ok=True)

    def test_open_url_action_valid_and_security_checks(self) -> None:
        valid_doc = {
            "schemaVersion": "0.4",
            "id": "hermes-brain-open-url",
            "title": "Hermes Brain",
            "state": {"threadId": "7bf55578", "deepLink": "t3-thread://v2/7bf55578", "opened": False},
            "root": {
                "type": "vstack",
                "children": [
                    {
                        "type": "button",
                        "label": "Open T3 Thread",
                        "action": {
                            "type": "openUrl",
                            "url": "t3-thread://v2/{{threadId}}",
                            "fallbackUrl": "https://t3.example.com/threads/{{threadId}}",
                            "onSuccess": {"type": "setState", "key": "opened", "value": True},
                            "onFailure": {"type": "toast", "message": "Install T3", "style": "warning"},
                        },
                    },
                    {
                        "type": "button",
                        "label": "Open From State",
                        "action": {
                            "type": "openURL",
                            "fromStateKey": "deepLink",
                        },
                    },
                    {
                        "type": "button",
                        "label": "Open From App State",
                        "action": {
                            "type": "openUrl",
                            "fromStateKey": "$app.latestUrl",
                        },
                    },
                ],
            },
        }
        report = self.validate_dict(valid_doc)
        self.assertEqual(report.errors, [])
        self.assertEqual(report.warnings, [])

        # Standalone AGUIServerResponse containing `openUrl` passes strict mode.
        with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False) as tmp:
            json.dump(
                {
                    "aguiResponse": "0.4",
                    "state": {"threadId": "7bf55578"},
                    "actions": [
                        {
                            "type": "openUrl",
                            "url": "t3-thread://v2/7bf55578",
                            "fallbackUrl": "https://t3.example.com/threads/7bf55578",
                        }
                    ],
                },
                tmp,
            )
            resp_path = tmp.name
        try:
            self.assertEqual(vp.main(["--strict", "--response", resp_path]), 0)
        finally:
            Path(resp_path).unlink(missing_ok=True)

        # Rejects missing url/fromStateKey, dangerous schemes, scheme-less URLs, and unknown keys.
        bad_doc = {
            "schemaVersion": "0.4",
            "title": "Bad openUrl",
            "root": {
                "type": "vstack",
                "children": [
                    {"type": "button", "label": "Empty", "action": {"type": "openUrl"}},
                    {"type": "button", "label": "JS", "action": {"type": "openUrl", "url": "javascript:alert(1)"}},
                    {"type": "button", "label": "File", "action": {"type": "openUrl", "url": "file:///etc/passwd"}},
                    {
                        "type": "button",
                        "label": "Bad Fallback",
                        "action": {
                            "type": "openUrl",
                            "url": "t3-thread://v2/123",
                            "fallbackUrl": "data:text/html,<h1>x</h1>",
                        },
                    },
                    {
                        "type": "button",
                        "label": "No Scheme",
                        "action": {"type": "openUrl", "url": "example.com/foo", "unknownKey": 1},
                    },
                    {
                        "type": "button",
                        "label": "Undeclared State",
                        "action": {"type": "openUrl", "fromStateKey": "missingUrlKey"},
                    },
                ],
            },
        }
        bad_report = self.validate_dict(bad_doc)
        self.assertTrue(any("requires 'url' or 'fromStateKey'" in e for e in bad_report.errors))
        self.assertTrue(any("javascript:" in e for e in bad_report.errors))
        self.assertTrue(any("file:" in e for e in bad_report.errors))
        self.assertTrue(any("data:" in e for e in bad_report.errors))
        self.assertTrue(any("explicit URL scheme" in e for e in bad_report.errors))
        self.assertTrue(any("unknownKey" in e for e in bad_report.errors))
        self.assertTrue(any("missingUrlKey" in w for w in bad_report.warnings))


if __name__ == "__main__":
    unittest.main()
