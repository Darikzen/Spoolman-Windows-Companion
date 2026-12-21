$ErrorActionPreference='Stop'; Set-StrictMode -Version 2
Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
namespace Windows.Forms {
 public class OpenFileDialog:IDisposable {
  public static int Calls; public string Title,Filter,FileName;
  public string ShowDialog(){Calls++; return "Cancel";} public void Dispose(){}
 }
 public class SaveFileDialog:IDisposable {
  public static string Destination; public string Title,Filter,FileName,DefaultExt;
  public bool AddExtension,OverwritePrompt;
  public string ShowDialog(){FileName=Destination;return "OK";} public void Dispose(){}
 }
 public static class MessageBox {
  public static List<string> Shown=new List<string>();
  public static string Show(string text,string title,string buttons,string icon){Shown.Add(title+":"+text); return "OK";}
 }
}
'@

$projectRoot=Split-Path -Parent $PSScriptRoot
$ast=[System.Management.Automation.Language.Parser]::ParseFile((Join-Path $projectRoot 'src/wizard.ps1'),[ref]$null,[ref]$null)
foreach($fn in $ast.FindAll({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst]},$true)){Invoke-Expression $fn.Extent.Text}
function Assert-Ux($Value,$Message){if(-not $Value){throw $Message}}
$scratch=if($env:TMPDIR){$env:TMPDIR}else{[IO.Path]::GetTempPath()}
$fixture=Join-Path $scratch ('ux-'+[guid]::NewGuid()); $oldLocal=$env:LOCALAPPDATA; $env:LOCALAPPDATA=$fixture
$script:TaskName='SpoolmanNative'; $script:Logs=Join-Path $fixture 'logs'; $script:StatusBox=$null
$script:Cfg=[pscustomobject]@{data=(Join-Path $fixture 'current-data');port=17913}; $script:Task=$null; $script:Registers=0; $script:Sets=0
function Get-Config {$script:Cfg}
function Get-ScheduledTask {param($TaskName,$ErrorAction) $script:Task}
function Test-OwnedTask {param($Config) if($script:Task -and $script:Task.Foreign){throw 'foreign task'}; return [bool]$script:Task}
function Register-OwnedTask {param($Config) $script:Registers++; $script:Task=[pscustomobject]@{Foreign=$false;State='Ready';Triggers=@([pscustomobject]@{Enabled=$true})}}
function Set-ScheduledTask {param($TaskName,$Trigger) $script:Sets++; $script:Task.Triggers=$Trigger}
function Stop-OwnedRuntime {throw 'Startup toggle must not stop runtime'}
try {
 New-Item -ItemType Directory -Force $script:Cfg.data |Out-Null; Set-Content (Join-Path $script:Cfg.data 'spoolman.db') 'current sentinel'
 $legacy=Join-Path $fixture 'SpoolmanNativeTrial'; $oldData=Join-Path $fixture 'old-data'; New-Item -ItemType Directory -Force $legacy,$oldData|Out-Null; Set-Content (Join-Path $oldData 'spoolman.db') 'old sentinel'
 @{data=$oldData;port=7913}|ConvertTo-Json|Set-Content (Join-Path $legacy 'native-config.json')
 $sources=@(Get-ExportSources)
 Assert-Ux ($sources.Count -eq 2 -and $sources[0].Label -match '17913' -and $sources[1].Label -match '7913') 'Installed inventories are not distinguished'
 Assert-Ux ($sources[1].Database -eq (Join-Path $oldData 'spoolman.db')) 'Legacy export did not use configured data path'
 'PASS: both inventory sources detected from config and explicitly labelled by installation/port'
 Assert-Ux (-not (Get-StartupEnabled)) 'Missing startup task shown enabled'
 Set-StartupEnabled $true
 Assert-Ux ((Get-StartupEnabled) -and $script:Registers -eq 1) 'Enable did not recreate missing owned registration'
 Set-StartupEnabled $false
 Assert-Ux (-not (Get-StartupEnabled)) 'Disable trigger readback failed'
 Assert-Ux ($null -ne $script:Task) 'Disabling startup removed registration'
 Set-StartupEnabled $true
 Assert-Ux ((Get-StartupEnabled) -and $script:Registers -eq 1) 'Re-enable did not reuse own registration'
 $script:Task.Foreign=$true; $blocked=$false
 try{Set-StartupEnabled $false}catch{$blocked=$true}
 Assert-Ux $blocked 'Foreign startup task was modified'
 'PASS: missing-task enable, reversible trigger toggle/readback and foreign refusal; no runtime-stop calls'
 $script:Task.Foreign=$false; $script:StartupButton=[pscustomobject]@{Text=''}; $script:CompletionBanner=[pscustomobject]@{Text=''}
 Update-StartupButton
 Assert-Ux ($script:StartupButton.Text -eq 'Disable startup') 'Enabled state does not expose disable action'
 Set-StartupEnabled $false; Update-StartupButton
 Assert-Ux ($script:StartupButton.Text -eq 'Enable startup') 'Disabled state does not expose enable action'
 'PASS: startup button visibly reflects enabled/disabled state'
 $source=[IO.File]::ReadAllText((Join-Path $projectRoot 'src/wizard.ps1'))
 Assert-Ux ($source.Contains("'Setup complete'") -and $source.Contains('Spoolman is running') -and $source.Contains('Show-SetupCompletion')) 'No explicit setup completion UI'
 Assert-Ux ($source.Contains('Export-SelectedInventory') -and $source.Contains('Save inventory backup') -and $source.Contains('Choose an inventory source')) 'Export flow is not connected to selected inventory + save destination'
 'PASS: explicit setup completion and source-aware save workflow are wired'
 $script:ExportSources=$sources
 # RED: guided replacement entry point must be present in production and reachable through the UI action.
 $source=[IO.File]::ReadAllText((Join-Path $projectRoot 'src/wizard.ps1'))
 $replaceHandler=@($ast.FindAll({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Invoke-NativeReplacement'},$true))
 Assert-Ux ($replaceHandler.Count -gt 0) 'Guided replacement entry point is missing'
 $backupSource=[pscustomobject]@{SelectedIndex=1;Items=(New-Object Collections.ArrayList)}
 $script:ExportSourceSeen=''; $destination=Join-Path $fixture 'named-by-user.zip'
 [Windows.Forms.SaveFileDialog]::Destination=$destination
 function Export-Database {param($DbPath,$OutputPath) $script:ExportSourceSeen=$DbPath; Set-Content -LiteralPath $OutputPath 'fixture ZIP bytes; archive correctness covered by portable tests'}
 $result=Export-SelectedInventory
 Assert-Ux ($script:ExportSourceSeen -eq $sources[1].Database -and (Test-Path $destination) -and [Windows.Forms.OpenFileDialog]::Calls -eq 0) 'Normal export prompted for source file or ignored selected inventory/destination'
 Assert-Ux ([Windows.Forms.MessageBox]::Shown[-1] -match 'Backup complete' -and [Windows.Forms.MessageBox]::Shown[-1] -match 'Original inventory unchanged') 'Backup completion was not explicit'
 $backupSource.SelectedIndex=-1; $blocked=$false
 try{Export-SelectedInventory|Out-Null}catch{$blocked=$true}
 Assert-Ux $blocked 'Two inventories were silently resolved to one source'
 'PASS: actual export UI function asks only Save for a selected inventory; multi-source ambiguity is refused'
 function Test-Api {[pscustomobject]@{version='0.27.1';data_dir=$script:Cfg.data}}
 $script:ReadyChecked=$false
 function Assert-ReadyOwnership {param($Config,$Api) $script:ReadyChecked=$true}
 Show-SetupCompletion
 Assert-Ux ($script:ReadyChecked -and $script:CompletionBanner.Text -match 'Setup complete' -and [Windows.Forms.MessageBox]::Shown[-1] -match 'Setup complete:Spoolman is running') 'Verified completion did not update banner and show success dialog'
 'PASS: production completion function validates readiness, changes banner and shows explicit completion popup'

} finally {$env:LOCALAPPDATA=$oldLocal; Remove-Item -LiteralPath $fixture -Recurse -Force}
