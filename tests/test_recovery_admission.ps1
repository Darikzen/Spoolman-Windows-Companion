# Production install/recovery entry with only privileged task/process seams substituted.
$ErrorActionPreference='Stop'; Set-StrictMode -Version 2
$projectRoot=Split-Path -Parent $PSScriptRoot
$ast=[System.Management.Automation.Language.Parser]::ParseFile((Join-Path $projectRoot 'src/wizard.ps1'),[ref]$null,[ref]$null)
foreach($fn in $ast.FindAll({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst]},$true)){Invoke-Expression $fn.Extent.Text}
function Assert-Recovery($Value,$Message){if(-not $Value){throw $Message}}
$scratch=if($env:TMPDIR){$env:TMPDIR}else{[IO.Path]::GetTempPath()}
$script:Root=Join-Path $scratch ('recovery-'+[guid]::NewGuid()); $script:App=Join-Path $script:Root 'app'; $script:Logs=Join-Path $script:Root 'logs'; $script:Config=Join-Path $script:Root 'config.json'; $script:Portable=Join-Path $projectRoot 'src/portable.py'; $script:Service=Join-Path $projectRoot 'src/service.py'; $script:TaskName='SpoolmanNative'; $script:StatusBox=$null
$script:FixtureConfig=[pscustomobject]@{owner_sid='S-1-5-21-99';port=17913;bind_addresses=@('127.0.0.1');base_python='fixture-base.exe';app=(Join-Path $script:App 'upstream');data=(Join-Path $script:Root 'data');version='0.27.1'}
$script:TaskFixture=[pscustomobject]@{State='Ready';Principal=[pscustomobject]@{UserId='fixture-user'};Actions=@([pscustomobject]@{Execute=(Join-Path $script:Root '.venv/Scripts/pythonw.exe');Arguments=('"'+(Join-Path $script:App 'installer/service.py')+'" --supervise "'+$script:Config+'"')})}
$script:Starts=0; $script:Stops=0; $script:Registrations=0
function Get-Config {$script:FixtureConfig}
function Get-ScheduledTask {param($TaskName,$ErrorAction) $script:TaskFixture}
function Resolve-AccountSid {param($Account) if($Account -eq 'fixture-user'){'S-1-5-21-99'}else{'S-1-5-21-98'}}
function Stop-OwnedRuntime {$script:Stops++}
function Test-Api {$null}
function Start-OwnedRuntime {$script:Starts++; [pscustomobject]@{version='0.27.1'}}
function Register-OwnedTask {param($Config) $script:Registrations++}
New-Item -ItemType Directory -Force -Path (Join-Path $script:App 'upstream/spoolman'),$script:FixtureConfig.data | Out-Null
Set-Content (Join-Path $script:App 'upstream/spoolman/main.py') 'real package-layout fixture'
$db=Join-Path $script:FixtureConfig.data 'spoolman.db'; Set-Content $db 'sentinel inventory bytes'
$before=[IO.File]::ReadAllBytes($db)
try {
 $result=Install-Spoolman 17913 $false '' '' ''
 Assert-Recovery ($result -like '*17913*' -and $script:Starts -eq 1 -and $script:Registrations -eq 0) 'Owned Ready task did not resume without replacement'
 Assert-Recovery ([Convert]::ToBase64String($before) -eq [Convert]::ToBase64String([IO.File]::ReadAllBytes($db))) 'Inventory bytes changed during helper repair'
 Assert-Recovery (Test-Path (Join-Path $script:App 'installer/service.py')) 'Repair did not promote a helper'
 'PASS: actual task validator admits owned Ready-task repair; preserves inventory bytes/port/task and correct upstream layout'
 $script:TaskFixture.Principal.UserId='foreign-user'; $rejected=$false
 try{Install-Spoolman 17913 $false '' '' ''|Out-Null}catch{$rejected=$true}
 Assert-Recovery ($rejected -and $script:Starts -eq 1) 'Foreign task was modified or resumed'
 $script:TaskFixture.Principal.UserId='fixture-user'; $rejected=$false
 try{Install-Spoolman 1793 $false '' '' ''|Out-Null}catch{$rejected=$true}
 Assert-Recovery ($rejected -and $script:FixtureConfig.port -eq 17913) 'Literal wrong port input changed configured port'
 'PASS: foreign task and changed-port attempt rejected before another start'
 $savedTask=$script:TaskFixture; $script:TaskFixture=$null
 $result=Install-Spoolman 17913 $false '' '' ''
 Assert-Recovery ($script:Registrations -eq 1 -and $script:Starts -eq 2) 'Missing owned task did not enter controlled registration/recovery'
 'PASS: existing own config with missing startup registration is recoverable'
 $script:TaskFixture=$savedTask; $script:VerifiedReady=$false
 function Test-Api {[pscustomobject]@{version='0.27.1';data_dir=$script:FixtureConfig.data}}
 function Assert-ReadyOwnership {param($Config,$Api) $script:VerifiedReady=$true}
 $stops=$script:Stops; $starts=$script:Starts
 $helper=Join-Path $script:App 'installer/service.py'; Set-Content $helper 'healthy helper sentinel'
 $result=Install-Spoolman 17913 $false '' '' ''
 Assert-Recovery ($script:VerifiedReady -and $script:Stops -eq $stops -and $script:Starts -eq $starts -and (Get-Content $helper -Raw).Trim() -eq 'healthy helper sentinel') 'Healthy rerun interrupted or overwrote the running installation'
 'PASS: healthy installation rerun validates ownership without restart or helper replacement'
} finally {Remove-Item -LiteralPath $script:Root -Recurse -Force}
