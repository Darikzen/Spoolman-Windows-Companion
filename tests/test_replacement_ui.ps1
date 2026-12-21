# Exercise state-aware replacement controls without a Windows display.
$ErrorActionPreference='Stop';Set-StrictMode -Version 2
. (Join-Path $PSScriptRoot '../src/replacement-ui.ps1')
$script:Receipt=$null
function Get-ReplacementReceipt {$script:Receipt}
function Check($ok,$msg){if(-not $ok){throw $msg}}
$buttons=@('Review','Migrate','Rollback','Validate','Cleanup')|ForEach-Object {[pscustomobject]@{Name=$_;Enabled=$true}}
$s=[pscustomobject]@{Buttons=$buttons;Busy=$false;Plan=$null;Source=[pscustomobject]@{SelectedIndex=-1};Idle=[pscustomobject]@{Checked=$false};Checked=[pscustomobject]@{Checked=$false}}
function Enabled($name){return [bool]($s.Buttons|Where-Object Name -eq $name).Enabled}
Update-ReplacementButtons $s
Check ((Enabled 'Review') -and -not (Enabled 'Migrate') -and -not (Enabled 'Rollback') -and -not (Enabled 'Cleanup')) 'Initial actions are unsafe'
$s.Plan=[pscustomobject]@{Reviewed=$true};$s.Idle.Checked=$true;$s.Source.SelectedIndex=0
Update-ReplacementButtons $s;Check (Enabled 'Migrate') 'Reviewed explicit choice/idle not admitted'
$s.Source.SelectedIndex=-1;Update-ReplacementButtons $s;Check (-not (Enabled 'Migrate')) 'Missing inventory choice admitted'
$s.Source.SelectedIndex=1;$s.Checked.Checked=$true
$script:Receipt=[pscustomobject]@{State='Committed';IntegrationConfirmed=$false};Update-ReplacementButtons $s
Check ((Enabled 'Rollback') -and (Enabled 'Validate') -and -not (Enabled 'Migrate') -and -not (Enabled 'Cleanup')) 'Committed/unvalidated action gate wrong'
$script:Receipt.IntegrationConfirmed=$true;Update-ReplacementButtons $s;Check (Enabled 'Cleanup') 'Validated cleanup not admitted'
$script:Receipt.State='CleanupStarted';Update-ReplacementButtons $s;Check ((Enabled 'Cleanup') -and -not (Enabled 'Rollback')) 'Cleanup resumption/rollback boundary wrong'
$script:Receipt.State='CleanedUp';Update-ReplacementButtons $s;Check (-not (Enabled 'Cleanup') -and -not (Enabled 'Rollback')) 'Retired runtime rollback offered'
$s.Busy=$true;Update-ReplacementButtons $s;Check (@($s.Buttons|Where-Object Enabled).Count -eq 0) 'Actions enabled during operation'
Write-Host 'PASS: replacement UI explicit selection/idle, commit, validation, cleanup, retirement and busy gates'
