# V2.2.2 requirements-stage resume: orchestrator transition review patch

This is a **draft PR #92 follow-up**, not a live-recovery authorization.

## Security correction

The resumed controller now requires the repeated orchestrator to return both `STATUS: PASS` and `NEXT_OWNER: product_requirements`. An interrupted requirements-stage task cannot silently skip to UX, architecture, or another stage. All other launcher and publication restrictions remain unchanged.

## Added offline tests

`scripts/ci/Test-HomeVault-OrchestrationResume-V222.ps1` extracts the actual controller's orchestrator handoff parser and requirements runner, then executes them with mock functions and disposable task-state storage. No real `gh`, Codex, or Git operations occur.

It verifies success, unexpected next owner, blocked status, unsupported status, missing required fields, echoed prompt handoffs, missing handoff blocked-state recording, requirements process failure, and a successful requirements process return. It does **not** execute the full controller or validate implementation/Flutter gates.

## Applying to the normal AAMIR checkout

1. Verify branch `ai/controller-v222-safe-task-recovery` and clean worktree.
2. Back up `HomeVault-AgentController.ps1` outside the repo.
3. Extract the ZIP to an isolated staging folder. Copy the controller replacement, new offline test, and this README to matching repository paths.
4. Validate controller and new-test PowerShell syntax, run:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\ci\Test-HomeVault-OrchestrationResume-V222.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\ci\Test-HomeVault-PlanningResume-V222.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\ci\Test-HomeVault-ResumeDispatch-V222.ps1
python scripts/ci/test_homevault_controller_v22.py
git diff --check
```

5. Add the new test script to the PowerShell syntax-check list in `.github/workflows/development-validation.yml`.
6. Add a step after the resume-dispatch test step:

```yaml
      - name: V2.2.2 offline orchestration resume tests
        shell: powershell
        run: |
          & powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/ci/Test-HomeVault-OrchestrationResume-V222.ps1
          if ($LASTEXITCODE -ne 0) { throw 'V2.2.2 orchestration resume tests failed.' }
```

7. Inspect staged diff and wait for successful Windows CI and independent review before approval. Do not merge or run issue #91 yet.

## Verification limits

The authoring environment does not contain Windows PowerShell, so the new behavioral test has **not** run here. If it fails locally, stop and report the exact output rather than bypassing security checks. The test harness mocks the invocation and parsing stages; it is not a replacement for a broader disposable-repository integration test.
