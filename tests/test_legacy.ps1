$ErrorActionPreference='Stop'; Set-StrictMode -Version 2
$root=Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'src/identity.ps1')
. (Join-Path $root 'src/legacy.ps1')
function Assert-Legacy($v,[string]$m){if(-not $v){throw $m}}
$script:LegacyRoot=Join-Path $env:TMPDIR ('legacy-test-'+[guid]::NewGuid().ToString('N'))
$env:LOCALAPPDATA=Join-Path $script:LegacyRoot 'local'
$script:OldRoot=Join-Path $env:LOCALAPPDATA 'SpoolmanNativeTrial'
$script:NewRoot=Join-Path $env:LOCALAPPDATA 'SpoolmanNative'
New-Item -ItemType Directory -Force (Join-Path $script:OldRoot 'app'),(Join-Path $script:OldRoot '.venv/Scripts'),(Join-Path $script:NewRoot 'tools/python')|Out-Null
$script:Runner=Join-Path $script:OldRoot 'run-native.py'; Set-Content $script:Runner '# runner'
$script:Pythonw=Join-Path $script:OldRoot '.venv/Scripts/pythonw.exe'; $script:Python=Join-Path $script:OldRoot '.venv/Scripts/python.exe'; $script:NewPython=Join-Path $script:NewRoot 'tools/python/python.exe'
foreach($p in @($script:Pythonw,$script:Python,$script:NewPython)){Set-Content $p 'fixture'}
$script:Data=Join-Path $script:LegacyRoot 'old-data'; New-Item -ItemType Directory -Force $script:Data|Out-Null; Set-Content (Join-Path $script:Data 'spoolman.db') 'db'
$script:ConfigPath=Join-Path $script:OldRoot 'native-config.json'; $script:Marker=Join-Path $script:OldRoot 'native-enabled'
$cfg=[pscustomobject]@{app=(Join-Path $script:OldRoot 'app');data=$script:Data;addresses=@('127.0.0.1','192.168.20.21');port=17913;env=[pscustomobject]@{SPOOLMAN_DIR_DATA=$script:Data;SPOOLMAN_DIR_LOGS=(Join-Path $script:OldRoot 'native-logs');SPOOLMAN_DIR_BACKUPS=(Join-Path $script:Data 'backups');SPOOLMAN_CORS_ORIGIN='http://192.168.20.22'}}
$cfg|ConvertTo-Json|Set-Content $script:ConfigPath; Set-Content $script:Marker 'enabled'
$script:Sid='S-1-5-21-99'; $script:Task=$null; $script:Processes=@(); $script:Rules=@{}; $script:FirewallCalls=@(); $script:Admin=$true
function Get-CurrentUserSid {$script:Sid}
function Resolve-AccountSid([string]$Account){if($Account -eq 'fixture-user'){$script:Sid}else{'S-1-5-21-98'}}
function Get-ScheduledTask {param($TaskName,$ErrorAction) if($TaskName -eq 'Spoolman Native'){$script:Task}}
function Export-ScheduledTask {param($TaskName) '<Task fixture="old" />'}
function Get-CimInstance {param($ClassName,$Filter,$ErrorAction) if($ClassName -eq 'Win32_Process'){$script:Processes}else{[pscustomobject]@{LastBootUpTime=([DateTime]::SpecifyKind([datetime]'2026-01-01T00:00:00',[DateTimeKind]::Utc))}}}
function Get-LegacyIsAdministrator {$script:Admin}
function Get-NetFirewallRule {param($Name,$ErrorAction) $script:Rules[$Name]}
function Get-NetFirewallApplicationFilter {param([Parameter(ValueFromPipeline=$true)]$InputObject) process{$InputObject.Application}}
function Get-NetFirewallAddressFilter {param([Parameter(ValueFromPipeline=$true)]$InputObject) process { if($InputObject -and $InputObject.PSObject.Properties['Address']){$InputObject.Address} }}
function Get-NetFirewallPortFilter {param([Parameter(ValueFromPipeline=$true)]$InputObject) process { if($InputObject -and $InputObject.PSObject.Properties['Port']){$InputObject.Port} }}
function New-NetFirewallRule {param($Name,$DisplayName,$Direction,$Action,$Program,$Protocol,$LocalPort,$LocalAddress,$RemoteAddress,$Profile) $script:FirewallCalls+=,@{Name=$Name;Program=$Program;LocalAddress=@($LocalAddress);RemoteAddress=@($RemoteAddress);LocalPort=$LocalPort;Profile=$Profile}; $script:Rules[$Name]=[pscustomobject]@{Name=$Name;Application=[pscustomobject]@{Program=$Program};Direction=$Direction;Action=$Action;Profile=$Profile;Enabled='True';Address=[pscustomobject]@{LocalAddress=@($LocalAddress);RemoteAddress=@($RemoteAddress)};Port=[pscustomobject]@{LocalPort=[string]$LocalPort;Protocol=$Protocol;RemotePort='Any'}}}
function Remove-NetFirewallRule {param($Name) $script:Rules.Remove($Name)|Out-Null}
function Stop-ScheduledTask {param($TaskName) $script:Calls.Add('stop-task')}
function Disable-ScheduledTask {param($TaskName) $script:Calls.Add('disable-task');$script:Task.State='Disabled'}
function Enable-ScheduledTask {param($TaskName) $script:Task.State='Ready'}
function Start-ScheduledTask {param($TaskName) $script:Calls.Add('start-task')}
function Unregister-ScheduledTask {param($TaskName,$Confirm) $script:Task=$null}
function Invoke-SetupPulse {param($AllowCancel) $script:Calls.Add('pulse')}
function Get-LegacyProcessesRaw {$script:Processes}
function Get-NetIPAddress {param($AddressFamily,$ErrorAction) foreach($ip in @('127.0.0.1','192.168.20.21')){[pscustomobject]@{IPAddress=$ip}}}
$script:Task=[pscustomobject]@{State='Ready';Principal=[pscustomobject]@{UserId='fixture-user';RunLevel='Limited'};Actions=@([pscustomobject]@{Execute=$script:Pythonw;Arguments=('"'+$script:Runner+'"')});Triggers=@()}
$oldName='SpoolmanNative-Printer17913'
$script:Rules[$oldName]=[pscustomobject]@{Name=$oldName;Application=[pscustomobject]@{Program='Any'};Direction='Inbound';Action='Allow';Profile='Any';Enabled='True';Address=[pscustomobject]@{LocalAddress=@('192.168.20.21');RemoteAddress=@('192.168.20.22')};Port=[pscustomobject]@{LocalPort='17913';Protocol='TCP';RemotePort='Any'}}
$script:Calls=New-Object 'Collections.Generic.List[string]'
try {
 $ctx=Get-LegacyNativeContext
 Assert-Legacy ($ctx.TaskXml -eq '<Task fixture="old" />' -and $ctx.Firewall.Name -eq $oldName -and $ctx.MarkerExists) 'Known own legacy context rejected or incomplete'
 $script:Task.Principal.UserId='foreign-user';$rejected=$false;try{Get-LegacyNativeContext|Out-Null}catch{$rejected=$true};Assert-Legacy $rejected 'Foreign task principal accepted';$script:Task.Principal.UserId='fixture-user'
 $script:Task.Actions[0].Arguments='"'+$script:Runner+'.other"';$rejected=$false;try{Get-LegacyNativeContext|Out-Null}catch{$rejected=$true};Assert-Legacy $rejected 'Foreign task action accepted';$script:Task.Actions[0].Arguments='"'+$script:Runner+'"'
 $good='"'+$script:Python+'" "'+$script:Runner+'" --serve';$script:Processes=@([pscustomobject]@{ProcessId=1;ExecutablePath=$script:Python;CommandLine=$good},[pscustomobject]@{ProcessId=2;ExecutablePath=$script:Python;CommandLine=('"'+$script:Python+'" "'+$script:OldRoot+'/other.py"')})
 $ctx=Get-LegacyNativeContext;Assert-Legacy (@(Get-LegacyNativeProcesses $ctx).Count -eq 1) 'Exact runner filter admitted other script or rejected real worker'
 $script:Processes=@();$ctx.Running=$false;$ctx.TaskEnabled=$true;$script:Calls.Clear();Stop-LegacyNative $ctx
 Assert-Legacy (-not (Test-Path $script:Marker) -and $script:Calls -contains 'disable-task') 'Stop failed marker removal/task disable'
 Assert-Legacy ($script:Rules.ContainsKey($oldName)) 'Stop changed original firewall rule'
 $clone=New-ReplacementFirewall $ctx $script:NewPython
 $copy=$script:Rules[$clone];Assert-Legacy ($clone -eq 'SpoolmanNative-Migrated-17913' -and $copy.Application.Program -eq (Get-SpoolmanCanonicalPath $script:NewPython) -and $copy.Profile -eq 'Any' -and $copy.Address.RemoteAddress[0] -eq '192.168.20.22') 'Firewall clone did not preserve scope/program'
 Remove-ReplacementFirewall $clone $script:NewPython 17913;Assert-Legacy (-not $script:Rules.ContainsKey($clone)) 'Clone rollback failed'
 $link=Join-Path (Join-Path $script:OldRoot 'app') 'unsafe-link';New-Item -ItemType SymbolicLink -Path $link -Target $script:Data|Out-Null
 $ctx.Root=$script:OldRoot; $ctx.Config.data=$script:Data; $ctx.Firewall=$null; $ctx.TaskXml=$null
 $rejected=$false;try{Remove-LegacyNativeRuntime $ctx|Out-Null}catch{$rejected=$true};Assert-Legacy $rejected 'Cleanup adapter did not refuse nested reparse path';Assert-Legacy (Test-Path $script:OldRoot) 'Cleanup changed runtime despite reparse refusal'
 Assert-Legacy ((Get-ReplacementBootStamp) -is [string]) 'Boot stamp seam failed'
 'PASS: legacy context ownership, strict process matching, stop safety, firewall clone/readback/removal, reparse rejection, boot stamp'
} finally {if(Test-Path $script:LegacyRoot){Remove-Item -LiteralPath $script:LegacyRoot -Recurse -Force}}
