# HomeVault V2.2: fail-closed code-only validation profile

This partial patch is based on the uploaded controller branch at commit
`28038537a6cecc2c09fbc2629312d523408c7d59`, with the earlier `--enforce-lockfile`
change applied to the finish script.

## Files

- `HomeVault-AgentFinish.ps1`: new `-ValidationProfile CodeOnly` option.
- `scripts/ci/test_homevault_controller_v22.py`: supplementary source-contract tests.

## Behavior

- **Default `Full` profile is unchanged**: it requires debug APK validation.
- `Full` explicitly blocks when the analysis-only stub is present.
- `CodeOnly` requires the non-runnable analysis-only stub, verifies it is Git-ignored,
  and runs source safety, lockfile, format, analysis and full Flutter tests, but **not APK**.
- `CodeOnly` unconditionally blocks `-PublishDraftPR`, before agents or Git publication.
- `CodeOnly` does not imply release readiness, Android build PASS, or PR approval.

## Limitations / not yet integrated

- The original `HomeVault-AgentController.ps1` still requires a valid runtime Firebase
  environment for its own full implementation pipeline. This patch does not enable
  an end-to-end autonomous pilot or draft PR publication in the isolated workspace.
- The finish script still requires an issue feature branch, validated task state,
  and changed implementation files. It cannot be used to validate a clean checkout.
- Windows PowerShell parsing and behavioral tests still need to run on the Windows laptop.
- Do not copy the analysis-only fixture into the main personal repository.

## Validation

Run from the repository root:

`python scripts/ci/test_homevault_controller_v22.py`

Then parse the PowerShell script using `System.Management.Automation.Language.Parser`,
inspect the diff and run negative publication tests. Do not publish PRs merely because
these supplementary source-contract checks pass.
