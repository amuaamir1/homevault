# HomeVault V2.2.2 offline security review patch

This is a review candidate for `ai/controller-v222-safe-task-recovery` and does not authorize execution of the live controller.

## Changes

- Reject duplicated or contradictory task-state fields during requirements-stage resume.
- Check that both integration and task HEAD look like complete SHA-1 object IDs, and check the exit code of each Git resolution separately.
- Add offline negative cases for duplicated issue number, requirements gate, and current-owner heading.
- Add one Python source-contract test for the new guard.

## Apply using the normal AAMIR PowerShell session

1. Confirm the intended branch (`ai/controller-v222-safe-task-recovery`) and the six expected changes; do not use the isolated `HomeVaultAgent` checkout.
2. Back up `HomeVault-AgentController.ps1`, `scripts/ci/Test-HomeVault-PlanningResume-V222.ps1`, and `scripts/ci/test_homevault_controller_v22.py` outside the repository before replacing them.
3. Extract into a **new** staging directory and copy the three files, preserving directory structure. This package contains no launch or publication commands.
4. Run:

```powershell
python scripts/ci/test_homevault_controller_v22.py
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\ci\Test-HomeVault-PlanningResume-V222.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\ci\Test-HomeVault-Recovery-V221.ps1
git diff --check
git status --short
```

## Limits and review requirements

The PowerShell behavioral harness runs only the extracted controller preflight with mocked Git. It does not exercise real `gh`, Codex execution, the controller orchestration-to-requirements transition, launcher locking, or interruption recovery. An independent Windows integration test and security review remain necessary before approving the draft PR or running live recovery.

Python source-contract tests ran successfully in the authoring environment (18 tests). Windows PowerShell was not available there, so the new offline PowerShell cases must be run on Windows.
