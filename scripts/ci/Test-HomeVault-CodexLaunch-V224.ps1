# Offline behavioral checks for the real Invoke-Agent function from HomeVault-AgentFinish.ps1.
# A disposable codex.cmd is placed first on PATH. No real Codex, GitHub or Flutter call is made.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$source = Join-Path $PSScriptRoot '..\..\HomeVault-AgentFinish.ps1'
if (-not (Test-Path -LiteralPath $source -PathType Leaf)) { throw 'Finish controller source is missing.' }

$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($source, [ref]$tokens, [ref]$parseErrors)
if (@($parseErrors).Count -ne 0) { throw 'Finish controller cannot be parsed.' }
$functionNodes = @($ast.FindAll({ param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq 'Invoke-Agent'
}, $true))
if ($functionNodes.Count -ne 1) { throw 'Expected exactly one Invoke-Agent function.' }
$functionText = $functionNodes[0].Extent.Text
if ($functionText -notmatch "Get-Command 'codex\.cmd' -CommandType Application" -or
    $functionText -notmatch '\$exitCode\s*=\s*\$LASTEXITCODE' -or
    $functionText -notmatch '\$ErrorActionPreference\s*=\s*\$previousErrorActionPreference') {
    throw 'Finish controller launch contract has changed; human review required.'
}

$scratch = Join-Path ([IO.Path]::GetTempPath()) ('homevault-v224-launch-' + [guid]::NewGuid().ToString('N'))
$oldPath = $env:PATH
$oldResponse = $env:HOMEVAULT_MOCK_RESPONSE
$oldExit = $env:HOMEVAULT_MOCK_EXIT
$oldSkip = $env:HOMEVAULT_MOCK_SKIP_FINAL
$oldLocation = Get-Location
$oldPreference = $ErrorActionPreference

function Assert($condition, [string]$message) { if (-not $condition) { throw $message } }

function Run-Case([string]$name, [bool]$expectSuccess, [string]$expectedFailure) {
    $result = $null
    $failure = ''
    $ErrorActionPreference = 'Stop'
    try { $result = Invoke-Agent 'qa_automation' 'Read-only offline fixture.' 'read-only' }
    catch { $failure = $_.Exception.Message }
    Assert ($ErrorActionPreference -eq 'Stop') "$name failed to restore ErrorActionPreference."
    if ($expectSuccess) {
        Assert (-not $failure) "$name unexpectedly failed: $failure"
        Assert ($result.Status -eq 'PASS' -and $result.UnresolvedSeverity -eq 'NONE') "$name did not return the PASS gate."
        Assert (Test-Path -LiteralPath $result.TranscriptPath -PathType Leaf) "$name has no captured transcript."
        $transcript = Get-Content -LiteralPath $result.TranscriptPath -Raw
        Assert ($transcript -match 'Offline Codex stderr banner') "$name did not capture stderr."
    }
    else {
        Assert ($failure.Contains($expectedFailure)) "$name failed for an unexpected reason: $failure"
    }
    Write-Host "PASS: $name" -ForegroundColor Green
}

try {
    $bin = Join-Path $scratch 'bin'
    $LogRoot = Join-Path $scratch 'runs'
    $IssueNumber = 91
    $RunStamp = 'offline-v224'
    $roleDir = Join-Path $scratch '.codex/agents'
    New-Item -ItemType Directory -Path $bin,$LogRoot,$roleDir -Force | Out-Null
    Set-Content -LiteralPath (Join-Path $roleDir 'qa_automation.toml') -Value 'Offline read-only QA fixture.' -Encoding UTF8

    $fakeCmd = @'
@echo off
setlocal
set "out="
:next_arg
if "%~1"=="" goto run
if /I "%~1"=="--output-last-message" (
  set "out=%~2"
  shift
  shift
  goto next_arg
)
shift
goto next_arg
:run
echo Offline Codex stderr banner 1>&2
if "%HOMEVAULT_MOCK_EXIT%"=="7" exit /b 7
if "%HOMEVAULT_MOCK_SKIP_FINAL%"=="1" exit /b 0
if "%out%"=="" exit /b 8
copy /y "%HOMEVAULT_MOCK_RESPONSE%" "%out%" >nul
if errorlevel 1 exit /b 9
exit /b 0
'@
    Set-Content -LiteralPath (Join-Path $bin 'codex.cmd') -Value $fakeCmd -Encoding Ascii
    Set-Content -LiteralPath (Join-Path $bin 'codex.ps1') -Value 'throw "Wrong Codex executable"' -Encoding Ascii
    $env:PATH = "$bin;$oldPath"
    $resolved = Get-Command 'codex.cmd' -CommandType Application -ErrorAction Stop
    Assert ($resolved.Source -eq (Join-Path $bin 'codex.cmd')) 'Mock codex.cmd was not selected.'

    # Load the actual function body, without executing the rest of HomeVault-AgentFinish.ps1.
    . ([scriptblock]::Create($functionText))
    Set-Location -LiteralPath $scratch
    $response = Join-Path $scratch 'response.txt'
    $env:HOMEVAULT_MOCK_RESPONSE = $response
    $env:HOMEVAULT_MOCK_EXIT = '0'
    $env:HOMEVAULT_MOCK_SKIP_FINAL = '0'

    $good = @'
Offline QA examined the focused Reminder Center tooltip behavior and the corresponding widget test.
The controlled fixture confirms that no publication commands run, and that the output contract is checked.
HOMEVAULT_GATE_BEGIN
ROLE: qa_automation
STATUS: PASS
UNRESOLVED_SEVERITY: NONE
SUMMARY: Focused offline fixture passed.
EVIDENCE: Reminder Center source and widget test contract.
CHECKS: Mock Codex output capture and gate validation.
FINDINGS: None
RISKS: None
EXACT_NEXT_ACTION: Continue to the next independent review.
HOMEVAULT_GATE_END
'@
    Set-Content -LiteralPath $response -Value $good -Encoding Ascii
    Run-Case 'valid gate with stderr banner' $true ''

    $env:HOMEVAULT_MOCK_EXIT = '7'
    Run-Case 'nonzero Codex exit rejected' $false 'Codex process failed with exit code 7'
    $env:HOMEVAULT_MOCK_EXIT = '0'

    $env:HOMEVAULT_MOCK_SKIP_FINAL = '1'
    Run-Case 'missing final response rejected' $false 'Missing qa_automation final response'
    $env:HOMEVAULT_MOCK_SKIP_FINAL = '0'

    Set-Content -LiteralPath $response -Value 'No machine gate was returned.' -Encoding Ascii
    Run-Case 'malformed final gate rejected' $false 'invalid number of machine-gate starts'

    $env:PATH = "$env:SystemRoot\System32;$env:SystemRoot"
    Run-Case 'missing codex.cmd rejected' $false 'codex.cmd'

    Write-Host 'PASS: all V2.2.4 offline Codex launch cases; no real Codex/GitHub/Flutter operations invoked.' -ForegroundColor Green
}
finally {
    $env:PATH = $oldPath
    $env:HOMEVAULT_MOCK_RESPONSE = $oldResponse
    $env:HOMEVAULT_MOCK_EXIT = $oldExit
    $env:HOMEVAULT_MOCK_SKIP_FINAL = $oldSkip
    $ErrorActionPreference = $oldPreference
    Set-Location $oldLocation
    if (Test-Path -LiteralPath $scratch) { Remove-Item -LiteralPath $scratch -Recurse -Force }
}
