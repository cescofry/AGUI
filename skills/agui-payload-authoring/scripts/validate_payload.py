#!/usr/bin/env python3
"""
Zero-dependency validator for AGUI (Agent Driven UI) v0.2 JSON payloads.

Checks:
  - JSON syntax and AGUI v0.2 envelope structure
  - Known node, action, binding, artifact, and navigation destination types
  - Required fields and enum tokens across all views, styles, and actions
  - Cross-references: named styles, artifactIds, embedded screenIds
  - Template tokens ({{key}}) and visibleWhen/disabledWhen references
  - Reactive JavaScript binder inputs and basic script hygiene

Usage:
  python3 validate_payload.py [--strict] <payload.json> [<payload2.json> ...]
"""

import argparse
import json
import re
import sys
from pathlib import Path
from typing import Any, Dict, List, Optional, Set, Tuple

TEMPLATE_RE = re.compile(r"\{\{\s*([^}]+?)\s*\}\}")

ALIGNMENTS = {
    "leading", "center", "trailing", "top", "bottom",
    "topLeading", "topTrailing", "bottomLeading", "bottomTrailing",
}
FONTS = {
    "largeTitle", "title", "title2", "title3",
    "headline", "subheadline", "body", "callout", "caption", "footnote",
}
FONT_WEIGHTS = {
    "ultraLight", "thin", "light", "regular",
    "medium", "semibold", "bold", "heavy", "black",
}
BUTTON_STYLES = {"automatic", "bordered", "borderedProminent", "plain"}
STYLE_KEYS = {
    "font", "fontSize", "fontWeight", "foregroundColor", "backgroundColor",
    "padding", "cornerRadius", "borderColor", "borderWidth",
    "width", "height", "maxWidth", "maxHeight", "frameAlignment",
    "opacity", "buttonStyle",
}
NAMED_COLORS = {
    "primary", "secondary", "tertiary", "accent",
    "systemBackground", "secondarySystemBackground", "tertiarySystemBackground",
    "red", "orange", "yellow", "green", "mint", "teal", "cyan",
    "blue", "indigo", "purple", "pink", "brown", "gray", "white", "black", "clear",
}
HEX_COLOR_RE = re.compile(r"^#(?:[0-9a-fA-F]{3}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$")

NODE_TYPES = {
    "vstack", "hstack", "zstack", "scroll", "spacer",
    "text", "image", "button", "divider",
    "toggle", "textField", "textArea", "textarea",
    "picker", "datePicker", "slider", "link", "map",
    "webView", "webview",
}
SHARED_NODE_KEYS = {"id", "type", "style", "styles", "inlineStyle", "visibleWhen", "disabledWhen"}
NODE_ALLOWED_KEYS = {
    "vstack": SHARED_NODE_KEYS | {"spacing", "alignment", "children"},
    "hstack": SHARED_NODE_KEYS | {"spacing", "alignment", "children"},
    "zstack": SHARED_NODE_KEYS | {"alignment", "children"},
    "scroll": SHARED_NODE_KEYS | {"axis", "showsIndicators", "children"},
    "spacer": SHARED_NODE_KEYS | {"minLength"},
    "text": SHARED_NODE_KEYS | {"text", "lineLimit", "multilineAlignment"},
    "image": SHARED_NODE_KEYS | {"artifactId", "systemName", "url", "contentMode", "renderingMode"},
    "button": SHARED_NODE_KEYS | {"label", "systemImage", "action", "actions", "role"},
    "divider": SHARED_NODE_KEYS,
    "toggle": SHARED_NODE_KEYS | {"label", "bind", "systemImage", "toggleStyle"},
    "textField": SHARED_NODE_KEYS | {
        "placeholder", "label", "bind", "secure", "keyboardType",
        "autocapitalization", "autocorrectionDisabled", "textFieldStyle", "submitLabel",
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
        "markers", "mapStyle", "interactionModes",
    },
    "webView": SHARED_NODE_KEYS | {"url", "artifactId", "allowsBackForwardNavigationGestures"},
    "webview": SHARED_NODE_KEYS | {"url", "artifactId", "allowsBackForwardNavigationGestures"},
}
ACTION_TYPES = {
    "setState", "increment", "toggle", "resetState", "sequence",
    "navigate", "pop", "dismiss", "popToRoot",
    "startTimer", "cancelTimer", "javascript", "js", "custom",
}
HTTP_METHODS = {"GET", "POST", "PUT", "PATCH", "DELETE"}
PARAM_ENCODINGS = {"automatic", "query", "jsonBody"}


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


def validate_color(val: Any, loc: str, report: ValidationReport) -> None:
    if not isinstance(val, str):
        report.error(loc, "Color must be a string.")
        return
    if val not in NAMED_COLORS and not HEX_COLOR_RE.match(val):
        report.warn(loc, f"Unrecognized color token '{val}'. Expected a named semantic/standard color or #RGB/#RRGGBB/#RRGGBBAA.")


def validate_style(style: Any, loc: str, report: ValidationReport) -> None:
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
        elif key == "frameAlignment" and val not in ALIGNMENTS:
            report.error(f"{loc}.frameAlignment", f"Invalid frameAlignment '{val}'.")
        elif key in ("foregroundColor", "backgroundColor", "borderColor"):
            validate_color(val, f"{loc}.{key}", report)
        elif key in ("fontSize", "cornerRadius", "borderWidth", "width", "height", "opacity"):
            if not is_number(val):
                report.error(f"{loc}.{key}", f"'{key}' must be a number.")
            elif key == "opacity" and not (0 <= val <= 1):
                report.error(f"{loc}.opacity", "opacity must be between 0 and 1.")
        elif key in ("maxWidth", "maxHeight"):
            if val != "infinity" and not is_number(val):
                report.error(f"{loc}.{key}", f"'{key}' must be a number or 'infinity'.")
        elif key == "padding":
            if isinstance(val, dict):
                for edge, edge_val in val.items():
                    if edge not in {"top", "leading", "bottom", "trailing"}:
                        report.error(f"{loc}.padding.{edge}", f"Unknown padding edge '{edge}'.")
                    elif not is_number(edge_val):
                        report.error(f"{loc}.padding.{edge}", "Padding edge must be a number.")
            elif not is_number(val):
                report.error(f"{loc}.padding", "padding must be a number or edge object.")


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

    def inspect_action(action: Any) -> None:
        nonlocal has_dynamic_js
        if not isinstance(action, dict):
            return
        atype = action.get("type")
        if atype in {"setState", "increment", "toggle"} and isinstance(action.get("key"), str):
            known.add(action["key"].split(".")[0])
        elif atype in {"sequence", "startTimer"}:
            if isinstance(action.get("action"), dict):
                inspect_action(action["action"])
            if isinstance(action.get("actions"), list):
                for sub in action["actions"]:
                    inspect_action(sub)
        elif atype in {"javascript", "js"}:
            if isinstance(action.get("output"), str) and action["output"]:
                known.add(action["output"])
            else:
                has_dynamic_js = True

    def inspect_node(node: Any) -> None:
        if not isinstance(node, dict):
            return
        if isinstance(node.get("bind"), str):
            known.add(node["bind"].split(".")[0])
        if isinstance(node.get("action"), dict):
            inspect_action(node["action"])
        if isinstance(node.get("actions"), list):
            for act in node["actions"]:
                inspect_action(act)
        if isinstance(node.get("children"), list):
            for child in node["children"]:
                inspect_node(child)

    for binding in bindings:
        if isinstance(binding, dict):
            if isinstance(binding.get("output"), str) and binding["output"]:
                known.add(binding["output"])
            else:
                has_dynamic_js = True

    if isinstance(lifecycle, dict):
        for hook in ("willActivate", "willDeactivate"):
            val = lifecycle.get(hook)
            if isinstance(val, dict):
                inspect_action(val)
            elif isinstance(val, list):
                for act in val:
                    inspect_action(act)

    inspect_node(root)
    return known, has_dynamic_js


def check_template_tokens(
    text: str,
    loc: str,
    known_keys: Set[str],
    has_dynamic_js: bool,
    report: ValidationReport,
) -> None:
    for match in TEMPLATE_RE.finditer(text):
        token = match.group(1).strip()
        if not token:
            report.error(loc, "Empty '{{}}' template placeholder.")
            continue
        root_key = token.split(".")[0]
        if root_key == "$input":
            continue
        if root_key not in known_keys and not has_dynamic_js:
            report.warn(loc, f"Template token '{{{{{token}}}}}' references undeclared state key '{root_key}'.")


def check_condition(
    expr: str,
    loc: str,
    known_keys: Set[str],
    has_dynamic_js: bool,
    report: ValidationReport,
) -> None:
    cleaned = expr.strip()
    if cleaned.startswith("!"):
        cleaned = cleaned[1:].strip()
    if not cleaned:
        report.error(loc, "Condition expression cannot be empty.")
        return
    root_key = cleaned.split(".")[0]
    if root_key == "$input":
        return
    if root_key not in known_keys and not has_dynamic_js:
        report.warn(loc, f"Condition '{expr}' references undeclared state key '{root_key}'.")


def validate_action(
    action: Any,
    loc: str,
    screen_ids: Set[str],
    known_keys: Set[str],
    has_dynamic_js: bool,
    report: ValidationReport,
) -> None:
    if not isinstance(action, dict):
        report.error(loc, "Action must be an object.")
        return
    atype = action.get("type")
    if atype not in ACTION_TYPES:
        report.error(f"{loc}.type", f"Unknown action type '{atype}'.")
        return

    if atype == "setState":
        if not isinstance(action.get("key"), str) or not action["key"]:
            report.error(f"{loc}.key", "setState requires non-empty string 'key'.")
        if "value" not in action:
            report.error(f"{loc}.value", "setState requires 'value'.")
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
                validate_action(sub, f"{loc}.actions[{idx}]", screen_ids, known_keys, has_dynamic_js, report)
    elif atype == "navigate":
        pres = action.get("presentation", "push")
        if pres not in {"push", "modal"}:
            report.error(f"{loc}.presentation", f"Invalid presentation '{pres}'. Expected 'push' or 'modal'.")
        dest = action.get("destination")
        if not isinstance(dest, dict):
            report.error(f"{loc}.destination", "navigate requires a 'destination' object.")
        else:
            dtype = dest.get("type")
            if dtype == "screen":
                sid = dest.get("screenId")
                if not isinstance(sid, str) or not sid:
                    report.error(f"{loc}.destination.screenId", "screen destination requires 'screenId'.")
                elif sid not in screen_ids:
                    report.error(f"{loc}.destination.screenId", f"Screen '{sid}' does not exist in document.screens.")
            elif dtype == "remotePayload":
                url = dest.get("url")
                if not isinstance(url, str) or not url.strip():
                    report.error(f"{loc}.destination.url", "remotePayload destination requires non-empty 'url'.")
                else:
                    check_template_tokens(url, f"{loc}.destination.url", known_keys, has_dynamic_js, report)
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
                                check_template_tokens(hv, f"{loc}.destination.headers.{hk}", known_keys, has_dynamic_js, report)
            elif dtype == "webView":
                url = dest.get("url")
                if not isinstance(url, str) or not url.strip():
                    report.error(f"{loc}.destination.url", "webView destination requires non-empty 'url'.")
                else:
                    check_template_tokens(url, f"{loc}.destination.url", known_keys, has_dynamic_js, report)
            else:
                report.error(f"{loc}.destination.type", f"Unknown destination type '{dtype}'.")
            if isinstance(dest.get("title"), str):
                check_template_tokens(dest["title"], f"{loc}.destination.title", known_keys, has_dynamic_js, report)
        data = action.get("data")
        if data is not None:
            if not isinstance(data, dict):
                report.error(f"{loc}.data", "navigate 'data' must be an object.")
            else:
                from_state = data.get("fromState")
                if from_state is not None:
                    if isinstance(from_state, list):
                        for item in from_state:
                            if not isinstance(item, str):
                                report.error(f"{loc}.data.fromState", "fromState array elements must be strings.")
                            elif item.split(".")[0] not in known_keys and item.split(".")[0] != "$input" and not has_dynamic_js:
                                report.warn(f"{loc}.data.fromState", f"fromState references undeclared key '{item}'.")
                    elif isinstance(from_state, dict):
                        for tk, sp in from_state.items():
                            if not isinstance(sp, str):
                                report.error(f"{loc}.data.fromState.{tk}", "fromState mapping values must be strings.")
                            elif sp.split(".")[0] not in known_keys and sp.split(".")[0] != "$input" and not has_dynamic_js:
                                report.warn(f"{loc}.data.fromState.{tk}", f"fromState references undeclared path '{sp}'.")
                    else:
                        report.error(f"{loc}.data.fromState", "fromState must be an array of strings or a string dictionary.")
                static_vals = data.get("static")
                if static_vals is not None:
                    if not isinstance(static_vals, dict):
                        report.error(f"{loc}.data.static", "data.static must be an object.")
                    else:
                        for sk, sv in static_vals.items():
                            if isinstance(sv, str):
                                check_template_tokens(sv, f"{loc}.data.static.{sk}", known_keys, has_dynamic_js, report)
    elif atype == "startTimer":
        if not isinstance(action.get("id"), str) or not action["id"]:
            report.error(f"{loc}.id", "startTimer requires non-empty string 'id'.")
        interval = action.get("interval", action.get("delay"))
        if not is_number(interval) or interval <= 0:
            report.error(f"{loc}.interval", "startTimer requires positive number 'interval' or 'delay'.")
        if "repeats" in action and not isinstance(action["repeats"], bool):
            report.error(f"{loc}.repeats", "startTimer 'repeats' must be a boolean.")
        sub_actions: List[Any] = []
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
            validate_action(sub, f"{loc}.actions[{idx}]", screen_ids, known_keys, has_dynamic_js, report)
    elif atype == "cancelTimer":
        if not isinstance(action.get("id"), str) or not action["id"]:
            report.error(f"{loc}.id", "cancelTimer requires non-empty string 'id'.")
    elif atype in {"javascript", "js"}:
        script = action.get("script")
        if not isinstance(script, str) or not script.strip():
            report.error(f"{loc}.script", "javascript action requires non-empty 'script'.")
        if "inputs" in action:
            if not isinstance(action["inputs"], list) or not all(isinstance(k, str) for k in action["inputs"]):
                report.error(f"{loc}.inputs", "javascript action 'inputs' must be an array of strings.")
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
        if "setTimeout" in script or "setInterval" in script:
            report.error(f"{loc}.script", "JavaScriptCore does not provide setTimeout/setInterval; emit a 'startTimer' action instead.")
        if "fetch(" in script:
            report.error(f"{loc}.script", "JavaScriptCore does not provide fetch(); use 'navigate' with 'remotePayload' instead.")
    if "output" in binding and (not isinstance(binding["output"], str) or not binding["output"]):
        report.error(f"{loc}.output", "Binding 'output' must be a non-empty string when provided.")


def validate_node(
    node: Any,
    loc: str,
    styles: Set[str],
    artifacts: Set[str],
    screen_ids: Set[str],
    known_keys: Set[str],
    has_dynamic_js: bool,
    report: ValidationReport,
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

    # Shared properties
    if "style" in node:
        if not isinstance(node["style"], str):
            report.error(f"{loc}.style", "'style' must be a string.")
        elif node["style"] not in styles:
            report.error(f"{loc}.style", f"Named style '{node['style']}' is not defined.")
    if "styles" in node:
        if not isinstance(node["styles"], list):
            report.error(f"{loc}.styles", "'styles' must be an array of style names.")
        else:
            for s in node["styles"]:
                if not isinstance(s, str):
                    report.error(f"{loc}.styles", "Each item in 'styles' must be a string.")
                elif s not in styles:
                    report.error(f"{loc}.styles", f"Named style '{s}' is not defined.")
    if "inlineStyle" in node:
        validate_style(node["inlineStyle"], f"{loc}.inlineStyle", report)
    if "visibleWhen" in node:
        if not isinstance(node["visibleWhen"], str):
            report.error(f"{loc}.visibleWhen", "'visibleWhen' must be a string.")
        else:
            check_condition(node["visibleWhen"], f"{loc}.visibleWhen", known_keys, has_dynamic_js, report)
    if "disabledWhen" in node:
        if not isinstance(node["disabledWhen"], str):
            report.error(f"{loc}.disabledWhen", "'disabledWhen' must be a string.")
        else:
            check_condition(node["disabledWhen"], f"{loc}.disabledWhen", known_keys, has_dynamic_js, report)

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
                validate_node(child, f"{loc}.children[{idx}]", styles, artifacts, screen_ids, known_keys, has_dynamic_js, report)

    elif ntype == "spacer":
        if "minLength" in node and not is_number(node["minLength"]):
            report.error(f"{loc}.minLength", "'minLength' must be a number.")

    elif ntype == "text":
        if not isinstance(node.get("text"), str):
            report.error(f"{loc}.text", "text node requires string 'text'.")
        else:
            check_template_tokens(node["text"], f"{loc}.text", known_keys, has_dynamic_js, report)
        if "multilineAlignment" in node and node["multilineAlignment"] not in ALIGNMENTS:
            report.error(f"{loc}.multilineAlignment", f"Invalid multilineAlignment '{node['multilineAlignment']}'.")

    elif ntype == "image":
        has_src = any(isinstance(node.get(k), str) and node.get(k) for k in ("artifactId", "systemName", "url"))
        if not has_src:
            report.error(loc, "image node requires one of 'artifactId', 'systemName', or 'url'.")
        if "artifactId" in node and node["artifactId"] not in artifacts:
            report.error(f"{loc}.artifactId", f"Artifact '{node['artifactId']}' is not defined.")
        if isinstance(node.get("url"), str):
            check_template_tokens(node["url"], f"{loc}.url", known_keys, has_dynamic_js, report)
        if isinstance(node.get("systemName"), str):
            check_template_tokens(node["systemName"], f"{loc}.systemName", known_keys, has_dynamic_js, report)
        if "contentMode" in node and node["contentMode"] not in {"fit", "fill"}:
            report.error(f"{loc}.contentMode", f"Invalid contentMode '{node['contentMode']}'.")
        if "renderingMode" in node and node["renderingMode"] not in {"original", "template"}:
            report.error(f"{loc}.renderingMode", f"Invalid renderingMode '{node['renderingMode']}'.")

    elif ntype == "button":
        if not isinstance(node.get("label"), str):
            report.error(f"{loc}.label", "button node requires string 'label'.")
        else:
            check_template_tokens(node["label"], f"{loc}.label", known_keys, has_dynamic_js, report)
        if "role" in node and node["role"] not in {"destructive", "cancel"}:
            report.error(f"{loc}.role", f"Invalid button role '{node['role']}'.")
        if "action" in node:
            validate_action(node["action"], f"{loc}.action", screen_ids, known_keys, has_dynamic_js, report)
        if "actions" in node:
            if not isinstance(node["actions"], list):
                report.error(f"{loc}.actions", "'actions' must be an array.")
            else:
                for idx, act in enumerate(node["actions"]):
                    validate_action(act, f"{loc}.actions[{idx}]", screen_ids, known_keys, has_dynamic_js, report)
        if "action" not in node and "actions" not in node:
            report.warn(loc, "button node has neither 'action' nor 'actions'.")

    elif ntype == "toggle":
        if not isinstance(node.get("bind"), str) or not node["bind"]:
            report.error(f"{loc}.bind", "toggle node requires non-empty string 'bind'.")
        if isinstance(node.get("label"), str):
            check_template_tokens(node["label"], f"{loc}.label", known_keys, has_dynamic_js, report)
        if "toggleStyle" in node and node["toggleStyle"] not in {"automatic", "switch", "button"}:
            report.error(f"{loc}.toggleStyle", f"Invalid toggleStyle '{node['toggleStyle']}'.")

    elif ntype == "textField":
        if not isinstance(node.get("bind"), str) or not node["bind"]:
            report.error(f"{loc}.bind", "textField node requires non-empty string 'bind'.")
        for field in ("placeholder", "label"):
            if isinstance(node.get(field), str):
                check_template_tokens(node[field], f"{loc}.{field}", known_keys, has_dynamic_js, report)
        if "keyboardType" in node and node["keyboardType"] not in {"default", "email", "number", "decimal", "url", "phone"}:
            report.error(f"{loc}.keyboardType", f"Invalid keyboardType '{node['keyboardType']}'.")
        if "autocapitalization" in node and node["autocapitalization"] not in {"sentences", "words", "characters", "never"}:
            report.error(f"{loc}.autocapitalization", f"Invalid autocapitalization '{node['autocapitalization']}'.")
        if "textFieldStyle" in node and node["textFieldStyle"] not in {"automatic", "plain", "roundedBorder"}:
            report.error(f"{loc}.textFieldStyle", f"Invalid textFieldStyle '{node['textFieldStyle']}'.")
        if "submitLabel" in node and node["submitLabel"] not in {"done", "go", "send", "search", "next", "continue", "return"}:
            report.error(f"{loc}.submitLabel", f"Invalid submitLabel '{node['submitLabel']}'.")

    elif ntype in {"textArea", "textarea"}:
        if not isinstance(node.get("bind"), str) or not node["bind"]:
            report.error(f"{loc}.bind", "textArea node requires non-empty string 'bind'.")
        if isinstance(node.get("placeholder"), str):
            check_template_tokens(node["placeholder"], f"{loc}.placeholder", known_keys, has_dynamic_js, report)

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
                check_template_tokens(node[field], f"{loc}.{field}", known_keys, has_dynamic_js, report)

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
            check_template_tokens(node["label"], f"{loc}.label", known_keys, has_dynamic_js, report)
        if not node.get("url") and not node.get("artifactId"):
            report.error(loc, "link node requires 'url' or 'artifactId'.")
        if "artifactId" in node and node["artifactId"] not in artifacts:
            report.error(f"{loc}.artifactId", f"Artifact '{node['artifactId']}' is not defined.")
        if isinstance(node.get("url"), str):
            check_template_tokens(node["url"], f"{loc}.url", known_keys, has_dynamic_js, report)

    elif ntype == "map":
        if "mapStyle" in node and node["mapStyle"] not in {"standard", "imagery", "hybrid"}:
            report.error(f"{loc}.mapStyle", f"Invalid mapStyle '{node['mapStyle']}'.")
        if "interactionModes" in node:
            modes = node["interactionModes"]
            if not isinstance(modes, list) or not all(m in {"pan", "zoom", "rotate", "pitch", "all", "none"} for m in modes):
                report.error(f"{loc}.interactionModes", "Invalid map interactionModes.")
        if "markers" in node:
            if not isinstance(node["markers"], list):
                report.error(f"{loc}.markers", "markers must be an array.")
            else:
                for idx, marker in enumerate(node["markers"]):
                    if not isinstance(marker, dict):
                        report.error(f"{loc}.markers[{idx}]", "Marker must be an object.")
                        continue
                    for req in ("title", "latitude", "longitude"):
                        if req not in marker:
                            report.error(f"{loc}.markers[{idx}].{req}", f"Marker requires '{req}'.")

    elif ntype in {"webView", "webview"}:
        if not node.get("url") and not node.get("artifactId"):
            report.error(loc, "webView node requires 'url' or 'artifactId'.")
        if "artifactId" in node and node["artifactId"] not in artifacts:
            report.error(f"{loc}.artifactId", f"Artifact '{node['artifactId']}' is not defined.")
        if isinstance(node.get("url"), str):
            check_template_tokens(node["url"], f"{loc}.url", known_keys, has_dynamic_js, report)


def validate_lifecycle(
    lifecycle: Any,
    loc: str,
    screen_ids: Set[str],
    known_keys: Set[str],
    has_dynamic_js: bool,
    report: ValidationReport,
) -> None:
    if not isinstance(lifecycle, dict):
        report.error(loc, "lifecycle must be an object.")
        return
    for key in lifecycle:
        if key not in {"willActivate", "willDeactivate"}:
            report.error(f"{loc}.{key}", f"Unknown lifecycle hook '{key}'.")
    for hook in ("willActivate", "willDeactivate"):
        if hook not in lifecycle:
            continue
        val = lifecycle[hook]
        if isinstance(val, dict):
            validate_action(val, f"{loc}.{hook}", screen_ids, known_keys, has_dynamic_js, report)
        elif isinstance(val, list):
            for idx, act in enumerate(val):
                validate_action(act, f"{loc}.{hook}[{idx}]", screen_ids, known_keys, has_dynamic_js, report)
        else:
            report.error(f"{loc}.{hook}", f"'{hook}' must be an action object or an array of actions.")


def validate_document(doc: Any, report: ValidationReport) -> None:
    if not isinstance(doc, dict):
        report.error("$", "Payload root must be a JSON object.")
        return

    allowed_top_keys = {
        "schemaVersion", "id", "title", "description", "icon",
        "state", "styles", "artifacts", "lifecycle", "bindings", "screens", "root",
    }
    for key in doc:
        if key not in allowed_top_keys:
            report.warn(f"$.{key}", f"Unknown top-level key '{key}' will be ignored by the runtime.")

    if doc.get("schemaVersion") != "0.2":
        report.error("$.schemaVersion", f"Expected schemaVersion '0.2', found '{doc.get('schemaVersion')}'.")
    if not isinstance(doc.get("title"), str) or not doc["title"].strip():
        report.error("$.title", "Document requires non-empty string 'title'.")
    if "root" not in doc:
        report.error("$.root", "Document requires 'root' node.")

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

    screens_dict = doc.get("screens", {})
    if not isinstance(screens_dict, dict):
        report.error("$.screens", "'screens' must be an object.")
        screens_dict = {}
    screen_ids = set(screens_dict.keys())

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
    for idx, binding in enumerate(root_bindings):
        validate_binding(binding, f"$.bindings[{idx}]", root_known, report)
    if "lifecycle" in doc:
        validate_lifecycle(doc["lifecycle"], "$.lifecycle", screen_ids, root_known, root_dynamic_js, report)
    if "root" in doc:
        validate_node(
            doc["root"], "$.root",
            set(styles_dict.keys()), set(artifacts_dict.keys()),
            screen_ids, root_known, root_dynamic_js, report,
        )

    # Validate embedded screens
    for sid, screen in screens_dict.items():
        sloc = f"$.screens.{sid}"
        if not isinstance(screen, dict):
            report.error(sloc, "Screen must be an object.")
            continue
        if "root" not in screen:
            report.error(f"{sloc}.root", "Screen requires 'root' node.")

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

        merged_styles = set(styles_dict.keys()) | set(screen_styles.keys())
        merged_artifacts = set(artifacts_dict.keys()) | set(screen_artifacts.keys())
        s_known, s_dynamic_js = collect_written_state_keys(
            screen_state, screen_bindings, screen.get("lifecycle"), screen.get("root")
        )

        for idx, binding in enumerate(screen_bindings):
            validate_binding(binding, f"{sloc}.bindings[{idx}]", s_known, report)
        if "lifecycle" in screen:
            validate_lifecycle(screen["lifecycle"], f"{sloc}.lifecycle", screen_ids, s_known, s_dynamic_js, report)
        if "root" in screen:
            validate_node(
                screen["root"], f"{sloc}.root",
                merged_styles, merged_artifacts,
                screen_ids, s_known, s_dynamic_js, report,
            )


def validate_file(file_path: Path) -> ValidationReport:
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

    validate_document(doc, report)
    return report


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="Validate AGUI v0.2 JSON payloads.")
    parser.add_argument("files", nargs="+", help="Path(s) to AGUI JSON payload files.")
    parser.add_argument("--strict", action="store_true", help="Treat warnings as errors.")
    args = parser.parse_args(argv)

    overall_failed = False
    for f in args.files:
        report = validate_file(Path(f))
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
