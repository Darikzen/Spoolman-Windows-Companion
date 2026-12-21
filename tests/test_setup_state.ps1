$ErrorActionPreference='Stop'; Set-StrictMode -Version 2
$projectRoot=Split-Path -Parent $PSScriptRoot
. (Join-Path $projectRoot 'src/replacement.ps1')
$ast=[System.Management.Automation.Language.Parser]::ParseFile((Join-Path $projectRoot 'src/wizard.ps1'),[ref]$null,[ref]$null)
foreach($fn in $ast.FindAll({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst]},$true)){Invoke-Expression $fn.Extent.Text}
function Assert-Setup($Value,$Message){if(-not $Value){throw $Message}}
Assert-Setup ((Get-BrowserOrigin 'http://printer.local:4408/fluidd/#/') -eq 'http://printer.local:4408') 'Browser URL did not yield scheme/host/port origin'
$blocked=$false; try{Get-BrowserOrigin 'http://user:password@printer.local/'|Out-Null}catch{$blocked=$true}
Assert-Setup $blocked 'Credentials in a printer URL were accepted'
foreach($ip in @('10.1.2.3','172.16.0.1','172.31.0.1','192.168.10.3')){Assert-Setup (Test-PrivateIPv4 $ip) ('Private address rejected: '+$ip)}
foreach($ip in @('172.32.0.1','8.8.8.8','127.0.0.1','0.0.0.0','::1')){Assert-Setup (-not (Test-PrivateIPv4 $ip)) ('Non-private bind allowed: '+$ip)}
'PASS: URL-derived exact origin, credential rejection and private-only LAN address admission'
$scratch=if($env:TMPDIR){$env:TMPDIR}else{[IO.Path]::GetTempPath()}
$script:Root=Join-Path $scratch ('setup-state-'+[guid]::NewGuid()); $script:App=Join-Path $script:Root 'app'; $script:Data=Join-Path $script:Root 'data'; $script:Backups=Join-Path $script:Root 'backups'; $script:Logs=Join-Path $script:Root 'logs'; $script:Config=Join-Path $script:Root 'config.json'; $script:Marker=Join-Path $script:Root 'enabled.flag'; $script:Version='0.27.1'; $script:StatusBox=$null
function Get-CurrentUserSid {'S-1-5-21-99'}
function Get-CimInstance {param($ClassName,$ErrorAction) @()}
try {
 New-Item -ItemType Directory -Force $script:Data|Out-Null
 $db=Join-Path $script:Data 'spoolman.db'; Set-Content $db 'sentinel inventory'
 Prepare-OwnedFreshAttempt
 Assert-Setup (Test-Path (Join-Path $script:Root 'setup-owner.json')) 'Fresh attempt did not checkpoint its owner'
 foreach($path in @($script:App,(Join-Path $script:Root '.venv'),(Join-Path $script:Root 'staging'))){New-Item -ItemType Directory -Force $path|Out-Null; Set-Content (Join-Path $path 'partial.txt') 'partial input'}
 Prepare-OwnedFreshAttempt
 Assert-Setup (-not (Test-Path $script:App)) 'Owned interrupted app inputs were not archived for retry'
 $script:Version='0.28.0';$blocked=$false
 try{Prepare-OwnedFreshAttempt}catch{$blocked=$true}
 Assert-Setup $blocked 'Release change accepted with an existing unconfigured database'
 Move-Item $db ($db+'.held')
 Prepare-OwnedFreshAttempt
 Assert-Setup ((Get-Content (Join-Path $script:Root 'setup-owner.json') -Raw|ConvertFrom-Json).version -eq '0.28.0') 'Empty interrupted setup cannot select another release'
 Move-Item ($db+'.held') $db;$script:Version='0.27.1'

 Assert-Setup ((Get-Content $db -Raw).Trim() -eq 'sentinel inventory') 'Retry changed inventory'
 Assert-Setup (@(Get-ChildItem (Join-Path $script:Root 'recovery') -Recurse -Filter partial.txt).Count -eq 3) 'Incomplete inputs were deleted instead of archived'
 'PASS: owner checkpoint admits interrupted setup retry; archive preserves inputs and inventory'
 $cfg=@{format='spoolman-native-config-v1';owner_sid='S-1-5-21-99';version='0.27.1';app=(Join-Path $script:App 'upstream');data=$script:Data;marker=$script:Marker;logs=$script:Logs;backups=$script:Backups;base_python='fixture-base.exe';bind_addresses=@('127.0.0.1');port=17913;cors_origin=$null;firewall_rule=$null}
 $cfg|ConvertTo-Json|Set-Content -LiteralPath $script:Config
 Assert-Setup ((Get-Config).port -eq 17913) 'Valid stored port/config was not loaded'
 $cfg.version='0.28.0';$cfg|ConvertTo-Json|Set-Content -LiteralPath $script:Config
 Assert-Setup ((Get-Config).version -eq '0.28.0') 'Owned valid newer-version config was rejected'
 $cfg.version='0.27.1';$cfg|ConvertTo-Json|Set-Content -LiteralPath $script:Config
 $cfg.data=Join-Path $scratch 'not-owned-data'; $cfg|ConvertTo-Json|Set-Content -LiteralPath $script:Config; $blocked=$false
 try{Get-Config|Out-Null}catch{$blocked=$true}
 Assert-Setup $blocked 'Config pointing outside owned data directory was accepted'
 'PASS: actual stored-config parser loads saved settings and rejects path escape'
 $script:OperationCancelRequested=$true; $blocked=$false
 try{Invoke-SetupPulse -AllowCancel $true}catch{$blocked=$true}
 Assert-Setup $blocked 'Safe phase boundary ignored cancellation'
 Invoke-SetupPulse -AllowCancel $false
 'PASS: cancellation is honoured at safe boundaries, deferred during native/cleanup phases'
 # Whole-package resources must include every helper dot-sourced by the real wizard.
 $builder=[IO.File]::ReadAllText((Join-Path $projectRoot 'build.py'))
 foreach($name in @('theme.ps1','identity.ps1','operations.ps1')){Assert-Setup ($builder.Contains("'src/$name'")) ('Runtime module missing from distribution: '+$name)}
 'PASS: manifest includes all mandatory runtime helper modules'
} finally {if(Test-Path $script:Root){Remove-Item -LiteralPath $script:Root -Recurse -Force}}
