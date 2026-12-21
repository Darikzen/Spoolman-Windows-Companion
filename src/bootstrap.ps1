$ErrorActionPreference='Stop'
try {
    $launchDirectory=Join-Path $env:LOCALAPPDATA 'SpoolmanNativeInstaller'
    New-Item -ItemType Directory -Force -Path $launchDirectory|Out-Null
    Add-Content -LiteralPath (Join-Path $launchDirectory 'launch.log') -Value (([DateTime]::UtcNow.ToString('o'))+' Bootstrap starting') -Encoding UTF8
    $f=$env:SPOOLMAN_INSTALLER_SELF
    $s=[IO.File]::ReadAllText($f)
    $m='::SPOOLMAN_PAYLOAD_BEGIN'
    $i=$s.LastIndexOf($m)
    if($i -lt 0){throw 'Installer payload missing'}
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $b=$s.Substring($i+$m.Length) -replace '[^A-Za-z0-9+/=]',''
    $d=[Convert]::FromBase64String($b)
    $r=Join-Path $env:LOCALAPPDATA 'SpoolmanNativeInstaller'
    $src=Join-Path $r 'source'
    New-Item -ItemType Directory -Force -Path $r|Out-Null
    if(Test-Path -LiteralPath $src){Remove-Item -LiteralPath $src -Recurse -Force}
    New-Item -ItemType Directory -Force -Path $src|Out-Null
    $z=Join-Path $r 'source.zip'
    [IO.File]::WriteAllBytes($z,$d)
    [IO.Compression.ZipFile]::ExtractToDirectory($z,$src)
    . (Join-Path $src 'src\diagnostics.ps1')
    Hide-SpoolmanLauncherConsole
    [void](Write-SpoolmanLaunchFailure 'Payload extracted; opening controller')
    & (Join-Path $src 'src\wizard.ps1')
    [void](Write-SpoolmanLaunchFailure 'Controller returned')
} catch {
    $failure=$_
    $logPath=Join-Path $env:LOCALAPPDATA 'SpoolmanNativeInstaller\launch.log'
    try {
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $logPath)|Out-Null
        Add-Content -LiteralPath $logPath -Value (([DateTime]::UtcNow.ToString('o'))+' '+($failure|Out-String)) -Encoding UTF8
    }catch{}
    Add-Type -AssemblyName System.Windows.Forms
    [Windows.Forms.MessageBox]::Show(('Spoolman could not start.'+[Environment]::NewLine+$failure.Exception.Message+[Environment]::NewLine+'Startup log: '+$logPath),'Spoolman Windows Companion - launch stopped','OK','Error')|Out-Null
    exit 1
}
