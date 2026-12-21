# Console policy through actual launch functions; Windows identity/process providers substituted.
$ErrorActionPreference='Stop';Set-StrictMode -Version 2
. (Join-Path $PSScriptRoot '../src/elevation.ps1')
function Check($ok,$msg){if(-not $ok){throw $msg}}
$script:Launches=@()
function Get-SpoolmanLaunchIdentity {[pscustomobject]@{Sid='S-1-5-21-99';Administrator=$false}}
function Start-Process {param($FilePath,$Verb,$WindowStyle,$ArgumentList,$ErrorAction) $script:Launches+=,[pscustomobject]@{Path=$FilePath;Verb=$Verb;Style=$WindowStyle;Arguments=$ArgumentList}}
if($env:OS -ne 'Windows_NT'){$env:WINDIR=$env:TMPDIR}
[void](Invoke-SpoolmanAdminLaunch -WizardPath "C:\Users\Fixture O'Neil\wizard.ps1")
Check ($script:Launches.Count -eq 1 -and $script:Launches[0].Style -eq 'Normal') 'Elevated GUI still inherits hidden-process startup state'
Check ((Get-Content (Join-Path $PSScriptRoot '../src/elevation.ps1') -Raw).Contains('Hide-SpoolmanLauncherConsole')) 'Elevated console is not explicitly hidden'
$dir=Join-Path $env:TMPDIR ("console O'Neil "+[guid]::NewGuid().ToString('N'));New-Item -ItemType Directory $dir|Out-Null
try{
 $log=Join-Path $dir 'setup.log';[IO.File]::WriteAllText($log,'fixture log')
 Show-SpoolmanDiagnosticConsole -LogPath $log|Out-Null
 Check ($script:Launches.Count -eq 2 -and $script:Launches[1].Style -eq 'Normal') 'Opt-in live-log viewer is not independent/visible'
 Check (-not $script:Launches[1].Verb -and $script:Launches[1].Arguments -notmatch '-Wait|-NoExit') 'Viewer changes elevation or holds controller open'
 Check ($script:Launches[1].Arguments -match '-EncodedCommand ([A-Za-z0-9+/=]+)$') 'Viewer lacks encoded literal command'
 $body=[Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($Matches[1]));$tokens=$null;$errors=$null
 [void][Management.Automation.Language.Parser]::ParseInput($body,[ref]$tokens,[ref]$errors);Check ($errors.Count -eq 0) 'Viewer command does not parse'
 $script:Observed=$null
 function Get-Content {param($LiteralPath,$Tail,[switch]$Wait,$ErrorAction) $script:Observed=[pscustomobject]@{Path=$LiteralPath;Wait=[bool]$Wait};[IO.File]::ReadAllText($LiteralPath)}
 & ([scriptblock]::Create($body))|Out-Null
 Check ($script:Observed.Path -ceq $log -and $script:Observed.Wait) 'Viewer did not tail the literal log path'
 Check ($body -notmatch 'Stop-Process|Remove-Item|Stop-ScheduledTask') 'Viewer can mutate/stop runtime'
 $before=$script:Launches.Count;$blocked=$false
 try{Show-SpoolmanDiagnosticConsole -LogPath (Join-Path $dir 'missing.log')}catch{$blocked=$true}
 Check ($blocked -and $script:Launches.Count -eq $before) 'Missing log silently launched an empty viewer'
 Write-Host 'PASS: hidden elevated GUI, independent visible read-only log viewer, quoted literal paths, no controller wait/stop, missing-log error'
}finally{Remove-Item $dir -Recurse -Force}
