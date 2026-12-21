$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$runner = Join-Path $root 'src/operations.ps1'
. $runner

function Assert-True([bool]$Condition, [string]$Message) { if (-not $Condition) { throw $Message } }
$python = (Get-Command python3 -ErrorAction Stop).Source
$script:lines = New-Object System.Collections.Generic.List[string]
$script:pulses = 0
$script:clock=[Diagnostics.Stopwatch]::StartNew(); $script:earlyAt=-1.0
$onLine = { param($line, $stream) $script:lines.Add("$stream`:$line"); if($line -eq "early"){$script:earlyAt=$script:clock.Elapsed.TotalMilliseconds} }
$onPulse = { $script:pulses++ }
$probe = 'import sys,time; print(repr(sys.argv[1:])); print("early",flush=True); print("warning",file=sys.stderr,flush=True); time.sleep(.65); print("late",flush=True)'
$args = @('-c', $probe, 'white space', 'a"b', 'tail\', '')
$out = Invoke-SpoolmanNative -Executable $python -Arguments $args -OnLine $onLine -OnPulse $onPulse -TimeoutSeconds 10
Assert-True ($out -match 'white space' -and $out -match 'a"b' -and $out -match 'tail\\\\' -and $out -match "''") "argv mismatch: $out"
Assert-True ($out -match 'early' -and $out -match 'late' -and $out -notmatch 'warning') 'stdout-only result or stream capture failed'
Assert-True (($script:lines -join '|') -match 'stderr:warning') 'stderr callback missing'
Assert-True (($script:lines -join '|') -match 'stdout:early') 'stdout callback missing'
Assert-True ($script:pulses -gt 0) 'pulse callback not called'
Assert-True ($script:earlyAt -ge 0 -and ($script:clock.Elapsed.TotalMilliseconds-$script:earlyAt) -gt 200) 'Progress was buffered until process exit'

$errScript = 'import sys; print("bad news",file=sys.stderr); sys.exit(7)'
$failed = $false
try { Invoke-SpoolmanNative -Executable $python -Arguments @('-c',$errScript) -OnLine $onLine -OnPulse $onPulse -TimeoutSeconds 10 | Out-Null }
catch { $failed = $_.Exception.Message -match [regex]::Escape($python) -and $_.Exception.Message -match '7' -and $_.Exception.Message -match 'bad news' }
Assert-True $failed 'nonzero exit diagnostic omitted executable, code, or stderr'

$timeout = $false
try { Invoke-SpoolmanNative -Executable $python -Arguments @('-c','import time; time.sleep(8)') -OnLine $onLine -OnPulse $onPulse -TimeoutSeconds 1 | Out-Null }
catch { $timeout = $_.Exception.Message -match 'timed out' }
Assert-True $timeout 'timeout did not produce bounded diagnostic'

$missing = $false
try { Invoke-SpoolmanNative -Executable 'spoolman-no-such-executable-9f31' -Arguments @() -OnLine $onLine -OnPulse $onPulse -TimeoutSeconds 2 | Out-Null }
catch { $missing = $_.Exception.Message -match 'spoolman-no-such-executable-9f31' }
Assert-True $missing 'missing executable diagnostic omitted executable'
# Existing but unlaunchable files must retain startup diagnostics, not be masked by HasExited.
$scratch=if($env:TMPDIR){$env:TMPDIR}else{[IO.Path]::GetTempPath()}
$invalid=Join-Path $scratch ('not-native-'+[guid]::NewGuid().ToString())
[IO.File]::WriteAllText($invalid,'this is not an executable')
try {
 $startFailed=$false; $startupMessage=''
 try{Invoke-SpoolmanNative -Executable $invalid -Arguments @() -OnLine $onLine -OnPulse $onPulse -TimeoutSeconds 2|Out-Null}catch{$startupMessage=$_.Exception.Message; $startFailed=($startupMessage -notmatch 'No process is associated|No process has been associated')}
 Assert-True $startFailed ('Startup failure masked by cleanup: '+$startupMessage)
} finally {Remove-Item -LiteralPath $invalid -Force}
'PASS: real native process argv/stream/pulse/exit/timeout/missing-executable/startup-error checks'
