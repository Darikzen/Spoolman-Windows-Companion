# Execute actual bootstrap failure path in a fresh PowerShell process; substitute only native dialog.
$ErrorActionPreference='Stop';Set-StrictMode -Version 2
$dir=Join-Path $env:TMPDIR ('bootstrap-failure-'+[guid]::NewGuid().ToString('N'));New-Item -ItemType Directory $dir|Out-Null
try{
 $bootstrap=(Resolve-Path (Join-Path $PSScriptRoot '../src/bootstrap.ps1')).Path.Replace("'","''")
 $root=$dir.Replace("'","''")
 $body=@"
Add-Type -TypeDefinition @'
namespace System.Windows.Forms {
 public static class MessageBox {
  public static int Show(string text,string title,string buttons,string icon) {
   System.IO.File.WriteAllText(System.Environment.GetEnvironmentVariable("SPOOLMAN_DIALOG_RECORD"),text);return 0;
  }
 }
}
'@
function Add-Type {param(`$AssemblyName)}
`$env:LOCALAPPDATA='$root'
`$env:SPOOLMAN_DIALOG_RECORD='$root/dialog.txt'
`$env:SPOOLMAN_INSTALLER_SELF='$root/missing.cmd'
& '$bootstrap'
"@
 $encoded=[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($body))
 $exe=(Get-Process -Id $PID).Path
 & $exe -NoLogo -NoProfile -EncodedCommand $encoded
 if($LASTEXITCODE -ne 1){throw 'Bootstrap failure did not signal nonzero exit'}
 $log=Join-Path $dir 'SpoolmanNativeInstaller/launch.log'
 if(-not (Test-Path $log)){throw 'Hidden bootstrap failure lost startup log'}
 $dialog=Get-Content (Join-Path $dir 'dialog.txt') -Raw
 if($dialog -notmatch 'Spoolman could not start' -or -not $dialog.Contains('launch.log')){throw 'Startup dialog lacks error/log guidance'}
 if((Get-Content $log -Raw) -notmatch 'missing.cmd'){throw 'Startup log does not preserve original failure context'}
 Write-Host 'PASS: actual hidden-bootstrap failure exits nonzero, records original error and invokes dialog/log guidance (dialog provider substituted)'
}finally{Remove-Item $dir -Recurse -Force}
