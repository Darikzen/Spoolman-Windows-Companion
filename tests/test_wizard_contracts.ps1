# Execute production call sites with native/WinForms dependencies substituted.
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$wizard=Join-Path $root 'src/wizard.ps1'
. (Join-Path $root 'src/identity.ps1')
$tokens=$null; $errors=$null
$ast=[System.Management.Automation.Language.Parser]::ParseFile($wizard,[ref]$tokens,[ref]$errors)
if($errors.Count){throw ($errors|Out-String)}
$functions=$ast.FindAll({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst]},$true)
foreach($fn in $functions){Invoke-Expression $fn.Extent.Text}
# Native process execution itself is exercised by test_operations.ps1 with real executables.
function Invoke-SpoolmanNative {
    param($Executable,[string[]]$Arguments,[scriptblock]$OnLine,[scriptblock]$OnPulse)
    $saved=$ErrorActionPreference
    try{$ErrorActionPreference='Continue'; $lines=@(& $Executable @Arguments 2>&1 | ForEach-Object {"$_"})}finally{$ErrorActionPreference=$saved}
    return ($lines -join "`r`n")
}
function Mock-NativeTool {
    param([Parameter(ValueFromRemainingArguments=$true)][string[]]$Words)
    $script:Seen=$Words; $global:LASTEXITCODE=0; 'fixture success'
}
$uv='Mock-NativeTool'; $pythonHome='/fixture/python';$pythonRequest='>=3.10,<3.15'
$call=$ast.FindAll({param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Invoke-Checked' -and $n.Extent.Text -like '*--no-registry*'},$true)[0]
Invoke-Expression $call.Extent.Text | Out-Null
if(($script:Seen -join '|') -ne '--no-config|python|install|>=3.10,<3.15|--install-dir|/fixture/python|--no-bin|--no-registry') {
    throw ('Native command lost production arguments: '+($script:Seen -join '|'))
}
'PASS: exact production uv install call forwards all arguments'
# Model the PS5 native-stderr ErrorRecord seam, which PS7 native processes no longer reproduce.
function Mock-StderrTool {
    Write-Error 'fixture native progress on stderr'
    $global:LASTEXITCODE=0
    'fixture stdout'
}
$captured=Invoke-Checked -Executable 'Mock-StderrTool' -Arguments @()
if($captured -notlike '*fixture stdout*' -or $captured -notlike '*fixture native progress*') { throw 'Native stdout/stderr capture contract failed' }
'PASS: progress on stderr does not abort an exit-zero native tool'
$wizardSourceRoot=Join-Path $root 'src'
foreach($name in @('Portable','Service')) {
    $assign=$ast.FindAll({param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq ('$script:'+$name)},$true)[0]
    Invoke-Expression ($assign.Extent.Text.Replace('$PSScriptRoot','$wizardSourceRoot'))
    $file=Get-Variable -Name $name -Scope Script -ValueOnly
    if(-not(Test-Path -LiteralPath $file -PathType Leaf)){throw "Packaged helper path is invalid: $file"}
}
'PASS: wizard resolves actual packaged helpers without a duplicated src directory'
$script:Root='/fixture'; $script:App='/fixture/app'; $script:Config='/fixture/config.json'
function Get-SpoolmanCanonicalPath {param($Path) [IO.Path]::GetFullPath($Path)}
function Get-Config {[pscustomobject]@{base_python='/fixture/tools/python/python.exe'}}
function Get-CimInstance {
    param($ClassName,$ErrorAction)
    [pscustomobject]@{ExecutablePath='/fixture/.venv/Scripts/python.exe';CommandLine='/fixture/.venv/Scripts/python.exe /fixture/app/installer/service.py --worker /fixture/config.json'}
}
if(@(Get-OwnedProcesses).Count -ne 1){throw 'Owned venv redirector is not recognized at its actual install location'}
'PASS: ownership checks use the installed venv location'
$command=$ast.FindAll({param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Invoke-Checked' -and $n.Extent.Text -like "*'find'*"},$true)[0]
Invoke-Expression $command.Extent.Text | Out-Null
if('--managed-python' -notin $script:Seen){throw 'Python discovery can select an unrelated system interpreter'}
'PASS: runtime discovery requests private managed Python only'
# Simulate a restore startup that leaves a worker alive; rollback must stop it first.
$scratch=if($env:TMPDIR){$env:TMPDIR}else{[IO.Path]::GetTempPath()}
$script:Root=Join-Path $scratch ('restore-contract-'+[guid]::NewGuid().ToString())
$script:Data=Join-Path $script:Root 'data'; $script:Backups=Join-Path $script:Root 'backups'; $script:Version='0.27.1'
New-Item -ItemType Directory -Path $script:Data,$script:Backups -Force | Out-Null
Set-Content (Join-Path $script:Data 'spoolman.db') 'fixture only'
$script:WorkerActive=$true; $script:Restores=0; $script:Starts=0; $script:Stops=0
function Get-Config {[pscustomobject]@{data=$script:Data}}
function Test-Api {[pscustomobject]@{version='0.27.1'}}
function Assert-ReadyOwnership {param($Config,$Api)}
function Stop-OwnedRuntime {$script:WorkerActive=$false; $script:Stops++}
function Start-OwnedRuntime {
    $script:WorkerActive=$true; $script:Starts++
    if($script:Starts -eq 1){throw 'simulated startup failure with live worker'}
    [pscustomobject]@{version='0.27.1'}
}
function Export-Database {param($DbPath,$OutputPath) Set-Content -LiteralPath $OutputPath 'rollback fixture'}
function Invoke-Checked {
    param($Executable,[string[]]$Arguments)
    if($Arguments[1] -eq 'restore'){
        if($script:WorkerActive){throw 'Database replacement attempted while a worker is alive'}
        $script:Restores++
    }
    'fixture result'
}
try {
    try {Import-Backup 'fixture.zip' | Out-Null; throw 'Expected initial start failure'} catch {
        if($_ -notlike '*simulated startup failure with live worker*'){throw}
    }
    if($script:Restores -ne 2 -or $script:Stops -ne 2){throw 'Restore rollback stop ordering failed'}
    'PASS: failed-start rollback waits for worker stop before replacing inventory'
} finally {Remove-Item -LiteralPath $script:Root -Recurse -Force}
