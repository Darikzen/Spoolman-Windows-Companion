$ErrorActionPreference='Stop'; Set-StrictMode -Version 2
$root=Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'src/identity.ps1')
$ast=[System.Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'src/wizard.ps1'),[ref]$null,[ref]$null)
foreach($fn in $ast.FindAll({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst]},$true)){Invoke-Expression $fn.Extent.Text}
function Assert-Identity($Value,$Message){if(-not $Value){throw $Message}}
$scratch=if($env:TMPDIR){$env:TMPDIR}else{[IO.Path]::GetTempPath()}
$script:Root=Join-Path $scratch ('identity-'+[guid]::NewGuid()); $script:App=Join-Path $script:Root 'app'; $script:Config=Join-Path $script:Root 'config.json'; $script:TaskName='SpoolmanNative'
try {
 $physical=Join-Path $script:Root 'python-physical'; $alias=Join-Path $script:Root 'python-alias'
 New-Item -ItemType Directory -Force $physical | Out-Null
 Set-Content (Join-Path $physical 'python.exe') 'fixture executable'
 New-Item -ItemType SymbolicLink -Path $alias -Target $physical | Out-Null
 Assert-Identity ((Get-SpoolmanCanonicalPath (Join-Path $alias 'python.exe')) -eq (Get-SpoolmanCanonicalPath (Join-Path $physical 'python.exe'))) 'Directory alias was not canonicalized'
 $script:FixtureConfig=[pscustomobject]@{base_python=(Join-Path $alias 'python.exe');owner_sid='S-1-5-21-99';port=17913;data=(Join-Path $script:Root 'data');version='0.27.1';bind_addresses=@('127.0.0.1')}
 function Get-Config {$script:FixtureConfig}
 $service=Join-Path $script:App 'installer/service.py'
 $good='"'+(Join-Path $physical 'python.exe')+'" "'+$service+'" --worker "'+$script:Config+'"'
 $script:ProcessFixture=@([pscustomobject]@{ProcessId=123;ExecutablePath=(Join-Path $physical 'python.exe');CommandLine=$good})
 function Get-CimInstance {param($ClassName,$Filter,$ErrorAction) $script:ProcessFixture}
 Assert-Identity (@(Get-OwnedProcesses).Count -eq 1) 'Owned interpreter through directory alias rejected'
 $script:ProcessFixture[0].CommandLine=$good+' unexpected'
 Assert-Identity (@(Get-OwnedProcesses).Count -eq 0) 'Extra command-line arguments were accepted'
 $script:ProcessFixture[0].CommandLine=$good.Replace($script:Config,$script:Config+'.other')
 Assert-Identity (@(Get-OwnedProcesses).Count -eq 0) 'Different config path was accepted'
 $script:ProcessFixture[0].CommandLine=$good
 $foreign=Join-Path $script:Root 'foreign.exe'; Set-Content $foreign 'unrelated'
 $script:ProcessFixture[0].ExecutablePath=$foreign
 Assert-Identity (@(Get-OwnedProcesses).Count -eq 0) 'Foreign executable accepted just because command line looked similar'
 'PASS: actual filesystem aliases admitted; wrong executable/config/extra args rejected'
 function Resolve-AccountSid {param($Account) if($Account -eq 'fixture-user'){'S-1-5-21-99'}else{'S-1-5-21-98'}}
 $script:TaskFixture=[pscustomobject]@{Principal=[pscustomobject]@{UserId='fixture-user'};Actions=@([pscustomobject]@{Execute=(Join-Path $script:Root '.venv/Scripts/pythonw.exe');Arguments=('"'+$service+'" --supervise "'+$script:Config+'"')})}
 function Get-ScheduledTask {param($TaskName,$ErrorAction) $script:TaskFixture}
 Assert-Identity (Test-OwnedTask $script:FixtureConfig) 'Name-to-SID task admission failed'
 $script:TaskFixture.Principal.UserId='foreign-user'; $rejected=$false
 try{[void](Test-OwnedTask $script:FixtureConfig)}catch{$rejected=$true}
 Assert-Identity $rejected 'Foreign task principal accepted'
 $script:TaskFixture.Principal.UserId='fixture-user'; $script:TaskFixture.Actions[0].Arguments+=' extra'; $rejected=$false
 try{[void](Test-OwnedTask $script:FixtureConfig)}catch{$rejected=$true}
 Assert-Identity $rejected 'Foreign task action accepted'
 $script:TaskFixture=$null
 Assert-Identity (-not (Test-OwnedTask $script:FixtureConfig)) 'Missing task claimed as owned'
 'PASS: production task validator admits exact own action, rejects foreign principal/action, distinguishes missing task'
 function Get-NetTCPConnection {param($LocalPort,$State,$ErrorAction) @([pscustomobject]@{LocalAddress='192.0.2.9';LocalPort=17913;OwningProcess=456})}
 Assert-Identity (@(Get-ListenerReport 17913 @('127.0.0.1')).Count -eq 0) 'Unrelated address on same port caused false conflict'
 Test-PortAvailable 17913 @('127.0.0.1')
 'PASS: empty and unrelated-address listener sets do not cause false conflict'
} finally {if(Test-Path $script:Root){Remove-Item -LiteralPath $script:Root -Recurse -Force}}
