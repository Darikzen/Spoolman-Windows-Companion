$ErrorActionPreference='Stop';Set-StrictMode -Version 2
. (Join-Path $PSScriptRoot '../src/elevation.ps1')
function Check($ok,$msg){if(-not $ok){throw $msg}}
$script:Admin=$false;$script:Calls=@();$script:Cancel=$false
function Get-SpoolmanLaunchIdentity {[pscustomobject]@{Sid='S-1-5-21-99';Administrator=$script:Admin}}
function Start-Process {param($FilePath,$Verb,$ArgumentList,$ErrorAction)
 if($script:Cancel){throw (New-Object ComponentModel.Win32Exception(1223))}
 $script:Calls+=,[pscustomobject]@{Path=$FilePath;Verb=$Verb;Arguments=$ArgumentList}
}
$env:WINDIR=if($env:OS -eq 'Windows_NT'){$env:WINDIR}else{$env:TMPDIR}
$path="C:\Users\Fixture O'Neil\Some Folder\wizard.ps1"
Check (Invoke-SpoolmanAdminLaunch -WizardPath $path) 'Normal launch did not hand off'
Check ($script:Calls.Count -eq 1 -and $script:Calls[0].Verb -eq 'RunAs') 'Not exactly one UAC handoff'
$argsText=$script:Calls[0].Arguments
Check ($argsText -match '-STA .*?-EncodedCommand ([A-Za-z0-9+/=]+)$') 'Missing STA/encoded command'
$body=[Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($Matches[1]))
$errors=$null;$tokens=$null;[void][Management.Automation.Language.Parser]::ParseInput($body,[ref]$tokens,[ref]$errors);Check ($errors.Count -eq 0) 'Child command does not parse'
Check ($body.Contains("Fixture O''Neil") -and $body.Contains('S-1-5-21-99')) 'Path quoting or original SID missing'
Check ($body.IndexOf('Different Windows account') -lt $body.IndexOf("& '")) 'SID guard occurs after executing wizard'
$script:Admin=$true
Check (-not (Invoke-SpoolmanAdminLaunch -WizardPath $path)) 'Elevated launch recursed'
Check ($script:Calls.Count -eq 1) 'Already-admin launch spawned another process'
$script:Admin=$false;$script:Cancel=$true;$message=''
try{Invoke-SpoolmanAdminLaunch -WizardPath $path|Out-Null}catch{$message=$_.Exception.Message}
Check ($message -match 'cancelled') 'UAC cancellation not explained'
$source=Get-Content (Join-Path $PSScriptRoot '../src/wizard.ps1') -Raw
Check ($source.IndexOf('Invoke-SpoolmanAdminLaunch') -lt $source.IndexOf('$script:Root=')) 'Elevation occurs after runtime initialization'
Write-Host 'PASS: single RunAs request, already-admin no-loop, quoted paths, SID guard before execution, cancellation, early wizard wiring (UAC provider substituted)'
