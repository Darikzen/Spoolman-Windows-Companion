$ErrorActionPreference='Stop';Set-StrictMode -Version 2
$root=Split-Path -Parent $PSScriptRoot
$env:LOCALAPPDATA=if($env:TMPDIR){$env:TMPDIR}else{[IO.Path]::GetTempPath()}
function Check($ok,$msg){if(-not $ok){throw $msg}}
. (Join-Path $root 'src/ux.ps1')
$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'src/wizard.ps1'),[ref]$null,[ref]$null)
foreach($fn in $ast.FindAll({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -in @('Show-SpoolmanUpdate','Set-WizardBusy')},$true)){Invoke-Expression $fn.Extent.Text}
$script:UiNavigation=[pscustomobject]@{HomeHint=[pscustomobject]@{Text=''};Actions=@{}}
foreach($key in @('Start','Stop','Open web UI','Startup...','Restore ZIP','Replace existing...','Update Spoolman','Check for updates','Recover interrupted update')){$script:UiNavigation.Actions[$key]=[pscustomobject]@{Enabled=$true;Text=$key;AccessibleName=$key}}
$script:OperationBusy=$false;$script:UpdateDiscovery=$null;$script:InstalledVersion='0.27.1';$script:ActionButtons=@($script:UiNavigation.Actions.Values)
$script:Receipt=$null;$script:MutationCount=0;$script:Target=[pscustomobject]@{Tag='v0.28.0';Version='0.28.0';Url='https://asset';Digest=('a'*64);Sha256=('a'*64)}
function Get-Config {[pscustomobject]@{port=7913;version=$script:InstalledVersion}}
function Get-StartupEnabled {$false};function Test-Api {$null};function Assert-ReadyOwnership {param($Config,$Api)}
function Get-ReplacementReceipt {$null}
function Get-SpoolmanUpdateReceipt {$script:Receipt};function Get-SpoolmanTargetRelease {$script:Target}
function Invoke-SpoolmanUpdate {$script:MutationCount++;'mutated'}
function Invalidate-SpoolmanUpdateDiscovery {Set-SpoolmanUpdateDiscovery -State Idle}
Add-Type -TypeDefinition 'namespace System.Windows.Forms { public static class MessageBox { public static string Show(string a,string b,string c,string d) { return "No"; } } }' -ErrorAction SilentlyContinue
Set-SpoolmanUpdateDiscovery -State Idle;Update-SpoolmanHomeStatus
# A guard can fail before busy is entered; its finally must still be safe.
Set-WizardBusy $false
Check (-not $script:UiNavigation.Actions['Update Spoolman'].Enabled -and $script:UiNavigation.Actions['Check for updates'].Enabled) 'Initial gating wrong'
Set-SpoolmanUpdateDiscovery -State Checked -InstalledVersion '0.27.1' -TargetVersion '0.27.1' -TargetTag 'v0.27.1'
Check (-not $script:UiNavigation.Actions['Update Spoolman'].Enabled) 'No-update result enabled update'
Set-SpoolmanUpdateDiscovery -State Checked -InstalledVersion '0.27.1' -TargetVersion '0.26.9' -TargetTag 'v0.26.9'
Check (-not $script:UiNavigation.Actions['Update Spoolman'].Enabled -and $script:UiNavigation.HomeHint.Text -match 'older than installed') 'Older selection was described as up to date or enabled'
Set-SpoolmanUpdateDiscovery -State Checked -InstalledVersion '0.27.1' -TargetVersion '0.28.0' -TargetTag 'v0.28.0' -TargetUrl $script:Target.Url -TargetDigest $script:Target.Digest
Check ($script:UiNavigation.Actions['Update Spoolman'].Enabled -and $script:UiNavigation.Actions['Update Spoolman'].Text -eq 'Update to 0.28.0') 'Newer validated release not enabled/labeled'
$script:UiNavigation.Actions['Start'].Enabled=$true;Set-WizardBusy $true
Check (-not $script:UiNavigation.Actions['Start'].Enabled -and -not $script:UiNavigation.Actions['Check for updates'].Enabled) 'Busy did not disable all actions'
Set-WizardBusy $false
Check ($script:UiNavigation.Actions['Start'].Enabled -and $script:UiNavigation.Actions['Update Spoolman'].Enabled) 'Busy reset lost generic action or discovery state'
# Actual production handler must reject missing discovery, pending receipt, stale installed version and changed same-tag asset before transaction.
Set-SpoolmanUpdateDiscovery -State Idle;$failed=$false;try{Show-SpoolmanUpdate}catch{$failed=$true};Check ($failed -and $script:MutationCount -eq 0) 'No-check path reached mutation'
Set-SpoolmanUpdateDiscovery -State Checked -InstalledVersion '0.27.1' -TargetVersion '0.28.0' -TargetTag 'v0.28.0' -TargetUrl $script:Target.Url -TargetDigest $script:Target.Digest
$script:Receipt=[pscustomobject]@{State='Staging'};$failed=$false;try{Show-SpoolmanUpdate}catch{$failed=$true};Check ($failed -and $script:MutationCount -eq 0) 'Pending recovery bypassed recovery action'
$script:Receipt=$null;$script:InstalledVersion='0.27.2';$failed=$false;try{Show-SpoolmanUpdate}catch{$failed=$true};Check ($failed -and $script:UpdateDiscovery.State -eq 'Idle' -and $script:MutationCount -eq 0) 'Stale installed version was accepted'
$script:InstalledVersion='0.27.1';Set-SpoolmanUpdateDiscovery -State Checked -InstalledVersion '0.27.1' -TargetVersion '0.28.0' -TargetTag 'v0.28.0' -TargetUrl $script:Target.Url -TargetDigest ('a'*64);$script:Target.Digest=('b'*64);$script:Target.Sha256=('b'*64);$failed=$false;try{Show-SpoolmanUpdate}catch{$failed=$true};Check ($failed -and $script:UpdateDiscovery.State -eq 'Idle' -and $script:MutationCount -eq 0) 'Changed asset digest was accepted'
# Matching exact release reaches the real confirmation branch; No must be side-effect free.
$script:Target.Digest=('a'*64);$script:Target.Sha256=('a'*64);Set-SpoolmanUpdateDiscovery -State Checked -InstalledVersion '0.27.1' -TargetVersion '0.28.0' -TargetTag 'v0.28.0' -TargetUrl $script:Target.Url -TargetDigest $script:Target.Digest
$result=Show-SpoolmanUpdate;Check ($result -like '*cancelled*' -and $script:MutationCount -eq 0) 'Declined matching update mutated transaction'
# Recovery control only appears enabled with an actual pending receipt, independent of config/network.
$script:Receipt=$null;Update-SpoolmanHomeStatus;Check (-not $script:UiNavigation.Actions['Recover interrupted update'].Enabled) ('Recovery enabled without receipt; actual='+$script:UiNavigation.Actions['Recover interrupted update'].Enabled+' hint='+$script:UiNavigation.HomeHint.Text)
$script:Receipt=[pscustomobject]@{State='Staging'};Update-SpoolmanHomeStatus;Check ($script:UiNavigation.Actions['Recover interrupted update'].Enabled) 'Pending receipt did not enable offline recovery'
# A completed install/update must also invalidate the old discovery during normal Home refresh.
$script:Receipt=$null;$script:InstalledVersion='0.28.0';Update-SpoolmanHomeStatus
Check (-not $script:UiNavigation.Actions['Update Spoolman'].Enabled -and $script:UpdateDiscovery.State -eq 'Idle') 'Home refresh retained discovery after installed version changed'
'PASS: production update handler gates discovery, installed identity, exact asset, confirmation; generic busy and actual receipt recovery state'
