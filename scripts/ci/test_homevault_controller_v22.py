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


if __name__ == "__main__":
    unittest.main()
