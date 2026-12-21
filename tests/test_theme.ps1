# Appearance contracts, using real colors/files and minimal control shims; not Windows UI proof.
$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
$root=Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'src/theme.ps1')
function Assert-Theme($Condition,[string]$Message) { if(-not $Condition){throw $Message} }
# Registry provider is substituted; getter must safely distinguish absent values.
$script:RegistryResult=$null
function Get-ItemProperty {param($Path,$ErrorAction) $script:RegistryResult}
Assert-Theme (-not (Get-SpoolmanSystemDark)) 'Absent personalization key must fall back to light'
$script:RegistryResult=[pscustomobject]@{}
Assert-Theme (-not (Get-SpoolmanSystemDark)) 'Absent AppsUseLightTheme must not throw'
$script:RegistryResult=[pscustomobject]@{AppsUseLightTheme=0}
Assert-Theme (Get-SpoolmanSystemDark) 'Windows app-dark preference not detected'
$script:RegistryResult=[pscustomobject]@{AppsUseLightTheme=1}
Assert-Theme (-not (Get-SpoolmanSystemDark)) 'Windows app-light preference not detected'
'PASS: system app preference and missing-key/property fallback'
$dark=Get-SpoolmanThemePalette -Mode System -SystemDark $true -HighContrast $false
$light=Get-SpoolmanThemePalette -Mode System -SystemDark $false -HighContrast $false
Assert-Theme ($dark.IsDark -and -not $light.IsDark) 'System did not follow Windows preference'
Assert-Theme ((Get-SpoolmanThemePalette -Mode Dark -SystemDark $false -HighContrast $false).IsDark) 'Dark override ignored'
Assert-Theme (-not (Get-SpoolmanThemePalette -Mode Light -SystemDark $true -HighContrast $false).IsDark) 'Light override ignored'
$contrast=Get-SpoolmanThemePalette -Mode Dark -SystemDark $true -HighContrast $true
Assert-Theme ($contrast.HighContrast -and -not $contrast.IsDark) 'High contrast must override app dark mode'
'PASS: System/Dark/Light resolution and high-contrast override'
Add-Type -TypeDefinition @'
using System.Collections.Generic;
namespace ThemeFixture {
 public class Control {
  public object BackColor {get;set;}
  public object ForeColor {get;set;}
  public List<Control> Controls = new List<Control>();
 }
 public class FlatAppearance {public object BorderColor {get;set;}}
 public class Button : Control {
  public bool UseVisualStyleBackColor {get;set;}
  public object FlatStyle {get;set;}
  public FlatAppearance FlatAppearance = new FlatAppearance();
 }
 public class TextBox : Control {public object BorderStyle {get;set;}}
 public class ComboBox : Control {public object FlatStyle {get;set;}}
 public class CheckBox : Control {public bool UseVisualStyleBackColor {get;set;}}
}
'@
$panel=New-Object ThemeFixture.Control
$button=New-Object ThemeFixture.Button; $field=New-Object ThemeFixture.TextBox
$combo=New-Object ThemeFixture.ComboBox; $check=New-Object ThemeFixture.CheckBox
foreach($control in @($button,$field,$combo,$check)){$panel.Controls.Add($control)}
Set-SpoolmanControlTheme -Control $panel -Palette $dark
Assert-Theme ($panel.BackColor.ToArgb() -eq $dark.Background.ToArgb()) 'Root background not themed'
Assert-Theme ($field.BackColor.ToArgb() -eq $dark.Field.ToArgb()) 'Textbox background not themed'
Assert-Theme ($combo.BackColor.ToArgb() -eq $dark.Field.ToArgb()) 'Dropdown background not themed'
Assert-Theme ($button.FlatStyle -eq 'Flat' -and -not $button.UseVisualStyleBackColor) 'Button still uses bright visual-style background'
Set-SpoolmanControlTheme -Control $panel -Palette $light
Assert-Theme ($field.BackColor.ToArgb() -eq $light.Field.ToArgb() -and $button.FlatStyle -eq 'Standard') 'Switching back to light left dark control styles'
Set-SpoolmanControlTheme -Control $panel -Palette $contrast
Assert-Theme ($button.UseVisualStyleBackColor) 'High contrast did not restore system button styling'
'PASS: recursive field/dropdown/button/checkbox colors and reversible styling'
$scratch=if($env:TMPDIR){$env:TMPDIR}else{[IO.Path]::GetTempPath()}
$folder=Join-Path $scratch ('theme-contract-'+[guid]::NewGuid().ToString())
$path=Join-Path $folder 'appearance.txt'
try {
 Assert-Theme ((Read-SpoolmanThemePreference -Path $path) -eq 'System') 'Missing preference did not default to System'
 Assert-Theme (-not (Test-Path $folder)) 'Reading defaults wrote files'
 Write-SpoolmanThemePreference -Path $path -Mode Dark
 Assert-Theme ((Read-SpoolmanThemePreference -Path $path) -eq 'Dark') 'Dark preference was not saved'
 Write-SpoolmanThemePreference -Path $path -Mode Light
 Assert-Theme ((Read-SpoolmanThemePreference -Path $path) -eq 'Light') 'Existing preference did not update atomically'
 [IO.File]::WriteAllText($path,'invalid-mode')
 Assert-Theme ((Read-SpoolmanThemePreference -Path $path) -eq 'System') 'Corrupt preference was trusted'
 [IO.File]::WriteAllText($path,('x'*512))
 Assert-Theme ((Read-SpoolmanThemePreference -Path $path) -eq 'System') 'Oversized preference was read'
} finally {if(Test-Path $folder){Remove-Item -LiteralPath $folder -Recurse -Force}}
'PASS: preference defaults/save/update/corruption fallback, with no startup writes'
# Verify integration wires these helpers into the actual wizard, not just unused code.
$tokens=$null; $errors=$null
$ast=[System.Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'src/wizard.ps1'),[ref]$tokens,[ref]$errors)
Assert-Theme (-not $errors.Count) 'Wizard parse failure'
$commands=$ast.FindAll({param($n) $n -is [System.Management.Automation.Language.InvokeMemberExpressionAst]},$true)
Assert-Theme (@($commands|Where-Object {$_.Member.Extent.Text -eq 'Add_Activated'}).Count -eq 1) 'No window-reactivation refresh'
Assert-Theme (@($commands|Where-Object {$_.Member.Extent.Text -eq 'Add_SelectedIndexChanged' -and $_.Expression.Extent.Text -eq '$themeBox'}).Count -eq 1) 'No appearance selection event'
Assert-Theme (@($ast.FindAll({param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Update-SpoolmanAppearance'},$true)).Count -ge 3) 'Theme not applied at startup/selection/activation'
'PASS: actual wizard startup/selection/reactivation wiring'
$themeTokens=$null; $themeErrors=$null
$themeAst=[System.Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'src/theme.ps1'),[ref]$themeTokens,[ref]$themeErrors)
Assert-Theme (-not $themeErrors.Count) 'Theme helper parse failure'
$native=$themeAst.FindAll({param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Add-Type'},$true)[0]
Add-Type -TypeDefinition $native.CommandElements[2].Value
Assert-Theme ($null -ne ('SpoolmanNativeAppearance' -as [type])) 'Native frame helper did not compile'
$Palette=[pscustomobject]@{Background=[Drawing.Color]::FromArgb(123,45,67)}
$colorAssignment=$themeAst.FindAll({param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$caption' -and $n.Extent.Text -like '*Palette.Background.R*'},$true)[0]
Invoke-Expression $colorAssignment.Extent.Text
Assert-Theme ($caption -eq 0x432D7B) 'Native caption color is not packed as COLORREF'
'PASS: exact native frame-helper C# compiles and COLORREF packing is correct (Windows API not invoked on Linux)'
