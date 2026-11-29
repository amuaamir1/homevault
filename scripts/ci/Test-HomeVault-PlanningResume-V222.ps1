# Offline V2.2.2 requirements-stage recovery preflight behavioral tests.
# Loads only the resume-preflight block from the real controller, with mock git.
# Does not run the controller, Codex, GitHub CLI, or any real Git command.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'

$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$controller = Get-Content -LiteralPath (Join-Path $root 'HomeVault-AgentController.ps1') -Raw
$controller = $controller -replace "`r`n", "`n"
$beginMarker = "if (`$ResumeTask) {`n    Section 'Verify Interrupted Requirements Task'"
$endMarker = "`nelse {`nSection `"Verify Development Branch`""
$begin = $controller.IndexOf($beginMarker, [StringComparison]::Ordinal)
$end = $controller.IndexOf($endMarker, [StringComparison]::Ordinal)
if ($begin -lt 0 -or $end -le $begin) {
    throw 'Resume preflight boundaries changed; update the harness after human review.'
}
$resumeSource = $controller.Substring($begin, $end - $begin)
# Diagnostic instrumentation exists only in this disposable test harness.
# The real controller is not modified and remains fail-closed.
$resumeSource = $resumeSource.Replace(
    "Fail 'Interrupted requirements state is missing, duplicated, or inconsistent.'",
    'Fail ("Interrupted requirements state is missing, duplicated, or inconsistent. Failed pattern: $pattern")'
)
$resumeBlock = [scriptblock]::Create($resumeSource)

$issueNumber = 91
$taskBranch = 'ai/issue-91-improve-reminder-center-refresh-button-accessibi'
$selected = [pscustomobject]@{ number = 91; title = '[AI TASK] Improve Reminder Center refresh button accessibility' }
$currentBranch = $taskBranch
$taskStatePath = '.agent-state/tasks/GH-91.md'
$DevelopmentBranch = 'develop/feature-developmenet'
$ResumeTask = $true
$script:baseCommit = '1111111111111111111111111111111111111111'
$script:taskCommit = $script:baseCommit
$script:published = $false
$script:gitCalls = New-Object 'System.Collections.Generic.List[string]'

function Section([string]$message) { }
function Fail([string]$message) { throw $message }
function git {
    param([Parameter(ValueFromRemainingArguments=$true)][string[]]$Parts)
    $call = $Parts -join ' '
    [void]$script:gitCalls.Add($call)
    $global:LASTEXITCODE = 0
    switch -Regex ($call) {
        '^fetch origin develop/feature-developmenet$' { return }
        '^rev-parse origin/develop/feature-developmenet$' { return $script:baseCommit }
        '^rev-parse HEAD$' { return $script:taskCommit }
        '^ls-remote --heads origin ai/issue-91-' { if ($script:published) { return '111111 refs/heads/ai/issue-91-test' }; return }
        default { throw "Unexpected Git operation during offline test: $call" }
    }
}

$fixture = @'
# GH-91

## GitHub Issue

- Number: 91
- Title: [AI TASK] Improve Reminder Center refresh button accessibility
- URL: https://github.com/amuaamir1/homevault/issues/91

## Status

PLANNING

## Stage

REQUIREMENTS

## Branch

ai/issue-91-improve-reminder-center-refresh-button-accessibi

## Gates

- Orchestration: PASS
- Requirements: NOT_RUN
- UX: NOT_RUN
- Architecture: NOT_RUN
- Implementation: NOT_RUN
- QA: NOT_RUN
- Security: NOT_RUN
- Code Review: NOT_RUN
- Release Readiness: NOT_RUN
- Human Review: NOT_RUN

## Current Owner

product_requirements
'@

$testDir = Join-Path ([System.IO.Path]::GetTempPath()) ('HomeVault-V222-OffLine-' + [guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Path (Join-Path $testDir '.agent-state/tasks') -Force)
$priorDirectory = (Get-Location).Path

function Test-Resume([string]$name, [string]$state, [bool]$expectedPass, [string]$expectedError = '') {
    Set-Content -LiteralPath $taskStatePath -Value $state -Encoding UTF8
    $script:gitCalls.Clear()
    $errorText = ''
    $passed = $false
    try { & $resumeBlock; $passed = $true }
    catch { $errorText = $_.Exception.Message }
    if ($passed -ne $expectedPass) { throw "FAIL: $name; error: $errorText" }
    if (-not $expectedPass -and $errorText -notmatch [regex]::Escape($expectedError)) {
        throw "FAIL: $name; expected '$expectedError', got '$errorText'"
    }
    if ($expectedPass) {
        if ($script:gitCalls -notcontains 'fetch origin develop/feature-developmenet') {
            throw 'FAIL: successful resume did not verify the current integration head.'
        }
    }
    Write-Host "PASS: $name" -ForegroundColor Green
}

try {
    Set-Location -LiteralPath $testDir
    Test-Resume 'valid requirements state is accepted' $fixture $true
    Test-Resume 'wrong issue number rejected' ($fixture.Replace('- Number: 91','- Number: 92')) $false 'missing, duplicated, or inconsistent'
    Test-Resume 'wrong issue title rejected' ($fixture.Replace('refresh button accessibility','different behavior')) $false 'missing, duplicated, or inconsistent'
    Test-Resume 'wrong state branch rejected' ($fixture.Replace('ai/issue-91-improve-reminder-center-refresh-button-accessibi','ai/issue-91-other')) $false 'missing, duplicated, or inconsistent'
    Test-Resume 'duplicate issue number rejected' ($fixture + "`r`n- Number: 92") $false 'duplicated: Number'
    Test-Resume 'duplicate requirement gate rejected' ($fixture + "`r`n- Requirements: BLOCKED") $false 'duplicated: Requirements'
    Test-Resume 'duplicate owner rejected' ($fixture + "`r`n## Current Owner`r`nother") $false 'duplicate or missing structural headings'
    Test-Resume 'advanced implementation rejected' ($fixture.Replace('- Implementation: NOT_RUN','- Implementation: PASS')) $false 'advanced Implementation gate'
    Test-Resume 'requirements already run rejected' ($fixture.Replace('- Requirements: NOT_RUN','- Requirements: PASS')) $false 'missing, duplicated, or inconsistent'
    Test-Resume 'orchestrator not passed rejected' ($fixture.Replace('- Orchestration: PASS','- Orchestration: BLOCKED')) $false 'missing, duplicated, or inconsistent'
    Test-Resume 'duplicate stage heading rejected' ($fixture + "`r`n## Stage`r`nREQUIREMENTS") $false 'missing, duplicated, or inconsistent'
    $currentBranch = 'ai/issue-91-different'
    Test-Resume 'wrong current branch rejected' $fixture $false 'exact issue-derived branch'
    $currentBranch = $taskBranch
    $script:taskCommit = '2222222222222222222222222222222222222222'
    Test-Resume 'divergent HEAD rejected' $fixture $false 'current integration HEAD'
    $script:taskCommit = $script:baseCommit
    $script:published = $true
    Test-Resume 'published branch rejected' $fixture $false 'published issue branch'
    Write-Host 'PASS: all V2.2.2 offline preflight cases; no real git/gh/codex operations invoked.' -ForegroundColor Green
}
finally {
    Set-Location -LiteralPath $priorDirectory
    if (Test-Path -LiteralPath $testDir) { Remove-Item -LiteralPath $testDir -Recurse -Force }
}
