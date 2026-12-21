# Real SQLite/config/directory transaction; only Windows runtime/task and payload preparation are seams.
$ErrorActionPreference='Stop';Set-StrictMode -Version 2
$project=Split-Path -Parent $PSScriptRoot
. (Join-Path $project 'src/replacement.ps1')
. (Join-Path $project 'src/update.ps1')
function Check($ok,$msg){if(-not $ok){throw $msg}}
$python=(Get-Command python3).Source
$all=Join-Path $env:TMPDIR ('update-matrix-'+[guid]::NewGuid().ToString('N'))
$script:FixturePython=$python
$script:ActualMove=${function:Move-SpoolmanUpdateDirectory}
function Move-SpoolmanUpdateDirectory {param($Source,$Destination)
 & $script:ActualMove $Source $Destination
 $script:Moves++
 if($script:FailMoveAt -eq $script:Moves){$script:FailMoveAt=0;throw 'Injected interruption after atomic directory rename'}
}
function Get-CurrentUserSid {'S-1-5-21-99'}
function Get-Config {Get-Content $script:Config -Raw|ConvertFrom-Json}
function Get-OwnedProcesses {if($script:Running){[pscustomobject]@{ProcessId=123}}}
function Test-OwnedTask {param($Config) $script:Owned}
function Get-ReplacementReceipt {$null}
function Get-StartupEnabled {$script:Startup}
function Test-Api {if($script:Running){$c=Get-Config;[pscustomobject]@{version=$c.version;data_dir=$c.data}}}
function Write-SetupStage {param($Name,$Detail)}
function Invoke-SetupPulse {param($AllowCancel)}
function Invoke-Checked {param($Executable,[string[]]$Arguments) $o=& $script:FixturePython @Arguments;if($LASTEXITCODE){throw 'Portable helper failed'};return ($o -join "`n")}
function Stop-OwnedRuntime {
 $script:Stops++
 if($script:StopFail){throw 'Injected stop refusal'}
 if($script:LateWrite){& $script:FixturePython -c 'import sqlite3,sys;c=sqlite3.connect(sys.argv[1]);c.execute("update spool set used_weight=13");c.commit();c.close()' (Join-Path $script:Data 'spoolman.db');$script:LateWrite=$false}
 $script:Running=$false
}
function Start-OwnedRuntime {
 $script:Running=$true;$c=Get-Config
 if($c.version -eq '0.27.2' -and $script:StartFail){
  & $script:FixturePython -c 'import sqlite3,sys;c=sqlite3.connect(sys.argv[1]);c.execute("update spool set used_weight=999");c.commit();c.close()' (Join-Path $script:Data 'spoolman.db')
  throw 'Injected new startup failure'
 }
 return Test-Api
}
function Assert-ReadyOwnership {param($Config,$Api) Check ($Api.version -eq $Config.version -and $Api.data_dir -eq $Config.data) 'Wrong API identity'}
function Prepare-SpoolmanUpdatePayload {param($Release,$Session,$Config)
 $script:Preparations++;if($script:StageFail){throw 'Injected staging failure'}
 $a=Join-Path $Session 'staged-upstream';$v=Join-Path $Session 'staged-venv'
 New-Item -ItemType Directory -Force $a,$v|Out-Null
 Set-Content (Join-Path $a 'new') new;Set-Content (Join-Path $v 'new') new
 return [pscustomobject]@{Upstream=$a;Venv=$v;BasePython=$Config.base_python}
}
function Init-Case($name,[bool]$running=$true){
 $script:Root=Join-Path $all $name;$script:App=Join-Path $script:Root 'app';$script:Data=Join-Path $script:Root 'data';$script:Config=Join-Path $script:Root 'config.json';$script:Portable=Join-Path $project 'src/portable.py'
 New-Item -ItemType Directory -Force (Join-Path $script:App 'upstream'),(Join-Path $script:Root '.venv'),$script:Data|Out-Null
 Set-Content (Join-Path $script:App 'upstream/old') old;Set-Content (Join-Path $script:Root '.venv/old') old
 $cfg=[pscustomobject]@{format='spoolman-native-config-v1';owner_sid='S-1-5-21-99';version='0.27.1';app=(Join-Path $script:App 'upstream');data=$script:Data;logs=(Join-Path $script:Root 'logs');backups=(Join-Path $script:Root 'backups');marker=(Join-Path $script:Root 'enabled.flag');bind_addresses=@('127.0.0.1','192.168.10.8');cors_origin='http://192.168.10.9';port=7913;base_python=$script:FixturePython;custom_preserved='sentinel'}
 Write-ReplacementJson $script:Config $cfg
 & $script:FixturePython -c 'import sqlite3,sys;c=sqlite3.connect(sys.argv[1]);c.execute("create table spool(id integer primary key,filament_id integer,initial_weight real,used_weight real)");c.execute("insert into spool values(4,2,900,12)");c.commit();c.close()' (Join-Path $script:Data 'spoolman.db')
 $script:Running=$running;$script:Owned=$true;$script:Startup=$false;$script:Stops=0;$script:Preparations=0;$script:StageFail=$false;$script:StartFail=$false;$script:StopFail=$false;$script:LateWrite=$false;$script:Moves=0;$script:FailMoveAt=0
}
function Assert-Old {
 Check ((Get-Config).version -eq '0.27.1' -and (Get-Config).custom_preserved -eq 'sentinel') 'Old config not restored'
 Check ((Test-Path (Join-Path $script:App 'upstream/old')) -and (Test-Path (Join-Path $script:Root '.venv/old'))) 'Old directories not restored'
 Check ((Get-SpoolmanUpdateFingerprint (Join-Path $script:Data 'spoolman.db') $script:FixturePython).spools[0].used_weight -eq 12) 'Database not restored'
}
$rel=[pscustomobject]@{Version='0.27.2';Tag='v0.27.2';Url='https://github.com/Donkie/Spoolman/releases/download/v0.27.2/spoolman.zip';Sha256=('a'*64)}
try{
 foreach($running in @($true,$false)){
  Init-Case ('success-'+$running) $running
  Invoke-SpoolmanUpdate $rel -PrinterIdle|Out-Null
  Check ((Get-Config).version -eq '0.27.2' -and $script:Running -eq $running -and -not $script:Startup) 'Success lost runtime/startup state'
  Check ((Get-Config).port -eq 7913 -and (Get-Config).custom_preserved -eq 'sentinel' -and (Get-SpoolmanUpdateReceipt).State -eq 'Committed') 'Success lost settings/commit'
 }
 Init-Case 'late-write';$script:LateWrite=$true;Invoke-SpoolmanUpdate $rel -PrinterIdle|Out-Null
 $receipt=Get-SpoolmanUpdateReceipt
 Check ($receipt.Fingerprint.spools[0].used_weight -eq 13) 'Backup/fingerprint taken before last live writer stopped'
 foreach($scenario in @('idle','same','downgrade','foreign','stage')){
  Init-Case $scenario;$candidate=$rel|ConvertTo-Json|ConvertFrom-Json
  switch($scenario){same {$candidate.Version='0.27.1'} downgrade {$candidate.Version='0.26.0'} foreign {$script:Owned=$false;$script:Running=$false} stage {$script:StageFail=$true}}
  $failed=$false;try{Invoke-SpoolmanUpdate $candidate -PrinterIdle:($scenario -ne 'idle')|Out-Null}catch{$failed=$true}
  Check (($failed -or $scenario -eq 'same') -and $script:Stops -eq 0) ('Unsafe preflight '+$scenario)
  Assert-Old
 }
 foreach($boundary in @(1,2,3,4)){
  Init-Case ('rename-boundary-'+$boundary);$script:FailMoveAt=$boundary;$failed=$false
  try{Invoke-SpoolmanUpdate $rel -PrinterIdle|Out-Null}catch{$failed=$true}
  Check ($failed -and (Get-SpoolmanUpdateReceipt).State -eq 'RolledBack' -and $script:Running) ('Rename-boundary recovery failed: '+$boundary)
  Assert-Old
 }
 Init-Case 'start-failure' ;$script:StartFail=$true;$failed=$false
 try{Invoke-SpoolmanUpdate $rel -PrinterIdle|Out-Null}catch{$failed=$true}
 Check ($failed -and (Get-SpoolmanUpdateReceipt).State -eq 'RolledBack' -and $script:Running) 'Startup failure did not restore old running state';Assert-Old
 Init-Case 'interrupted';Invoke-SpoolmanUpdate $rel -PrinterIdle|Out-Null
 $receipt=Get-SpoolmanUpdateReceipt;$receipt.State='Starting';Save-SpoolmanUpdateReceipt $receipt
 & $script:FixturePython -c 'import sqlite3,sys;c=sqlite3.connect(sys.argv[1]);c.execute("update spool set used_weight=999");c.commit();c.close()' (Join-Path $script:Data 'spoolman.db')
 $script:StopFail=$true;$failed=$false;try{Restore-SpoolmanUpdate|Out-Null}catch{$failed=$true}
 Check ($failed -and (Get-Config).version -eq '0.27.2') 'Recovery changed config while stop failed'
 Check ((Get-SpoolmanUpdateFingerprint (Join-Path $script:Data 'spoolman.db') $script:FixturePython).spools[0].used_weight -eq 999) 'Recovery restored DB under a live writer'
 $script:StopFail=$false;Restore-SpoolmanUpdate|Out-Null;Assert-Old
 # Recovery reentry after app/venv restored but before final journal commit.
 $receipt=Get-SpoolmanUpdateReceipt;$receipt.State='RollingBack';Save-SpoolmanUpdateReceipt $receipt
 Restore-SpoolmanUpdate|Out-Null;Assert-Old
 Init-Case 'tampered';Invoke-SpoolmanUpdate $rel -PrinterIdle|Out-Null
 $receipt=Get-SpoolmanUpdateReceipt;$receipt.State='Starting';$receipt.NewApp=Join-Path $all 'outside';Save-SpoolmanUpdateReceipt $receipt
 $failed=$false;try{Restore-SpoolmanUpdate|Out-Null}catch{$failed=$true};Check $failed 'Unsafe receipt path accepted'
 Write-Host 'PASS: update running/stopped, late-write backup, idle/no-op/downgrade/foreign/staging guards, failed-start rollback, interrupted/reentrant recovery, live-writer and receipt-path refusal'
}finally{Remove-Item $all -Recurse -Force -ErrorAction SilentlyContinue}
