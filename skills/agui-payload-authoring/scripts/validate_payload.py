#!/usr/bin/env python3
# TODO: Tighten per-node-type JSON Schema if/then constraints in agui.schema.json and add skills/agui-swift-integration/ (see ARCHITECTURE.md §4).
"""
Zero-dependency validator for AGUI (Agent Driven UI) v0.4 JSON payloads, external
blocks, screen fragments, and AGUIServerResponse directives (backward-compatible
with v0.2 and v0.3).

Usage:
  python3 validate_payload.py [--strict] <payload.json> [<payload2.json> ...]
  python3 validate_payload.py --block <auto|styles|artifacts|actions|node|screen> [--strict] <block.json>
  python3 validate_payload.py --response [--strict] <response.json>
  python3 validate_payload.py --screen [--strict] <screen-fragment.json>
"""

import argparse
import json
import re
import sys
from pathlib import Path
from typing import Any, Dict, List, Optional, Set, Tuple

TEMPLATE_RE = re.compile(r"\{\{\s*([^}]+?)\s*\}\}")

SUPPORTED_SCHEMA_VERSIONS = {"0.2", "0.3", "0.4"}

ALIGNMENTS = {
    "leading", "center", "trailing", "top", "bottom",
    "topLeading", "topTrailing", "bottomLeading", "bottomTrailing",
}
FONTS = {
    "largeTitle", "title", "title2", "title3",
    "headline", "subheadline", "body", "callout", "caption", "caption2", "footnote",
}
FONT_WEIGHTS = {
    "ultraLight", "thin", "light", "regular",
    "medium", "semibold", "bold", "heavy", "black",
}
BUTTON_STYLES = {"automatic", "bordered", "borderedProminent", "plain"}
CLIP_SHAPES = {"circle", "capsule", "roundedRectangle"}
SAFE_AREA_EDGES = {"all", "top", "bottom", "leading", "trailing", "horizontal", "vertical"}
NAV_BAR_DISPLAY_MODES = {"automatic", "inline", "large", "hidden"}
ANIMATION_CURVES = {"spring", "snappy", "smooth", "easeInOut", "easeOut", "easeIn", "linear"}
TRANSITION_KINDS = {
    "opacity", "scale", "slide", "moveBottom", "moveTop", "moveLeading", "moveTrailing", "identity",
}
DRAWER_DETENT_NAMES = {"small", "collapsed", "peek", "medium", "half", "large", "expanded", "full"}
LIST_STYLES = {"automatic", "plain", "inset", "insetGrouped", "grouped", "sidebar"}
ROW_SEPARATORS = {"automatic", "visible", "hidden"}
MERGE_STRATEGIES = {"upsert", "replace"}
PROGRESS_STYLES = {"automatic", "linear", "circular"}
MAP_MARKER_STYLES = {"marker", "pin", "pill", "icon"}
MAP_CAMERA_MODES = {"manual", "region", "fitMarkers", "followUser"}
PERMISSION_TYPES = {"locationWhenInUse", "location"}
BLOCK_KINDS = {"styles", "artifacts", "actions", "node", "screen"}
BLOCK_PRIORITIES = {"high", "normal", "low"}
SKELETON_SHAPES = {"rect", "rectangle", "roundedRectangle", "capsule", "circle", "text", "lines"}
TOAST_STYLES = {"info", "success", "warning", "error"}

STYLE_KEYS = {
    "font", "fontSize", "fontWeight", "foregroundColor", "backgroundColor",
    "padding", "cornerRadius", "clipShape", "borderColor", "borderWidth", "shadow",
    "width", "height", "maxWidth", "maxHeight", "frameAlignment",
    "opacity", "buttonStyle", "ignoresSafeArea",
}
NAMED_COLORS = {
    "primary", "secondary", "tertiary", "accent",
    "systemBackground", "secondarySystemBackground", "tertiarySystemBackground",
    "red", "orange", "yellow", "green", "mint", "teal", "cyan",
    "blue", "indigo", "purple", "pink", "brown", "gray", "grey", "white", "black", "clear",
}
HEX_COLOR_RE = re.compile(r"^#(?:[0-9a-fA-F]{3}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$")

NODE_TYPES = {
    "vstack", "hstack", "zstack", "scroll", "spacer",
    "list", "table", "drawer", "bottomSheet", "screenSlot", "embeddedScreen", "remoteSlot",
    "tabs", "tabView",
    "text", "image", "button", "divider", "progressView", "progress",
    "blockRef", "componentRef", "skeleton", "shimmer",
    "toggle", "textField", "textArea", "textarea",
    "picker", "datePicker", "slider", "link", "map",
    "webView", "webview",
}
SHARED_NODE_KEYS = {
    "id", "type", "style", "styles", "inlineStyle", "styleWhen",
    "visibleWhen", "disabledWhen", "onTap", "onRefresh", "contextMenu", "longPressTooltip",
    "matchedGeometryId", "transitionId", "transition", "animation",
}
LIST_KEYS = SHARED_NODE_KEYS | {
    "itemsBind", "dataSource", "itemIdKey", "itemTemplate", "emptyState",
    "listStyle", "rowSeparator", "rowInsets", "rowBackground",
    "onItemTap", "leadingSwipeActions", "trailingSwipeActions",
}
DRAWER_KEYS = SHARED_NODE_KEYS | {
    "detents", "detentBind", "isPresentedBind", "dismissible",
    "dragIndicator", "interactiveBackground", "cornerRadius", "backgroundColor",
    "background", "footer", "children",
}
REMOTE_SLOT_KEYS = SHARED_NODE_KEYS | {"url", "method", "headers", "data", "shell", "cacheBlockId"}
SCREEN_SLOT_KEYS = REMOTE_SLOT_KEYS | {"screenId", "screenIdBind"}
TABS_KEYS = SHARED_NODE_KEYS | {"selectionBind", "tabs"}
BLOCK_REF_KEYS = SHARED_NODE_KEYS | {"ref", "props", "fallback"}
SKELETON_KEYS = SHARED_NODE_KEYS | {"shape", "lines", "lineSpacing", "width", "height", "cornerRadius"}
PROGRESS_KEYS = SHARED_NODE_KEYS | {"label", "value", "valueBind", "total", "progressStyle", "tint"}

NODE_ALLOWED_KEYS = {
    "vstack": SHARED_NODE_KEYS | {"spacing", "alignment", "children"},
    "hstack": SHARED_NODE_KEYS | {"spacing", "alignment", "children"},
    "zstack": SHARED_NODE_KEYS | {"alignment", "children"},
    "scroll": SHARED_NODE_KEYS | {"axis", "showsIndicators", "children"},
    "spacer": SHARED_NODE_KEYS | {"minLength"},
    "list": LIST_KEYS,
    "table": LIST_KEYS,
    "drawer": DRAWER_KEYS,
    "bottomSheet": DRAWER_KEYS,
    "screenSlot": SCREEN_SLOT_KEYS,
    "embeddedScreen": SCREEN_SLOT_KEYS,
    "remoteSlot": REMOTE_SLOT_KEYS,
    "tabs": TABS_KEYS,
    "tabView": TABS_KEYS,
    "text": SHARED_NODE_KEYS | {"text", "lineLimit", "multilineAlignment"},
    "image": SHARED_NODE_KEYS | {"artifactId", "systemName", "url", "contentMode", "renderingMode"},
    "button": SHARED_NODE_KEYS | {"label", "systemImage", "action", "actions", "role"},
    "divider": SHARED_NODE_KEYS,
    "progressView": PROGRESS_KEYS,
    "progress": PROGRESS_KEYS,
    "blockRef": BLOCK_REF_KEYS,
    "componentRef": BLOCK_REF_KEYS,
    "skeleton": SKELETON_KEYS,
    "shimmer": SKELETON_KEYS,
    "toggle": SHARED_NODE_KEYS | {"label", "bind", "systemImage", "toggleStyle"},
    "textField": SHARED_NODE_KEYS | {
        "placeholder", "label", "bind", "secure", "keyboardType",
        "autocapitalization", "autocorrectionDisabled", "textFieldStyle", "submitLabel",
        "autoFocus", "clearButton", "onSubmit",
    },
    "textArea": SHARED_NODE_KEYS | {"placeholder", "bind", "minHeight", "autocorrectionDisabled"},
    "textarea": SHARED_NODE_KEYS | {"placeholder", "bind", "minHeight", "autocorrectionDisabled"},
    "picker": SHARED_NODE_KEYS | {"label", "options", "optionsBind", "placeholder", "bind", "pickerStyle"},
    "datePicker": SHARED_NODE_KEYS | {
        "label", "bind", "displayedComponents", "datePickerStyle", "minDate", "maxDate",
    },
    "slider": SHARED_NODE_KEYS | {"bind", "min", "max", "step", "label"},
    "link": SHARED_NODE_KEYS | {"label", "url", "artifactId", "systemImage"},
    "map": SHARED_NODE_KEYS | {
        "latitude", "longitude", "latitudeDelta", "longitudeDelta",
        "markers", "markersBind", "polylines", "polylinesBind",
        "mapStyle", "interactionModes", "cameraMode", "regionBind",
        "showsUserLocation", "showsUserLocationButton", "showsCompass", "bottomInset",
    },
    "webView": SHARED_NODE_KEYS | {"url", "artifactId", "allowsBackForwardNavigationGestures"},
    "webview": SHARED_NODE_KEYS | {"url", "artifactId", "allowsBackForwardNavigationGestures"},
}

ACTION_TYPES = {
    "setState", "setAppState", "removeAppState",
    "increment", "toggle", "resetState", "sequence", "animate",
    "navigate", "pop", "dismiss", "popToRoot",
    "startTimer", "cancelTimer",
    "httpRequest", "fetch", "cancelRequest",
    "callback", "stopRefresh", "toast", "alert", "confirm", "confirmationDialog",
    "setAuthToken", "clearAuthToken",
    "openUrl", "openURL",
    "invokeAction", "callAction", "prefetch",
    "requestPermission", "startLocationUpdates", "stopLocationUpdates", "fetchCurrentLocation",
    "javascript", "js", "custom",
}
HTTP_METHODS = {"GET", "POST", "PUT", "PATCH", "DELETE"}
PARAM_ENCODINGS = {"automatic", "query", "jsonBody"}
BUILTIN_NAMESPACES = {"$input", "$app", "$location", "$props", "$params"}
BLOCKED_URL_SCHEMES = {"javascript", "vbscript", "data", "file", "blob", "about", "applewebdata"}
URL_SCHEME_RE = re.compile(r"^([A-Za-z][A-Za-z0-9+.-]*):")


class ValidationReport:
    def __init__(self, path: str) -> None:
        self.path = path
        self.errors: List[str] = []
        self.warnings: List[str] = []

    def error(self, loc: str, msg: str) -> None:
        self.errors.append(f"ERROR [{loc}]: {msg}")

    def warn(self, loc: str, msg: str) -> None:
        self.warnings.append(f"WARN  [{loc}]: {msg}")


def is_number(val: Any) -> bool:
    return isinstance(val, (int, float)) and not isinstance(val, bool)


def is_int(val: Any) -> bool:
    return isinstance(val, int) and not isinstance(val, bool)


def normalize_permission(raw: str) -> str:
    if raw == "location":
        return "locationWhenInUse"
    return raw


def validate_padding(val: Any, loc: str, report: ValidationReport) -> None:
    if isinstance(val, dict):
        for edge, edge_val in val.items():
            if edge not in {"top", "leading", "bottom", "trailing"}:
                report.error(f"{loc}.{edge}", f"Unknown padding edge '{edge}'.")
            elif not is_number(edge_val):
                report.error(f"{loc}.{edge}", "Padding edge must be a number.")
    elif not is_number(val):
        report.error(loc, "padding must be a number or edge object.")


def validate_color(
    val: Any,
    loc: str,
    report: ValidationReport,
    known_keys: Optional[Set[str]] = None,
    has_dynamic_js: bool = True,
    in_list_scope: bool = False,
) -> None:
    if not isinstance(val, str):
        report.error(loc, "Color must be a string.")
        return
    if "{{" in val and "}}" in val:
        if known_keys is not None:
            check_template_tokens(val, loc, known_keys, has_dynamic_js, report, in_list_scope=in_list_scope)
        return
    if val not in NAMED_COLORS and not HEX_COLOR_RE.match(val):
        report.warn(
            loc,
            f"Unrecognized color token '{val}'. Expected a named semantic/standard color, #RGB/#RRGGBB/#RRGGBBAA, or '{{{{...}}}}'.",
        )


def validate_animation(val: Any, loc: str, report: ValidationReport) -> None:
    if isinstance(val, str):
        if val not in ANIMATION_CURVES:
            report.error(loc, f"Invalid animation curve '{val}'.")
        return
    if not isinstance(val, dict):
        report.error(loc, "Animation must be a curve string or object.")
        return
    for key in val:
        if key not in {"type", "duration", "bounce"}:
            report.error(f"{loc}.{key}", f"Unknown animation property '{key}'.")
    if "type" in val and val["type"] not in ANIMATION_CURVES:
        report.error(f"{loc}.type", f"Invalid animation curve '{val['type']}'.")
    if "duration" in val and (not is_number(val["duration"]) or val["duration"] <= 0):
        report.error(f"{loc}.duration", "Animation 'duration' must be a positive number.")
    if "bounce" in val and not is_number(val["bounce"]):
        report.error(f"{loc}.bounce", "Animation 'bounce' must be a number.")


def validate_transition(val: Any, loc: str, report: ValidationReport) -> None:
    if isinstance(val, str):
        if val not in TRANSITION_KINDS:
            report.error(loc, f"Invalid transition '{val}'.")
        return
    if not isinstance(val, dict):
        report.error(loc, "Transition must be a string or object.")
        return
    for key in val:
        if key != "type":
            report.error(f"{loc}.{key}", f"Unknown transition property '{key}'.")
    if val.get("type") not in TRANSITION_KINDS:
        report.error(f"{loc}.type", f"Invalid transition type '{val.get('type')}'.")


def validate_overlay_options(val: Any, loc: str, report: ValidationReport) -> None:
    if not isinstance(val, dict):
        report.error(loc, "overlayOptions must be an object.")
        return
    for key in val:
        if key not in {"backdropDimming", "dismissOnBackdropTap", "transition", "animation"}:
            report.error(f"{loc}.{key}", f"Unknown overlayOptions property '{key}'.")
    if "backdropDimming" in val:
        dim = val["backdropDimming"]
        if not is_number(dim) or not (0 <= dim <= 1):
            report.error(f"{loc}.backdropDimming", "backdropDimming must be a number between 0 and 1.")
    if "dismissOnBackdropTap" in val and not isinstance(val["dismissOnBackdropTap"], bool):
        report.error(f"{loc}.dismissOnBackdropTap", "dismissOnBackdropTap must be a boolean.")
    if "transition" in val:
        validate_transition(val["transition"], f"{loc}.transition", report)
    if "animation" in val:
        validate_animation(val["animation"], f"{loc}.animation", report)


def validate_style(
    style: Any,
    loc: str,
    report: ValidationReport,
    known_keys: Optional[Set[str]] = None,
    has_dynamic_js: bool = True,
    in_list_scope: bool = False,
) -> None:
    if not isinstance(style, dict):
        report.error(loc, "Style must be an object.")
        return
    for key, val in style.items():
        if key not in STYLE_KEYS:
            report.error(f"{loc}.{key}", f"Unknown style property '{key}'.")
            continue
        if key == "font" and val not in FONTS:
            report.error(f"{loc}.font", f"Invalid font '{val}'.")
        elif key == "fontWeight" and val not in FONT_WEIGHTS:
            report.error(f"{loc}.fontWeight", f"Invalid fontWeight '{val}'.")
        elif key == "buttonStyle" and val not in BUTTON_STYLES:
            report.error(f"{loc}.buttonStyle", f"Invalid buttonStyle '{val}'.")
        elif key == "clipShape" and val not in CLIP_SHAPES:
            report.error(f"{loc}.clipShape", f"Invalid clipShape '{val}'.")
        elif key == "frameAlignment" and val not in ALIGNMENTS:
            report.error(f"{loc}.frameAlignment", f"Invalid frameAlignment '{val}'.")
        elif key in ("foregroundColor", "backgroundColor", "borderColor"):
            validate_color(val, f"{loc}.{key}", report, known_keys, has_dynamic_js, in_list_scope)
        elif key == "shadow":
            if not isinstance(val, dict):
                report.error(f"{loc}.shadow", "shadow must be an object.")
            else:
                for sk, sv in val.items():
                    if sk not in {"color", "radius", "x", "y"}:
                        report.error(f"{loc}.shadow.{sk}", f"Unknown shadow property '{sk}'.")
                    elif sk == "color":
                        validate_color(sv, f"{loc}.shadow.color", report, known_keys, has_dynamic_js, in_list_scope)
                    elif sk == "radius":
                        if not is_number(sv) or sv < 0:
                            report.error(f"{loc}.shadow.radius", "shadow.radius must be a non-negative number.")
                    elif sk in ("x", "y") and not is_number(sv):
                        report.error(f"{loc}.shadow.{sk}", f"shadow.{sk} must be a number.")
        elif key == "ignoresSafeArea":
            if isinstance(val, bool):
                pass
            elif isinstance(val, str):
                if val not in SAFE_AREA_EDGES:
                    report.error(f"{loc}.ignoresSafeArea", f"Invalid safe area edge '{val}'.")
            elif isinstance(val, list):
                for idx, edge in enumerate(val):
                    if edge not in SAFE_AREA_EDGES:
                        report.error(f"{loc}.ignoresSafeArea[{idx}]", f"Invalid safe area edge '{edge}'.")
            else:
                report.error(f"{loc}.ignoresSafeArea", "ignoresSafeArea must be a boolean, edge string, or array of edges.")
        elif key in ("fontSize", "cornerRadius", "borderWidth", "width", "height", "opacity"):
            if not is_number(val):
                report.error(f"{loc}.{key}", f"'{key}' must be a number.")
            elif key == "fontSize" and val <= 0:
                report.error(f"{loc}.fontSize", "fontSize must be greater than 0.")
            elif key in ("cornerRadius", "borderWidth", "width", "height") and val < 0:
                report.error(f"{loc}.{key}", f"'{key}' must be non-negative.")
            elif key == "opacity" and not (0 <= val <= 1):
                report.error(f"{loc}.opacity", "opacity must be between 0 and 1.")
        elif key in ("maxWidth", "maxHeight"):
            if val != "infinity" and not is_number(val):
                report.error(f"{loc}.{key}", f"'{key}' must be a number or 'infinity'.")
        elif key == "padding":
            validate_padding(val, f"{loc}.padding", report)


def validate_artifact(artifact: Any, loc: str, report: ValidationReport) -> None:
    if not isinstance(artifact, dict):
        report.error(loc, "Artifact must be an object.")
        return
    kind = artifact.get("kind")
    if kind not in {"image", "document", "pdf", "link"}:
        report.error(f"{loc}.kind", f"Invalid artifact kind '{kind}'.")
    source = artifact.get("source")
    if not isinstance(source, dict):
        report.error(f"{loc}.source", "Artifact source must be an object.")
        return
    stype = source.get("type")
    if stype in {"sfSymbol", "bundle"}:
        if not isinstance(source.get("name"), str) or not source["name"]:
            report.error(f"{loc}.source.name", f"Artifact source '{stype}' requires non-empty 'name'.")
    elif stype == "base64":
        if not isinstance(source.get("data"), str) or not source["data"]:
            report.error(f"{loc}.source.data", "Artifact source 'base64' requires non-empty 'data'.")
    elif stype == "url":
        if not isinstance(source.get("url"), str) or not source["url"]:
            report.error(f"{loc}.source.url", "Artifact source 'url' requires non-empty 'url'.")
    else:
        report.error(f"{loc}.source.type", f"Unknown artifact source type '{stype}'.")


def _iter_actions(val: Any) -> List[Any]:
    if isinstance(val, dict):
        return [val]
    if isinstance(val, list):
        return val
    return []


def collect_written_state_keys(
    state: Dict[str, Any],
    bindings: List[Any],
    lifecycle: Optional[Dict[str, Any]],
    root: Any,
) -> Tuple[Set[str], bool]:
    """Collects top-level keys declared in state or written by controls/actions/bindings.
    Returns (known_root_keys, has_dynamic_js_state_writes)."""
    known: Set[str] = set(state.keys())
    has_dynamic_js = False

    def record_key(raw: Any) -> None:
        if isinstance(raw, str) and raw:
            root_key = raw.split(".")[0]
            if root_key not in BUILTIN_NAMESPACES:
                known.add(root_key)

    def inspect_action(action: Any) -> None:
        nonlocal has_dynamic_js
        if not isinstance(action, dict):
            return
        atype = action.get("type")
        if atype in {"setState", "increment", "toggle"}:
            record_key(action.get("key"))
        elif atype in {"sequence", "startTimer", "animate"}:
            for sub in _iter_actions(action.get("action")) + _iter_actions(action.get("actions")):
                inspect_action(sub)
        elif atype in {"httpRequest", "fetch"}:
            for k in ("responseKey", "statusCodeKey", "loadingKey", "errorKey"):
                record_key(action.get(k))
            for sub in _iter_actions(action.get("onSuccess")) + _iter_actions(action.get("onError")):
                inspect_action(sub)
        elif atype == "callback":
            has_dynamic_js = True
            for k in ("loadingKey", "errorKey"):
                record_key(action.get(k))
            for sub in _iter_actions(action.get("onSuccess")) + _iter_actions(action.get("onError")):
                inspect_action(sub)
        elif atype in {"invokeAction", "callAction"}:
            has_dynamic_js = True
        elif atype in {"confirm", "confirmationDialog"}:
            for sub in _iter_actions(action.get("onConfirm")) + _iter_actions(action.get("onCancel")):
                inspect_action(sub)
        elif atype == "alert":
            for btn in action.get("buttons", []) if isinstance(action.get("buttons"), list) else []:
                if isinstance(btn, dict):
                    for sub in _iter_actions(btn.get("action")) + _iter_actions(btn.get("actions")):
                        inspect_action(sub)
        elif atype in {"openUrl", "openURL"}:
            for sub in _iter_actions(action.get("onSuccess")) + _iter_actions(action.get("onFailure")):
                inspect_action(sub)
        elif atype == "requestPermission":
            record_key(action.get("statusKey"))
            for sub in _iter_actions(action.get("onGranted")) + _iter_actions(action.get("onDenied")):
                inspect_action(sub)
        elif atype in {"startLocationUpdates", "fetchCurrentLocation"}:
            record_key(action.get("targetKey"))
            for sub in _iter_actions(action.get("onSuccess")) + _iter_actions(action.get("onError")):
                inspect_action(sub)
        elif atype in {"javascript", "js"}:
            if isinstance(action.get("output"), str) and action["output"]:
                record_key(action["output"])
            else:
                has_dynamic_js = True

    def inspect_menu_entries(entries: Any) -> None:
        if not isinstance(entries, list):
            return
        for entry in entries:
            if isinstance(entry, dict):
                for sub in _iter_actions(entry.get("action")) + _iter_actions(entry.get("actions")):
                    inspect_action(sub)

    def inspect_node(node: Any) -> None:
        if not isinstance(node, dict):
            return
        for bind_field in (
            "bind", "itemsBind", "detentBind", "isPresentedBind",
            "valueBind", "markersBind", "polylinesBind", "regionBind", "screenIdBind", "selectionBind",
        ):
            record_key(node.get(bind_field))

        ds = node.get("dataSource")
        if isinstance(ds, dict):
            for k in ("cacheKey", "queryBind", "displayedItemsKey"):
                record_key(ds.get(k))
            remote = ds.get("remote")
            if isinstance(remote, dict):
                for k in ("loadingKey", "errorKey"):
                    record_key(remote.get(k))

        for act_field in ("action", "actions", "onTap", "onRefresh", "onItemTap", "onSubmit"):
            for act in _iter_actions(node.get(act_field)):
                inspect_action(act)

        inspect_menu_entries(node.get("leadingSwipeActions"))
        inspect_menu_entries(node.get("trailingSwipeActions"))
        inspect_menu_entries(node.get("contextMenu"))
        tooltip = node.get("longPressTooltip")
        if isinstance(tooltip, dict):
            inspect_menu_entries(tooltip.get("actions"))

        for child_field in ("itemTemplate", "emptyState", "background", "footer", "fallback"):
            if isinstance(node.get(child_field), dict):
                inspect_node(node[child_field])
        if isinstance(node.get("children"), list):
            for child in node["children"]:
                inspect_node(child)
        if isinstance(node.get("tabs"), list):
            for tab in node["tabs"]:
                if isinstance(tab, dict) and isinstance(tab.get("node"), dict):
                    inspect_node(tab["node"])

    for binding in bindings:
        if isinstance(binding, dict):
            if isinstance(binding.get("output"), str) and binding["output"]:
                record_key(binding["output"])
            else:
                has_dynamic_js = True

    if isinstance(lifecycle, dict):
        for hook in ("onMount", "willActivate", "willDeactivate"):
            for act in _iter_actions(lifecycle.get(hook)):
                inspect_action(act)

    inspect_node(root)
    return known, has_dynamic_js


def _is_known_root_key(root_key: str, known_keys: Set[str], in_list_scope: bool) -> bool:
    if root_key in BUILTIN_NAMESPACES:
        return True
    if in_list_scope and root_key in {"$item", "$index"}:
        return True
    return root_key in known_keys


def check_template_tokens(
    text: str,
    loc: str,
    known_keys: Set[str],
    has_dynamic_js: bool,
    report: ValidationReport,
    in_list_scope: bool = False,
) -> None:
    for match in TEMPLATE_RE.finditer(text):
        token = match.group(1).strip()
        if not token:
            report.error(loc, "Empty '{{}}' template placeholder.")
            continue
        root_key = token.split(".")[0]
        if _is_known_root_key(root_key, known_keys, in_list_scope):
            continue
        if not has_dynamic_js:
            report.warn(loc, f"Template token '{{{{{token}}}}}' references undeclared state key '{root_key}'.")


def check_condition(
    expr: str,
    loc: str,
    known_keys: Set[str],
    has_dynamic_js: bool,
    report: ValidationReport,
    in_list_scope: bool = False,
) -> None:
    cleaned = expr.strip()
    if cleaned.startswith("!"):
        cleaned = cleaned[1:].strip()
    if not cleaned:
        report.error(loc, "Condition expression cannot be empty.")
        return
    root_key = cleaned.split(".")[0]
    if _is_known_root_key(root_key, known_keys, in_list_scope):
        return
    if not has_dynamic_js:
        report.warn(loc, f"Condition '{expr}' references undeclared state key '{root_key}'.")


def check_external_url(raw_url: str, loc: str, report: ValidationReport) -> None:
    trimmed = raw_url.strip()
    if not trimmed:
        report.error(loc, "External URL cannot be empty.")
        return
    if any(ord(ch) < 0x20 or ord(ch) == 0x7F for ch in trimmed):
        report.error(loc, "External URL must not contain control characters.")
        return
    if trimmed.startswith("{{"):
        return
    match = URL_SCHEME_RE.match(trimmed)
    if match:
        scheme = match.group(1).lower()
        if scheme in BLOCKED_URL_SCHEMES:
            report.error(
                loc,
                f"Blocked disallowed URL scheme '{scheme}:'. Use https:, http:, mailto:, tel:, or a custom app scheme (e.g. t3-thread://).",
            )
            return
        if "{{" not in trimmed:
            if any(ch.isspace() for ch in trimmed):
                report.error(loc, "External URL must not contain unencoded whitespace.")
                return
            after_colon = trimmed[match.end():]
            remainder = after_colon[2:] if after_colon.startswith("//") else after_colon
            if not remainder:
                report.error(loc, f"External URL '{trimmed}' is missing a target after '{scheme}:'.")
                return
            if scheme in {"http", "https"}:
                if not after_colon.startswith("//"):
                    report.error(loc, f"HTTP(S) URL '{trimmed}' must include '//<host>'.")
                    return
                host_part = remainder.split("/", 1)[0].split("?", 1)[0].split("#", 1)[0]
                if not host_part:
                    report.error(loc, f"HTTP(S) URL '{trimmed}' is missing a host.")
    elif "{{" not in trimmed:
        report.error(
            loc,
            f"External URL '{trimmed}' must include an explicit URL scheme (e.g. 'https://...' or 't3-thread://...').",
        )


def validate_js_hygiene(script: str, loc: str, report: ValidationReport, context_label: str) -> None:
    if "setTimeout" in script or "setInterval" in script:
        report.error(loc, f"JavaScriptCore does not provide setTimeout/setInterval in {context_label}; use 'startTimer' instead.")
    if "fetch(" in script:
        report.error(loc, f"JavaScriptCore does not provide fetch() in {context_label}; use 'httpRequest' or 'remotePayload' instead.")


def validate_navigation_data(
    data: Any,
    loc: str,
    known_keys: Set[str],
    has_dynamic_js: bool,
    report: ValidationReport,
    in_list_scope: bool = False,
) -> None:
    if not isinstance(data, dict):
        report.error(loc, "'data' must be an object.")
        return
    for key in data:
        if key not in {"fromState", "static"}:
            report.error(f"{loc}.{key}", f"Unknown data property '{key}'.")
    from_state = data.get("fromState")
    if from_state is not None:
        if isinstance(from_state, list):
            for item in from_state:
                if not isinstance(item, str):
                    report.error(f"{loc}.fromState", "fromState array elements must be strings.")
                elif not _is_known_root_key(item.split(".")[0], known_keys, in_list_scope) and not has_dynamic_js:
                    report.warn(f"{loc}.fromState", f"fromState references undeclared key '{item}'.")
        elif isinstance(from_state, dict):
            for tk, sp in from_state.items():
                if not isinstance(sp, str):
                    report.error(f"{loc}.fromState.{tk}", "fromState mapping values must be strings.")
                elif not _is_known_root_key(sp.split(".")[0], known_keys, in_list_scope) and not has_dynamic_js:
                    report.warn(f"{loc}.fromState.{tk}", f"fromState references undeclared path '{sp}'.")
        else:
            report.error(f"{loc}.fromState", "fromState must be an array of strings or a string dictionary.")
    static_vals = data.get("static")
    if static_vals is not None:
        if not isinstance(static_vals, dict):
            report.error(f"{loc}.static", "data.static must be an object.")
        else:
            for sk, sv in static_vals.items():
                if isinstance(sv, str):
                    check_template_tokens(sv, f"{loc}.static.{sk}", known_keys, has_dynamic_js, report, in_list_scope)


def validate_block_reference(ref: Any, loc: str, report: ValidationReport) -> Optional[Tuple[str, str]]:
    if not isinstance(ref, dict):
        report.error(loc, "Block reference must be an object.")
        return None
    allowed = {"id", "kind", "url", "hash", "version", "priority", "headers"}
    for key in ref:
        if key not in allowed:
            report.error(f"{loc}.{key}", f"Unknown block reference property '{key}'.")
    bid = ref.get("id")
    if not isinstance(bid, str) or not bid.strip():
        report.error(f"{loc}.id", "Block reference requires non-empty string 'id'.")
        bid = None
    kind = ref.get("kind")
    if not isinstance(kind, str) or kind not in BLOCK_KINDS:
        report.error(f"{loc}.kind", f"Invalid block kind '{kind}'. Expected one of {sorted(BLOCK_KINDS)}.")
        kind = None
    url = ref.get("url")
    if not isinstance(url, str) or not url.strip():
        report.error(f"{loc}.url", "Block reference requires non-empty string 'url'.")
    if "priority" in ref and ref["priority"] not in BLOCK_PRIORITIES:
        report.error(f"{loc}.priority", f"Invalid block priority '{ref['priority']}'.")
    if "headers" in ref:
        if not isinstance(ref["headers"], dict) or not all(isinstance(v, str) for v in ref["headers"].values()):
            report.error(f"{loc}.headers", "Block reference 'headers' must be a string dictionary.")
    if bid and kind:
        return (bid, kind)
    return None


def validate_block_references(refs: Any, loc: str, report: ValidationReport) -> List[Tuple[str, str]]:
    found: List[Tuple[str, str]] = []
    if not isinstance(refs, list):
        report.error(loc, "Expected an array of block references.")
        return found
    for idx, ref in enumerate(refs):
        pair = validate_block_reference(ref, f"{loc}[{idx}]", report)
        if pair:
            found.append(pair)
    return found


def validate_refresh_policy(
    policy: Any,
    loc: str,
    known_keys: Set[str],
    has_dynamic_js: bool,
    report: ValidationReport,
) -> None:
    if not isinstance(policy, dict):
        report.error(loc, "refresh policy must be an object.")
        return
    allowed = {
        "interval", "intervalSeconds", "endpoint", "url", "method",
        "headers", "data", "includeAppState", "event", "stopWhen", "onlyWhileActive",
    }
    for key in policy:
        if key not in allowed:
            report.error(f"{loc}.{key}", f"Unknown refresh policy property '{key}'.")
    interval = policy.get("interval", policy.get("intervalSeconds"))
    if not is_number(interval) or interval <= 0:
        report.error(f"{loc}.interval", "refresh policy requires positive number 'interval' (or 'intervalSeconds').")
    endpoint = policy.get("endpoint", policy.get("url"))
    if endpoint is not None:
        if not isinstance(endpoint, str) or not endpoint.strip():
            report.error(f"{loc}.endpoint", "refresh 'endpoint' must be a non-empty string.")
        else:
            check_template_tokens(endpoint, f"{loc}.endpoint", known_keys, has_dynamic_js, report)
    if "method" in policy:
        m = policy["method"]
        if not isinstance(m, str) or m.upper() not in HTTP_METHODS:
            report.error(f"{loc}.method", f"Invalid HTTP method '{m}'.")
    if "headers" in policy:
        if not isinstance(policy["headers"], dict) or not all(isinstance(v, str) for v in policy["headers"].values()):
            report.error(f"{loc}.headers", "refresh 'headers' must be a string dictionary.")
    if policy.get("data") is not None:
        validate_navigation_data(policy["data"], f"{loc}.data", known_keys, has_dynamic_js, report)
    if "includeAppState" in policy:
        inc = policy["includeAppState"]
        if not isinstance(inc, list) or not all(isinstance(k, str) and k for k in inc):
            report.error(f"{loc}.includeAppState", "'includeAppState' must be an array of non-empty strings.")
    if "stopWhen" in policy:
        if not isinstance(policy["stopWhen"], str) or not policy["stopWhen"].strip():
            report.error(f"{loc}.stopWhen", "refresh 'stopWhen' must be a non-empty string.")
        else:
            check_condition(policy["stopWhen"], f"{loc}.stopWhen", known_keys, has_dynamic_js, report)
    if "onlyWhileActive" in policy and not isinstance(policy["onlyWhileActive"], bool):
        report.error(f"{loc}.onlyWhileActive", "refresh 'onlyWhileActive' must be a boolean.")


def validate_shell_spec(
    shell: Any,
    loc: str,
    styles: Set[str],
    artifacts: Set[str],
    screen_ids: Set[str],
    declared_permissions: Set[str],
    known_keys: Set[str],
    has_dynamic_js: bool,
    report: ValidationReport,
    in_list_scope: bool = False,
    v04_ctx: Optional[Dict[str, Any]] = None,
) -> None:
    if isinstance(shell, str):
        if not shell.strip():
            report.error(loc, "Shell screenId string cannot be empty.")
        elif shell not in screen_ids and not (v04_ctx or {}).get("allow_external_screens", False):
            report.error(loc, f"Shell screenId '{shell}' is not defined in document.screens or screen imports/prefetch.")
        return
    if isinstance(shell, dict):
        if "screenId" in shell and "type" not in shell:
            sid = shell["screenId"]
            if not isinstance(sid, str) or not sid.strip():
                report.error(f"{loc}.screenId", "Shell 'screenId' must be a non-empty string.")
            elif sid not in screen_ids and not (v04_ctx or {}).get("allow_external_screens", False):
                report.error(f"{loc}.screenId", f"Shell screenId '{sid}' is not defined in document.screens or screen imports/prefetch.")
            return
        validate_node(
            shell, loc, styles, artifacts, screen_ids, declared_permissions,
            known_keys, has_dynamic_js, report, in_list_scope=in_list_scope, v04_ctx=v04_ctx,
        )
        return
    report.error(loc, "shell must be a screenId string, { screenId }, or inline AGUINode object.")


def validate_action_or_array(
    val: Any,
    loc: str,
    screen_ids: Set[str],
    declared_permissions: Set[str],
    known_keys: Set[str],
    has_dynamic_js: bool,
    report: ValidationReport,
    in_list_scope: bool = False,
    v04_ctx: Optional[Dict[str, Any]] = None,
) -> None:
    if isinstance(val, dict):
        validate_action(val, loc, screen_ids, declared_permissions, known_keys, has_dynamic_js, report, in_list_scope, v04_ctx=v04_ctx)
    elif isinstance(val, list):
        for idx, act in enumerate(val):
            validate_action(
                act, f"{loc}[{idx}]", screen_ids, declared_permissions, known_keys, has_dynamic_js, report, in_list_scope, v04_ctx=v04_ctx
            )
    else:
        report.error(loc, "Expected an action object or an array of actions.")


def validate_action(
    action: Any,
    loc: str,
    screen_ids: Set[str],
    declared_permissions: Set[str],
    known_keys: Set[str],
    has_dynamic_js: bool,
    report: ValidationReport,
    in_list_scope: bool = False,
    v04_ctx: Optional[Dict[str, Any]] = None,
) -> None:
    if not isinstance(action, dict):
        report.error(loc, "Action must be an object.")
        return
    atype = action.get("type")
    if atype not in ACTION_TYPES:
        report.error(f"{loc}.type", f"Unknown action type '{atype}'.")
        return

    if atype in {"setState", "setAppState"}:
        if not isinstance(action.get("key"), str) or not action["key"]:
            report.error(f"{loc}.key", f"{atype} requires non-empty string 'key'.")
        if "value" not in action:
            report.error(f"{loc}.value", f"{atype} requires 'value'.")
    elif atype == "removeAppState":
        if not isinstance(action.get("key"), str) or not action["key"]:
            report.error(f"{loc}.key", "removeAppState requires non-empty string 'key'.")
    elif atype == "increment":
        if not isinstance(action.get("key"), str) or not action["key"]:
            report.error(f"{loc}.key", "increment requires non-empty string 'key'.")
        if "amount" in action and not is_number(action["amount"]):
            report.error(f"{loc}.amount", "increment 'amount' must be a number.")
    elif atype == "toggle":
        if not isinstance(action.get("key"), str) or not action["key"]:
            report.error(f"{loc}.key", "toggle requires non-empty string 'key'.")
    elif atype == "sequence":
        actions = action.get("actions")
        if not isinstance(actions, list) or not actions:
            report.error(f"{loc}.actions", "sequence requires a non-empty 'actions' array.")
        else:
            for idx, sub in enumerate(actions):
                validate_action(
                    sub, f"{loc}.actions[{idx}]", screen_ids, declared_permissions, known_keys, has_dynamic_js, report, in_list_scope, v04_ctx=v04_ctx
                )
    elif atype == "animate":
        if "animation" in action:
            validate_animation(action["animation"], f"{loc}.animation", report)
        sub_actions: List[Any] = []
        if "action" in action:
            sub_actions.append(action["action"])
        if "actions" in action:
            if not isinstance(action["actions"], list):
                report.error(f"{loc}.actions", "animate 'actions' must be an array.")
            else:
                sub_actions.extend(action["actions"])
        if not sub_actions:
            report.error(loc, "animate requires 'action' or non-empty 'actions'.")
        for idx, sub in enumerate(sub_actions):
            validate_action(
                sub, f"{loc}.actions[{idx}]", screen_ids, declared_permissions, known_keys, has_dynamic_js, report, in_list_scope, v04_ctx=v04_ctx
            )
    elif atype == "navigate":
        pres = action.get("presentation", "push")
        if pres not in {"push", "modal", "overlay"}:
            report.error(f"{loc}.presentation", f"Invalid presentation '{pres}'. Expected 'push', 'modal', or 'overlay'.")
        dest = action.get("destination")
        if not isinstance(dest, dict):
            report.error(f"{loc}.destination", "navigate requires a 'destination' object.")
        else:
            dtype = dest.get("type")
            if dtype == "screen":
                sid = dest.get("screenId")
                if not isinstance(sid, str) or not sid:
                    report.error(f"{loc}.destination.screenId", "screen destination requires 'screenId'.")
                elif sid not in screen_ids and not (v04_ctx or {}).get("allow_external_screens", False):
                    report.error(f"{loc}.destination.screenId", f"Screen '{sid}' does not exist in document.screens.")
            elif dtype == "inlineScreen":
                if not isinstance(dest.get("screen"), dict):
                    report.error(f"{loc}.destination.screen", "inlineScreen destination requires 'screen' object.")
                elif "root" not in dest["screen"]:
                    report.error(f"{loc}.destination.screen.root", "inlineScreen.screen requires 'root' node.")
            elif dtype == "remotePayload":
                url = dest.get("url")
                if not isinstance(url, str) or not url.strip():
                    report.error(f"{loc}.destination.url", "remotePayload destination requires non-empty 'url'.")
                else:
                    check_template_tokens(url, f"{loc}.destination.url", known_keys, has_dynamic_js, report, in_list_scope)
                if "method" in dest:
                    m = dest["method"]
                    if not isinstance(m, str) or m.upper() not in HTTP_METHODS:
                        report.error(f"{loc}.destination.method", f"Invalid HTTP method '{m}'.")
                if "encoding" in dest and dest["encoding"] not in PARAM_ENCODINGS:
                    report.error(f"{loc}.destination.encoding", f"Invalid encoding '{dest['encoding']}'.")
                if "headers" in dest:
                    if not isinstance(dest["headers"], dict):
                        report.error(f"{loc}.destination.headers", "headers must be a string dictionary.")
                    else:
                        for hk, hv in dest["headers"].items():
                            if not isinstance(hv, str):
                                report.error(f"{loc}.destination.headers.{hk}", "Header value must be a string.")
                            else:
                                check_template_tokens(
                                    hv, f"{loc}.destination.headers.{hk}", known_keys, has_dynamic_js, report, in_list_scope
                                )
                if "shell" in dest:
                    ctx_styles = (v04_ctx or {}).get("styles", set())
                    ctx_artifacts = (v04_ctx or {}).get("artifacts", set())
                    validate_shell_spec(
                        dest["shell"], f"{loc}.destination.shell",
                        ctx_styles, ctx_artifacts, screen_ids, declared_permissions,
                        known_keys, has_dynamic_js, report, in_list_scope, v04_ctx=v04_ctx,
                    )
                if "cacheBlockId" in dest and (not isinstance(dest["cacheBlockId"], str) or not dest["cacheBlockId"].strip()):
                    report.error(f"{loc}.destination.cacheBlockId", "'cacheBlockId' must be a non-empty string.")
                if (v04_ctx or {}).get("schema_version") == "0.4" and "shell" not in dest and "cacheBlockId" not in dest:
                    report.warn(
                        f"{loc}.destination",
                        "v0.4 remotePayload navigation without 'shell' or 'cacheBlockId' will show a generic spinner; declare a minimal 'shell' or pre-cached block for 0ms native transitions.",
                    )
            elif dtype == "webView":
                url = dest.get("url")
                if not isinstance(url, str) or not url.strip():
                    report.error(f"{loc}.destination.url", "webView destination requires non-empty 'url'.")
                else:
                    check_template_tokens(url, f"{loc}.destination.url", known_keys, has_dynamic_js, report, in_list_scope)
            else:
                report.error(f"{loc}.destination.type", f"Unknown destination type '{dtype}'.")
            if isinstance(dest.get("title"), str):
                check_template_tokens(dest["title"], f"{loc}.destination.title", known_keys, has_dynamic_js, report, in_list_scope)
        if action.get("data") is not None:
            validate_navigation_data(action["data"], f"{loc}.data", known_keys, has_dynamic_js, report, in_list_scope)
    elif atype == "startTimer":
        if not isinstance(action.get("id"), str) or not action["id"]:
            report.error(f"{loc}.id", "startTimer requires non-empty string 'id'.")
        interval = action.get("interval", action.get("delay"))
        if not is_number(interval) or interval <= 0:
            report.error(f"{loc}.interval", "startTimer requires positive number 'interval' or 'delay'.")
        if "repeats" in action and not isinstance(action["repeats"], bool):
            report.error(f"{loc}.repeats", "startTimer 'repeats' must be a boolean.")
        sub_actions = []
        if "action" in action:
            sub_actions.append(action["action"])
        if "actions" in action:
            if not isinstance(action["actions"], list):
                report.error(f"{loc}.actions", "startTimer 'actions' must be an array.")
            else:
                sub_actions.extend(action["actions"])
        if not sub_actions:
            report.error(loc, "startTimer requires 'action' or non-empty 'actions'.")
        for idx, sub in enumerate(sub_actions):
            validate_action(
                sub, f"{loc}.actions[{idx}]", screen_ids, declared_permissions, known_keys, has_dynamic_js, report, in_list_scope, v04_ctx=v04_ctx
            )
    elif atype in {"cancelTimer", "cancelRequest"}:
        if not isinstance(action.get("id"), str) or not action["id"]:
            report.error(f"{loc}.id", f"{atype} requires non-empty string 'id'.")
    elif atype in {"httpRequest", "fetch"}:
        allowed_http_keys = {
            "type", "id", "url", "method", "headers", "data", "encoding",
            "responseKey", "statusCodeKey", "loadingKey", "errorKey",
            "cancelPrevious", "onSuccess", "onError",
        }
        for key in action:
            if key not in allowed_http_keys:
                report.error(f"{loc}.{key}", f"Unknown property '{key}' on '{atype}' action.")
        url = action.get("url")
        if not isinstance(url, str) or not url.strip():
            report.error(f"{loc}.url", f"{atype} requires non-empty string 'url'.")
        else:
            check_template_tokens(url, f"{loc}.url", known_keys, has_dynamic_js, report, in_list_scope)
        if "method" in action:
            m = action["method"]
            if not isinstance(m, str) or m.upper() not in HTTP_METHODS:
                report.error(f"{loc}.method", f"Invalid HTTP method '{m}'.")
        if "encoding" in action and action["encoding"] not in PARAM_ENCODINGS:
            report.error(f"{loc}.encoding", f"Invalid encoding '{action['encoding']}'.")
        if "headers" in action:
            if not isinstance(action["headers"], dict):
                report.error(f"{loc}.headers", "headers must be a string dictionary.")
            else:
                for hk, hv in action["headers"].items():
                    if not isinstance(hv, str):
                        report.error(f"{loc}.headers.{hk}", "Header value must be a string.")
                    else:
                        check_template_tokens(hv, f"{loc}.headers.{hk}", known_keys, has_dynamic_js, report, in_list_scope)
        if action.get("data") is not None:
            validate_navigation_data(action["data"], f"{loc}.data", known_keys, has_dynamic_js, report, in_list_scope)
        if "cancelPrevious" in action and not isinstance(action["cancelPrevious"], bool):
            report.error(f"{loc}.cancelPrevious", "'cancelPrevious' must be a boolean.")
        for cb in ("onSuccess", "onError"):
            if cb in action:
                validate_action_or_array(
                    action[cb], f"{loc}.{cb}", screen_ids, declared_permissions, known_keys, has_dynamic_js, report, in_list_scope, v04_ctx=v04_ctx
                )
    elif atype == "requestPermission":
        perm = action.get("permission")
        if not isinstance(perm, str) or perm not in PERMISSION_TYPES:
            report.error(f"{loc}.permission", f"Invalid permission '{perm}'. Expected 'locationWhenInUse'.")
        else:
            norm = normalize_permission(perm)
            if norm not in declared_permissions:
                report.error(
                    f"{loc}.permission",
                    f"Permission '{norm}' is requested but not declared in top-level 'document.permissions'.",
                )
        if "statusKey" in action and (not isinstance(action["statusKey"], str) or not action["statusKey"]):
            report.error(f"{loc}.statusKey", "requestPermission 'statusKey' must be a non-empty string.")
        for cb in ("onGranted", "onDenied"):
            if cb in action:
                validate_action_or_array(
                    action[cb], f"{loc}.{cb}", screen_ids, declared_permissions, known_keys, has_dynamic_js, report, in_list_scope, v04_ctx=v04_ctx
                )
    elif atype == "startLocationUpdates":
        if "locationWhenInUse" not in declared_permissions:
            report.error(loc, "startLocationUpdates requires declaring 'locationWhenInUse' in top-level 'document.permissions'.")
        if "targetKey" in action and (not isinstance(action["targetKey"], str) or not action["targetKey"]):
            report.error(f"{loc}.targetKey", "startLocationUpdates 'targetKey' must be a non-empty string.")
    elif atype == "fetchCurrentLocation":
        if "locationWhenInUse" not in declared_permissions:
            report.error(loc, "fetchCurrentLocation requires declaring 'locationWhenInUse' in top-level 'document.permissions'.")
        if "targetKey" in action and (not isinstance(action["targetKey"], str) or not action["targetKey"]):
            report.error(f"{loc}.targetKey", "fetchCurrentLocation 'targetKey' must be a non-empty string.")
        for cb in ("onSuccess", "onError"):
            if cb in action:
                validate_action_or_array(
                    action[cb], f"{loc}.{cb}", screen_ids, declared_permissions, known_keys, has_dynamic_js, report, in_list_scope, v04_ctx=v04_ctx
                )
    elif atype in {"javascript", "js"}:
        script = action.get("script")
        if not isinstance(script, str) or not script.strip():
            report.error(f"{loc}.script", "javascript action requires non-empty 'script'.")
        else:
            validate_js_hygiene(script, f"{loc}.script", report, "javascript action")
        if "inputs" in action:
            if not isinstance(action["inputs"], list) or not all(isinstance(k, str) for k in action["inputs"]):
                report.error(f"{loc}.inputs", "javascript action 'inputs' must be an array of strings.")
    elif atype == "callback":
        allowed_cb_keys = {
            "type", "id", "event", "endpoint", "url", "method", "headers",
            "data", "includeAppState", "loadingKey", "errorKey",
            "cancelPrevious", "onSuccess", "onError",
        }
        for key in action:
            if key not in allowed_cb_keys:
                report.error(f"{loc}.{key}", f"Unknown property '{key}' on 'callback' action.")
        endpoint = action.get("endpoint", action.get("url"))
        if not isinstance(endpoint, str) or not endpoint.strip():
            report.error(f"{loc}.endpoint", "callback action requires non-empty string 'endpoint' or 'url'.")
        else:
            check_template_tokens(endpoint, f"{loc}.endpoint", known_keys, has_dynamic_js, report, in_list_scope)
        if "method" in action:
            m = action["method"]
            if not isinstance(m, str) or m.upper() not in HTTP_METHODS:
                report.error(f"{loc}.method", f"Invalid HTTP method '{m}'.")
        if "headers" in action:
            if not isinstance(action["headers"], dict) or not all(isinstance(v, str) for v in action["headers"].values()):
                report.error(f"{loc}.headers", "callback 'headers' must be a string dictionary.")
        if action.get("data") is not None:
            validate_navigation_data(action["data"], f"{loc}.data", known_keys, has_dynamic_js, report, in_list_scope)
        if "includeAppState" in action:
            inc = action["includeAppState"]
            if not isinstance(inc, list) or not all(isinstance(k, str) and k for k in inc):
                report.error(f"{loc}.includeAppState", "'includeAppState' must be an array of non-empty strings.")
        if "cancelPrevious" in action and not isinstance(action["cancelPrevious"], bool):
            report.error(f"{loc}.cancelPrevious", "'cancelPrevious' must be a boolean.")
        for cb in ("onSuccess", "onError"):
            if cb in action:
                validate_action_or_array(
                    action[cb], f"{loc}.{cb}", screen_ids, declared_permissions, known_keys, has_dynamic_js, report, in_list_scope, v04_ctx=v04_ctx
                )
    elif atype == "stopRefresh":
        pass
    elif atype == "toast":
        if not isinstance(action.get("message"), str) or not action["message"].strip():
            report.error(f"{loc}.message", "toast action requires non-empty string 'message'.")
        else:
            check_template_tokens(action["message"], f"{loc}.message", known_keys, has_dynamic_js, report, in_list_scope)
        if "style" in action and action["style"] not in TOAST_STYLES:
            report.error(f"{loc}.style", f"Invalid toast style '{action['style']}'.")
        if "duration" in action and (not is_number(action["duration"]) or action["duration"] <= 0):
            report.error(f"{loc}.duration", "toast 'duration' must be a positive number.")
    elif atype == "alert":
        if not isinstance(action.get("title"), str) or not action["title"].strip():
            report.error(f"{loc}.title", "alert action requires non-empty string 'title'.")
        else:
            check_template_tokens(action["title"], f"{loc}.title", known_keys, has_dynamic_js, report, in_list_scope)
        if isinstance(action.get("message"), str):
            check_template_tokens(action["message"], f"{loc}.message", known_keys, has_dynamic_js, report, in_list_scope)
        if "buttons" in action:
            if not isinstance(action["buttons"], list):
                report.error(f"{loc}.buttons", "alert 'buttons' must be an array.")
            else:
                for bidx, btn in enumerate(action["buttons"]):
                    bloc = f"{loc}.buttons[{bidx}]"
                    if not isinstance(btn, dict) or not isinstance(btn.get("label"), str) or not btn["label"]:
                        report.error(bloc, "alert button requires non-empty string 'label'.")
                        continue
                    if "role" in btn and btn["role"] not in {"destructive", "cancel"}:
                        report.error(f"{bloc}.role", f"Invalid button role '{btn['role']}'.")
                    if "action" in btn:
                        validate_action(btn["action"], f"{bloc}.action", screen_ids, declared_permissions, known_keys, has_dynamic_js, report, in_list_scope, v04_ctx=v04_ctx)
                    if "actions" in btn:
                        validate_action_or_array(btn["actions"], f"{bloc}.actions", screen_ids, declared_permissions, known_keys, has_dynamic_js, report, in_list_scope, v04_ctx=v04_ctx)
    elif atype in {"confirm", "confirmationDialog"}:
        if not isinstance(action.get("title"), str) or not action["title"].strip():
            report.error(f"{loc}.title", f"{atype} requires non-empty string 'title'.")
        if "confirmRole" in action and action["confirmRole"] not in {"destructive", "cancel"}:
            report.error(f"{loc}.confirmRole", f"Invalid confirmRole '{action['confirmRole']}'.")
        if "onConfirm" in action:
            validate_action_or_array(action["onConfirm"], f"{loc}.onConfirm", screen_ids, declared_permissions, known_keys, has_dynamic_js, report, in_list_scope, v04_ctx=v04_ctx)
        if "onCancel" in action:
            validate_action_or_array(action["onCancel"], f"{loc}.onCancel", screen_ids, declared_permissions, known_keys, has_dynamic_js, report, in_list_scope, v04_ctx=v04_ctx)
    elif atype in {"setAuthToken", "clearAuthToken"}:
        if "tokenKey" in action and (not isinstance(action["tokenKey"], str) or not action["tokenKey"]):
            report.error(f"{loc}.tokenKey", f"{atype} 'tokenKey' must be a non-empty string.")
    elif atype in {"openUrl", "openURL"}:
        allowed_open_url_keys = {"type", "url", "fromStateKey", "fallbackUrl", "onSuccess", "onFailure"}
        for key in action:
            if key not in allowed_open_url_keys:
                report.error(f"{loc}.{key}", f"Unknown property '{key}' on '{atype}' action.")
        has_url = "url" in action
        has_from_state = "fromStateKey" in action
        if not has_url and not has_from_state:
            report.error(loc, f"{atype} requires 'url' or 'fromStateKey'.")
        if has_url:
            url_val = action.get("url")
            if not isinstance(url_val, str) or not url_val.strip():
                report.error(f"{loc}.url", f"{atype} 'url' must be a non-empty string.")
            else:
                check_template_tokens(url_val, f"{loc}.url", known_keys, has_dynamic_js, report, in_list_scope)
                check_external_url(url_val, f"{loc}.url", report)
        if has_from_state:
            state_key = action.get("fromStateKey")
            if not isinstance(state_key, str) or not state_key.strip():
                report.error(f"{loc}.fromStateKey", f"{atype} 'fromStateKey' must be a non-empty string.")
            else:
                root_key = state_key.split(".")[0]
                if not _is_known_root_key(root_key, known_keys, in_list_scope) and not has_dynamic_js:
                    report.warn(f"{loc}.fromStateKey", f"{atype} 'fromStateKey' references undeclared state key '{state_key}'.")
        if "fallbackUrl" in action:
            fb_val = action.get("fallbackUrl")
            if not isinstance(fb_val, str) or not fb_val.strip():
                report.error(f"{loc}.fallbackUrl", f"{atype} 'fallbackUrl' must be a non-empty string.")
            else:
                check_template_tokens(fb_val, f"{loc}.fallbackUrl", known_keys, has_dynamic_js, report, in_list_scope)
                check_external_url(fb_val, f"{loc}.fallbackUrl", report)
        for cb in ("onSuccess", "onFailure"):
            if cb in action:
                validate_action_or_array(
                    action[cb], f"{loc}.{cb}", screen_ids, declared_permissions, known_keys, has_dynamic_js, report, in_list_scope, v04_ctx=v04_ctx
                )
    elif atype in {"invokeAction", "callAction"}:
        name = action.get("name")
        if not isinstance(name, str) or not name.strip():
            report.error(f"{loc}.name", f"{atype} requires non-empty string 'name'.")
        elif v04_ctx is not None:
            known_macros = v04_ctx.get("action_names", set())
            if name not in known_macros and not v04_ctx.get("has_imported_actions", False):
                report.error(f"{loc}.name", f"Named action macro '{name}' is not defined in document.actions.")
        if action.get("data") is not None:
            validate_navigation_data(action["data"], f"{loc}.data", known_keys, has_dynamic_js, report, in_list_scope)
    elif atype == "prefetch":
        if "blocks" not in action:
            report.error(f"{loc}.blocks", "prefetch action requires 'blocks' array.")
        else:
            validate_block_references(action["blocks"], f"{loc}.blocks", report)
    elif atype == "custom":
        if not isinstance(action.get("name"), str) or not action["name"]:
            report.error(f"{loc}.name", "custom action requires non-empty string 'name'.")
        if "payload" in action and not isinstance(action["payload"], dict):
            report.error(f"{loc}.payload", "custom action 'payload' must be an object.")


def validate_binding(
    binding: Any,
    loc: str,
    known_keys: Set[str],
    report: ValidationReport,
) -> None:
    if not isinstance(binding, dict):
        report.error(loc, "Binding must be an object.")
        return
    btype = binding.get("type", "javascript")
    if btype not in {"javascript", "js"}:
        report.error(f"{loc}.type", f"Unknown binding type '{btype}'. Expected 'javascript'.")
        return
    inputs = binding.get("inputs", [])
    if not isinstance(inputs, list) or not all(isinstance(k, str) for k in inputs):
        report.error(f"{loc}.inputs", "Binding 'inputs' must be an array of strings.")
    elif not inputs:
        report.warn(f"{loc}.inputs", "Reactive binding has empty 'inputs'; it will only run on initial activation/reset.")
    script = binding.get("script")
    if not isinstance(script, str) or not script.strip():
        report.error(f"{loc}.script", "Binding requires non-empty 'script'.")
    else:
        if "return" not in script:
            report.warn(f"{loc}.script", "Binding script contains no 'return' statement and will have no effect.")
        validate_js_hygiene(script, f"{loc}.script", report, "reactive binding")
    if "output" in binding and (not isinstance(binding["output"], str) or not binding["output"]):
        report.error(f"{loc}.output", "Binding 'output' must be a non-empty string when provided.")


def validate_menu_actions(
    entries: Any,
    loc: str,
    screen_ids: Set[str],
    declared_permissions: Set[str],
    known_keys: Set[str],
    has_dynamic_js: bool,
    report: ValidationReport,
    in_list_scope: bool,
    is_swipe: bool = False,
    v04_ctx: Optional[Dict[str, Any]] = None,
) -> None:
    if not isinstance(entries, list):
        report.error(loc, "Expected an array of actions.")
        return
    allowed = {"label", "systemImage", "role", "action", "actions"}
    if is_swipe:
        allowed |= {"tint", "allowsFullSwipe"}
    for idx, entry in enumerate(entries):
        eloc = f"{loc}[{idx}]"
        if not isinstance(entry, dict):
            report.error(eloc, "Action entry must be an object.")
            continue
        for key in entry:
            if key not in allowed:
                report.error(f"{eloc}.{key}", f"Unknown property '{key}' on action entry.")
        if not isinstance(entry.get("label"), str) or not entry["label"]:
            report.error(f"{eloc}.label", "Action entry requires non-empty string 'label'.")
        else:
            check_template_tokens(entry["label"], f"{eloc}.label", known_keys, has_dynamic_js, report, in_list_scope)
        if "role" in entry and entry["role"] not in {"destructive", "cancel"}:
            report.error(f"{eloc}.role", f"Invalid role '{entry['role']}'.")
        if is_swipe:
            if "tint" in entry:
                validate_color(entry["tint"], f"{eloc}.tint", report, known_keys, has_dynamic_js, in_list_scope)
            if "allowsFullSwipe" in entry and not isinstance(entry["allowsFullSwipe"], bool):
                report.error(f"{eloc}.allowsFullSwipe", "'allowsFullSwipe' must be a boolean.")
        sub_actions: List[Any] = []
        if "action" in entry:
            sub_actions.append(entry["action"])
        if "actions" in entry:
            if not isinstance(entry["actions"], list):
                report.error(f"{eloc}.actions", "'actions' must be an array.")
            else:
                sub_actions.extend(entry["actions"])
        if not sub_actions:
            report.warn(eloc, "Action entry has neither 'action' nor 'actions'.")
        for sidx, sub in enumerate(sub_actions):
            validate_action(
                sub, f"{eloc}.actions[{sidx}]", screen_ids, declared_permissions, known_keys, has_dynamic_js, report, in_list_scope, v04_ctx=v04_ctx
            )


def validate_data_source(
    ds: Any,
    loc: str,
    known_keys: Set[str],
    has_dynamic_js: bool,
    report: ValidationReport,
) -> None:
    if not isinstance(ds, dict):
        report.error(loc, "dataSource must be an object.")
        return
    allowed = {"cacheKey", "idKey", "queryBind", "filterFields", "showAllWhenEmpty", "displayedItemsKey", "remote"}
    for key in ds:
        if key not in allowed:
            report.error(f"{loc}.{key}", f"Unknown dataSource property '{key}'.")
    if not isinstance(ds.get("cacheKey"), str) or not ds["cacheKey"]:
        report.error(f"{loc}.cacheKey", "dataSource requires non-empty string 'cacheKey'.")
    if "filterFields" in ds:
        if not isinstance(ds["filterFields"], list) or not all(isinstance(f, str) for f in ds["filterFields"]):
            report.error(f"{loc}.filterFields", "dataSource 'filterFields' must be an array of strings.")
    if "showAllWhenEmpty" in ds and not isinstance(ds["showAllWhenEmpty"], bool):
        report.error(f"{loc}.showAllWhenEmpty", "dataSource 'showAllWhenEmpty' must be a boolean.")
    if "remote" in ds:
        remote = ds["remote"]
        rloc = f"{loc}.remote"
        if not isinstance(remote, dict):
            report.error(rloc, "dataSource.remote must be an object.")
            return
        remote_allowed = {
            "url", "method", "headers", "queryParam", "data", "encoding",
            "debounceMs", "minQueryLength", "resultsPath", "mergeStrategy", "loadingKey", "errorKey",
        }
        for key in remote:
            if key not in remote_allowed:
                report.error(f"{rloc}.{key}", f"Unknown dataSource.remote property '{key}'.")
        url = remote.get("url")
        if not isinstance(url, str) or not url.strip():
            report.error(f"{rloc}.url", "dataSource.remote requires non-empty string 'url'.")
        else:
            check_template_tokens(url, f"{rloc}.url", known_keys, has_dynamic_js, report)
        if "method" in remote:
            m = remote["method"]
            if not isinstance(m, str) or m.upper() not in HTTP_METHODS:
                report.error(f"{rloc}.method", f"Invalid HTTP method '{m}'.")
        if "encoding" in remote and remote["encoding"] not in PARAM_ENCODINGS:
            report.error(f"{rloc}.encoding", f"Invalid encoding '{remote['encoding']}'.")
        if "headers" in remote:
            if not isinstance(remote["headers"], dict):
                report.error(f"{rloc}.headers", "headers must be a string dictionary.")
            else:
                for hk, hv in remote["headers"].items():
                    if not isinstance(hv, str):
                        report.error(f"{rloc}.headers.{hk}", "Header value must be a string.")
        if remote.get("data") is not None:
            validate_navigation_data(remote["data"], f"{rloc}.data", known_keys, has_dynamic_js, report)
        if "debounceMs" in remote and (not is_int(remote["debounceMs"]) or remote["debounceMs"] < 0):
            report.error(f"{rloc}.debounceMs", "debounceMs must be a non-negative integer.")
        if "minQueryLength" in remote and (not is_int(remote["minQueryLength"]) or remote["minQueryLength"] < 0):
            report.error(f"{rloc}.minQueryLength", "minQueryLength must be a non-negative integer.")
        if "mergeStrategy" in remote and remote["mergeStrategy"] not in MERGE_STRATEGIES:
            report.error(f"{rloc}.mergeStrategy", f"Invalid mergeStrategy '{remote['mergeStrategy']}'.")


def validate_node(
    node: Any,
    loc: str,
    styles: Set[str],
    artifacts: Set[str],
    screen_ids: Set[str],
    declared_permissions: Set[str],
    known_keys: Set[str],
    has_dynamic_js: bool,
    report: ValidationReport,
    in_list_scope: bool = False,
    v04_ctx: Optional[Dict[str, Any]] = None,
) -> None:
    if not isinstance(node, dict):
        report.error(loc, "Node must be an object.")
        return

    ntype = node.get("type")
    if ntype not in NODE_TYPES:
        report.error(f"{loc}.type", f"Unknown node type '{ntype}'.")
        return

    allowed_keys = NODE_ALLOWED_KEYS[ntype]
    for key in node:
        if key not in allowed_keys:
            report.error(f"{loc}.{key}", f"Unknown property '{key}' on '{ntype}' node.")

    has_imported_styles = bool((v04_ctx or {}).get("has_imported_styles", False))
    has_imported_artifacts = bool((v04_ctx or {}).get("has_imported_artifacts", False))

    # Shared properties
    if "style" in node:
        if not isinstance(node["style"], str):
            report.error(f"{loc}.style", "'style' must be a string.")
        elif node["style"] not in styles and not has_imported_styles:
            report.error(f"{loc}.style", f"Named style '{node['style']}' is not defined.")
    if "styles" in node:
        if not isinstance(node["styles"], list):
            report.error(f"{loc}.styles", "'styles' must be an array of style names.")
        else:
            for s in node["styles"]:
                if not isinstance(s, str):
                    report.error(f"{loc}.styles", "Each item in 'styles' must be a string.")
                elif s not in styles and not has_imported_styles:
                    report.error(f"{loc}.styles", f"Named style '{s}' is not defined.")
    if "inlineStyle" in node:
        validate_style(node["inlineStyle"], f"{loc}.inlineStyle", report, known_keys, has_dynamic_js, in_list_scope)
    if "styleWhen" in node:
        if not isinstance(node["styleWhen"], list):
            report.error(f"{loc}.styleWhen", "'styleWhen' must be an array of conditional styles.")
        else:
            for idx, cond_style in enumerate(node["styleWhen"]):
                cloc = f"{loc}.styleWhen[{idx}]"
                if not isinstance(cond_style, dict):
                    report.error(cloc, "styleWhen entry must be an object.")
                    continue
                for ck in cond_style:
                    if ck not in {"condition", "style", "styles", "inlineStyle"}:
                        report.error(f"{cloc}.{ck}", f"Unknown styleWhen property '{ck}'.")
                cond = cond_style.get("condition")
                if not isinstance(cond, str) or not cond.strip():
                    report.error(f"{cloc}.condition", "styleWhen requires non-empty string 'condition'.")
                else:
                    check_condition(cond, f"{cloc}.condition", known_keys, has_dynamic_js, report, in_list_scope)
                if "style" in cond_style:
                    if not isinstance(cond_style["style"], str):
                        report.error(f"{cloc}.style", "'style' must be a string.")
                    elif cond_style["style"] not in styles and not has_imported_styles:
                        report.error(f"{cloc}.style", f"Named style '{cond_style['style']}' is not defined.")
                if "styles" in cond_style:
                    if not isinstance(cond_style["styles"], list):
                        report.error(f"{cloc}.styles", "'styles' must be an array.")
                    else:
                        for s in cond_style["styles"]:
                            if not isinstance(s, str) or (s not in styles and not has_imported_styles):
                                report.error(f"{cloc}.styles", f"Named style '{s}' is not defined.")
                if "inlineStyle" in cond_style:
                    validate_style(
                        cond_style["inlineStyle"], f"{cloc}.inlineStyle", report, known_keys, has_dynamic_js, in_list_scope
                    )
    if "visibleWhen" in node:
        if not isinstance(node["visibleWhen"], str):
            report.error(f"{loc}.visibleWhen", "'visibleWhen' must be a string.")
        else:
            check_condition(node["visibleWhen"], f"{loc}.visibleWhen", known_keys, has_dynamic_js, report, in_list_scope)
    if "disabledWhen" in node:
        if not isinstance(node["disabledWhen"], str):
            report.error(f"{loc}.disabledWhen", "'disabledWhen' must be a string.")
        else:
            check_condition(node["disabledWhen"], f"{loc}.disabledWhen", known_keys, has_dynamic_js, report, in_list_scope)
    if "onTap" in node:
        validate_action_or_array(
            node["onTap"], f"{loc}.onTap", screen_ids, declared_permissions, known_keys, has_dynamic_js, report, in_list_scope, v04_ctx=v04_ctx
        )
    if "onRefresh" in node:
        validate_action_or_array(
            node["onRefresh"], f"{loc}.onRefresh", screen_ids, declared_permissions, known_keys, has_dynamic_js, report, in_list_scope, v04_ctx=v04_ctx
        )
    if "contextMenu" in node:
        validate_menu_actions(
            node["contextMenu"], f"{loc}.contextMenu", screen_ids, declared_permissions,
            known_keys, has_dynamic_js, report, in_list_scope, is_swipe=False, v04_ctx=v04_ctx,
        )
    if "longPressTooltip" in node:
        tooltip = node["longPressTooltip"]
        tloc = f"{loc}.longPressTooltip"
        if not isinstance(tooltip, dict):
            report.error(tloc, "longPressTooltip must be an object.")
        else:
            for tk in tooltip:
                if tk not in {"title", "actions"}:
                    report.error(f"{tloc}.{tk}", f"Unknown longPressTooltip property '{tk}'.")
            if isinstance(tooltip.get("title"), str):
                check_template_tokens(tooltip["title"], f"{tloc}.title", known_keys, has_dynamic_js, report, in_list_scope)
            if "actions" not in tooltip or not isinstance(tooltip["actions"], list) or not tooltip["actions"]:
                report.error(f"{tloc}.actions", "longPressTooltip requires a non-empty 'actions' array.")
            else:
                validate_menu_actions(
                    tooltip["actions"], f"{tloc}.actions", screen_ids, declared_permissions,
                    known_keys, has_dynamic_js, report, in_list_scope, is_swipe=False, v04_ctx=v04_ctx,
                )
    if "transition" in node:
        validate_transition(node["transition"], f"{loc}.transition", report)
    if "animation" in node:
        validate_animation(node["animation"], f"{loc}.animation", report)

    # Type-specific checks
    if ntype in {"vstack", "hstack", "zstack", "scroll"}:
        if "alignment" in node and node["alignment"] not in ALIGNMENTS:
            report.error(f"{loc}.alignment", f"Invalid alignment '{node['alignment']}'.")
        if "axis" in node and node["axis"] not in {"vertical", "horizontal"}:
            report.error(f"{loc}.axis", f"Invalid scroll axis '{node['axis']}'.")
        children = node.get("children", [])
        if not isinstance(children, list):
            report.error(f"{loc}.children", "'children' must be an array.")
        else:
            for idx, child in enumerate(children):
                validate_node(
                    child, f"{loc}.children[{idx}]", styles, artifacts, screen_ids,
                    declared_permissions, known_keys, has_dynamic_js, report, in_list_scope, v04_ctx=v04_ctx,
                )

    elif ntype == "spacer":
        if "minLength" in node and not is_number(node["minLength"]):
            report.error(f"{loc}.minLength", "'minLength' must be a number.")

    elif ntype in {"list", "table"}:
        if not node.get("itemsBind") and not node.get("dataSource"):
            report.error(loc, f"{ntype} node requires either 'itemsBind' or 'dataSource'.")
        if "dataSource" in node:
            validate_data_source(node["dataSource"], f"{loc}.dataSource", known_keys, has_dynamic_js, report)
        if "itemTemplate" not in node:
            report.error(f"{loc}.itemTemplate", f"{ntype} node requires 'itemTemplate'.")
        else:
            validate_node(
                node["itemTemplate"], f"{loc}.itemTemplate", styles, artifacts, screen_ids,
                declared_permissions, known_keys, has_dynamic_js, report, in_list_scope=True, v04_ctx=v04_ctx,
            )
        if "emptyState" in node:
            validate_node(
                node["emptyState"], f"{loc}.emptyState", styles, artifacts, screen_ids,
                declared_permissions, known_keys, has_dynamic_js, report, in_list_scope=in_list_scope, v04_ctx=v04_ctx,
            )
        if "listStyle" in node and node["listStyle"] not in LIST_STYLES:
            report.error(f"{loc}.listStyle", f"Invalid listStyle '{node['listStyle']}'.")
        if "rowSeparator" in node and node["rowSeparator"] not in ROW_SEPARATORS:
            report.error(f"{loc}.rowSeparator", f"Invalid rowSeparator '{node['rowSeparator']}'.")
        if "rowInsets" in node:
            validate_padding(node["rowInsets"], f"{loc}.rowInsets", report)
        if "rowBackground" in node:
            validate_color(node["rowBackground"], f"{loc}.rowBackground", report, known_keys, has_dynamic_js, in_list_scope=True)
        if "onItemTap" in node:
            validate_action_or_array(
                node["onItemTap"], f"{loc}.onItemTap", screen_ids, declared_permissions,
                known_keys, has_dynamic_js, report, in_list_scope=True, v04_ctx=v04_ctx,
            )
        if "leadingSwipeActions" in node:
            validate_menu_actions(
                node["leadingSwipeActions"], f"{loc}.leadingSwipeActions", screen_ids, declared_permissions,
                known_keys, has_dynamic_js, report, in_list_scope=True, is_swipe=True, v04_ctx=v04_ctx,
            )
        if "trailingSwipeActions" in node:
            validate_menu_actions(
                node["trailingSwipeActions"], f"{loc}.trailingSwipeActions", screen_ids, declared_permissions,
                known_keys, has_dynamic_js, report, in_list_scope=True, is_swipe=True, v04_ctx=v04_ctx,
            )

    elif ntype in {"drawer", "bottomSheet"}:
        if "detents" in node:
            detents = node["detents"]
            if not isinstance(detents, list) or not detents:
                report.error(f"{loc}.detents", "drawer 'detents' must be a non-empty array.")
            else:
                for idx, d in enumerate(detents):
                    if isinstance(d, str):
                        if d.strip().lower() not in DRAWER_DETENT_NAMES:
                            report.error(f"{loc}.detents[{idx}]", f"Invalid drawer detent '{d}'.")
                    elif is_number(d):
                        if not (0.15 <= d <= 0.95):
                            report.error(f"{loc}.detents[{idx}]", f"Numeric drawer detent {d} must be between 0.15 and 0.95.")
                    else:
                        report.error(f"{loc}.detents[{idx}]", "Drawer detent must be a detent name or fraction (0.15-0.95).")
        for bkey in ("dismissible", "dragIndicator", "interactiveBackground"):
            if bkey in node and not isinstance(node[bkey], bool):
                report.error(f"{loc}.{bkey}", f"drawer '{bkey}' must be a boolean.")
        if "cornerRadius" in node and (not is_number(node["cornerRadius"]) or node["cornerRadius"] < 0):
            report.error(f"{loc}.cornerRadius", "drawer 'cornerRadius' must be a non-negative number.")
        if "backgroundColor" in node:
            validate_color(node["backgroundColor"], f"{loc}.backgroundColor", report, known_keys, has_dynamic_js, in_list_scope)
        if "background" in node:
            validate_node(
                node["background"], f"{loc}.background", styles, artifacts, screen_ids,
                declared_permissions, known_keys, has_dynamic_js, report, in_list_scope, v04_ctx=v04_ctx,
            )
        if "footer" in node:
            validate_node(
                node["footer"], f"{loc}.footer", styles, artifacts, screen_ids,
                declared_permissions, known_keys, has_dynamic_js, report, in_list_scope, v04_ctx=v04_ctx,
            )
        children = node.get("children", [])
        if not isinstance(children, list):
            report.error(f"{loc}.children", "'children' must be an array.")
        else:
            for idx, child in enumerate(children):
                validate_node(
                    child, f"{loc}.children[{idx}]", styles, artifacts, screen_ids,
                    declared_permissions, known_keys, has_dynamic_js, report, in_list_scope, v04_ctx=v04_ctx,
                )

    elif ntype in {"screenSlot", "embeddedScreen", "remoteSlot"}:
        remote_url = node.get("url")
        if ntype == "remoteSlot" or (isinstance(remote_url, str) and remote_url.strip()):
            if not isinstance(remote_url, str) or not remote_url.strip():
                report.error(f"{loc}.url", "remoteSlot requires non-empty string 'url'.")
            else:
                check_template_tokens(remote_url, f"{loc}.url", known_keys, has_dynamic_js, report, in_list_scope)
            if "method" in node:
                m = node["method"]
                if not isinstance(m, str) or m.upper() not in HTTP_METHODS:
                    report.error(f"{loc}.method", f"Invalid HTTP method '{m}'.")
            if "headers" in node and (not isinstance(node["headers"], dict) or not all(isinstance(v, str) for v in node["headers"].values())):
                report.error(f"{loc}.headers", "remoteSlot 'headers' must be a string dictionary.")
            if "shell" in node:
                validate_shell_spec(
                    node["shell"], f"{loc}.shell", styles, artifacts, screen_ids, declared_permissions,
                    known_keys, has_dynamic_js, report, in_list_scope, v04_ctx=v04_ctx,
                )
            if "cacheBlockId" in node and (not isinstance(node["cacheBlockId"], str) or not node["cacheBlockId"].strip()):
                report.error(f"{loc}.cacheBlockId", "'cacheBlockId' must be a non-empty string.")
            if node.get("data") is not None:
                validate_navigation_data(node["data"], f"{loc}.data", known_keys, has_dynamic_js, report, in_list_scope)
        else:
            sid = node.get("screenId")
            sid_bind = node.get("screenIdBind")
            if not sid and not sid_bind:
                report.error(loc, f"{ntype} requires 'screenId', 'screenIdBind', or remote 'url'.")
            if sid is not None:
                if not isinstance(sid, str) or not sid:
                    report.error(f"{loc}.screenId", "'screenId' must be a non-empty string.")
                elif sid not in screen_ids and not (v04_ctx or {}).get("allow_external_screens", False):
                    report.error(f"{loc}.screenId", f"Screen '{sid}' does not exist in document.screens.")
            if sid_bind is not None and (not isinstance(sid_bind, str) or not sid_bind):
                report.error(f"{loc}.screenIdBind", "'screenIdBind' must be a non-empty string.")
            if node.get("data") is not None:
                validate_navigation_data(node["data"], f"{loc}.data", known_keys, has_dynamic_js, report, in_list_scope)

    elif ntype in {"tabs", "tabView"}:
        if "selectionBind" in node and (not isinstance(node["selectionBind"], str) or not node["selectionBind"]):
            report.error(f"{loc}.selectionBind", "tabs 'selectionBind' must be a non-empty string.")
        tabs = node.get("tabs")
        if not isinstance(tabs, list) or not tabs:
            report.error(f"{loc}.tabs", "tabs node requires a non-empty 'tabs' array.")
        else:
            tab_allowed = {
                "id", "title", "systemImage", "badge", "badgeBind",
                "screenId", "url", "method", "headers", "shell", "cacheBlockId", "node", "data",
            }
            for tidx, tab in enumerate(tabs):
                tloc = f"{loc}.tabs[{tidx}]"
                if not isinstance(tab, dict):
                    report.error(tloc, "Tab item must be an object.")
                    continue
                for tk in tab:
                    if tk not in tab_allowed:
                        report.error(f"{tloc}.{tk}", f"Unknown tab property '{tk}'.")
                if not isinstance(tab.get("id"), str) or not tab["id"].strip():
                    report.error(f"{tloc}.id", "Tab item requires non-empty string 'id'.")
                if not isinstance(tab.get("title"), str) or not tab["title"].strip():
                    report.error(f"{tloc}.title", "Tab item requires non-empty string 'title'.")
                if not tab.get("screenId") and not tab.get("url") and not tab.get("node"):
                    report.error(tloc, "Tab item requires one of 'screenId', 'url', or 'node'.")
                if "screenId" in tab:
                    if not isinstance(tab["screenId"], str) or not tab["screenId"].strip():
                        report.error(f"{tloc}.screenId", "Tab 'screenId' must be a non-empty string.")
                    elif tab["screenId"] not in screen_ids and not (v04_ctx or {}).get("allow_external_screens", False):
                        report.error(f"{tloc}.screenId", f"Tab screenId '{tab['screenId']}' does not exist in document.screens.")
                if "shell" in tab:
                    validate_shell_spec(
                        tab["shell"], f"{tloc}.shell", styles, artifacts, screen_ids, declared_permissions,
                        known_keys, has_dynamic_js, report, in_list_scope, v04_ctx=v04_ctx,
                    )
                if "node" in tab:
                    validate_node(
                        tab["node"], f"{tloc}.node", styles, artifacts, screen_ids, declared_permissions,
                        known_keys, has_dynamic_js, report, in_list_scope, v04_ctx=v04_ctx,
                    )
                if tab.get("data") is not None:
                    validate_navigation_data(tab["data"], f"{tloc}.data", known_keys, has_dynamic_js, report, in_list_scope)

    elif ntype in {"blockRef", "componentRef"}:
        ref_id = node.get("ref")
        if not isinstance(ref_id, str) or not ref_id.strip():
            report.error(f"{loc}.ref", f"{ntype} requires non-empty string 'ref'.")
        elif v04_ctx is not None and "{{" not in ref_id:
            known_blocks = v04_ctx.get("block_ids", set())
            if ref_id not in known_blocks and not v04_ctx.get("has_imported_nodes", False):
                report.error(f"{loc}.ref", f"Node block '{ref_id}' is not defined in document.blocks or imports.")
        if "props" in node and not isinstance(node["props"], dict):
            report.error(f"{loc}.props", f"{ntype} 'props' must be an object.")
        if "fallback" in node:
            validate_node(
                node["fallback"], f"{loc}.fallback", styles, artifacts, screen_ids, declared_permissions,
                known_keys, has_dynamic_js, report, in_list_scope, v04_ctx=v04_ctx,
            )

    elif ntype in {"skeleton", "shimmer"}:
        if "shape" in node and node["shape"] not in SKELETON_SHAPES:
            report.error(f"{loc}.shape", f"Invalid skeleton shape '{node['shape']}'.")
        if "lines" in node and (not is_int(node["lines"]) or node["lines"] < 1):
            report.error(f"{loc}.lines", "skeleton 'lines' must be a positive integer.")
        for nkey in ("lineSpacing", "width", "height", "cornerRadius"):
            if nkey in node and (not is_number(node[nkey]) or node[nkey] < 0):
                report.error(f"{loc}.{nkey}", f"skeleton '{nkey}' must be a non-negative number.")

    elif ntype == "text":
        if not isinstance(node.get("text"), str):
            report.error(f"{loc}.text", "text node requires string 'text'.")
        else:
            check_template_tokens(node["text"], f"{loc}.text", known_keys, has_dynamic_js, report, in_list_scope)
        if "multilineAlignment" in node and node["multilineAlignment"] not in ALIGNMENTS:
            report.error(f"{loc}.multilineAlignment", f"Invalid multilineAlignment '{node['multilineAlignment']}'.")

    elif ntype == "image":
        has_src = any(isinstance(node.get(k), str) and node.get(k) for k in ("artifactId", "systemName", "url"))
        if not has_src:
            report.error(loc, "image node requires one of 'artifactId', 'systemName', or 'url'.")
        if "artifactId" in node and node["artifactId"] not in artifacts and not has_imported_artifacts:
            report.error(f"{loc}.artifactId", f"Artifact '{node['artifactId']}' is not defined.")
        if isinstance(node.get("url"), str):
            check_template_tokens(node["url"], f"{loc}.url", known_keys, has_dynamic_js, report, in_list_scope)
            check_external_url(node["url"], f"{loc}.url", report)
        if isinstance(node.get("systemName"), str):
            check_template_tokens(node["systemName"], f"{loc}.systemName", known_keys, has_dynamic_js, report, in_list_scope)
        if "contentMode" in node and node["contentMode"] not in {"fit", "fill"}:
            report.error(f"{loc}.contentMode", f"Invalid contentMode '{node['contentMode']}'.")
        if "renderingMode" in node and node["renderingMode"] not in {"original", "template"}:
            report.error(f"{loc}.renderingMode", f"Invalid renderingMode '{node['renderingMode']}'.")

    elif ntype == "button":
        if not isinstance(node.get("label"), str):
            report.error(f"{loc}.label", "button node requires string 'label'.")
        else:
            check_template_tokens(node["label"], f"{loc}.label", known_keys, has_dynamic_js, report, in_list_scope)
        if "role" in node and node["role"] not in {"destructive", "cancel"}:
            report.error(f"{loc}.role", f"Invalid button role '{node['role']}'.")
        if "action" in node:
            validate_action(
                node["action"], f"{loc}.action", screen_ids, declared_permissions, known_keys, has_dynamic_js, report, in_list_scope, v04_ctx=v04_ctx
            )
        if "actions" in node:
            if not isinstance(node["actions"], list):
                report.error(f"{loc}.actions", "'actions' must be an array.")
            else:
                for idx, act in enumerate(node["actions"]):
                    validate_action(
                        act, f"{loc}.actions[{idx}]", screen_ids, declared_permissions,
                        known_keys, has_dynamic_js, report, in_list_scope, v04_ctx=v04_ctx,
                    )
        if "action" not in node and "actions" not in node:
            report.warn(loc, "button node has neither 'action' nor 'actions'.")

    elif ntype in {"progressView", "progress"}:
        if isinstance(node.get("label"), str):
            check_template_tokens(node["label"], f"{loc}.label", known_keys, has_dynamic_js, report, in_list_scope)
        if "value" in node and not is_number(node["value"]):
            report.error(f"{loc}.value", "progressView 'value' must be a number.")
        if "total" in node and (not is_number(node["total"]) or node["total"] <= 0):
            report.error(f"{loc}.total", "progressView 'total' must be a positive number.")
        if "progressStyle" in node and node["progressStyle"] not in PROGRESS_STYLES:
            report.error(f"{loc}.progressStyle", f"Invalid progressStyle '{node['progressStyle']}'.")
        if "tint" in node:
            validate_color(node["tint"], f"{loc}.tint", report, known_keys, has_dynamic_js, in_list_scope)

    elif ntype == "toggle":
        if not isinstance(node.get("bind"), str) or not node["bind"]:
            report.error(f"{loc}.bind", "toggle node requires non-empty string 'bind'.")
        if isinstance(node.get("label"), str):
            check_template_tokens(node["label"], f"{loc}.label", known_keys, has_dynamic_js, report, in_list_scope)
        if "toggleStyle" in node and node["toggleStyle"] not in {"automatic", "switch", "button"}:
            report.error(f"{loc}.toggleStyle", f"Invalid toggleStyle '{node['toggleStyle']}'.")

    elif ntype == "textField":
        if not isinstance(node.get("bind"), str) or not node["bind"]:
            report.error(f"{loc}.bind", "textField node requires non-empty string 'bind'.")
        for field in ("placeholder", "label"):
            if isinstance(node.get(field), str):
                check_template_tokens(node[field], f"{loc}.{field}", known_keys, has_dynamic_js, report, in_list_scope)
        if "keyboardType" in node and node["keyboardType"] not in {"default", "email", "number", "decimal", "url", "phone"}:
            report.error(f"{loc}.keyboardType", f"Invalid keyboardType '{node['keyboardType']}'.")
        if "autocapitalization" in node and node["autocapitalization"] not in {"sentences", "words", "characters", "never"}:
            report.error(f"{loc}.autocapitalization", f"Invalid autocapitalization '{node['autocapitalization']}'.")
        if "textFieldStyle" in node and node["textFieldStyle"] not in {"automatic", "plain", "roundedBorder"}:
            report.error(f"{loc}.textFieldStyle", f"Invalid textFieldStyle '{node['textFieldStyle']}'.")
        if "submitLabel" in node and node["submitLabel"] not in {"done", "go", "send", "search", "next", "continue", "return"}:
            report.error(f"{loc}.submitLabel", f"Invalid submitLabel '{node['submitLabel']}'.")
        for bkey in ("autoFocus", "clearButton"):
            if bkey in node and not isinstance(node[bkey], bool):
                report.error(f"{loc}.{bkey}", f"textField '{bkey}' must be a boolean.")
        if "onSubmit" in node:
            validate_action_or_array(
                node["onSubmit"], f"{loc}.onSubmit", screen_ids, declared_permissions,
                known_keys, has_dynamic_js, report, in_list_scope, v04_ctx=v04_ctx,
            )

    elif ntype in {"textArea", "textarea"}:
        if not isinstance(node.get("bind"), str) or not node["bind"]:
            report.error(f"{loc}.bind", "textArea node requires non-empty string 'bind'.")
        if isinstance(node.get("placeholder"), str):
            check_template_tokens(node["placeholder"], f"{loc}.placeholder", known_keys, has_dynamic_js, report, in_list_scope)

    elif ntype == "picker":
        if not isinstance(node.get("bind"), str) or not node["bind"]:
            report.error(f"{loc}.bind", "picker node requires non-empty string 'bind'.")
        if "options" not in node and "optionsBind" not in node:
            report.error(loc, "picker node requires 'options' or 'optionsBind'.")
        if "options" in node:
            if not isinstance(node["options"], list):
                report.error(f"{loc}.options", "picker 'options' must be an array.")
            else:
                for idx, opt in enumerate(node["options"]):
                    if isinstance(opt, str):
                        continue
                    elif isinstance(opt, dict):
                        if "value" not in opt and "label" not in opt:
                            report.error(f"{loc}.options[{idx}]", "picker option object requires 'value' or 'label'.")
                    else:
                        report.error(f"{loc}.options[{idx}]", "picker option must be a string or object.")
        if "optionsBind" in node and (not isinstance(node["optionsBind"], str) or not node["optionsBind"]):
            report.error(f"{loc}.optionsBind", "picker 'optionsBind' must be a non-empty string.")
        if "pickerStyle" in node and node["pickerStyle"] not in {"automatic", "menu", "segmented", "wheel", "inline"}:
            report.error(f"{loc}.pickerStyle", f"Invalid pickerStyle '{node['pickerStyle']}'.")
        if node.get("pickerStyle") == "segmented" and node.get("placeholder"):
            report.warn(f"{loc}.placeholder", "Avoid 'placeholder' on segmented pickers; it adds a blank segment.")
        for field in ("label", "placeholder"):
            if isinstance(node.get(field), str):
                check_template_tokens(node[field], f"{loc}.{field}", known_keys, has_dynamic_js, report, in_list_scope)

    elif ntype == "datePicker":
        if not isinstance(node.get("bind"), str) or not node["bind"]:
            report.error(f"{loc}.bind", "datePicker node requires non-empty string 'bind'.")
        if "displayedComponents" in node:
            comps = node["displayedComponents"]
            if not isinstance(comps, list) or not all(c in {"date", "hourAndMinute", "time"} for c in comps):
                report.error(f"{loc}.displayedComponents", "Invalid displayedComponents.")
        if "datePickerStyle" in node and node["datePickerStyle"] not in {"automatic", "compact", "graphical", "wheel"}:
            report.error(f"{loc}.datePickerStyle", f"Invalid datePickerStyle '{node['datePickerStyle']}'.")

    elif ntype == "slider":
        if not isinstance(node.get("bind"), str) or not node["bind"]:
            report.error(f"{loc}.bind", "slider node requires non-empty string 'bind'.")

    elif ntype == "link":
        if not isinstance(node.get("label"), str):
            report.error(f"{loc}.label", "link node requires string 'label'.")
        else:
            check_template_tokens(node["label"], f"{loc}.label", known_keys, has_dynamic_js, report, in_list_scope)
        if not node.get("url") and not node.get("artifactId"):
            report.error(loc, "link node requires 'url' or 'artifactId'.")
        if "artifactId" in node and node["artifactId"] not in artifacts and not has_imported_artifacts:
            report.error(f"{loc}.artifactId", f"Artifact '{node['artifactId']}' is not defined.")
        if isinstance(node.get("url"), str):
            check_template_tokens(node["url"], f"{loc}.url", known_keys, has_dynamic_js, report, in_list_scope)
            check_external_url(node["url"], f"{loc}.url", report)

    elif ntype == "map":
        if "mapStyle" in node and node["mapStyle"] not in {"standard", "imagery", "hybrid"}:
            report.error(f"{loc}.mapStyle", f"Invalid mapStyle '{node['mapStyle']}'.")
        if "cameraMode" in node and node["cameraMode"] not in MAP_CAMERA_MODES:
            report.error(f"{loc}.cameraMode", f"Invalid cameraMode '{node['cameraMode']}'.")
        if "interactionModes" in node:
            modes = node["interactionModes"]
            if not isinstance(modes, list) or not all(m in {"pan", "zoom", "rotate", "pitch", "all", "none"} for m in modes):
                report.error(f"{loc}.interactionModes", "Invalid map interactionModes.")
        if (node.get("showsUserLocation") is True or node.get("cameraMode") == "followUser") and "locationWhenInUse" not in declared_permissions:
            report.error(
                loc,
                "map with showsUserLocation/followUser requires declaring 'locationWhenInUse' in top-level 'document.permissions'.",
            )
        if "markers" in node:
            if not isinstance(node["markers"], list):
                report.error(f"{loc}.markers", "markers must be an array.")
            else:
                for idx, marker in enumerate(node["markers"]):
                    mloc = f"{loc}.markers[{idx}]"
                    if not isinstance(marker, dict):
                        report.error(mloc, "Marker must be an object.")
                        continue
                    for req in ("title", "latitude", "longitude"):
                        if req not in marker:
                            report.error(f"{mloc}.{req}", f"Marker requires '{req}'.")
                    if "style" in marker and marker["style"] not in MAP_MARKER_STYLES:
                        report.error(f"{mloc}.style", f"Invalid marker style '{marker['style']}'.")
                    if "tint" in marker:
                        validate_color(marker["tint"], f"{mloc}.tint", report, known_keys, has_dynamic_js, in_list_scope)
        if "polylines" in node:
            if not isinstance(node["polylines"], list):
                report.error(f"{loc}.polylines", "polylines must be an array.")
            else:
                for idx, line in enumerate(node["polylines"]):
                    ploc = f"{loc}.polylines[{idx}]"
                    if not isinstance(line, dict):
                        report.error(ploc, "Polyline must be an object.")
                        continue
                    coords = line.get("coordinates")
                    if not isinstance(coords, list) or len(coords) < 2:
                        report.error(f"{ploc}.coordinates", "Polyline requires at least 2 coordinates.")
                    else:
                        for cidx, coord in enumerate(coords):
                            if not isinstance(coord, dict) or not is_number(coord.get("latitude")) or not is_number(coord.get("longitude")):
                                report.error(f"{ploc}.coordinates[{cidx}]", "Coordinate requires numeric 'latitude' and 'longitude'.")
                    if "color" in line:
                        validate_color(line["color"], f"{ploc}.color", report, known_keys, has_dynamic_js, in_list_scope)
                    if "lineWidth" in line and (not is_number(line["lineWidth"]) or line["lineWidth"] <= 0):
                        report.error(f"{ploc}.lineWidth", "Polyline 'lineWidth' must be a positive number.")

    elif ntype in {"webView", "webview"}:
        if not node.get("url") and not node.get("artifactId"):
            report.error(loc, "webView node requires 'url' or 'artifactId'.")
        if "artifactId" in node and node["artifactId"] not in artifacts and not has_imported_artifacts:
            report.error(f"{loc}.artifactId", f"Artifact '{node['artifactId']}' is not defined.")
        if isinstance(node.get("url"), str):
            check_template_tokens(node["url"], f"{loc}.url", known_keys, has_dynamic_js, report, in_list_scope)
            check_external_url(node["url"], f"{loc}.url", report)


def validate_lifecycle(
    lifecycle: Any,
    loc: str,
    screen_ids: Set[str],
    declared_permissions: Set[str],
    known_keys: Set[str],
    has_dynamic_js: bool,
    report: ValidationReport,
    v04_ctx: Optional[Dict[str, Any]] = None,
) -> None:
    if not isinstance(lifecycle, dict):
        report.error(loc, "lifecycle must be an object.")
        return
    for key in lifecycle:
        if key not in {"onMount", "willActivate", "willDeactivate"}:
            report.error(f"{loc}.{key}", f"Unknown lifecycle hook '{key}'.")
    for hook in ("onMount", "willActivate", "willDeactivate"):
        if hook not in lifecycle:
            continue
        validate_action_or_array(
            lifecycle[hook], f"{loc}.{hook}", screen_ids, declared_permissions, known_keys, has_dynamic_js, report, v04_ctx=v04_ctx
        )


def validate_mock_services(endpoints: Any, loc: str, report: ValidationReport) -> None:
    if not isinstance(endpoints, list):
        report.error(loc, "'mockServices' must be an array.")
        return
    allowed = {"id", "method", "host", "pathPattern", "delayMs", "script"}
    for idx, ep in enumerate(endpoints):
        eloc = f"{loc}[{idx}]"
        if not isinstance(ep, dict):
            report.error(eloc, "Mock service endpoint must be an object.")
            continue
        for key in ep:
            if key not in allowed:
                report.error(f"{eloc}.{key}", f"Unknown mockServices property '{key}'.")
        if "method" in ep:
            m = ep["method"]
            if not isinstance(m, str) or m.upper() not in HTTP_METHODS:
                report.error(f"{eloc}.method", f"Invalid HTTP method '{m}'.")
        if not isinstance(ep.get("pathPattern"), str) or not ep["pathPattern"].strip():
            report.error(f"{eloc}.pathPattern", "Mock service endpoint requires non-empty string 'pathPattern'.")
        if "delayMs" in ep and (not is_int(ep["delayMs"]) or ep["delayMs"] < 0):
            report.error(f"{eloc}.delayMs", "Mock service 'delayMs' must be a non-negative integer.")
        script = ep.get("script")
        if not isinstance(script, str) or not script.strip():
            report.error(f"{eloc}.script", "Mock service endpoint requires non-empty 'script'.")
        else:
            validate_js_hygiene(script, f"{eloc}.script", report, "mockServices handler")


def validate_permissions(permissions: Any, loc: str, report: ValidationReport) -> Set[str]:
    declared: Set[str] = set()
    if not isinstance(permissions, list):
        report.error(loc, "'permissions' must be an array.")
        return declared
    for idx, decl in enumerate(permissions):
        dloc = f"{loc}[{idx}]"
        if not isinstance(decl, dict):
            report.error(dloc, "Permission declaration must be an object.")
            continue
        for key in decl:
            if key not in {"type", "purpose"}:
                report.error(f"{dloc}.{key}", f"Unknown permission property '{key}'.")
        ptype = decl.get("type")
        if not isinstance(ptype, str) or ptype not in PERMISSION_TYPES:
            report.error(f"{dloc}.type", f"Invalid permission type '{ptype}'. Expected 'locationWhenInUse'.")
        else:
            declared.add(normalize_permission(ptype))
        if not isinstance(decl.get("purpose"), str) or not decl["purpose"].strip():
            report.error(f"{dloc}.purpose", "Permission declaration requires non-empty string 'purpose'.")
    return declared


def _extract_block_ref_meta(refs: Any) -> Dict[str, Any]:
    meta: Dict[str, Any] = {
        "screen_ids": set(),
        "node_ids": set(),
        "has_styles": False,
        "has_artifacts": False,
        "has_actions": False,
        "has_nodes": False,
    }
    if not isinstance(refs, list):
        return meta
    for ref in refs:
        if not isinstance(ref, dict):
            continue
        kind = ref.get("kind")
        rid = ref.get("id")
        if kind == "styles":
            meta["has_styles"] = True
        elif kind == "artifacts":
            meta["has_artifacts"] = True
        elif kind == "actions":
            meta["has_actions"] = True
        elif kind == "node":
            meta["has_nodes"] = True
            if isinstance(rid, str) and rid.strip():
                meta["node_ids"].add(rid)
        elif kind == "screen":
            if isinstance(rid, str) and rid.strip():
                meta["screen_ids"].add(rid)
    return meta


def _validate_screen_body(
    screen: Dict[str, Any],
    sloc: str,
    base_styles: Set[str],
    base_artifacts: Set[str],
    screen_ids: Set[str],
    declared_permissions: Set[str],
    base_v04_ctx: Dict[str, Any],
    report: ValidationReport,
) -> None:
    allowed_screen_keys = {
        "title", "navigationBarDisplayMode", "overlayOptions",
        "state", "styles", "artifacts", "lifecycle", "bindings",
        "imports", "prefetch", "refresh", "root",
    }
    for skey in screen:
        if skey not in allowed_screen_keys:
            report.warn(f"{sloc}.{skey}", f"Unknown screen property '{skey}' will be ignored by the runtime.")
    if "root" not in screen:
        report.error(f"{sloc}.root", "Screen requires 'root' node.")
    if "navigationBarDisplayMode" in screen and screen["navigationBarDisplayMode"] not in NAV_BAR_DISPLAY_MODES:
        report.error(
            f"{sloc}.navigationBarDisplayMode",
            f"Invalid navigationBarDisplayMode '{screen['navigationBarDisplayMode']}'.",
        )
    if "overlayOptions" in screen:
        validate_overlay_options(screen["overlayOptions"], f"{sloc}.overlayOptions", report)

    if "imports" in screen:
        validate_block_references(screen["imports"], f"{sloc}.imports", report)
    if "prefetch" in screen:
        validate_block_references(screen["prefetch"], f"{sloc}.prefetch", report)

    screen_imp = _extract_block_ref_meta(screen.get("imports"))
    screen_pre = _extract_block_ref_meta(screen.get("prefetch"))

    screen_styles = screen.get("styles", {})
    if not isinstance(screen_styles, dict):
        report.error(f"{sloc}.styles", "'styles' must be an object.")
        screen_styles = {}
    for sname, sstyle in screen_styles.items():
        validate_style(sstyle, f"{sloc}.styles.{sname}", report)

    screen_artifacts = screen.get("artifacts", {})
    if not isinstance(screen_artifacts, dict):
        report.error(f"{sloc}.artifacts", "'artifacts' must be an object.")
        screen_artifacts = {}
    for aname, aobj in screen_artifacts.items():
        validate_artifact(aobj, f"{sloc}.artifacts.{aname}", report)

    screen_state = screen.get("state", {})
    if not isinstance(screen_state, dict):
        report.error(f"{sloc}.state", "'state' must be an object.")
        screen_state = {}

    screen_bindings = screen.get("bindings", [])
    if not isinstance(screen_bindings, list):
        report.error(f"{sloc}.bindings", "'bindings' must be an array.")
        screen_bindings = []

    merged_styles = base_styles | set(screen_styles.keys())
    merged_artifacts = base_artifacts | set(screen_artifacts.keys())
    merged_screen_ids = screen_ids | screen_imp["screen_ids"] | screen_pre["screen_ids"]

    s_known, s_dynamic_js = collect_written_state_keys(
        screen_state, screen_bindings, screen.get("lifecycle"), screen.get("root")
    )
    if "refresh" in screen and screen["refresh"] is not None:
        s_dynamic_js = True
        validate_refresh_policy(screen["refresh"], f"{sloc}.refresh", s_known, s_dynamic_js, report)

    screen_v04_ctx = dict(base_v04_ctx)
    screen_v04_ctx["styles"] = merged_styles
    screen_v04_ctx["artifacts"] = merged_artifacts
    screen_v04_ctx["block_ids"] = set(base_v04_ctx.get("block_ids", set())) | screen_imp["node_ids"] | screen_pre["node_ids"]
    screen_v04_ctx["has_imported_styles"] = bool(base_v04_ctx.get("has_imported_styles")) or screen_imp["has_styles"] or screen_pre["has_styles"]
    screen_v04_ctx["has_imported_artifacts"] = bool(base_v04_ctx.get("has_imported_artifacts")) or screen_imp["has_artifacts"] or screen_pre["has_artifacts"]
    screen_v04_ctx["has_imported_actions"] = bool(base_v04_ctx.get("has_imported_actions")) or screen_imp["has_actions"] or screen_pre["has_actions"]
    screen_v04_ctx["has_imported_nodes"] = bool(base_v04_ctx.get("has_imported_nodes")) or screen_imp["has_nodes"] or screen_pre["has_nodes"]

    for idx, binding in enumerate(screen_bindings):
        validate_binding(binding, f"{sloc}.bindings[{idx}]", s_known, report)
    if "lifecycle" in screen:
        validate_lifecycle(
            screen["lifecycle"], f"{sloc}.lifecycle", merged_screen_ids, declared_permissions, s_known, s_dynamic_js, report, v04_ctx=screen_v04_ctx
        )
    if "root" in screen:
        validate_node(
            screen["root"], f"{sloc}.root",
            merged_styles, merged_artifacts,
            merged_screen_ids, declared_permissions, s_known, s_dynamic_js, report, v04_ctx=screen_v04_ctx,
        )


def validate_document(doc: Any, report: ValidationReport) -> None:
    if not isinstance(doc, dict):
        report.error("$", "Payload root must be a JSON object.")
        return

    allowed_top_keys = {
        "schemaVersion", "id", "title", "description", "icon",
        "navigationBarDisplayMode", "overlayOptions",
        "state", "appState", "persistedAppStateKeys",
        "styles", "artifacts", "blocks", "actions",
        "imports", "prefetch", "refresh", "networkDomains",
        "lifecycle", "bindings", "screens",
        "mockServices", "mockServerState", "permissions", "root",
    }
    for key in doc:
        if key not in allowed_top_keys:
            report.warn(f"$.{key}", f"Unknown top-level key '{key}' will be ignored by the runtime.")

    version = doc.get("schemaVersion")
    if version not in SUPPORTED_SCHEMA_VERSIONS:
        report.error("$.schemaVersion", f"Expected schemaVersion in {sorted(SUPPORTED_SCHEMA_VERSIONS)}, found '{version}'.")
    if not isinstance(doc.get("title"), str) or not doc["title"].strip():
        report.error("$.title", "Document requires non-empty string 'title'.")
    if "root" not in doc:
        report.error("$.root", "Document requires 'root' node.")

    if "navigationBarDisplayMode" in doc and doc["navigationBarDisplayMode"] not in NAV_BAR_DISPLAY_MODES:
        report.error("$.navigationBarDisplayMode", f"Invalid navigationBarDisplayMode '{doc['navigationBarDisplayMode']}'.")
    if "overlayOptions" in doc:
        validate_overlay_options(doc["overlayOptions"], "$.overlayOptions", report)

    if "networkDomains" in doc:
        nd = doc["networkDomains"]
        if not isinstance(nd, list) or not all(isinstance(d, str) and d.strip() for d in nd):
            report.error("$.networkDomains", "'networkDomains' must be an array of non-empty domain strings.")

    if "imports" in doc:
        validate_block_references(doc["imports"], "$.imports", report)
    if "prefetch" in doc:
        validate_block_references(doc["prefetch"], "$.prefetch", report)

    doc_imp = _extract_block_ref_meta(doc.get("imports"))
    doc_pre = _extract_block_ref_meta(doc.get("prefetch"))

    if "appState" in doc and not isinstance(doc["appState"], dict):
        report.error("$.appState", "'appState' must be an object.")
    if "persistedAppStateKeys" in doc:
        pkeys = doc["persistedAppStateKeys"]
        if not isinstance(pkeys, list) or not all(isinstance(k, str) and k for k in pkeys):
            report.error("$.persistedAppStateKeys", "'persistedAppStateKeys' must be an array of non-empty strings.")
        elif pkeys and (not isinstance(doc.get("id"), str) or not doc["id"].strip()):
            report.warn("$.id", "Documents using 'persistedAppStateKeys' should define a stable top-level 'id'.")

    declared_permissions: Set[str] = set()
    if "permissions" in doc:
        declared_permissions = validate_permissions(doc["permissions"], "$.permissions", report)
        if declared_permissions and (not isinstance(doc.get("id"), str) or not doc["id"].strip()):
            report.warn("$.id", "Documents declaring 'permissions' should define a stable top-level 'id'.")

    if "mockServices" in doc:
        validate_mock_services(doc["mockServices"], "$.mockServices", report)
    if "mockServerState" in doc and not isinstance(doc["mockServerState"], dict):
        report.error("$.mockServerState", "'mockServerState' must be an object.")

    styles_dict = doc.get("styles", {})
    if not isinstance(styles_dict, dict):
        report.error("$.styles", "'styles' must be an object.")
        styles_dict = {}
    for name, style in styles_dict.items():
        validate_style(style, f"$.styles.{name}", report)

    artifacts_dict = doc.get("artifacts", {})
    if not isinstance(artifacts_dict, dict):
        report.error("$.artifacts", "'artifacts' must be an object.")
        artifacts_dict = {}
    for name, artifact in artifacts_dict.items():
        validate_artifact(artifact, f"$.artifacts.{name}", report)

    blocks_dict = doc.get("blocks", {})
    if not isinstance(blocks_dict, dict):
        report.error("$.blocks", "'blocks' must be an object mapping blockId to AGUINode.")
        blocks_dict = {}

    actions_dict = doc.get("actions", {})
    if not isinstance(actions_dict, dict):
        report.error("$.actions", "'actions' must be an object mapping action name to action or array of actions.")
        actions_dict = {}

    screens_dict = doc.get("screens", {})
    if not isinstance(screens_dict, dict):
        report.error("$.screens", "'screens' must be an object.")
        screens_dict = {}

    # Collect screen IDs from document.screens plus document/screen imports & prefetch
    screen_ids = set(screens_dict.keys()) | doc_imp["screen_ids"] | doc_pre["screen_ids"]
    for s_obj in screens_dict.values():
        if isinstance(s_obj, dict):
            screen_ids |= _extract_block_ref_meta(s_obj.get("imports"))["screen_ids"]
            screen_ids |= _extract_block_ref_meta(s_obj.get("prefetch"))["screen_ids"]

    base_v04_ctx: Dict[str, Any] = {
        "schema_version": version,
        "styles": set(styles_dict.keys()),
        "artifacts": set(artifacts_dict.keys()),
        "block_ids": set(blocks_dict.keys()) | doc_imp["node_ids"] | doc_pre["node_ids"],
        "action_names": set(actions_dict.keys()),
        "has_imported_styles": doc_imp["has_styles"] or doc_pre["has_styles"],
        "has_imported_artifacts": doc_imp["has_artifacts"] or doc_pre["has_artifacts"],
        "has_imported_actions": doc_imp["has_actions"] or doc_pre["has_actions"],
        "has_imported_nodes": doc_imp["has_nodes"] or doc_pre["has_nodes"],
        "allow_external_screens": False,
    }

    # Validate reusable document.blocks and document.actions
    for bid, bnode in blocks_dict.items():
        validate_node(
            bnode, f"$.blocks.{bid}",
            set(styles_dict.keys()), set(artifacts_dict.keys()),
            screen_ids, declared_permissions, set(), True, report, v04_ctx=base_v04_ctx,
        )
    for aname, aentry in actions_dict.items():
        validate_action_or_array(
            aentry, f"$.actions.{aname}",
            screen_ids, declared_permissions, set(), True, report, v04_ctx=base_v04_ctx,
        )

    # Validate root screen
    root_state = doc.get("state", {})
    if not isinstance(root_state, dict):
        report.error("$.state", "'state' must be an object.")
        root_state = {}
    root_bindings = doc.get("bindings", [])
    if not isinstance(root_bindings, list):
        report.error("$.bindings", "'bindings' must be an array.")
        root_bindings = []

    root_known, root_dynamic_js = collect_written_state_keys(
        root_state, root_bindings, doc.get("lifecycle"), doc.get("root")
    )
    if "refresh" in doc and doc["refresh"] is not None:
        root_dynamic_js = True
        validate_refresh_policy(doc["refresh"], "$.refresh", root_known, root_dynamic_js, report)

    for idx, binding in enumerate(root_bindings):
        validate_binding(binding, f"$.bindings[{idx}]", root_known, report)
    if "lifecycle" in doc:
        validate_lifecycle(
            doc["lifecycle"], "$.lifecycle", screen_ids, declared_permissions, root_known, root_dynamic_js, report, v04_ctx=base_v04_ctx
        )
    if "root" in doc:
        validate_node(
            doc["root"], "$.root",
            set(styles_dict.keys()), set(artifacts_dict.keys()),
            screen_ids, declared_permissions, root_known, root_dynamic_js, report, v04_ctx=base_v04_ctx,
        )

    # Validate embedded screens
    for sid, screen in screens_dict.items():
        sloc = f"$.screens.{sid}"
        if not isinstance(screen, dict):
            report.error(sloc, "Screen must be an object.")
            continue
        _validate_screen_body(
            screen, sloc, set(styles_dict.keys()), set(artifacts_dict.keys()),
            screen_ids, declared_permissions, base_v04_ctx, report,
        )


def _external_fragment_ctx() -> Dict[str, Any]:
    return {
        "schema_version": "0.4",
        "styles": set(),
        "artifacts": set(),
        "block_ids": set(),
        "action_names": set(),
        "has_imported_styles": True,
        "has_imported_artifacts": True,
        "has_imported_actions": True,
        "has_imported_nodes": True,
        "allow_external_screens": True,
    }


def validate_screen_fragment(screen: Any, report: ValidationReport, loc: str = "$") -> None:
    if not isinstance(screen, dict):
        report.error(loc, "Screen fragment must be a JSON object.")
        return
    ctx = _external_fragment_ctx()
    _validate_screen_body(screen, loc, set(), set(), set(), {"locationWhenInUse"}, ctx, report)


def _detect_block_kind(obj: Dict[str, Any]) -> Optional[str]:
    declared = obj.get("kind")
    if isinstance(declared, str) and declared in BLOCK_KINDS:
        return declared
    for k in ("styles", "artifacts", "actions", "node", "screen"):
        if k in obj and isinstance(obj[k], dict):
            return k
    if "root" in obj and isinstance(obj["root"], dict):
        return "screen"
    if isinstance(obj.get("type"), str) and obj["type"] in NODE_TYPES:
        return "node"
    # Direct map heuristic: artifacts have kind+source; actions map to action/list; styles map to style props
    if obj:
        sample = next(iter(obj.values()))
        if isinstance(sample, list):
            return "actions"
        if isinstance(sample, dict):
            if "type" in sample and sample["type"] in ACTION_TYPES:
                return "actions"
            if "kind" in sample and "source" in sample:
                return "artifacts"
            if any(k in STYLE_KEYS for k in sample):
                return "styles"
    return None


def validate_block_payload(obj: Any, expected_kind: str, report: ValidationReport) -> None:
    if not isinstance(obj, dict):
        report.error("$", "Block payload must be a JSON object.")
        return
    kind = expected_kind
    if kind == "auto":
        detected = _detect_block_kind(obj)
        if not detected:
            report.error("$", "Unable to auto-detect block kind; pass --block styles|artifacts|actions|node|screen or include 'kind'.")
            return
        kind = detected
    elif kind not in BLOCK_KINDS:
        report.error("$", f"Unsupported block kind '{kind}'. Expected one of {sorted(BLOCK_KINDS)} or 'auto'.")
        return

    declared_kind = obj.get("kind")
    if declared_kind is not None and declared_kind != kind:
        report.error("$.kind", f"Block envelope kind '{declared_kind}' does not match expected kind '{kind}'.")
        return

    envelope_meta = {"blockVersion", "id", "kind", "version"}
    ctx = _external_fragment_ctx()

    if kind == "styles":
        is_env = "styles" in obj and isinstance(obj["styles"], dict) and any(k in obj for k in envelope_meta)
        payload = obj["styles"] if is_env else obj
        if is_env:
            for k in obj:
                if k not in envelope_meta | {"styles"}:
                    report.warn(f"$.{k}", f"Unknown styles block envelope key '{k}'.")
        for sname, sstyle in payload.items():
            validate_style(sstyle, f"$.styles.{sname}" if is_env else f"$.{sname}", report)
    elif kind == "artifacts":
        is_env = "artifacts" in obj and isinstance(obj["artifacts"], dict) and any(k in obj for k in envelope_meta)
        payload = obj["artifacts"] if is_env else obj
        if is_env:
            for k in obj:
                if k not in envelope_meta | {"artifacts"}:
                    report.warn(f"$.{k}", f"Unknown artifacts block envelope key '{k}'.")
        for aname, aobj in payload.items():
            validate_artifact(aobj, f"$.artifacts.{aname}" if is_env else f"$.{aname}", report)
    elif kind == "actions":
        is_env = "actions" in obj and isinstance(obj["actions"], dict) and any(k in obj for k in envelope_meta)
        payload = obj["actions"] if is_env else obj
        if is_env:
            for k in obj:
                if k not in envelope_meta | {"actions"}:
                    report.warn(f"$.{k}", f"Unknown actions block envelope key '{k}'.")
        for aname, aentry in payload.items():
            validate_action_or_array(
                aentry, f"$.actions.{aname}" if is_env else f"$.{aname}",
                set(), {"locationWhenInUse"}, set(), True, report, v04_ctx=ctx,
            )
    elif kind == "node":
        is_env = "type" not in obj and "node" in obj and isinstance(obj["node"], dict)
        payload = obj["node"] if is_env else obj
        if is_env:
            for k in obj:
                if k not in envelope_meta | {"node"}:
                    report.warn(f"$.{k}", f"Unknown node block envelope key '{k}'.")
        validate_node(
            payload, "$.node" if is_env else "$",
            set(), set(), set(), {"locationWhenInUse"}, set(), True, report, v04_ctx=ctx,
        )
    elif kind == "screen":
        is_env = "root" not in obj and "screen" in obj and isinstance(obj["screen"], dict)
        payload = obj["screen"] if is_env else obj
        if is_env:
            for k in obj:
                if k not in envelope_meta | {"screen"}:
                    report.warn(f"$.{k}", f"Unknown screen block envelope key '{k}'.")
        validate_screen_fragment(payload, report, loc="$.screen" if is_env else "$")


def validate_server_response(obj: Any, report: ValidationReport) -> None:
    if not isinstance(obj, dict):
        report.error("$", "AGUIServerResponse must be a JSON object.")
        return

    allowed = {
        "aguiResponse", "state", "appState", "action", "actions",
        "screen", "screens", "templateRef", "screenId", "presentation",
        "slots", "refresh", "prefetch", "imports",
    }
    for key in obj:
        if key not in allowed:
            report.warn(f"$.{key}", f"Unknown AGUIServerResponse property '{key}' will be ignored by the runtime.")

    directive_keys = allowed - {"aguiResponse"}
    if not any(k in obj for k in directive_keys):
        report.warn("$", "AGUIServerResponse contains no directive fields (state, appState, actions, screen, templateRef, slots, refresh, prefetch, imports).")

    if "aguiResponse" in obj and (not isinstance(obj["aguiResponse"], str) or not obj["aguiResponse"].strip()):
        report.error("$.aguiResponse", "'aguiResponse' must be a non-empty version string (e.g. '0.4').")

    if "state" in obj and not isinstance(obj["state"], dict):
        report.error("$.state", "'state' must be an object.")
    if "appState" in obj and not isinstance(obj["appState"], dict):
        report.error("$.appState", "'appState' must be an object.")

    ctx = _external_fragment_ctx()
    if "action" in obj:
        validate_action(obj["action"], "$.action", set(), {"locationWhenInUse"}, set(), True, report, v04_ctx=ctx)
    if "actions" in obj:
        if not isinstance(obj["actions"], list):
            report.error("$.actions", "'actions' must be an array.")
        else:
            for idx, act in enumerate(obj["actions"]):
                validate_action(act, f"$.actions[{idx}]", set(), {"locationWhenInUse"}, set(), True, report, v04_ctx=ctx)

    if "screen" in obj:
        validate_screen_fragment(obj["screen"], report, loc="$.screen")
    if "screens" in obj:
        if not isinstance(obj["screens"], dict):
            report.error("$.screens", "'screens' must be an object mapping screenId to AGUIScreen.")
        else:
            for sid, scr in obj["screens"].items():
                validate_screen_fragment(scr, report, loc=f"$.screens.{sid}")

    if "templateRef" in obj and (not isinstance(obj["templateRef"], str) or not obj["templateRef"].strip()):
        report.error("$.templateRef", "'templateRef' must be a non-empty string.")
    if "screenId" in obj and (not isinstance(obj["screenId"], str) or not obj["screenId"].strip()):
        report.error("$.screenId", "'screenId' must be a non-empty string.")
    if "presentation" in obj and obj["presentation"] not in {"push", "modal", "overlay"}:
        report.error("$.presentation", f"Invalid presentation '{obj['presentation']}'. Expected 'push', 'modal', or 'overlay'.")

    if "slots" in obj:
        slots = obj["slots"]
        if not isinstance(slots, dict):
            report.error("$.slots", "'slots' must be an object mapping slot id to AGUISlotUpdate.")
        else:
            slot_allowed = {"screen", "templateRef", "screenId", "state", "node", "root"}
            for slot_key, update in slots.items():
                uloc = f"$.slots.{slot_key}"
                if not isinstance(update, dict):
                    report.error(uloc, "Slot update must be an object.")
                    continue
                if "root" in update and "screen" not in update:
                    validate_screen_fragment(update, report, loc=uloc)
                    continue
                for uk in update:
                    if uk not in slot_allowed:
                        report.error(f"{uloc}.{uk}", f"Unknown slot update property '{uk}'.")
                if "screen" in update:
                    validate_screen_fragment(update["screen"], report, loc=f"{uloc}.screen")
                if "templateRef" in update and (not isinstance(update["templateRef"], str) or not update["templateRef"].strip()):
                    report.error(f"{uloc}.templateRef", "'templateRef' must be a non-empty string.")
                if "screenId" in update and (not isinstance(update["screenId"], str) or not update["screenId"].strip()):
                    report.error(f"{uloc}.screenId", "'screenId' must be a non-empty string.")
                if "state" in update and not isinstance(update["state"], dict):
                    report.error(f"{uloc}.state", "'state' must be an object.")
                if "node" in update:
                    validate_node(update["node"], f"{uloc}.node", set(), set(), set(), {"locationWhenInUse"}, set(), True, report, v04_ctx=ctx)

    if "refresh" in obj and obj["refresh"] is not None:
        validate_refresh_policy(obj["refresh"], "$.refresh", set(), True, report)
    if "prefetch" in obj:
        validate_block_references(obj["prefetch"], "$.prefetch", report)
    if "imports" in obj:
        validate_block_references(obj["imports"], "$.imports", report)


def validate_file(file_path: Path, mode: str = "document", block_kind: str = "auto") -> ValidationReport:
    report = ValidationReport(str(file_path))
    try:
        raw = file_path.read_text(encoding="utf-8")
    except OSError as exc:
        report.error("$", f"Unable to read file: {exc}")
        return report

    try:
        doc = json.loads(raw)
    except json.JSONDecodeError as exc:
        report.error("$", f"Invalid JSON at line {exc.lineno}, column {exc.colno}: {exc.msg}")
        return report

    if mode == "document":
        validate_document(doc, report)
    elif mode == "block":
        validate_block_payload(doc, block_kind, report)
    elif mode == "response":
        validate_server_response(doc, report)
    elif mode == "screen":
        validate_screen_fragment(doc, report)
    else:
        report.error("$", f"Unknown validation mode '{mode}'.")
    return report


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="Validate AGUI v0.2 / v0.3 / v0.4 JSON payloads, blocks, and server responses.")
    parser.add_argument("files", nargs="+", help="Path(s) to AGUI JSON files.")
    parser.add_argument("--strict", action="store_true", help="Treat warnings as errors.")
    mode_group = parser.add_mutually_exclusive_group()
    mode_group.add_argument(
        "--block",
        nargs="?",
        const="auto",
        default=None,
        choices=["auto", "styles", "artifacts", "actions", "node", "screen"],
        help="Validate standalone external AGUI block JSON (auto-detect or explicit kind).",
    )
    mode_group.add_argument(
        "--response",
        action="store_true",
        help="Validate standalone AGUIServerResponse directive JSON.",
    )
    mode_group.add_argument(
        "--screen",
        action="store_true",
        help="Validate standalone AGUIScreen fragment JSON.",
    )
    args = parser.parse_args(argv)

    mode = "document"
    block_kind = "auto"
    if args.block is not None:
        mode = "block"
        block_kind = args.block
    elif args.response:
        mode = "response"
    elif args.screen:
        mode = "screen"

    overall_failed = False
    for f in args.files:
        report = validate_file(Path(f), mode=mode, block_kind=block_kind)
        has_errors = bool(report.errors) or (args.strict and bool(report.warnings))
        status = "FAIL" if has_errors else "PASS"
        print(f"[{status}] {report.path} ({len(report.errors)} errors, {len(report.warnings)} warnings)")
        for err in report.errors:
            print(f"  {err}")
        for warn in report.warnings:
            print(f"  {warn}")
        if has_errors:
            overall_failed = True

    return 1 if overall_failed else 0


if __name__ == "__main__":
    sys.exit(main())
