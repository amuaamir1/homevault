# Offline V2.2.2 launcher/finish handoff tests.
# Uses code extracted from the actual launcher with mocked Run functions.
# Never executes Git, GitHub, Codex, Flutter, or a child PowerShell process.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'

$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$launcherText = (Get-Content -LiteralPath (Join-Path $root 'Start-HomeVault-Autonomous.ps1') -Raw) -replace "`r`n", "`n"

$beginMarker = "    if (`$RecoverBlockedValidation) {`n        Write-Host 'RECOVERY: independently revalidating blocked CodeOnly implementation;"
$endMarker = "`n    `$finalBranch = Get-GitBranch"
$begin = $launcherText.IndexOf($beginMarker, [StringComparison]::Ordinal)
$end = $launcherText.IndexOf($endMarker, [StringComparison]::Ordinal)
if ($begin -lt 0 -or $end -le $begin) {
    throw 'Launcher resume/finish boundaries changed; human review is required.'
}
$dispatchBlock = [scriptblock]::Create($launcherText.Substring($begin, $end - $begin))

# Use the real launcher authorization expressions, without running its setup.
$guardLines = @($launcherText -split "`n" | Where-Object {
    $_ -match '^\s+Assert \(-not \(\$ResumeTask -and '
})
if ($guardLines.Count -ne 4) {
    throw 'Expected exactly four explicit resume authorization checks.'
}
$guardBlock = [scriptblock]::Create($guardLines -join "`n")

$IssueNumber = 91
$root = 'C:\Offline-HomeVault-Fixture'
$ResumeTask = $true
$RecoverBlockedValidation = $false
$RecoverValidatedBranch = $false
$EnableLocalImplementation = $true
$EnableGitHubPublication = $false
$ValidationProfile = 'CodeOnly'
$MaxRepairs = 2
$script:calls = New-Object 'System.Collections.Generic.List[object]'
$script:failController = $false
$script:failFinish = $false

function Assert($condition, [string]$message) {
    if (-not $condition) { throw $message }
}
function Run([string]$tool, [string[]]$arguments) {
    [void]$script:calls.Add([pscustomobject]@{ Kind='Controller'; Tool=$tool; Arguments=@($arguments) })
    if ($script:failController) { throw 'Mock controller exited with 1' }
}
function Run-Finish([string[]]$arguments) {
    [void]$script:calls.Add([pscustomobject]@{ Kind='Finish'; Arguments=@($arguments) })
    if ($script:failFinish) { throw 'Mock finish exited with 1' }
}
function Check([bool]$condition, [string]$label) {
    if (-not $condition) { throw "FAIL: $label" }
    Write-Host "PASS: $label" -ForegroundColor Green
}
function Verify-Blocked([string]$label, [string]$message) {
    $errorText = ''
    try { & $guardBlock } catch { $errorText = $_.Exception.Message }
    Check ($errorText -match [regex]::Escape($message)) $label
}

try {
    & $guardBlock
    Check $true 'valid CodeOnly resume authorization'

    $EnableGitHubPublication = $true
    Verify-Blocked 'resume rejects publication' 'Planning resume cannot publish'
    $EnableGitHubPublication = $false

    $RecoverValidatedBranch = $true
    Verify-Blocked 'resume rejects recovery-mode combination' 'Planning resume and validated-branch recovery'
    $RecoverValidatedBranch = $false

    $ValidationProfile = 'Full'
    Verify-Blocked 'resume rejects Full profile' 'restricted to CodeOnly'
    $ValidationProfile = 'CodeOnly'

    $EnableLocalImplementation = $false
    Verify-Blocked 'resume requires local-implementation authorization' 'requires explicit -EnableLocalImplementation'
    $EnableLocalImplementation = $true

    & $dispatchBlock
    Check ($script:calls.Count -eq 2) 'resume dispatch invokes exactly two handoffs'
    Check ($script:calls[0].Kind -eq 'Controller' -and $script:calls[0].Arguments -contains '-ResumeTask' -and $script:calls[0].Arguments -contains 'CodeOnly') 'resume dispatch passes CodeOnly and -ResumeTask'
    Check ($script:calls[1].Kind -eq 'Finish' -and $script:calls[1].Arguments -notcontains '-PublishDraftPR') 'CodeOnly finish has no publication flag'

    $script:calls.Clear()
    $script:failController = $true
    $controllerError = ''
    try { & $dispatchBlock } catch { $controllerError = $_.Exception.Message }
    Check ($controllerError -eq 'Mock controller exited with 1' -and $script:calls.Count -eq 1 -and $script:calls[0].Kind -eq 'Controller') 'controller failure blocks finish execution'
    $script:failController = $false

    $script:calls.Clear()
    $script:failFinish = $true
    $finishError = ''
    try { & $dispatchBlock } catch { $finishError = $_.Exception.Message }
    Check ($finishError -eq 'Mock finish exited with 1' -and $script:calls.Count -eq 2) 'finish failure propagates to launcher'

    Write-Host 'PASS: all offline resume dispatch cases; no external tools invoked.' -ForegroundColor Green
}
finally {
    # Mocked tests create no repositories, run artifacts, or temporary files.
}
