# Offline preflight and validation lifecycle tests. All external commands are mocked.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$source = Join-Path $PSScriptRoot 'Recover-HomeVault-ValidationBlocked-V223.ps1'
if (-not (Test-Path -LiteralPath $source)) { throw 'Recovery source missing.' }
$scratch = Join-Path ([IO.Path]::GetTempPath()) ('homevault-v223-test-' + [guid]::NewGuid().ToString('N'))
$global:mockBranch = 'ai/issue-91-improve-reminder-center-refresh-button-accessibi'
$global:mockHead = 'ab4d56f36fe0ce7fba2c30bbec7aae4e19ae580f'
$global:mockBase = $global:mockHead
$global:mockRemoteBranch = $false
$global:mockExtraPath = $false
$global:mockStaged = $false
$global:mockFailAt = ''
$global:mockMutate = ''
$global:mockValidationCalls = New-Object 'System.Collections.Generic.List[string]'
function git {
    $command = ($args -join ' ')
    $global:LASTEXITCODE = 0
    switch -Regex ($command) {
        '^branch --show-current$' { return $global:mockBranch }
        '^rev-parse HEAD$' { return $global:mockHead }
        '^rev-parse origin/develop/feature-developmenet$' { return $global:mockBase }
        '^ls-remote --heads origin ' { if ($global:mockRemoteBranch) { return 'ab4d56f refs/heads/mock' }; return }
        '^diff --cached --name-only --$' { if ($global:mockStaged) { return 'test/reminder_center_screen_test.dart' }; return }
        '^ls-files --unmerged --$' { return }
        '^rev-parse --git-path ' { return '.git/never-present' }
        '^ls-files -- .agent-state/tasks/GH-91.md$' { return }
        '^check-ignore --quiet -- lib/firebase_options.dart$' { return }
        '^check-ignore --quiet lib/firebase_options\.dart$' {
            $global:LASTEXITCODE = 0
            return
        }
        '^status --porcelain=v1 --untracked-files=all --$' {
            $status = @(' M lib/screens/reminders/reminder_center_screen.dart',' M test/reminder_center_screen_test.dart','?? .agent-state/tasks/GH-91.md')
            if ($global:mockExtraPath) { $status += ' M android/app/build.gradle.kts' }
            return $status
        }
        default { throw "Unrecognized mocked git operation: $command" }
    }
}
function gh {
    $flattenedArgs = foreach ($argument in $args) {
        if ($argument -is [array]) {
            foreach ($item in $argument) {
                [string]$item
            }
        } else {
            [string]$argument
        }
    }

    $command = $flattenedArgs -join ' '

    $expected = '^issue view 91 --repo amuaamir1/homevault --json (?:number,title,state|number title state)$'

    if ($command -notmatch $expected) {
        throw "Unexpected mocked GitHub call: $command"
    }

    $global:LASTEXITCODE = 0

    return '{"number":91,"title":"[AI TASK] Improve Reminder Center refresh button accessibility","state":"OPEN"}'
}
function Mock-Validation([string]$name) {
    $global:mockValidationCalls.Add($name)
    $global:LASTEXITCODE = if ($global:mockFailAt -ceq $name) { 1 } else { 0 }
    if ($global:mockMutate -ceq $name) {
        Add-Content -LiteralPath (Join-Path $scratch 'test/reminder_center_screen_test.dart') -Value 'mutated during validation'
    }
    if ($global:mockMutate -ceq "$name-state") {
        Add-Content -LiteralPath $global:mockStatePath -Value 'mutated during validation'
    }
    if ($global:mockMutate -ceq "$name-platform") { $global:mockExtraPath = $true }
}
function python { Mock-Validation ('python ' + ($args -join ' ')) }
function flutter { Mock-Validation ('flutter ' + ($args -join ' ')) }
function dart { Mock-Validation ('dart ' + ($args -join ' ')) }
function Run-Case([string]$name, [bool]$accepted, [string]$messageFragment) {
    $previous = Get-Location
    $output = ''
    $result = 0
    try {
        $output = (& $global:copiedRecovery -IssueNumber 91 -AuthorizeRecovery -PreflightOnly 2>&1 | Out-String)
    }
    catch {
        $result = 1
        $output = $_.Exception.Message
    }
    finally {
        Set-Location $previous
    }
    if ($accepted -and $result -ne 0) { throw "FAIL: $name; $output" }
    if (-not $accepted -and $result -eq 0) { throw "FAIL: $name incorrectly accepted." }
    if (-not $accepted -and -not $output.Contains($messageFragment)) { throw "FAIL: $name; wrong reason: $output" }
    Write-Host "PASS: $name" -ForegroundColor Green
}
function Run-LifecycleCase([string]$name, [bool]$accepted, [string]$failAt, [string]$mutateAt, [string]$expectedError) {
    $originalLocation = Get-Location
    Set-Content -LiteralPath $script:statePath -Value $script:fixture
    Set-Content -LiteralPath (Join-Path $scratch 'test/reminder_center_screen_test.dart') -Value 'expect(find.byTooltip("Refresh warranty reminder schedule"), findsOneWidget);'
    $global:mockFailAt = $failAt
    $global:mockMutate = $mutateAt
    $global:mockExtraPath = $false
    $global:mockValidationCalls.Clear()
    $failure = ''
    try { & $global:copiedRecovery -IssueNumber 91 -AuthorizeRecovery | Out-Null }
    catch { $failure = $_.Exception.Message }
    finally { Set-Location $originalLocation }
    if ($accepted) {
        if ($failure) { throw "FAIL: $name; unexpected failure: $failure" }
        $updated = Get-Content -LiteralPath $script:statePath -Raw
        if ($updated -notmatch '(?m)^IMPLEMENTATION_VALIDATED\s*$' -or $updated -notmatch '(?m)^QA_READY\s*$') { throw "FAIL: $name did not reach QA_READY." }
        if ($updated -notmatch 'Original implementation status: BLOCKED' -or $updated -notmatch 'Android APK: NOT_RUN') { throw "FAIL: $name lost recovery audit evidence." }
    }
    else {
        if (-not $failure.Contains($expectedError)) { throw "FAIL: $name; unexpected failure: $failure" }
        $updated = Get-Content -LiteralPath $script:statePath -Raw
        if ($updated -match '(?m)^IMPLEMENTATION_VALIDATED\s*$' -or $updated -match '(?m)^QA_READY\s*$') { throw "FAIL: $name incorrectly promoted task state." }
    }
    Write-Host "PASS: $name" -ForegroundColor Green
}
try {
    New-Item -ItemType Directory -Force -Path (Join-Path $scratch 'scripts/ci'),(Join-Path $scratch '.agent-state/tasks'),(Join-Path $scratch 'lib/screens/reminders'),(Join-Path $scratch 'test') | Out-Null
    $global:copiedRecovery = Join-Path $scratch 'scripts/ci/Recover-HomeVault-ValidationBlocked-V223.ps1'
    Copy-Item -LiteralPath $source -Destination $global:copiedRecovery
    Set-Content -LiteralPath (Join-Path $scratch 'lib/screens/reminders/reminder_center_screen.dart') -Value 'Tooltip(message: "Refresh warranty reminder schedule")'
    Set-Content -LiteralPath (Join-Path $scratch 'test/reminder_center_screen_test.dart') -Value 'expect(find.byTooltip("Refresh warranty reminder schedule"), findsOneWidget);'
    $script:statePath = Join-Path $scratch '.agent-state/tasks/GH-91.md'
    $global:mockStatePath = $script:statePath
    $script:fixture = @'
# GH-91

## GitHub Issue

- Number: 91
- Title: [AI TASK] Improve Reminder Center refresh button accessibility
- URL: https://github.com/amuaamir1/homevault/issues/91

## Status

BLOCKED

## Stage

HUMAN_REVIEW

## Branch

ai/issue-91-improve-reminder-center-refresh-button-accessibi

## Gates

- Orchestration: PASS
- Requirements: PASS
- UX: PASS
- Architecture: SKIPPED
- Planning Reconciliation: PASS
- Implementation: BLOCKED
- Local Validation: NOT_RUN
- QA: NOT_RUN
- Security: NOT_RUN
- Code Review: NOT_RUN
- Release Readiness: NOT_RUN
- Human Review: NOT_RUN

## Repair Attempts

0 / 3

## Current Owner

human

## Planning Reconciliation

- Status: PASS
- Run Flutter Developer: YES
- Run Backend Data: NO
- Summary: Existing agreed UI-only tooltip task.
- Exact next action: Run developer and local tests.

## Implementation Handoff

- Status: BLOCKED
- Summary: Added tooltip and test, but sandbox networking blocked Flutter tests.
- Exact next action: Rerun tests outside the sandbox.

## Implementation Changed Paths

- lib/screens/reminders/reminder_center_screen.dart
- test/reminder_center_screen_test.dart

## Blockers

Sandbox networking blocked Flutter tests.
'@
    Set-Content -LiteralPath $script:statePath -Value $script:fixture
    Run-Case 'valid blocked state accepted without changing files' $true ''
    $originalHash = (Get-FileHash $script:statePath -Algorithm SHA256).Hash
    $global:mockBranch = 'ai/issue-92-wrong'
    Run-Case 'wrong branch rejected' $false 'Wrong issue feature branch'
    $global:mockBranch = 'ai/issue-91-improve-reminder-center-refresh-button-accessibi'
    $global:mockBase = '0000000000000000000000000000000000000000'
    Run-Case 'stale development HEAD rejected' $false 'requires HEAD exactly'
    $global:mockBase = $global:mockHead
    $global:mockRemoteBranch = $true
    Run-Case 'published issue branch rejected' $false 'Published task branch'
    $global:mockRemoteBranch = $false
    $global:mockStaged = $true
    Run-Case 'staged changes rejected' $false 'Staged changes'
    $global:mockStaged = $false
    $global:mockExtraPath = $true
    Run-Case 'unexpected platform change rejected' $false 'Unauthorized changed path'
    $global:mockExtraPath = $false
    Set-Content -LiteralPath $script:statePath -Value ($script:fixture.Replace('HUMAN_REVIEW','QA_READY'))
    Run-Case 'advanced task state rejected' $false 'Task-state Stage'
    Set-Content -LiteralPath $script:statePath -Value ($script:fixture.Replace('sandbox networking blocked Flutter tests','other blocker'))
    Run-Case 'unrecognized blocker rejected' $false 'sandbox networking test blockage'
    Set-Content -LiteralPath $script:statePath -Value $script:fixture
    if ((Get-FileHash $script:statePath -Algorithm SHA256).Hash -ne $originalHash) { throw 'Preflight modified the fixture state.' }
    Set-Content -LiteralPath (Join-Path $scratch 'lib/firebase_options.dart') -Value '// HOMEVAULT ANALYSIS-ONLY STUB'
    foreach ($command in @(
        'python scripts/ci/homevault_ci.py validate-source',
        'flutter pub get --enforce-lockfile',
        'python scripts/ci/homevault_ci.py validate-lock',
        'dart format --output=none --set-exit-if-changed lib test',
        'flutter analyze',
        'flutter test test/reminder_center_screen_test.dart --concurrency=1',
        'flutter test --concurrency=1'
    )) {
        Run-LifecycleCase "failure at $command remains blocked" $false $command '' 'Local validation failed:'
    }
    Run-LifecycleCase 'source mutation during validation remains blocked' $false '' 'flutter analyze' 'Validation changed source files'
    Run-LifecycleCase 'task state mutation during validation remains blocked' $false '' 'flutter analyze-state' 'Validation changed source files or task state'
    Run-LifecycleCase 'platform change during validation remains blocked' $false '' 'flutter analyze-platform' 'Unauthorized changed path'
    Run-LifecycleCase 'successful host validation records QA_READY and recovery audit' $true '' '' ''
    Write-Host 'PASS: all offline V2.2.3 lifecycle cases; no real git, gh, Codex or Flutter actions.' -ForegroundColor Green
}
finally {
    Set-Location $PSScriptRoot
    if (Test-Path -LiteralPath $scratch) { Remove-Item -LiteralPath $scratch -Recurse -Force }
}
