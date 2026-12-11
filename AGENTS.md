# AGENTS.md — Repository Operating Rules

## Project Overview

- **Repository:** `cescofry/AGUI` (**ADUI - Agent Driven UI**)
- **Current platform focus:** **iOS** (`AGUI-Samples.xcodeproj`, shared scheme `AGUI-Samples`, bundle ID `com.cescofry.AGUI-Samples`, tests target `AGUI-SamplesTests`).
- **Build environment:** Agents run on Linux; iOS builds, tests, and TestFlight archives run in **Xcode Cloud** and report results back to GitHub Commit Statuses and Check Runs.

## Xcode Cloud Workflows

1. **`Branch Check`**
   - **Trigger:** Push to **any branch**.
   - **What it does:** Builds and runs tests for **iOS**.
2. **`Release Publish`**
   - **Trigger:** Push to any branch whose name starts with `release` (e.g. `release-1.0`).
   - **What it does:** Archives **iOS** and uploads the build to **TestFlight**.

## Mandatory Operating Rules

1. **Always develop on a branch:**
   - Create a descriptive development branch (e.g. `feat/...`, `fix/...`, `test/...`) for code changes instead of working directly on `main`.
2. **Push occasionally to verify builds:**
   - Because `Branch Check` runs on every branch push, group related edits locally and push at meaningful milestones to verify the iOS build and tests via Xcode Cloud.
   - Check Xcode Cloud results via GitHub's API:
     - `GET https://api.github.com/repos/cescofry/AGUI/commits/<sha>/status`
     - `GET https://api.github.com/repos/cescofry/AGUI/commits/<sha>/check-runs`
3. **Merge verified work into `main`:**
   - Only merge a branch into `main` after `Branch Check` passes with 0 errors and 0 test failures (or when instructed by the user).
4. **Release branches are strictly opt-in (user-directed only):**
   - **NEVER** create or push a branch starting with `release` unless the user **explicitly** asks to cut a release / send to TestFlight.
   - When instructed to release, read `<current_version>` from `MARKETING_VERSION` in `AGUI-Samples.xcodeproj/project.pbxproj`, cut `release-<current_version>` (e.g. `release-1.0`), push it, and verify `Release Publish` succeeds.
