# HomeVault Controller V2.2 — reproducible dependency stage

This is a **partial V2.2 patch**, prepared against the uploaded `ai/autonomous-controller-v2` source archive (commit `28038537a6cecc2c09fbc2629312d523408c7d59`).

## Modified files

- `HomeVault-AgentController.ps1`: run `flutter pub get --enforce-lockfile` during implementation validation.
- `HomeVault-AgentFinish.ps1`: run `flutter pub get --enforce-lockfile` during completion validation.
- `.github/workflows/development-validation.yml`: use the same locked resolution in CI.

## Safety and limitations

- No Firebase credentials, generated configuration, signing files or secrets are included.
- The controller **still stops** when `lib/firebase_options.dart` is absent; debug APK still requires valid development `google-services.json`.
- No validation gate is skipped or silently treated as PASS.
- This package is **not** an end-to-end completed V2.2 controller and is **not** approval to merge PR #90 or run agents unattended.
- Windows PowerShell syntax, Flutter lockfile resolution and GitHub CI must be verified on the intended machines before applying to a branch.

## Install after review

1. In the **normal AAMIR user checkout** on `ai/autonomous-controller-v2`, confirm `git status --short` is empty.
2. Review the three source changes (these are full replacement files, not a Git patch).
3. Replace only these three files, preserving their relative paths.
4. Verify PowerShell parsing of both controller scripts, `git diff --check`, and run `flutter pub get --enforce-lockfile` under the pinned SDK.
5. Do not push/update PR #90 until the full V2.2 validation design and controller tests are completed.

## Outstanding implementation work

1. A genuinely credential-safe compile/test fixture, without changing HomeVault's production Firebase guardrails.
2. A trusted debug Android build using an approved nonproduction Firebase Android app configuration.
3. Verification of distinct local and CI build gates before PR promotion.
4. Windows controller behavior tests: lock handling, negative paths, recovery, and no duplicate publication.
