# V2.2.2 offline resume dispatch tests (PR #92 follow-up)

This package adds an **offline** Windows PowerShell regression harness. It does not modify the production controller, run live Codex, call GitHub, or resume issue #91.

## Coverage

- Reads the actual launcher guard expressions and verifies resume requires the CodeOnly profile and explicit implementation permission.
- Verifies resume cannot be combined with GitHub publication or validated-branch recovery.
- Extracts the actual launcher dispatch-to-finish section, replaces its external execution functions with mocks, and verifies:
  - Controller receives `-ResumeTask` and `CodeOnly`.
  - Successful controller execution invokes the finish controller without `-PublishDraftPR`.
  - A controller failure stops before invoking the finish controller.
  - A finish-controller failure propagates as an error.

This does **not** execute the complete controller planning chain or prove that the agent-runner and GitHub interactions are safe. Keep PR #92 in draft until independently reviewed.

## Apply (AAMIR normal checkout)

Confirm branch `ai/controller-v222-safe-task-recovery` and a clean committed worktree. Extract into a separate staging folder. Copy `scripts/ci/Test-HomeVault-ResumeDispatch-V222.ps1` into the corresponding repository directory. This package adds a test; it does not replace existing controller files.

Run:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\ci\Test-HomeVault-ResumeDispatch-V222.ps1
git diff --check
git status --short
```

## Add to Windows CI after local test PASS

In `.github/workflows/development-validation.yml`:

1. Add `'scripts/ci/Test-HomeVault-ResumeDispatch-V222.ps1'` to the PowerShell syntax-check `$files` array.
2. Add this step under `jobs.controller-security.steps`, after the planning recovery tests:

```yaml
      - name: V2.2.2 offline resume dispatch tests
        shell: powershell
        run: |
          & powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/ci/Test-HomeVault-ResumeDispatch-V222.ps1
          if ($LASTEXITCODE -ne 0) { throw 'V2.2.2 resume dispatch tests failed.' }
```

Run existing controller security tests again. Inspect the diff before committing; do not merge or execute live resume solely on the basis of these tests.
