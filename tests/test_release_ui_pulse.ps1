$ErrorActionPreference='Stop';Set-StrictMode -Version 2
$project=Split-Path -Parent $PSScriptRoot
. (Join-Path $project 'src/releases.ps1')
$script:PulseCount=0;$script:CancelAt=0;$script:AllowedCancel=$false
function Write-SetupStage {param($Name,$Detail)}
function Invoke-SetupPulse {param($AllowCancel)
    $script:PulseCount++
    if($AllowCancel){$script:AllowedCancel=$true;if($script:CancelAt -gt 0 -and $script:PulseCount -ge $script:CancelAt){throw [OperationCanceledException]::new('fixture cancellation')}}
}
$listener=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,0);$listener.Start();$port=([Net.IPEndPoint]$listener.LocalEndpoint).Port;$listener.Stop()
$serverScript=Join-Path $env:TMPDIR ('release-http-'+[guid]::NewGuid().ToString('N')+'.py')
$out=Join-Path $env:TMPDIR ('release-http-'+[guid]::NewGuid().ToString('N')+'.out')
$err=Join-Path $env:TMPDIR ('release-http-'+[guid]::NewGuid().ToString('N')+'.err')
$python=(Get-Command python3 -ErrorAction Stop).Source
$source=@'
import http.server,sys,time
class H(http.server.BaseHTTPRequestHandler):
 def do_GET(self):
  if self.path.endswith('/header') or self.path.endswith('/combined'):
   time.sleep(0.65 if self.path.endswith('/combined') else 1.35)
  self.send_response(200); self.send_header('Content-Length','2'); self.end_headers()
  if self.path.endswith('/body') or self.path.endswith('/body-cancel') or self.path.endswith('/combined'):
   time.sleep(0.65 if self.path.endswith('/combined') else 1.35)
  self.wfile.write(b'{}')
 def log_message(self,*a): pass
http.server.ThreadingHTTPServer(('127.0.0.1',int(sys.argv[1])),H).serve_forever()
'@
[IO.File]::WriteAllText($serverScript,$source)
$server=Start-Process -FilePath $python -ArgumentList @($serverScript,[string]$port) -PassThru -NoNewWindow -RedirectStandardOutput $out -RedirectStandardError $err
$script:SpoolmanMetadataBaseUri="http://127.0.0.1:$port";$script:SpoolmanMetadataTimeoutSeconds=1
try{
 $ready=[Diagnostics.Stopwatch]::StartNew();$connected=$false
 while(-not $connected){try{$c=[Net.Sockets.TcpClient]::new('127.0.0.1',$port);$c.Close();$connected=$true}catch{if($server.HasExited -or $ready.Elapsed.TotalSeconds -gt 4){throw 'HTTP fixture did not start'};Start-Sleep -Milliseconds 25}}
 foreach($path in @('/header','/body','/combined')){
  $script:PulseCount=0;$script:CancelAt=0;$script:AllowedCancel=$false;$watch=[Diagnostics.Stopwatch]::StartNew();$failed=$false
  try{$null=Invoke-SpoolmanReleaseMetadata $path}catch{$failed=$true}
  $watch.Stop()
  if(-not $failed){throw "Expected bounded timeout for $path; elapsed=$($watch.Elapsed.TotalSeconds)s pulses=$script:PulseCount"}
  if($watch.Elapsed.TotalSeconds -gt 3.2){throw "Total deadline exceeded for $path ($($watch.Elapsed.TotalSeconds)s)"}
  if($script:PulseCount -lt 5){throw "UI did not pulse during $path wait: $script:PulseCount"}
 }
 $script:PulseCount=0;$script:CancelAt=3;$script:AllowedCancel=$false;$watch=[Diagnostics.Stopwatch]::StartNew();$cancelled=$false
 try{$null=Invoke-SpoolmanReleaseMetadata '/body-cancel'}catch{if($_.Exception -is [OperationCanceledException]){$cancelled=$true}}
 $watch.Stop();if(-not $cancelled -or -not $script:AllowedCancel){throw 'Cancellation was not honored during body wait'}
 if($watch.Elapsed.TotalSeconds -gt 1){throw 'Cancellation was not prompt'}
 $script:CancelAt=0;$script:PulseCount=0;$r=Invoke-SpoolmanReleaseMetadata '/success'
 if($null -eq $r -or $script:PulseCount -lt 1){throw 'Successful JSON metadata was not returned with UI pulses'}
 Write-Host 'PASS: stalled headers/body bounded by total deadline; cancellation prompt; JSON succeeds; UI pulsed in both waits'
}finally{
 if($server -and -not $server.HasExited){$server.Kill();$server.WaitForExit()};$listener.Stop()
 Remove-Item -LiteralPath @($serverScript,$out,$err) -Force -ErrorAction SilentlyContinue
}
