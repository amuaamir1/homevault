# HomeVault V2.2.3 — Validation-blocked CodeOnly recovery candidate

This patch is designed **only for GH-91's known sandbox-networking failure**. It is not a general unblocking mechanism, and it has **not** been executed against the live agent workspace.

The expanded V2.2.3 offline harness additionally mocks all seven deterministic validation commands and verifies failure handling, source/state mutation detection, and successful `QA_READY` transition with recovery audit evidence. It never invokes real Git, GitHub, Flutter or Codex.

## Replaced/added files

- Replace `Start-HomeVault-Autonomous.ps1`.
- Add `scripts/ci/Recover-HomeVault-ValidationBlocked-V223.ps1`.
- Add `scripts/ci/Test-HomeVault-ValidationRecovery-V223.ps1`.

Develop/test this patch under the normal `AAMIR\AAMIR` account, on `ai/controller-v223-validation-recovery`. Do not copy it into `C:\HomeVaultAgentWorkspace\homevault` until GitHub review, CI, and merge are completed. The existing issue implementation and task state must be preserved.

## Required local review

```powershell
cd C:\Projects\homeVaultApp

$files = @(
  'Start-HomeVault-Autonomous.ps1',
  'scripts/ci/Recover-HomeVault-ValidationBlocked-V223.ps1',
  'scripts/ci/Test-HomeVault-ValidationRecovery-V223.ps1'
)
foreach ($file in $files) {
  $tokens = $null
  $parseErrors = $null
  [void][System.Management.Automation.Language.Parser]::ParseFile((Join-Path (Get-Location) $file),[ref]$tokens,[ref]$parseErrors)
  if (@($parseErrors).Count -gt 0) { throw "Invalid PowerShell: $file - $parseErrors" }
  Write-Host "PASS syntax: $file"
}

powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\ci\Test-HomeVault-ValidationRecovery-V223.ps1
python scripts/ci/test_homevault_controller_v22.py
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\ci\Test-HomeVault-Recovery-V221.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\ci\Test-HomeVault-PlanningResume-V222.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\ci\Test-HomeVault-ResumeDispatch-V222.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\ci\Test-HomeVault-OrchestrationResume-V222.ps1
git diff --check
git diff -- Start-HomeVault-Autonomous.ps1
git status --short
```

## Windows CI integration (before PR)

In `.github/workflows/development-validation.yml`, add the new script to the PowerShell parser file list:

```yaml
            'scripts/ci/Recover-HomeVault-ValidationBlocked-V223.ps1',
            'scripts/ci/Test-HomeVault-ValidationRecovery-V223.ps1'
```

Add this step under the existing `controller-security` Windows job:

```yaml
      - name: V2.2.3 offline validation recovery tests
        shell: powershell
        run: |
          & powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/ci/Test-HomeVault-ValidationRecovery-V223.ps1
          if ($LASTEXITCODE -ne 0) { throw 'V2.2.3 offline validation recovery tests failed.' }
```

## Recovery behavior after a separately reviewed/merged patch

Only in the isolated agent workspace, on the unchanged issue #91 branch, after a verified controller upgrade:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Start-HomeVault-Autonomous.ps1 `
  -IssueNumber 91 `
  -ValidationProfile CodeOnly `
  -EnableLocalImplementation `
  -RecoverBlockedValidation
```

**Do not run that command while this patch is still under review.** It is a write-capable command: it revalidates all source, records successful results in the task state, and allows independent QA/security/review agents to proceed. No GitHub publication is permitted.

The recovery script refuses unrelated blocked states, wrong issue branches, published feature branches, staged files, divergent HEAD, altered task-state structure, changes outside the two expected GH-91 paths, and validation failures. It records the original BLOCKED handoff in a separate `Recovery Audit` section. It neither calls a developer agent nor commits, pushes, or publishes.

**Important generated-file caveat:** Flutter tooling can rewrite generated Linux/macOS/Windows plugin files due to LF/CRLF conversions. Recovery intentionally refuses those changes rather than silently restoring files. If this occurs, the task remains blocked; inspect `git diff --ignore-space-at-eol`, and let the human owner decide whether to restore exactly those known generated files before a new recovery attempt.

## Known limitation and review requirement

This candidate currently generates a host-validated PASS implementation handoff from a previously BLOCKED agent handoff, with the original failure preserved in `Recovery Audit`. An independent maintainer security review must approve that evidence transition and the strict GH-91-only scope before merge. Offline mocks do not establish that Flutter testing or live Codex integration will succeed on the isolated Windows account.

**No release, APK, commit, push, PR, merge, or deployment is authorized for GH-91.**
