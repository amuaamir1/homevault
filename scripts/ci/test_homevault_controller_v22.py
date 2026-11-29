"""Source-contract checks for the fail-closed V2.2 validation profiles.

These checks are supplementary; Windows PowerShell execution and an actual
Android build still require independent verification on Windows.
"""

from pathlib import Path
import unittest


ROOT = Path(__file__).resolve().parents[2]


class ControllerValidationContract(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.finish = (ROOT / "HomeVault-AgentFinish.ps1").read_text(encoding="utf-8-sig")
        cls.controller = (ROOT / "HomeVault-AgentController.ps1").read_text(encoding="utf-8-sig")
        cls.launcher = (ROOT / "Start-HomeVault-Autonomous.ps1").read_text(encoding="utf-8-sig")
        cls.recovery = (ROOT / "Recover-HomeVault-DraftPR.ps1").read_text(encoding="utf-8-sig")

    def test_full_is_default(self):
        self.assertIn("[string]$ValidationProfile = 'Full'", self.finish)

    def test_full_requires_android_build(self):
        self.assertIn("if ($ValidationProfile -eq 'Full')", self.finish)
        self.assertIn("Name='DebugAPK'", self.finish)

    def test_code_only_cannot_publish(self):
        self.assertIn("$PublishDraftPR -and $ValidationProfile -eq 'CodeOnly'", self.finish)
        self.assertIn("CodeOnly validation never authorizes a commit, push, or PR", self.finish)

    def test_stub_must_be_ignored_and_not_run(self):
        self.assertIn("HOMEVAULT ANALYSIS-ONLY STUB", self.finish)
        self.assertIn("git check-ignore --quiet -- lib/firebase_options.dart", self.finish)
        self.assertIn("Analysis-only Firebase stub cannot satisfy the full Android build gate", self.finish)

    def test_controller_requires_profile_matched_firebase_configuration(self):
        self.assertIn("[string]$ValidationProfile = 'Full'", self.controller)
        self.assertIn("if ($ValidationProfile -eq 'Full' -and $analysisOnlyStub)", self.controller)
        self.assertIn("if ($ValidationProfile -eq 'CodeOnly')", self.controller)
        self.assertIn("git check-ignore --quiet -- lib/firebase_options.dart", self.controller)
        self.assertIn("## Validation Profile", self.controller)
        self.assertIn("## Android Build Gate", self.controller)

    def test_launcher_forwards_profile_and_blocks_code_only_publication(self):
        self.assertIn("[string]$ValidationProfile = 'Full'", self.launcher)
        self.assertIn("$EnableGitHubPublication -and $ValidationProfile -eq 'CodeOnly'", self.launcher)
        self.assertIn("'-RunImplementation','-ValidationProfile'", self.launcher)
        self.assertIn("'-Mode','Run','-MaxRepairs'", self.launcher)
        self.assertIn("'-ValidationProfile',\"$ValidationProfile\"", self.launcher)

    def test_finish_rejects_task_state_profile_mismatch(self):
        self.assertIn("Get-StateSection $text 'Validation Profile'", self.finish)
        self.assertIn("Get-StateSection $text 'Android Build Gate'", self.finish)

    def test_recovery_rejects_code_only(self):
        self.assertIn("Recovery requires exactly one Full validation profile; CodeOnly cannot publish", self.recovery)
        self.assertIn("Publication receipt lacks Full debug APK PASS", self.recovery)

    def test_finish_records_explicit_successful_apk(self):
        self.assertIn('HOMEVAULT_VALIDATION_GATE: $($check.Name) PASS', self.finish)
        self.assertIn('HOMEVAULT_VALIDATION_COMPLETE: PASS', self.finish)
        self.assertIn("$ValidationProfile -eq 'Full' -and $validation.Passed", self.finish)

    def test_receipt_precedes_push_and_binds_commit_tree(self):
        self.assertIn('publication-receipt.json', self.finish)
        self.assertIn('Commit=$createdCommit', self.finish)
        self.assertIn('Tree=$expectedTree', self.finish)
        self.assertLess(self.finish.index('Set-Content -LiteralPath $receiptPath'),
                        self.finish.index("Invoke-Tool 'git' @('push'"))

    def test_recovery_verifies_receipt_and_log_hashes(self):
        self.assertIn('publication-receipt.json', self.recovery)
        self.assertIn('Publication receipt does not belong to this commit', self.recovery)
        self.assertIn('Publication receipt Git tree differs from the committed source', self.recovery)
        self.assertIn('Final validation log hash mismatch', self.recovery)
        self.assertIn('Review evidence log hash mismatch', self.recovery)
        self.assertIn('Receipt evidence cannot be a symlink or reparse point', self.recovery)

    def test_recovery_fails_closed_without_apk_gate(self):
        self.assertIn('No successful debug APK gate in bound evidence', self.recovery)
        self.assertIn('Bound validation evidence is incomplete', self.recovery)
        self.assertIn('Validation log profile/issue mismatch', self.recovery)

    def test_recovery_uses_bound_review_evidence_not_latest_log(self):
        self.assertIn('Get-Content -LiteralPath $reviewPath -Raw', self.recovery)
        self.assertNotIn('Sort-Object LastWriteTime -Descending', self.recovery)

    def test_empty_github_pr_list_does_not_become_one_null_entry(self):
        self.assertIn('Where-Object { $null -ne $_ }', self.recovery)
        self.assertIn("GitHub PR query returned no JSON", self.recovery)
        self.assertIn("if ($existingJson -match '^\\[\\s*\\]$')", self.recovery)
        self.assertIn('$existing = @()', self.recovery)

    def test_v222_resume_is_explicit_and_code_only(self):
        self.assertIn('[switch]$ResumeTask', self.launcher)
        self.assertIn('[switch]$ResumeTask', self.controller)
        self.assertIn('$ResumeTask -and $EnableGitHubPublication', self.launcher)
        self.assertIn("$ResumeTask -and $ValidationProfile -ne 'CodeOnly'", self.launcher)
        self.assertIn('$ResumeTask -and $RecoverValidatedBranch', self.launcher)
        self.assertIn("'-ResumeTask'", self.launcher)
        self.assertIn("$ResumeTask -and ($DryRun -or -not $RunImplementation", self.controller)

    def test_v222_resume_rejects_ambiguous_or_published_state(self):
        self.assertIn("('(?m)^# GH-' + $IssueNumber + '\\s*$')", self.controller)
        self.assertIn("('(?m)^- Title: ' + [regex]::Escape($selected.title) + '\\s*$')", self.controller)
        self.assertIn("('(?m)^## Branch\\r?\\n\\s*' + [regex]::Escape($taskBranch) + '\\s*$')", self.controller)
        for required in (
            'strictStatus.Count -ne 1',
            'exactly one untracked task-state file',
            'Task state is not a regular file',
            'Task state size is invalid',
            'Orchestration: PASS',
            'Requirements: NOT_RUN',
            'product_requirements',
            'Current branch does not match',
            'agent-in-progress',
            'Resume refuses a published issue branch',
            'Resume requires an uncommitted task branch',
        ):
            self.assertIn(required, self.controller)

    def test_v222_resume_rechecks_orchestration_without_claiming_again(self):
        self.assertIn('Re-running read-only orchestration', self.controller)
        self.assertLess(self.controller.index("if ($ResumeTask) {\n    Section 'Verify Interrupted Requirements Task'"),
                        self.controller.index('Section "Claim GitHub Issue"'))
        self.assertIn('else {\nSection "Verify Development Branch"', self.controller)
        self.assertIn('No pull request was created."\n}', self.controller)

    def test_v222_resume_rejects_duplicate_fields_and_git_resolution_errors(self):
        self.assertIn("Resume state field is missing or duplicated: $field", self.controller)
        self.assertIn("[regex]::Matches($stateText, $pattern).Count -ne 1", self.controller)
        self.assertIn("Cannot resolve current integration HEAD.", self.controller)
        self.assertIn("$taskHead -notmatch '^[0-9a-f]{40}$'", self.controller)


if __name__ == "__main__":
    unittest.main()
