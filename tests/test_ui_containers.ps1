# Actual production control relocation with a native-control factory seam; not a Windows rendering test.
$ErrorActionPreference='Stop';Set-StrictMode -Version 2
$root=Split-Path -Parent $PSScriptRoot;$source=Get-Content (Join-Path $root 'src/wizard.ps1') -Raw
function Check($ok,$msg){if(-not $ok){throw $msg}}
Check ($source.Contains(". (Join-Path `$PSScriptRoot 'ux.ps1')") -and $source.Contains('Apply-SpoolmanUiLayout -Form $form')) 'Production wizard does not actually apply task-based tabs'
$tokens=$null;$errors=$null;$ast=[Management.Automation.Language.Parser]::ParseInput($source,[ref]$tokens,[ref]$errors)
$definition=$ast.FindAll({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Get-SpoolmanUiLayout'},$true)|Select-Object -First 1
Invoke-Expression $definition.Extent.Text
. (Join-Path $root 'src/ux.ps1')
Add-Type -TypeDefinition @'
using System;using System.Collections;using System.Collections.Generic;
namespace SpoolmanUiFixture {
 public class Controls:IEnumerable {
  Control owner;List<Control> items=new List<Control>();public int Count {get{return items.Count;}}
  public Controls(Control c){owner=c;}
  public void Add(Control c){if(c.Parent!=null)c.Parent.Controls.Remove(c);items.Add(c);c.Parent=owner;}
  public void Remove(Control c){items.Remove(c);c.Parent=null;}
  public IEnumerator GetEnumerator(){return items.GetEnumerator();}
 }
 public class FlatAppearance {public int BorderSize;}
 public class Control {
 public FlatAppearance FlatAppearance=new FlatAppearance();public string Text {get;set;} public event EventHandler TextChanged; public void RaiseTextChanged(){if(TextChanged!=null)TextChanged(this,EventArgs.Empty);}
  public string FixtureKind,AccessibleName,AccessibleDescription,Anchor,AutoScaleMode;
  public object Location,Size,MinimumSize,ClientSize,Tag; public int Width {get{return Size==null?0:((System.Drawing.Size)Size).Width;}set{Size=new System.Drawing.Size(value,((System.Drawing.Size)Size).Height);}} public bool AutoSize; public string BorderStyle,FlatStyle; public event EventHandler Click; public event EventHandler Resize; public void RaiseClick(){if(Click!=null)Click(this,EventArgs.Empty);} public void RaiseResize(){if(Resize!=null)Resize(this,EventArgs.Empty);}public bool AutoScroll,Visible=true,Enabled=true;public int TabIndex;
  public Control Parent;public Controls Controls;
  public Control(string kind){FixtureKind=kind;Text="";Controls=new Controls(this);}
 }
}
'@
function New-SpoolmanUiContainer([string]$Kind){return New-Object SpoolmanUiFixture.Control($Kind)}
$script:MeasureScale=1;$script:MeasureCalls=0
$script:SpoolmanTextMeasure={param($text,$width) $script:MeasureCalls++;[Math]::Ceiling(([string]$text).Length*8/[double]$width)*18*$script:MeasureScale}
$script:UiNavigation=$null
$form=New-SpoolmanUiContainer 'Form';$map=@{}
foreach($key in @('VersionLabel','Version','Title','Trust','Summary','Lan','UrlLabel','Url','Help','AdvancedToggle','Advanced','ThemeLabel','Theme','BackupLabel','BackupSource','Status','Cancel','Port')){$kind=if($key -in @('Version','BackupSource')){'ComboBox'}elseif($key -in @('VersionLabel','BackupLabel','Title','Trust','Summary','UrlLabel','Help','ThemeLabel')){'Label'}else{$key};$map[$key]=New-SpoolmanUiContainer $kind;$form.Controls.Add($map[$key])}
$actions=New-Object Collections.ArrayList
foreach($section in @(Get-SpoolmanUiLayout)){foreach($name in $section.Actions){$b=New-SpoolmanUiContainer 'Button';$b.Text=$name;$form.Controls.Add($b);[void]$actions.Add($b)}}
$startup=@($actions|Where-Object Text -eq 'Startup...')[0];$startup.Text='Enable startup'
$nav=Apply-SpoolmanUiLayout -Form $form -Map $map -Actions $actions -StartupButton $startup
Check ($nav.Tabs.Parent -eq $form -and $nav.Pages.Count -eq 4 -and $nav.Tabs.Controls.Count -eq 4) 'Four real task containers not attached'
foreach($section in @(Get-SpoolmanUiLayout)){foreach($name in $section.Actions){Check ($nav.Actions[$name].Parent -eq $nav.Pages[$section.Page]) "Action not in actual declared page: $name"}}
Check ($map.BackupSource.Parent -eq $nav.Pages.Backups -and $map.Theme.Parent -eq $form) 'Source/theme controls not actually moved'
Check ($map.Status.Parent -eq $form -and $map.Cancel.Parent -eq $form) 'Progress/cancellation disappears on tab switch'
Check ($map.Advanced.Visible -and -not $map.AdvancedToggle.Visible) 'Advanced overrides still hidden behind redundant toggle'
Check ((Get-SpoolmanHomeMessage -Installed $false -LegacyDetected $true) -match 'free port.*17913') 'Earlier-install first-use guidance missing'
Check ((Get-SpoolmanHomeMessage -Installed $true -Endpoint 'http://127.0.0.1:7913' -ServiceState 'Running' -Startup $true) -match '7913[\s\S]*Enabled') 'Actual endpoint/startup state guidance missing'
Check ((Get-SpoolmanHomeMessage -Installed $true -RecoveryState 'CleanupStarted') -match 'Recovery needs attention') 'Interrupted cleanup not signposted'
$script:UiNavigation=$nav;$script:OperationBusy=$false;$script:UpdateDiscovery=$null;$script:FixtureConfig=$null;$script:FixtureReceipt=$null;$script:MutationCalls=0
$env:LOCALAPPDATA=$env:TMPDIR
function Get-Config {$script:FixtureConfig}
function Get-StartupEnabled {$true}
function Test-Api {[pscustomobject]@{version='fixture'}}
function Assert-ReadyOwnership {param($c,$api)}
function Get-ReplacementReceipt {$script:FixtureReceipt}
function Start-OwnedRuntime {$script:MutationCalls++;throw 'UI refresh attempted runtime mutation'}
function Set-StartupEnabled {$script:MutationCalls++;throw 'UI refresh attempted startup mutation'}
Update-SpoolmanHomeStatus
Check (-not $nav.Actions['Start'].Enabled -and -not $nav.Actions['Restore ZIP'].Enabled) 'Fresh setup exposes unavailable service/restore actions'
$script:FixtureConfig=[pscustomobject]@{port=17913};Update-SpoolmanHomeStatus
Check ($nav.HomeHint.Text -match '17913' -and $nav.HomeHint.Text -match 'Running' -and $nav.HomeHint.Text -match 'Enabled') 'Home refresh does not display observed endpoint/service/startup'
Check ($nav.Actions['Start'].Enabled -and $nav.Actions['Restore ZIP'].Enabled) 'Installed instance keeps required controls disabled'
$script:FixtureReceipt=[pscustomobject]@{State='CleanupStarted'};Update-SpoolmanHomeStatus
Check ($nav.HomeHint.Text -match 'Recovery needs attention' -and $script:MutationCalls -eq 0) 'Recovery status missing or UI mutated runtime'
$map.Summary.Text=('Long operation status '*35);$map.Summary.RaiseTextChanged()
Check ($map.Summary.Size.Height -gt 30 -and ($nav.Content.Location.Y+$nav.Content.Size.Height) -le $map.Summary.Location.Y) 'Footer status did not wrap and reserve vertical space'
$map.Summary.Text='Ready';$map.Summary.RaiseTextChanged()
Check ($map.VersionLabel.Size.Width -eq 124) 'Short caption expanded over its dropdown'
$form.ClientSize=New-Object Drawing.Size(820,680);$form.RaiseResize()
$script:FixtureConfig=[pscustomobject]@{port=('1'*180)};Update-SpoolmanHomeStatus
$nav.HomeHint.Text=('Dynamic status '+('detail '*70));$form.RaiseResize()
$expectedHeight=[int](& $script:SpoolmanTextMeasure $nav.HomeHint.Text ($nav.Pages.Home.Size.Width-32))+4
$nextControl=$nav.Actions['Open web UI']
Check ($nav.HomeHint.Size.Height -ge $expectedHeight -and $nextControl.Location.Y -ge ($nav.HomeHint.Location.Y+$nav.HomeHint.Size.Height)) 'Resize did not remeasure long status or move following action clear'
$script:MeasureScale=2;$form.RaiseResize()
$scaledExpected=[int](& $script:SpoolmanTextMeasure $nav.HomeHint.Text ($nav.Pages.Home.Size.Width-32))+4
Check ($nav.HomeHint.Size.Height -ge $scaledExpected -and $nextControl.Location.Y -ge ($nav.HomeHint.Location.Y+$nav.HomeHint.Size.Height)) 'Scaled measurement did not reflow status and downstream action'
$script:MeasureScale=1;$script:FixtureConfig=$null;Update-SpoolmanHomeStatus
Check ($nav.Tabs.FixtureKind -eq 'Panel' -and $nav.Tabs.Location.Y -le 60) 'Navigation is not compact borderless top strip'
Check ($map.Theme.Location.Y -le 25 -and $map.Theme.Visible) 'Appearance not visible in header'
foreach($size in @(@(844,690),@(820,680),@(1000,800),@(820,680))){$form.ClientSize=New-Object Drawing.Size($size[0],$size[1]);$form.RaiseResize();foreach($control in @($nav.Pages.Home.Controls|Where-Object {$_.FixtureKind -eq 'ComboBox'})+@($nav.Pages.Backups.Controls|Where-Object {$_.FixtureKind -eq 'ComboBox'})){Check ($control.Width -le ($nav.Pages.Home.Size.Width-$control.Location.X-16)) 'Dropdown exceeds available page width'}}
Check (-not $map.Status.Visible -and -not $form.AutoScroll) 'Logs expanded or entire window scrolls by default'
Check ($map.Lan.Parent -eq $nav.Pages.'Advanced & help') 'Connection settings crowd Home'
$nav.Buttons.Backups.RaiseClick()
Check ($nav.Pages.Backups.Visible -and -not $nav.Pages.Home.Visible) 'Navigation click does not switch visible content'
$nav.DetailsButton.RaiseClick()
Check ($map.Status.Visible -and $nav.DetailsButton.Text -eq 'Hide details') 'Details do not expand'
$nav.DetailsButton.RaiseClick()
Check (-not $map.Status.Visible) 'Details do not collapse'
$form.ClientSize=New-Object Drawing.Size(788,680);$form.RaiseResize()
foreach($page in $nav.Pages.Values){foreach($control in $page.Controls){if($control.FixtureKind -eq 'Label'){Check ($control.Size.Width -le ($page.Size.Width-32)) "Label exceeds available width after narrowing: $($control.Text)"}}}
$form.ClientSize=New-Object Drawing.Size(1000,800);$form.RaiseResize()
Check ($nav.Content.Size.Width -eq 968 -and $map.Cancel.Location.X -eq 814) 'Resizing breaks content/footer'
foreach($page in $nav.Pages.Values){foreach($control in $page.Controls){if($control.FixtureKind -eq 'Label'){Check ($control.Size.Width -le ($page.Size.Width-32)) 'Label exceeds available width after widening back'}}}
Write-Host 'PASS: compact navigation, visible appearance, collapsed details, actual click/resize events; actual tab/control hierarchy, action placement, renamed startup identity, persistent progress/cancel, advanced/source placement and fresh/installed/recovery guidance'
