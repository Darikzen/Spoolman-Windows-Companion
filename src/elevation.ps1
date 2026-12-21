# Elevate only the installer/control UI, not the Spoolman service.
. (Join-Path $PSScriptRoot 'diagnostics.ps1')
function Get-SpoolmanLaunchIdentity {
    $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
    $principal=New-Object Security.Principal.WindowsPrincipal($identity)
    return [pscustomobject]@{Sid=$identity.User.Value;Administrator=$principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)}
}
function Invoke-SpoolmanAdminLaunch([string]$WizardPath) {
    $identity=Get-SpoolmanLaunchIdentity
    if($identity.Administrator){return $false}
    if($identity.Sid -notmatch '^S-1-[0-9-]+$'){throw 'Cannot determine original Windows account; elevation refused.'}
    $quoted=$WizardPath.Replace("'","''")
    $sid=[string]$identity.Sid
    # The child checks the OS identity BEFORE loading any per-user script/runtime.
    $body=@"
`$ErrorActionPreference='Stop'
try {
    `$actual=[Security.Principal.WindowsIdentity]::GetCurrent()
    if(`$actual.User.Value -cne '$sid'){throw 'Different Windows account selected in UAC. Use the same account that owns this Spoolman installation.'}
    `$principal=New-Object Security.Principal.WindowsPrincipal(`$actual)
    if(-not `$principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Administrator approval was not granted.'}
    . (Join-Path (Split-Path -Parent '$quoted') 'diagnostics.ps1')
    Hide-SpoolmanLauncherConsole
    [void](Write-SpoolmanLaunchFailure 'Same-account elevated controller starting')
    & '$quoted'
    [void](Write-SpoolmanLaunchFailure 'Elevated controller returned')
} catch {
    `$failure=`$_
    if(`$actual -and `$actual.User.Value -ceq '$sid'){
        try{
            `$directory=Join-Path `$env:LOCALAPPDATA 'SpoolmanNativeInstaller'
            New-Item -ItemType Directory -Force -Path `$directory|Out-Null
            Add-Content -LiteralPath (Join-Path `$directory 'launch.log') -Value (([DateTime]::UtcNow.ToString('o'))+' '+(`$failure|Out-String)) -Encoding UTF8
        }catch{}
    }
    Add-Type -AssemblyName System.Windows.Forms
    [Windows.Forms.MessageBox]::Show(`$failure.Exception.Message,'Spoolman Windows Companion - launch stopped','OK','Error')|Out-Null
    exit 1
}
"@
    $encoded=[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($body))
    $powershell=Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
    try{
        Start-Process -FilePath $powershell -Verb RunAs -WindowStyle Normal -ArgumentList ('-NoLogo -NoProfile -STA -ExecutionPolicy Bypass -EncodedCommand '+$encoded) -ErrorAction Stop|Out-Null
    }catch{
        $native=$_.Exception;while($native.InnerException){$native=$native.InnerException}
        if($native -is [ComponentModel.Win32Exception] -and $native.NativeErrorCode -eq 1223){throw 'Administrator request cancelled. Spoolman runtime, inventory and settings were not changed.'}
        try{[void](Write-SpoolmanLaunchFailure $native.Message)}catch{}
        throw "Could not request administrator approval: $($native.Message)"
    }
    return $true
}
