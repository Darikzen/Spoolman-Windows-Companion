$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
$root=Split-Path -Parent $PSScriptRoot
$cmdPath=Join-Path $root 'dist\Spoolman-Windows-Companion.cmd'
$wizard=Join-Path $root 'src\wizard.ps1'
foreach($file in @(Get-ChildItem -LiteralPath (Join-Path $root 'src') -Filter '*.ps1' | ForEach-Object FullName)) {
    $tokens=$null; $errors=$null
    [void][System.Management.Automation.Language.Parser]::ParseFile($file,[ref]$tokens,[ref]$errors)
    if($errors.Count){throw "PowerShell parse error in $file`n$($errors | Out-String)"}
    Write-Output "PASS parser: $file"
}
$lines=[IO.File]::ReadAllText($cmdPath) -split "`r`n"
$line=$lines | Where-Object { $_ -like 'powershell.exe*' } | Select-Object -First 1
if(-not $line){throw 'CMD bootstrap command not found'}
if($line -match ' -EncodedCommand ([A-Za-z0-9+/=]+)$'){$bootstrap=[Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($Matches[1]))}
elseif($line -match ' -Command "(.*)"$'){$bootstrap=$Matches[1]}
else{throw 'CMD bootstrap command not found'}
$tokens=$null; $errors=$null
[void][System.Management.Automation.Language.Parser]::ParseInput($bootstrap,[ref]$tokens,[ref]$errors)
if($errors.Count){throw "PowerShell bootstrap parse error`n$($errors | Out-String)"}
Write-Output 'PASS parser: embedded CMD PowerShell bootstrap'
