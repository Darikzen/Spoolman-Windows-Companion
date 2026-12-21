# Independent, read-only log viewer. Closing this process cannot terminate the GUI/controller.
function Show-SpoolmanDiagnosticConsole([string]$LogPath) {
    if(-not (Test-Path -LiteralPath $LogPath -PathType Leaf)){throw 'No setup log exists yet. Open logs or run an operation first.'}
    $quoted=([IO.Path]::GetFullPath($LogPath)).Replace("'","''")
    $body="Write-Host 'Spoolman live log (read-only). Close this window at any time; Spoolman and its control window keep running.'; Get-Content -LiteralPath '$quoted' -Tail 60 -Wait -ErrorAction Stop"
    $encoded=[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($body))
    $powershell=Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
    Start-Process -FilePath $powershell -WindowStyle Normal -ArgumentList ('-NoLogo -NoProfile -EncodedCommand '+$encoded) -ErrorAction Stop|Out-Null
    return 'Opened an independent live-log viewer. Closing it does not stop Spoolman or this window.'
}
function Write-SpoolmanLaunchFailure([string]$Message) {
    $directory=Join-Path $env:LOCALAPPDATA 'SpoolmanNativeInstaller'
    $path=Join-Path $directory 'launch.log'
    New-Item -ItemType Directory -Force -Path $directory|Out-Null
    Add-Content -LiteralPath $path -Value (([DateTime]::UtcNow.ToString('o'))+' '+$Message) -Encoding UTF8
    return $path
}
# Hide only this launcher's console explicitly, not the GUI process through STARTUPINFO.
function Hide-SpoolmanLauncherConsole {
    if($env:OS -ne 'Windows_NT'){return}
    if(-not ('SpoolmanLauncherConsole' -as [type])){
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class SpoolmanLauncherConsole {
    [DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr handle,int command);
}
'@
    }
    $handle=[SpoolmanLauncherConsole]::GetConsoleWindow()
    if($handle -ne [IntPtr]::Zero){[void][SpoolmanLauncherConsole]::ShowWindow($handle,0)}
}
