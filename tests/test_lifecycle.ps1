$ErrorActionPreference='Stop'; Set-StrictMode -Version 2
$root=Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'src/identity.ps1')
$ast=[System.Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'src/wizard.ps1'),[ref]$null,[ref]$null)
foreach($fn in $ast.FindAll({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst]},$true)){Invoke-Expression $fn.Extent.Text}
function Assert-Life($Value,$Message){if(-not $Value){throw $Message}}
$scratch=if($env:TMPDIR){$env:TMPDIR}else{[IO.Path]::GetTempPath()}
$script:Root=Join-Path $scratch ('life-'+[guid]::NewGuid()); New-Item -ItemType Directory $script:Root|Out-Null
$script:App=Join-Path $script:Root 'app'; $script:Config=Join-Path $script:Root 'config.json'; $script:Logs=Join-Path $script:Root 'logs'; $script:Marker=Join-Path $script:Root 'enabled.flag'; $script:TaskName='SpoolmanNative'; $script:Version='0.27.1'
$script:FixtureConfig=[pscustomobject]@{owner_sid='S-1-5-21-99';base_python='fixture-base.exe';port=17913;data=(Join-Path $script:Root 'data');version='0.27.1';bind_addresses=@('127.0.0.1')}
$script:Api=[pscustomobject]@{version='0.27.1';data_dir=$script:FixtureConfig.data}
$script:Processes=@([pscustomobject]@{ProcessId=123})
$script:ListenerRows=@([pscustomobject]@{LocalAddress='127.0.0.1';LocalPort=17913;OwningProcess=123})
$script:TaskPresent=$true; $script:StartCalls=0; $script:RegisterCalls=0
function Get-Config {$script:FixtureConfig}
function Test-OwnedTask {param($Config) $script:TaskPresent}
function Get-OwnedProcesses {$script:Processes}
function Test-Api {$script:Api}
function Get-NetTCPConnection {param($LocalPort,$State,$ErrorAction) $script:ListenerRows}
function Get-CimInstance {param($ClassName,$Filter,$ErrorAction) [pscustomobject]@{ExecutablePath='foreign.exe';CommandLine='not an owned command'}}
function Get-ScheduledTask {param($TaskName,$ErrorAction) if($script:TaskPresent){[pscustomobject]@{State='Ready'}}}
function Write-SetupStage {param($Name,$Detail)}
function Invoke-SetupPulse {param($AllowCancel)}
function Register-OwnedTask {param($Config) $script:RegisterCalls++; $script:TaskPresent=$true}
function Start-ScheduledTask {
 param($TaskName)
 $script:StartCalls++; $script:Api=[pscustomobject]@{version='0.27.1';data_dir=$script:FixtureConfig.data}; $script:Processes=@([pscustomobject]@{ProcessId=123}); $script:ListenerRows=@([pscustomobject]@{LocalAddress='127.0.0.1';LocalPort=17913;OwningProcess=123})
}
try {
 $result=Start-OwnedRuntime
 Assert-Life ($result.data_dir -eq $script:FixtureConfig.data -and $script:StartCalls -eq 0) 'Already-owned healthy API was restarted or rejected'
 'PASS: healthy exact-owned running instance is idempotent'
 $script:ListenerRows[0].OwningProcess=456; $blocked=$false
 try{[void](Start-OwnedRuntime)}catch{$failureMessage=$_.Exception.Message; $blocked=$failureMessage -like '*456*'}
 Assert-Life $blocked "Foreign listener not rejected with PID; actual error: $failureMessage"
 Assert-Life ($script:StartCalls -eq 0) 'A foreign listener caused a second start'
 $script:ListenerRows[0].OwningProcess=123; $script:Api.data_dir='different-data'; $blocked=$false
 try{[void](Start-OwnedRuntime)}catch{$blocked=$true}
 Assert-Life $blocked 'Wrong inventory API was accepted'
 'PASS: foreign listener and wrong inventory API are refused without task starts'
 $script:Api=$null; $script:Processes=@(); $script:ListenerRows=@(); $script:TaskPresent=$false
 $result=Start-OwnedRuntime
 Assert-Life ($script:RegisterCalls -eq 1 -and $script:StartCalls -eq 1 -and $result.data_dir -eq $script:FixtureConfig.data) 'Owned config with missing task did not safely recreate and start its task'
 'PASS: own config with missing task recreates only its validated task and starts once'
} finally {Remove-Item -LiteralPath $script:Root -Recurse -Force}
