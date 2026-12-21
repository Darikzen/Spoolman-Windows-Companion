# Actual JSON writer, real files, injected Windows error only at native replacement seam.
$ErrorActionPreference='Stop';Set-StrictMode -Version 2
. (Join-Path $PSScriptRoot '../src/replacement.ps1')
$dir=Join-Path ([System.IO.Path]::GetTempPath()) ('json-write-'+[guid]::NewGuid().ToString('N'))
if($env:OS -eq 'Windows_NT'){$dir=Join-Path $env:LOCALAPPDATA ('json-write-test-'+[guid]::NewGuid().ToString('N'))}
New-Item -ItemType Directory -Path $dir|Out-Null
$script:Attempts=0;$script:FailCount=2;$script:ErrorCode=1175
function Invoke-ReplacementFileReplace([string]$Source,[string]$Destination){
 $script:Attempts++
 if($script:Attempts -le $script:FailCount){
  $hr=[int](-2147024896+$script:ErrorCode)
  throw (New-Object IO.IOException('Unable to remove the file to be replaced.',$hr))
 }
 [IO.File]::Replace($Source,$Destination,[NullString]::Value)
}
function Check($ok,$msg){if(-not $ok){throw $msg}}
try{
 $p=Join-Path $dir 'config.json';Write-ReplacementJson $p ([pscustomobject]@{port=17913})
 Write-ReplacementJson $p ([pscustomobject]@{port=7913})
 Check ($script:Attempts -eq 3) 'Transient 1175 did not retry native replacement exactly to success'
 Check ((Get-Content $p -Raw|ConvertFrom-Json).port -eq 7913) 'Successful retry did not publish new JSON'
 $script:Attempts=0;$script:FailCount=100;$message=''
 try{Write-ReplacementJson $p ([pscustomobject]@{port=9999})}catch{$message=$_.Exception.Message}
 Check ($message.Contains($p) -and $message.Contains('1175')) 'Persistent failure lacks destination/error code'
 Check ($script:Attempts -le 6 -and $script:Attempts -gt 1) 'Retry limit was not bounded'
 Check ((Get-Content $p -Raw|ConvertFrom-Json).port -eq 7913) 'Persistent failure damaged prior JSON'
 $script:Attempts=0;$script:ErrorCode=5;$message=''
 try{Write-ReplacementJson $p ([pscustomobject]@{port=9999})}catch{$message=$_.Exception.Message}
 Check ($script:Attempts -eq 1) 'Access denied was incorrectly retried'
 Check ($message.Contains($p) -and $message.Contains('5')) 'Access denial lacks diagnostic path/code'
 Check (@(Get-ChildItem $dir -Filter '*.tmp').Count -eq 0) 'Writer leaked temporary files'
 Write-Host 'PASS: actual JSON writer retries injected Windows1175, bounds persistent failure, preserves old JSON, refuses unrelated errors and reports path/code'
}finally{Remove-Item $dir -Recurse -Force}
