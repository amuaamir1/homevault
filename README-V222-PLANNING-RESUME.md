# HomeVault V2.2.2 candidate: interrupted CodeOnly planning recovery

This is a **review candidate**, not a production-authorized upgrade. It is intentionally narrower than general task recovery.

## Supported state

- Existing issue-specific branch, with `HEAD` equal to the current integration branch.
- The **only** worktree change is the untracked `.agent-state/tasks/GH-<number>.md` file.
- State is `PLANNING` / `REQUIREMENTS`, `Orchestration: PASS`, `Requirements: NOT_RUN`, with every later gate `NOT_RUN`.
- Issue is open, has `ai-agent-task` and `agent-in-progress`, and does not have `needs-orchestration`.
- `CodeOnly` local implementation explicitly authorized; no GitHub publication switch.

On resume, the controller verifies these conditions and **re-runs read-only orchestration**, rather than trusting the previous orchestration PASS recorded while shell commands were blocked. It then continues the existing requirements/planning/implementation sequence. It skips branch creation, task-state initialization, and issue claiming. All normal CodeOnly validation and finish-controller checks remain in place.

Any other interrupted stage, source change, staged change, already-published task branch, incompatible state, unexpected issue label, or altered integration head is rejected. No automatic reset, checkout, cleanup, rebase, merge, or deletion occurs.

## Apply for review in the AAMIR checkout

1. Verify branch `ai/controller-v222-safe-task-recovery` and a clean worktree.
2. Make an external backup of the three files replaced by this package.
3. Copy the package paths over their corresponding paths in `C:\Projects\homeVaultApp`.
4. Run in Windows PowerShell 5.1 (not the isolated agent account):

```powershell
$files = @('Start-HomeVault-Autonomous.ps1','HomeVault-AgentController.ps1')
foreach ($file in $files) {
    $tokens = $null; $parseErrors = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile((Join-Path (Get-Location) $file),[ref]$tokens,[ref]$parseErrors)
    if ($parseErrors.Count) { $parseErrors; throw "PowerShell parse failure in $file" }
}
python scripts/ci/test_homevault_controller_v22.py
powershell.exe -NoProfile -ExecutionPolicy Bypass -File '.\scripts\ci\Test-HomeVault-PlanningResume-V222.ps1'
git diff --check
git status --short
```

5. Independently review the Git diff and extend the provided offline behavioral harness with fail-closed entry checks (issue labels, clean Git worktree and lock state), end-to-end continuation, and interrupted-agent replay cases before merging. The supplied harness directly exercises the controller's resume preflight block with mock `git`; it does **not** exercise the entire controller or GitHub orchestration.
6. Open a draft PR and use human review and CI. Do not merge until offline negative-path tests and the existing controller security tests pass.

## Installing after human-approved merge

The agent checkout is on an issue branch at the old integration commit. **Do not use `git pull` blindly.** Preserve the existing untracked task-state file and verify that it will not collide with tracked files. Fetch integration, inspect the ancestry and divergence, and only if the issue branch is a strict ancestor with no tracked changes, fast-forward it to the reviewed integration commit. Otherwise stop for human recovery.

The intended *future* invocation, after installation and verification, is:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File '.\Start-HomeVault-Autonomous.ps1' -IssueNumber 91 -ValidationProfile CodeOnly -EnableLocalImplementation -ResumeTask
```

**Do not execute this until Windows behavioral testing and an approved merge are complete.** The GitHub-hosted Codex action still requires a separate valid API key; this patch only handles local ChatGPT-authenticated controller execution.
