$ErrorActionPreference='Stop'; Set-StrictMode -Version 2
$projectRoot=Split-Path -Parent $PSScriptRoot
$tokens=$null; $errors=$null
$ast=[System.Management.Automation.Language.Parser]::ParseFile((Join-Path $projectRoot 'src/wizard.ps1'),[ref]$tokens,[ref]$errors)
if($errors.Count){throw ($errors|Out-String)}
foreach($name in @('Get-SpoolmanUiLayout','Get-SpoolmanUiGuidance')) {
    $definition=$ast.FindAll({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name},$true) | Select-Object -First 1
    if(-not $definition){throw "Production layout helper missing: $name"}
    Invoke-Expression $definition.Extent.Text
}
function Assert-Layout($Value,$Message){if(-not $Value){throw $Message}}
$layout=@(Get-SpoolmanUiLayout)
Assert-Layout ($layout.Count -eq 4) 'Expected four discoverable task sections'
$actions=@($layout | ForEach-Object {$_.Actions})
foreach($required in @('Install / repair','Open web UI','Export backup ZIP','Restore ZIP','Replace existing...','Diagnose','Copy report','Open logs','Startup...')) {
    Assert-Layout ($actions -contains $required) "Action contract missing from UI layout: $required"
}
Assert-Layout (@($layout | Where-Object Page -eq 'Backups').Purpose -match 'source.*destination.*restore') 'Backup section does not communicate source/destination/restore flow'
Assert-Layout (@($layout | Where-Object Page -eq 'Recovery').Actions -contains 'Replace existing...') 'Destructive replacement is not isolated in recovery section'
$guidance=Get-SpoolmanUiGuidance
Assert-Layout ($guidance.LanWarning -match 'no login' -and $guidance.LanWarning -match 'change inventory') 'LAN consequence is not explicit'
Assert-Layout ($guidance.LocalEndpoint -match '127\.0\.0\.1' -and $guidance.LocalEndpoint -match 'not internet exposure') 'Local-only vs LAN explanation missing'
Assert-Layout ($guidance.Fluidd -match 'only' -and $guidance.Fluidd -match 'origin checks') 'Fluidd URL purpose is unclear'
Assert-Layout ($guidance.Restore -match 'replaces' -and $guidance.Restore -match 'rollback ZIP') 'Restore overwrite and rollback behavior unclear'
Assert-Layout ($guidance.Export -match 'separate ZIP' -and $guidance.Export -match 'does not change') 'Export source/destination effect unclear'
'PASS: exercised production UI section/action layout and user-facing safety guidance'
