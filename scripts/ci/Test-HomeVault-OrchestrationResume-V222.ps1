# Offline tests of the real controller's orchestrator handoff and requirements runner.
# No real Git, gh, Codex, Flutter, or repository mutation occurs.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'

$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$source = (Get-Content -LiteralPath (Join-Path $root 'HomeVault-AgentController.ps1') -Raw) -replace "`r`n", "`n"

function Extract-Block([string]$start, [string]$end) {
    $first = $source.IndexOf($start, [StringComparison]::Ordinal)
    $last = $source.IndexOf($end, [StringComparison]::Ordinal)
    if ($first -lt 0 -or $last -le $first) { throw "Controller test boundary changed: $start" }
    return $source.Substring($first, $last - $first)
}

$handoffSource = Extract-Block '$handoffMatches = [regex]::Matches(' "# Convert next owner to controller stage."
if ($handoffSource -notmatch "Requirements resume requires a PASS orchestrator handoff") {
    throw 'Requirements-stage resume guard is missing from the controller.'
}
# The real invalid-handoff path exits. Replace only that exit in this test copy.
$handoffSource = $handoffSource.Replace('    exit 1', "    throw 'Mocked controller exit 1'")
$handoffBlock = [scriptblock]::Create($handoffSource)

$requirementsSource = Extract-Block '$requirementsLines = New-Object' '# Codex may echo the prompt containing an example handoff.'
$requirementsBlock = [scriptblock]::Create($requirementsSource)

$IssueNumber = 91
$taskId = 'GH-91'
$Repo = 'amuaamir1/homevault'
$taskBranch = 'ai/issue-91-improve-reminder-center-refresh-button-accessibi'
$selected = [pscustomobject]@{number=91;title='[AI TASK] Improve Reminder Center refresh button accessibility';url='https://github.com/amuaamir1/homevault/issues/91'}
$ResumeTask = $true
$orchestrationSummary = 'Scoped UI change'
$requirementsTask = 'Mock requirements task'
$script:mockAgentExit = 0
$script:mockAgentOutput = ''
$script:ghCalls = New-Object 'System.Collections.Generic.List[string]'
$agentRunner = 'Mock-AgentRunner'

function Fail([string]$message) { throw $message }
function Section([string]$message) { }
function gh {
    param([Parameter(ValueFromRemainingArguments=$true)][string[]]$Parts)
    [void]$script:ghCalls.Add(($Parts -join ' '))
    $global:LASTEXITCODE = 0
}
function Mock-AgentRunner {
    param([string]$Role, [string]$Task)
    if ($Role -ne 'requirements') { throw "Unexpected agent role: $Role" }
    $global:LASTEXITCODE = $script:mockAgentExit
    return $script:mockAgentOutput
}
function Check([bool]$condition, [string]$label) {
    if (-not $condition) { throw "FAIL: $label" }
    Write-Host "PASS: $label" -ForegroundColor Green
}
function Make-Handoff([string]$status, [string]$owner) {
    return "HOMEVAULT_HANDOFF_BEGIN`nSTATUS: $status`nNEXT_OWNER: $owner`nSUMMARY: Scoped UI change`nEXACT_NEXT_ACTION: Confirm requirements`nHOMEVAULT_HANDOFF_END"
}
function Test-Handoff([string]$label, [string]$output, [bool]$expectPass, [string]$expectedError='') {
    $agentOutput = $output
    $errorText = ''
    $passed = $false
    try { & $handoffBlock; $passed = $true } catch { $errorText = $_.Exception.Message }
    Check ($passed -eq $expectPass -and ($expectPass -or $errorText -match [regex]::Escape($expectedError))) $label
}

$testDir = Join-Path ([IO.Path]::GetTempPath()) ('HomeVault-V222-Transition-' + [guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Path $testDir -Force)
$taskStatePath = Join-Path $testDir 'GH-91.md'
try {
    Test-Handoff 'valid requirements handoff accepted' (Make-Handoff 'PASS' 'product_requirements') $true
    Test-Handoff 'different next owner rejected' (Make-Handoff 'PASS' 'ux_workflow') $false 'Requirements resume requires a PASS'
    Test-Handoff 'blocked orchestrator handoff rejected' (Make-Handoff 'BLOCKED' 'product_requirements') $false 'Requirements resume requires a PASS'
    Test-Handoff 'unsupported status rejected' (Make-Handoff 'INVALID' 'product_requirements') $false 'Unsupported orchestrator STATUS'
    Test-Handoff 'missing next-owner field rejected' "HOMEVAULT_HANDOFF_BEGIN`nSTATUS: PASS`nSUMMARY: X`nEXACT_NEXT_ACTION: Y`nHOMEVAULT_HANDOFF_END" $false 'missing one or more required fields'
    Test-Handoff 'final handoff wins over echoed prompt' ((Make-Handoff 'PASS' 'ux_workflow') + "`n" + (Make-Handoff 'PASS' 'product_requirements')) $true

    $script:ghCalls.Clear()
    Test-Handoff 'missing handoff exits blocked' 'No handoff supplied' $false 'Mocked controller exit 1'
    Check ((Test-Path -LiteralPath $taskStatePath) -and ((Get-Content -LiteralPath $taskStatePath -Raw) -match 'Orchestration: BLOCKED')) 'missing handoff records blocked state'
    Check ($script:ghCalls.Count -eq 1 -and $script:ghCalls[0] -match 'agent-blocked') 'missing handoff requests blocked label only'

    $script:mockAgentOutput = 'Requirements agent failed'
    $script:mockAgentExit = 7
    $script:ghCalls.Clear()
    $requirementsError = ''
    try { & $requirementsBlock } catch { $requirementsError = $_.Exception.Message }
    Check ($requirementsError -match 'product_requirements exited with code 7') 'requirements agent failure stops controller'
    Check ((Get-Content -LiteralPath $taskStatePath -Raw) -match 'Requirements: BLOCKED') 'requirements failure records blocked gate'
    Check ($script:ghCalls.Count -eq 1 -and $script:ghCalls[0] -match 'agent-blocked') 'requirements failure requests blocked label only'

    $script:mockAgentOutput = 'HOMEVAULT_REQUIREMENTS_HANDOFF_BEGIN'
    $script:mockAgentExit = 0
    $script:ghCalls.Clear()
    $success = $true
    try { & $requirementsBlock } catch { $success = $false }
    Check ($success -and $script:ghCalls.Count -eq 0) 'requirements agent success proceeds without GitHub writes'

    Write-Host 'PASS: all offline orchestration-to-requirements tests; no external tools invoked.' -ForegroundColor Green
}
finally {
    if (Test-Path -LiteralPath $testDir) { Remove-Item -LiteralPath $testDir -Recurse -Force }
}
