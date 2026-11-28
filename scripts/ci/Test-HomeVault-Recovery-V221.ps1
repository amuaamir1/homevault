# Disposable, offline behavioral tests for Recover-HomeVault-DraftPR.ps1.
# Uses a temporary script copy and mock git/gh functions; never invokes real gh.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$source = Join-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) 'Recover-HomeVault-DraftPR.ps1'
if (-not (Test-Path -LiteralPath $source -PathType Leaf)) { throw "Recovery controller missing: $source" }

$testRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("HomeVault-V221-RecoveryTest-" + [guid]::NewGuid().ToString('N'))
$repo = Join-Path $testRoot 'repo'
$runRoot = Join-Path $testRoot 'HomeVaultAgent\runs'
$oldLocalAppData = $env:LOCALAPPDATA
$oldLocation = Get-Location
$sha = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'
$parent = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb'
$tree = 'cccccccccccccccccccccccccccccccccccccccc'
$issue = 123
$branch = 'ai/issue-123-fixture'
$global:mockStateProfile = 'Full'
$global:mockCalls = New-Object System.Collections.Generic.List[string]
$global:mockPRCount = 0

function global:git {
    $cmd = ($args -join ' ')
    $global:mockCalls.Add("git $cmd")
    $global:LASTEXITCODE = 0
    switch -Regex ($cmd) {
        '^branch --show-current$' { return 'ai/issue-123-fixture' }
        '^status --porcelain=v1 --untracked-files=all$' { return }
        '^diff --cached --quiet(?: --)?$' { return }
        '^rev-parse --git-path ' { return (Join-Path $testRoot 'unused-git-operation-state') }
        '^remote get-url origin$' { return 'https://github.com/amuaamir1/homevault.git' }
        '^rev-parse HEAD$' { return $sha }
        '^rev-parse HEAD\^\{tree\}$' { return $tree }
        '^log -1 --pretty=%s$' { return 'feat: implement HomeVault GH-123' }
        '^rev-list --parents -n 1 HEAD$' { return "$sha $parent" }
        '^diff-tree --no-commit-id --name-only -r HEAD(?: --)?$' { return @('.agent-state/tasks/GH-123.md','lib/example.dart') }
        '^show HEAD:.agent-state/tasks/GH-123.md$' { return "# GH-123`n## Status`nIMPLEMENTATION_VALIDATED`n## Stage`nQA_READY`n## Validation Profile`n$global:mockStateProfile`n## Android Build Gate`nNOT_RUN (delegated)`n## Gates`n- Local Validation: PASS" }
        '^fetch --no-tags origin ' { return }
        '^rev-parse refs/remotes/origin/' { return $parent }
        '^merge-base --is-ancestor ' { return }
        '^ls-remote --heads origin ' { return "$sha`trefs/heads/$branch" }
        default { throw "Unrecognized mock git command: $cmd" }
    }
}
function global:gh {
    $cmd = ($args -join ' ')
    $global:mockCalls.Add("gh $cmd")
    $global:LASTEXITCODE = 0
    if ($cmd -eq 'auth status') { return }
    if ($cmd -match '^pr list ') { return '[]' }
    if ($cmd -match '^issue view ') { return '{"title":"Fixture only","state":"OPEN","labels":[{"name":"ai-agent-task"}]}' }
    if ($cmd -match '^pr create ') {
        $global:mockPRCount++
        return 'MOCK DRAFT PR CREATED'
    }
    throw "Unrecognized mock gh command: $cmd"
}
function Assert-Test([bool]$condition,[string]$message) { if (-not $condition) { throw "TEST FAILED: $message" } }
function Run-Case([string]$name,[string]$expected,[bool]$allowCreate=$false) {
    $global:mockPRCount = 0
    $global:mockCalls.Clear()
    $recovery = Join-Path $repo 'Recover-HomeVault-DraftPR.ps1'
    $outputText = ''
    try {
        $outputText = (& $recovery -IssueNumber $issue -PublishDraftPR *>&1 | Out-String)
    } catch {
        $outputText += "`n$($_.Exception.Message)"
    }
    if ($allowCreate) {
        Assert-Test ($global:mockPRCount -eq 1) "$name should reach exactly one mocked draft-PR create. $outputText"
    } else {
        Assert-Test ($global:mockPRCount -eq 0) "$name unexpectedly reached PR create. $outputText"
        Assert-Test ($outputText -match [regex]::Escape($expected)) "$name did not fail with '$expected': $outputText"
    }
    Assert-Test (@($global:mockCalls | Where-Object { $_ -match '^gh pr create ' }).Count -eq $global:mockPRCount) "$name command log mismatch."
    Write-Host "PASS: $name" -ForegroundColor Green
}

try {
    New-Item -ItemType Directory -Path $repo,$runRoot -Force | Out-Null
    Copy-Item -LiteralPath $source -Destination (Join-Path $repo 'Recover-HomeVault-DraftPR.ps1')
    Set-Content -LiteralPath (Join-Path $repo 'AGENTS.md') -Value 'Test fixture; never use real GitHub.'
    $env:LOCALAPPDATA = $testRoot
    Set-Location -LiteralPath $repo

    $global:mockStateProfile = 'CodeOnly'
    Run-Case 'CodeOnly state blocked' 'CodeOnly cannot publish'
    $global:mockStateProfile = 'Full'
    Run-Case 'missing receipt blocked' 'publication receipt missing'

    $validationName = '123-20261129-000001-validation-1.log'
    $reviewName = '123-20261129-000001-gate-evidence.log'
    $validationPath = Join-Path $runRoot $validationName
    $reviewPath = Join-Path $runRoot $reviewName
    $validationContent = "GH-123 validation 2026-11-29T00:00:00; profile=Full; DebugAPK=REQUIRED`nHOMEVAULT_VALIDATION_GATE: DebugAPK PASS`nHOMEVAULT_VALIDATION_COMPLETE: PASS"
    Set-Content -LiteralPath $validationPath -Value $validationContent -Encoding UTF8
    $reviewContent = @(
        @('qa_automation','security_privacy','code_reviewer') | ForEach-Object {
            "===== $_ | 2026-11-29T00:00:00 | PASS =====`nHOMEVAULT_GATE_BEGIN`nROLE: $_`nSTATUS: PASS`nUNRESOLVED_SEVERITY: NONE`nHOMEVAULT_GATE_END"
        }
    ) -join "`n"
    Set-Content -LiteralPath $reviewPath -Value $reviewContent -Encoding UTF8
    $receiptPath = Join-Path $runRoot "123-$sha-publication-receipt.json"
    $receipt = [ordered]@{
        Schema=1; Issue=$issue; Branch=$branch; Commit=$sha; Parent=$parent; Tree=$tree;
        ValidationProfile='Full'; DebugAPK='PASS'; QA='PASS'; Security='PASS'; CodeReview='PASS';
        ValidationLogName=$validationName;
        ValidationLogSHA256=(Get-FileHash -LiteralPath $validationPath -Algorithm SHA256).Hash;
        ReviewLogName=$reviewName;
        ReviewLogSHA256=(Get-FileHash -LiteralPath $reviewPath -Algorithm SHA256).Hash
    }
    function Save-Receipt { Set-Content -LiteralPath $receiptPath -Value ($receipt | ConvertTo-Json -Compress) -Encoding UTF8 }

    $receipt.Commit = 'dddddddddddddddddddddddddddddddddddddddd'
    Save-Receipt
    Run-Case 'commit mismatch blocked' 'receipt does not belong to this commit'
    $receipt.Commit = $sha
    $receipt.Tree = 'dddddddddddddddddddddddddddddddddddddddd'
    Save-Receipt
    Run-Case 'Git tree mismatch blocked' 'Git tree differs'
    $receipt.Tree = $tree
    $receipt.DebugAPK = 'NOT_RUN'
    Save-Receipt
    Run-Case 'missing APK PASS blocked' 'lacks Full debug APK PASS'
    $receipt.DebugAPK = 'PASS'
    Save-Receipt
    Add-Content -LiteralPath $validationPath -Value 'tampered'
    Run-Case 'modified validation evidence blocked' 'Final validation log hash mismatch'
    Set-Content -LiteralPath $validationPath -Value $validationContent -Encoding UTF8
    Add-Content -LiteralPath $reviewPath -Value 'tampered'
    Run-Case 'modified review evidence blocked' 'Review evidence log hash mismatch'
    Set-Content -LiteralPath $reviewPath -Value $reviewContent -Encoding UTF8
    Run-Case 'valid Full evidence reaches mock draft PR' '' $true
    Write-Host 'PASS: all offline recovery cases; no real git/gh operations invoked.' -ForegroundColor Green
}
finally {
    Set-Location $oldLocation
    $env:LOCALAPPDATA = $oldLocalAppData
    Remove-Item Function:\git -ErrorAction SilentlyContinue
    Remove-Item Function:\gh -ErrorAction SilentlyContinue
    if (Test-Path -LiteralPath $testRoot) {
        Remove-Item -LiteralPath $testRoot -Recurse -Force
    }
}

