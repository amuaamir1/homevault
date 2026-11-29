# HomeVault V2.2.4 offline Codex launch tests

This patch adds a focused offline behavioral test for the existing `Invoke-Agent` function in `HomeVault-AgentFinish.ps1`, plus a Windows CI step. It does **not** replace the finish controller, which you have already edited in your `ai/controller-v224-codex-launch-fix` branch.

## Apply on the normal account

In `C:\Projects\homeVaultApp` on `AAMIR\AAMIR`, first confirm the branch is `ai/controller-v224-codex-launch-fix` and that the only existing modification is `HomeVault-AgentFinish.ps1`.

Copy these patch files from staging:

- `scripts/ci/Test-HomeVault-CodexLaunch-V224.ps1` to the matching repo path.
- `.github/workflows/development-validation.yml` to the matching repo path.
- `README-V224-CODEX-LAUNCH-TESTS.md` to the repo root.

Do not copy anything into `C:\HomeVaultAgentWorkspace\homevault` while this controller patch is under review.

## Run local checks

```powershell
$test = 'scripts/ci/Test-HomeVault-CodexLaunch-V224.ps1'
$tokens = $null
$errorsFound = $null
[void][System.Management.Automation.Language.Parser]::ParseFile((Join-Path (Get-Location) $test), [ref]$tokens, [ref]$errorsFound)
if (@($errorsFound).Count -ne 0) { $errorsFound; throw 'V2.2.4 test parser error' }

powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\ci\Test-HomeVault-CodexLaunch-V224.ps1
if ($LASTEXITCODE -ne 0) { throw 'V2.2.4 offline tests failed' }

python scripts/ci/test_homevault_controller_v22.py
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\ci\Test-HomeVault-Recovery-V221.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\ci\Test-HomeVault-ValidationRecovery-V223.ps1
git diff --check
git status --short
```

The harness extracts the **actual** `Invoke-Agent` function from the finish controller's PowerShell AST, executes it in a temporary workspace, and prepends an intentionally fake `codex.cmd` to PATH. The fake process prints a stderr banner and writes controlled final responses. Scenarios test valid handoffs, nonzero exit status, missing response, malformed handoff, and missing executable. The test does not invoke real Codex, GitHub, or Flutter.

These tests have **not** been executed on Windows by the patch author. Run them before committing. A PASS from the offline harness does not constitute live independent QA, security, or code-review approval for GH-91.

## Review and publication guardrail

After all offline checks pass, review the complete staged diff and submit the controller patch for GitHub CI and sole-maintainer approval. The GH-91 implementation remains CodeOnly and may not be committed, pushed, published, merged, or deployed.
