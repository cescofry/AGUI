# AGENTS.md — Repository Operating Rules

## Project Overview

- **Repository:** `cescofry/AGUI` (**ADUI - Agent Driven UI**)
- **Primary platforms:** **iOS** (primary focus) and **macOS** (archived during releases). Project: `AGUI-Samples.xcodeproj`, shared scheme `AGUI-Samples`, bundle ID `com.cescofry.AGUI-Samples`, test targets `AGUITests` (SwiftPM package tests) and `AGUI-SamplesTests` (app & bundled payload tests).
- **Build environment:** Agents run primarily on Linux; Swift builds, XCTest runs, and TestFlight archives run in **Xcode Cloud** and report results back to GitHub Commit Statuses and Check Runs.
- **Cross-platform rule:** Always guard UIKit/iOS-only APIs with `#if os(iOS)` / `#if canImport(UIKit)` and AppKit APIs with `#elseif canImport(AppKit)` so macOS archives in `Release Publish` never break.

## Xcode Cloud Workflows & CI Scripts

1. **`ci_scripts/ci_post_clone.sh`** (runs automatically before builds in all workflows)
   - Runs Python `unittest` suite for `skills/agui-payload-authoring/scripts/validate_payload.py` and validates all repository JSON payloads with `--strict`.
2. **`Branch Check`**
   - **Trigger:** Push to **any branch**.
   - **What it does:** Runs `ci_post_clone.sh`, builds **iOS**, and runs `AGUITests` + `AGUI-SamplesTests` on **iOS**.
3. **`Release Publish`**
   - **Trigger:** Push to any branch whose name starts with `release` (e.g. `release-1.0`).
   - **What it does:** Runs `ci_post_clone.sh`, archives **iOS** and **macOS**, and uploads to **TestFlight**.

> **Xcode Cloud Test Container Note:** `Test - iOS` runs in an isolated container without `/Volumes/workspace/repository` mounted. Never read repo files via `#filePath` inside iOS unit tests—bundle any test fixtures as resources in the test target instead.

## Mandatory Operating Rules

1. **Always develop on a branch:**
   - Create a descriptive development branch (e.g. `feat/...`, `fix/...`, `refactor/...`, `test/...`) for code changes instead of working directly on `main`.
2. **Run local Python checks & push occasionally to verify Swift builds:**
   - Before pushing payload or skill changes, run `python3 -m unittest discover -s skills/agui-payload-authoring/scripts -p "test_*.py" -v` locally.
   - Because `Branch Check` runs on every branch push, group related edits locally and push at meaningful milestones to verify the iOS build and tests via Xcode Cloud.
   - Check Xcode Cloud results via GitHub's API:
     - `GET https://api.github.com/repos/cescofry/AGUI/commits/<sha>/status`
     - `GET https://api.github.com/repos/cescofry/AGUI/commits/<sha>/check-runs`
3. **Merge verified work into `main`:**
   - Only merge a branch into `main` after `Branch Check` passes with 0 errors and 0 test failures (or when instructed by the user).
4. **Release branches are strictly opt-in (user-directed only):**
   - **NEVER** create or push a branch starting with `release` unless the user **explicitly** asks to cut a release / send to TestFlight.
   - When instructed to release, read `<current_version>` from `MARKETING_VERSION` in `AGUI-Samples.xcodeproj/project.pbxproj`, cut/fast-forward `release-<current_version>` (e.g. `release-1.0`), push it, and verify `Release Publish` succeeds. Note: Xcode Cloud's `Release Publish` path filter may skip pushes whose commits modify *only* `AGUI-Samples/` without touching `Packages/AGUI/`.
