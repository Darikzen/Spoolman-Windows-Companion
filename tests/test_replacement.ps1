# Full transaction over real nonempty SQLite files; only Windows service/task/firewall providers are substituted.
$ErrorActionPreference='Stop'; Set-StrictMode -Version 2
$projectRoot=Split-Path -Parent $PSScriptRoot
. (Join-Path $projectRoot 'src/replacement.ps1')
$ast=[System.Management.Automation.Language.Parser]::ParseFile((Join-Path $projectRoot 'src/wizard.ps1'),[ref]$null,[ref]$null)
foreach($fn in $ast.FindAll({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst]},$true)){Invoke-Expression $fn.Extent.Text}
function Check($Value,$Message){if(-not $Value){throw $Message}}
$python=(Get-Command python3 -ErrorAction Stop).Source; $scratch=if($env:TMPDIR){$env:TMPDIR}else{[IO.Path]::GetTempPath()}
$script:FixturePython=$python
$all=Join-Path $scratch ('replacement-flow-'+[guid]::NewGuid()); $oldLocal=$env:LOCALAPPDATA
function Get-CurrentUserSid {'S-1-5-21-99'}
function Invoke-Checked {param($Executable,[string[]]$Arguments) $out=& $script:FixturePython @Arguments; if($LASTEXITCODE -ne 0){throw "Real portable helper exit $LASTEXITCODE"}; return ($out -join "`n")}
function Test-OwnedTask {param($Config) $true}
function Export-ScheduledTask {param($TaskName) '<fixture-task/>'}
function Get-StartupEnabled {$script:NewStartup}
function Set-StartupEnabled {param([bool]$Enabled) $script:NewStartup=$Enabled}
function Get-ReplacementBootStamp {$script:Boot}
function Get-LegacyIsAdministrator {$true}
function Get-LegacyFirewallRule {param($Name) if($script:Rule){[pscustomobject]@{Name=$Name}}}
function Get-LegacyNativeContext { $copy=$script:Legacy|ConvertTo-Json -Depth 20|ConvertFrom-Json; $copy.Running=$script:OldRunning; return $copy }
function Get-LegacyNativeProcesses {param($Legacy) if($script:OldRunning){[pscustomobject]@{ProcessId=123}}}
function Get-OwnedProcesses {if($script:NewRunning){[pscustomobject]@{ProcessId=456}}}
function Get-NetTCPConnection {param($LocalPort,$State,$ErrorAction)
 if($script:OldRunning -and $LocalPort -eq 7913){foreach($a in $script:Legacy.Config.addresses){[pscustomobject]@{LocalAddress=$a;OwningProcess=123}}}
 if($script:NewRunning -and $LocalPort -eq (Get-Config).port){foreach($a in (Get-Config).bind_addresses){[pscustomobject]@{LocalAddress=$a;OwningProcess=456}}}
}
function Invoke-RestMethod {param($Uri,$TimeoutSec) if($script:OldRunning -and $Uri -like '*:7913/*'){[pscustomobject]@{version='0.27.1';data_dir=$script:Legacy.Config.data}}else{throw 'API not running'}}
function Test-Api {if($script:NewRunning){[pscustomobject]@{version='0.27.1';data_dir=(Get-Config).data}}}
function Assert-ReadyOwnership {param($Config,$Api) if(-not $script:NewRunning -or $Api.data_dir -ne $Config.data){throw 'Wrong new API identity'}}
function Test-PortAvailable {param($Port,$Addresses) if($script:OldRunning -and $Port -eq 7913){throw 'Old port still occupied'}}
function Stop-OwnedRuntime {[void]$script:Events.Add('stop-new'); $script:NewRunning=$false}
function Stop-LegacyNative {param($Legacy) [void]$script:Events.Add('stop-old'); $script:OldRunning=$false; $script:OldEnabled=$false}
function Restore-LegacyNative {param($Legacy)
 if($script:NewRunning -and (Get-Config).port -eq 7913){throw 'Cannot restore old while new owns its endpoint'}
 [void]$script:Events.Add('restore-old'); $script:OldRunning=[bool]$Legacy.Running; $script:OldEnabled=[bool]$Legacy.TaskEnabled
}
function Start-OwnedRuntime {
 [void]$script:Events.Add('start-new')
 if($script:OldRunning -and (Get-Config).port -eq 7913){throw 'Two owners on old endpoint'}
 if($script:FailStart -and (Get-Config).port -eq 7913){throw 'injected startup failure'}
 $script:NewRunning=$true; return Test-Api
}
function New-ReplacementFirewall {param($Legacy,$NewPython) if($script:FailRule){throw 'injected firewall failure'}; $script:Rule=$true; return 'SpoolmanNative-Migrated-7913'}
function Remove-ReplacementFirewall {param($Name,$NewPython,$Port) $script:Rule=$false}
function Remove-LegacyNativeRuntime {param($Legacy) if($script:OldRunning){throw 'Old worker active'}; $script:Cleaned=$true; 'Old runtime retired; original data retained'}
function Init-Case([string]$Name){
 $env:LOCALAPPDATA=Join-Path $all $Name; $script:Root=Join-Path $env:LOCALAPPDATA 'SpoolmanNative'; $script:App=Join-Path $script:Root 'app'; $script:Data=Join-Path $script:Root 'data'; $script:Logs=Join-Path $script:Root 'logs'; $script:Backups=Join-Path $script:Root 'backups'; $script:Marker=Join-Path $script:Root 'enabled.flag'; $script:Config=Join-Path $script:Root 'config.json'; $script:Portable=Join-Path $projectRoot 'src/portable.py'; $script:TaskName='SpoolmanNative'; $script:Version='0.27.1'; $script:StatusBox=$null; $script:OperationCancelRequested=$false
 $legacyRoot=Join-Path $env:LOCALAPPDATA 'SpoolmanNativeTrial'; $oldData=Join-Path $env:LOCALAPPDATA 'original-inventory'; New-Item -ItemType Directory -Force $script:Data,$oldData,$legacyRoot|Out-Null
 $script:Legacy=[pscustomobject]@{Root=$legacyRoot;ConfigPath=(Join-Path $legacyRoot 'native-config.json');Marker=(Join-Path $legacyRoot 'native-enabled');Runner=(Join-Path $legacyRoot 'run-native.py');TaskName='Spoolman Native';TaskXml='<old-fixture-task/>';TaskEnabled=$true;MarkerExists=$true;KnownPython=@('fixture');Pythonw='fixture';PythonExe='fixture';Running=$true;Firewall=[pscustomobject]@{Name='SpoolmanNative-Printer7913'};Config=[pscustomobject]@{app=(Join-Path $legacyRoot 'app');data=$oldData;port=7913;addresses=@('127.0.0.1','192.168.10.20');env=[pscustomobject]@{SPOOLMAN_CORS_ORIGIN='http://192.168.10.30'}}}
 $script:Legacy.Config|ConvertTo-Json -Depth 10|Set-Content $script:Legacy.ConfigPath
 $cfg=@{format='spoolman-native-config-v1';owner_sid='S-1-5-21-99';version='0.27.1';app=(Join-Path $script:App 'upstream');data=$script:Data;logs=$script:Logs;backups=$script:Backups;marker=$script:Marker;base_python=(Join-Path $script:Root 'tools/python/python.exe');bind_addresses=@('127.0.0.1');port=17913;cors_origin=$null;firewall_rule=$null}
 Write-ReplacementJson $script:Config $cfg
 foreach($pair in @(@((Join-Path $oldData 'spoolman.db'),123),@((Join-Path $script:Data 'spoolman.db'),456))){& $python -c 'import sqlite3,sys; c=sqlite3.connect(sys.argv[1]); c.execute("create table spool(id integer primary key,filament_id integer,initial_weight real,used_weight real)"); c.execute("insert into spool values(7,3,1000,?)",(int(sys.argv[2]),));c.commit();c.close()' $pair[0] $pair[1]; if($LASTEXITCODE){throw 'SQLite fixture creation failed'}}
 $script:OldRunning=$true; $script:NewRunning=$true; $script:NewStartup=$false; $script:OldEnabled=$true; $script:Rule=$false; $script:FailStart=$false; $script:FailRule=$false; $script:Cleaned=$false; $script:Boot='2026-01-01T00:00:00Z'; $script:Events=New-Object Collections.ArrayList
}
try {
 Init-Case 'success'; $plan=Get-NativeReplacementPlan
 Check ($plan.OldInventory.table_counts.spool -eq $plan.NewInventory.table_counts.spool -and $plan.OldInventory.inventory_digest -ne $plan.NewInventory.inventory_digest) 'Review missed unequal contents with equal counts'
 $result=Start-NativeReplacement $plan Old -PrinterIdle
 Check ((Get-ReplacementReceipt).State -eq 'Committed' -and (Get-Config).port -eq 7913 -and -not $script:OldRunning -and $script:NewRunning -and -not $script:NewStartup) 'Cutover did not preserve endpoint/startup intent or single owner'
 Check ((Get-ReplacementFingerprint (Join-Path $script:Data 'spoolman.db')).spools[0].used_weight -eq 123) 'Chosen old inventory lost ID/weight'
 Check ($script:Events[0] -eq 'stop-new' -and $script:Events[1] -eq 'stop-old') 'Cutover stop ordering incorrect'
 $blocked=$false; try{Clear-NativeReplacementLegacy|Out-Null}catch{$blocked=$true}; Check ($blocked -and -not $script:Cleaned) 'Cleanup allowed without post-reboot owner confirmation'
 $blocked=$false;try{Confirm-NativeReplacement -IntegrationConfirmed|Out-Null}catch{$blocked=$true};Check $blocked 'Same-boot validation allowed'
 $script:Boot='2026-01-02T00:00:00Z'; Confirm-NativeReplacement -IntegrationConfirmed|Out-Null; Clear-NativeReplacementLegacy|Out-Null
 Check ($script:Cleaned -and (Get-ReplacementReceipt).State -eq 'CleanedUp' -and (Test-Path (Join-Path $script:Legacy.Config.data 'spoolman.db'))) 'Cleanup did not retain original data'
 $blocked=$false; try{Invoke-ReplacementRollback|Out-Null}catch{$blocked=$true}; Check $blocked 'Rollback advertised after runtime cleanup'
 'PASS: full real-SQLite cutover preserves endpoint/IDs/weights/source choice; post-reboot/owner cleanup gates and old-data retention'
 Init-Case 'rollback'; $plan=Get-NativeReplacementPlan; Start-NativeReplacement $plan New -PrinterIdle|Out-Null
 Check ((Get-ReplacementFingerprint (Join-Path $script:Data 'spoolman.db')).spools[0].used_weight -eq 456) 'Chosen imported/new inventory overwritten by old'
 Invoke-ReplacementRollback|Out-Null
 Check ((Get-ReplacementReceipt).State -eq 'RolledBack' -and (Get-Config).port -eq 17913 -and $script:OldRunning -and $script:OldEnabled -and $script:NewRunning -and -not $script:Rule) 'Rollback did not restore old and new independent states'
 'PASS: explicit keep-new choice and durable receipt rollback restore both original inventories/configurations/running states'
 foreach($failure in @('rule','startup')){
  Init-Case $failure; $plan=Get-NativeReplacementPlan; if($failure -eq 'rule'){$script:FailRule=$true}else{$script:FailStart=$true}
  $failed=$false;try{Start-NativeReplacement $plan Old -PrinterIdle|Out-Null}catch{$failed=$true}
  Check ($failed -and (Get-ReplacementReceipt).State -eq 'RolledBack' -and $script:OldRunning -and (Get-Config).port -eq 17913) ('Failed rollback for '+$failure)
  Check ((Get-ReplacementFingerprint (Join-Path $script:Data 'spoolman.db')).spools[0].used_weight -eq 456) 'Failure recovery lost pre-migration new inventory'
 }
 'PASS: injected firewall/startup failures restore both services safely, without losing imported edits'
 Init-Case 'drift'; $plan=Get-NativeReplacementPlan; & $python -c 'import sqlite3,sys;c=sqlite3.connect(sys.argv[1]);c.execute("update spool set used_weight=999");c.commit();c.close()' (Join-Path $script:Data 'spoolman.db')
 $failed=$false;try{Start-NativeReplacement $plan Old -PrinterIdle|Out-Null}catch{$failed=$true};Check ($failed -and $script:Events.Count -eq 0) 'Data drift was not refused before stopping'
 Init-Case 'changed-after'; $plan=Get-NativeReplacementPlan; Start-NativeReplacement $plan Old -PrinterIdle|Out-Null
 & $python -c 'import sqlite3,sys;c=sqlite3.connect(sys.argv[1]);c.execute("update spool set used_weight=999");c.commit();c.close()' (Join-Path $script:Data 'spoolman.db')
 $failed=$false;try{Invoke-ReplacementRollback|Out-Null}catch{$failed=$true};Check ($failed -and $script:NewRunning -and (Get-ReplacementFingerprint (Join-Path $script:Data 'spoolman.db')).spools[0].used_weight -eq 999) 'Rollback silently discarded post-migration usage'
 'PASS: pre-switch drift rejected before mutation; later usage preserved/backed up instead of stale automatic rollback'
 Init-Case 'interrupted'; $plan=Get-NativeReplacementPlan; Start-NativeReplacement $plan Old -PrinterIdle|Out-Null; $rec=Get-ReplacementReceipt; $rec.State='Starting'; Write-ReplacementJson (Join-Path (Get-ReplacementDirectory) 'receipt.json') $rec
 Invoke-ReplacementRollback|Out-Null;Check ((Get-ReplacementReceipt).State -eq 'RolledBack' -and $script:OldRunning) 'Interrupted activation receipt not recoverable'
 Init-Case 'tamper'; $plan=Get-NativeReplacementPlan; Start-NativeReplacement $plan Old -PrinterIdle|Out-Null; $rec=Get-ReplacementReceipt; $rec.NewConfig.data=Join-Path $all 'outside'; Write-ReplacementJson (Join-Path (Get-ReplacementDirectory) 'receipt.json') $rec
 $failed=$false;try{Invoke-ReplacementRollback|Out-Null}catch{$failed=$true};Check ($failed -and $script:NewRunning) 'Tampered receipt path not rejected before service changes'
 'PASS: persisted interrupted-activation recovery and unsafe receipt-path refusal exercise real production transaction'
} finally {$env:LOCALAPPDATA=$oldLocal; if(Test-Path $all){Remove-Item -LiteralPath $all -Recurse -Force}}
