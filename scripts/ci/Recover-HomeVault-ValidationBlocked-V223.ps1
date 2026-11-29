# Human-authorized, local-only continuation of a CodeOnly implementation blocked by Codex sandbox networking.
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][ValidateRange(1,999999)][int]$IssueNumber,
    [switch]$AuthorizeRecovery,
    [switch]$PreflightOnly
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../..')).Path
Set-Location -LiteralPath $root

function Assert($condition, [string]$message) { if (-not $condition) { throw $message } }
function Invoke-VerifiedGit([string[]]$arguments) {
    $result = @(& git @arguments)
    Assert ($LASTEXITCODE -eq 0) "Git verification failed: $($arguments -join ' ')"
    return $result
}
function Section([string]$source, [string]$name) {
    $escaped = [regex]::Escape($name)
    $hits = [regex]::Matches($source, "(?ms)^## $escaped\s*\r?\n(?<body>.*?)(?=^## |\z)")
    Assert ($hits.Count -eq 1) "Missing or duplicate task-state heading: $name"
    return $hits[0].Groups['body'].Value.Trim()
}
function ExactField([string]$source, [string]$name, [string]$expected) {
    Assert ((Section $source $name) -ceq $expected) "Task-state $name is not the expected $expected"
}
function Pass([string]$name, [string]$tool, [string[]]$arguments) {
    Write-Host "VALIDATE: $name" -ForegroundColor Cyan
    & $tool @arguments
    Assert ($LASTEXITCODE -eq 0) "Local validation failed: $name ($LASTEXITCODE)"
}
function CheckedPaths {
    $paths = @(Invoke-VerifiedGit -arguments @('status','--porcelain=v1','--untracked-files=all','--'))
    Assert ($paths.Count -gt 0) 'Recovery requires existing source changes.'
    $found = New-Object System.Collections.Generic.List[string]
    foreach ($line in $paths) {
        Assert ($line.Length -ge 4) 'Malformed Git status entry.'
        $path = $line.Substring(3).Replace('\','/')
        Assert (-not $path.Contains(' -> ')) 'Renames are not authorized for recovery.'
        Assert ($line.Substring(0,2) -in @(' M','??')) "Staged, deleted, or otherwise ambiguous path: $path"
        Assert (-not $found.Contains($path)) "Duplicate changed path: $path"
        if ($path -ne $stateRel) {
            Assert ($path -match '^(lib|test)/[A-Za-z0-9_./-]+$') "Unauthorized changed path: $path"
            $item = Get-Item -LiteralPath $path -Force -ErrorAction Stop
            Assert (-not $item.PSIsContainer -and -not ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) "Nonregular or linked source path: $path"
        }
        $found.Add($path)
    }
    Assert ($found.Contains($stateRel)) 'Untracked task-state file is required.'
    return @($found | Where-Object { $_ -ne $stateRel } | Sort-Object)
}
function Fingerprint([string[]]$paths) {
    $entries = @((Invoke-VerifiedGit -arguments @('rev-parse','HEAD') | Select-Object -First 1))
    foreach ($path in $paths) {
        $entries += "$path|$((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash)"
    }
    return ($entries -join "`n")
}

try {
    Assert $AuthorizeRecovery 'Explicit -AuthorizeRecovery is required.'
    $stateRel = ".agent-state/tasks/GH-$IssueNumber.md"
    Assert (Test-Path -LiteralPath $stateRel -PathType Leaf) 'Existing issue task state is missing.'
    $branch = (Invoke-VerifiedGit -arguments @('branch','--show-current') | Select-Object -First 1).Trim()
    Assert ($branch -match "^ai/issue-$IssueNumber-[a-z0-9][a-z0-9-]*$") 'Wrong issue feature branch.'
    $head = (Invoke-VerifiedGit -arguments @('rev-parse','HEAD') | Select-Object -First 1).Trim()
    $base = (Invoke-VerifiedGit -arguments @('rev-parse','origin/develop/feature-developmenet') | Select-Object -First 1).Trim()
    Assert ($head -ceq $base) 'Recovery requires HEAD exactly at current origin development HEAD.'
    $remoteTask = @(Invoke-VerifiedGit -arguments @('ls-remote','--heads','origin',$branch))
    Assert ($remoteTask.Count -eq 0) 'Published task branch cannot use local-only recovery.'
    $staged = @(Invoke-VerifiedGit -arguments @('diff','--cached','--name-only','--'))
    Assert ($staged.Count -eq 0) 'Staged changes are prohibited.'
    $unmerged = @(Invoke-VerifiedGit -arguments @('ls-files','--unmerged','--'))
    Assert ($unmerged.Count -eq 0) 'Unmerged files are prohibited.'
    foreach ($operation in @('MERGE_HEAD','CHERRY_PICK_HEAD','REVERT_HEAD','REBASE_HEAD','REBASE_APPLY','rebase-merge','rebase-apply','sequencer')) {
        $path = (Invoke-VerifiedGit -arguments @('rev-parse','--git-path',$operation) | Select-Object -First 1).Trim()
        Assert (-not (Test-Path -LiteralPath $path)) "Incomplete Git operation: $operation"
    }
    $stateItem = Get-Item -LiteralPath $stateRel -Force
    Assert (-not ($stateItem.Attributes -band [IO.FileAttributes]::ReparsePoint)) 'Task state cannot be a symlink.'
    $trackedState = @(Invoke-VerifiedGit -arguments @('ls-files','--',$stateRel))
    Assert ($trackedState.Count -eq 0) 'Task state must remain untracked.'
    $original = Get-Content -LiteralPath $stateRel -Raw
    Assert ($original.StartsWith("# GH-$IssueNumber`n") -or $original.StartsWith("# GH-$IssueNumber`r`n")) 'Task-state heading mismatch.'
    ExactField $original 'Status' 'BLOCKED'
    ExactField $original 'Stage' 'HUMAN_REVIEW'
    ExactField $original 'Branch' $branch
    ExactField $original 'Current Owner' 'human'
    ExactField $original 'Repair Attempts' '0 / 3'
    $issueSection = Section $original 'GitHub Issue'
    Assert ([regex]::Matches($issueSection, "(?m)^- Number: $IssueNumber\r?$").Count -eq 1) 'Issue number does not match.'
    $titleMatch = [regex]::Matches($issueSection, '(?m)^- Title: (.+)\r?$')
    Assert ($titleMatch.Count -eq 1) 'Missing or duplicate issue title.'
    $urlMatch = [regex]::Matches($issueSection, "(?m)^- URL: https://github\.com/amuaamir1/homevault/issues/$IssueNumber\r?$")
    Assert ($urlMatch.Count -eq 1) 'Task-state issue URL does not match.'
    $gates = Section $original 'Gates'
    $expectedGates = [ordered]@{
        'Orchestration'='PASS'; 'Requirements'='PASS'; 'UX'='PASS'; 'Architecture'='SKIPPED';
        'Planning Reconciliation'='PASS'; 'Implementation'='BLOCKED'; 'Local Validation'='NOT_RUN';
        'QA'='NOT_RUN'; 'Security'='NOT_RUN'; 'Code Review'='NOT_RUN';
        'Release Readiness'='NOT_RUN'; 'Human Review'='NOT_RUN'
    }
    $gateLines = @($gates -split '\r?\n' | Where-Object { $_.Trim() })
    Assert ($gateLines.Count -eq $expectedGates.Count) 'Task-state gate count mismatch.'
    foreach ($key in $expectedGates.Keys) {
        $literal = "- ${key}: $($expectedGates[$key])"
        Assert (@($gateLines | Where-Object { $_ -ceq $literal }).Count -eq 1) "Task-state gate mismatch: $key"
    }
    $implementation = Section $original 'Implementation Handoff'
    Assert ($implementation -match '(?m)^- Status: BLOCKED\r?$') 'Only implementation-blocked handoffs are recoverable.'
    Assert ($implementation -match '(?i)sandbox networking blocked Flutter tests') 'Recovery applies only to sandbox networking test blockage.'
    $summaryMatch = [regex]::Matches($implementation, '(?m)^- Summary: (.+)\r?$')
    Assert ($summaryMatch.Count -eq 1) 'Implementation summary is invalid.'
    $planning = Section $original 'Planning Reconciliation'
    Assert ($planning -match '(?m)^- Status: PASS\r?$') 'Planning reconciliation must have passed.'
    Assert ($planning -match '(?m)^- Run Flutter Developer: YES\r?$') 'Flutter developer must have been authorized.'
    Assert ($planning -match '(?m)^- Run Backend Data: NO\r?$') 'Backend changes are outside recovery scope.'
    $planSummary = [regex]::Matches($planning, '(?m)^- Summary: (.+)\r?$')
    $planNext = [regex]::Matches($planning, '(?m)^- Exact next action: (.+)\r?$')
    Assert ($planSummary.Count -eq 1 -and $planNext.Count -eq 1) 'Planning details are malformed.'
    $declaredText = Section $original 'Implementation Changed Paths'
    $declared = @($declaredText -split '\r?\n' | ForEach-Object { $_.Trim() })
    Assert ($declared.Count -eq 2) 'This limited recovery requires exactly two implementation paths.'
    $expectedPaths = @('lib/screens/reminders/reminder_center_screen.dart','test/reminder_center_screen_test.dart')
    foreach ($path in $expectedPaths) { Assert ($declared -ccontains "- $path") "Unexpected or missing implementation path: $path" }
    Assert ($declared.Count -eq @($declared | Sort-Object -Unique).Count) 'Duplicate implementation paths are forbidden.'
    $actual = @(CheckedPaths)
    Assert ($actual.Count -eq $expectedPaths.Count) 'Actual changed source path count differs from the approved paths.'
    foreach ($path in $expectedPaths) { Assert ($actual -ccontains $path) "Approved path is not changed: $path" }
    $before = Fingerprint ($actual + @($stateRel))
    $stateHash = (Get-FileHash -LiteralPath $stateRel -Algorithm SHA256).Hash
    Write-Host 'PASS: validation-blocked recovery preflight (no files changed).' -ForegroundColor Green
    if ($PreflightOnly) { return }

    $issueJson = (& gh issue view $IssueNumber --repo amuaamir1/homevault --json number,title,state | Out-String).Trim()
    Assert ($LASTEXITCODE -eq 0) 'Unable to validate current GitHub issue identity.'
    $issue = $issueJson | ConvertFrom-Json
    Assert ($issue.number -eq $IssueNumber -and $issue.title -ceq $titleMatch[0].Groups[1].Value.Trim() -and $issue.state -eq 'OPEN') 'GitHub issue identity or state changed.'
    Assert ((Get-Content -LiteralPath 'lib/firebase_options.dart' -Raw).Contains('HOMEVAULT ANALYSIS-ONLY STUB')) 'CodeOnly requires its local analysis-only Firebase stub.'
    & git check-ignore --quiet -- lib/firebase_options.dart
    Assert ($LASTEXITCODE -eq 0) 'Firebase analysis-only stub must be Git-ignored.'
    foreach ($tool in @('python','flutter','dart')) { Assert ($null -ne (Get-Command $tool -ErrorAction SilentlyContinue)) "Validation tool missing: $tool" }
    Pass 'Source safety' 'python' @('scripts/ci/homevault_ci.py','validate-source')
    Pass 'Dependency resolution' 'flutter' @('pub','get','--enforce-lockfile')
    Pass 'Lockfile reproducibility' 'python' @('scripts/ci/homevault_ci.py','validate-lock')
    Pass 'Formatting' 'dart' @('format','--output=none','--set-exit-if-changed','lib','test')
    Pass 'Flutter analyze' 'flutter' @('analyze')
    Pass 'Focused tests' 'flutter' @('test','test/reminder_center_screen_test.dart','--concurrency=1')
    Pass 'Full tests' 'flutter' @('test','--concurrency=1')
    $afterPaths = @(CheckedPaths)
    Assert (($afterPaths -join "`n") -ceq ($actual -join "`n")) 'Validation changed the allowed source path set.'
    Assert ((Fingerprint ($actual + @($stateRel))) -ceq $before) 'Validation changed source files or task state.'
    Assert ((Get-FileHash -LiteralPath $stateRel -Algorithm SHA256).Hash -eq $stateHash) 'Task state changed during validation.'
    $validated = @"
# GH-$IssueNumber

## GitHub Issue

$issueSection

## Status

IMPLEMENTATION_VALIDATED

## Stage

QA_READY

## Branch

$branch

## Validation Profile

CodeOnly

## Android Build Gate

NOT_RUN (CodeOnly; Android APK was not built)

## Gates

- Orchestration: PASS
- Requirements: PASS
- UX: PASS
- Architecture: SKIPPED
- Planning Reconciliation: PASS
- Implementation: PASS
- Local Validation: PASS
- QA: NOT_RUN
- Security: NOT_RUN
- Code Review: NOT_RUN
- Release Readiness: NOT_RUN
- Human Review: NOT_RUN

## Repair Attempts

0 / 3

## Current Owner

qa_automation

## Planning Reconciliation

- Status: PASS
- Run Flutter Developer: YES
- Run Backend Data: NO
- Summary: $($planSummary[0].Groups[1].Value.Trim())
- Exact next action: $($planNext[0].Groups[1].Value.Trim())

## Implementation Handoff

- Status: PASS
- Summary: Recovered existing implementation after host-controlled CodeOnly validation; original agent reported sandbox network test blockage.
- Exact next action: Run independent QA, security and engineering review. No publication is authorized.

## Implementation Changed Paths

- lib/screens/reminders/reminder_center_screen.dart
- test/reminder_center_screen_test.dart

## Local Validation

- Source safety: PASS
- Dependency resolution: PASS
- Lockfile reproducibility: PASS
- Formatting: PASS
- Flutter analyze: PASS
- Focused tests: PASS
- Full Flutter tests: PASS
- Post-validation write boundary: PASS

## Validation

Controller preparation: PASS
Planning chain: PASS
flutter_developer: PASS
Write-boundary enforcement: PASS
Local Flutter validation: PASS

## Recovery Audit

- Recovery mechanism: V2.2.3 explicitly authorized validation-blocked CodeOnly continuation
- Original implementation status: BLOCKED
- Original blocker: Codex sandbox networking blocked Flutter tests
- Recovery HEAD: $head
- Original state SHA256: $stateHash
- Android APK: NOT_RUN
- Publication: NOT_AUTHORIZED

## Blockers

None.

## Next Action

Run independent QA and security validation in a later controller phase.
"@
    # A temporary file is not used here: an interruption must never be interpreted as successful validation.
    Set-Content -LiteralPath $stateRel -Value $validated -Encoding UTF8
    Write-Host 'PASS: host-side CodeOnly validation; QA_READY state recorded. No commit, push or PR was created.' -ForegroundColor Green
}
catch {
    throw "HOMEVAULT RECOVERY BLOCKED: $($_.Exception.Message). Task state is not promoted on validation failure."
}
