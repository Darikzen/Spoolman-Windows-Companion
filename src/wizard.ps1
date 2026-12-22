# Unofficial companion installer/control wizard for unmodified Spoolman 0.27.1.
# Windows PowerShell 5.1 + .NET Framework; no global policy, PATH, registry or Python changes.
$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
Add-Type -AssemblyName System.Windows.Forms
. (Join-Path $PSScriptRoot 'elevation.ps1')
try{if(Invoke-SpoolmanAdminLaunch -WizardPath $PSCommandPath){return}}catch{
    [Windows.Forms.MessageBox]::Show($_.Exception.Message,'Spoolman Windows Companion - launch stopped','OK','Warning')|Out-Null
    return
}
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.IO.Compression.FileSystem
. (Join-Path $PSScriptRoot 'theme.ps1')
. (Join-Path $PSScriptRoot 'identity.ps1')
. (Join-Path $PSScriptRoot 'operations.ps1')
. (Join-Path $PSScriptRoot 'legacy.ps1')
. (Join-Path $PSScriptRoot 'replacement.ps1')
. (Join-Path $PSScriptRoot 'replacement-ui.ps1')
. (Join-Path $PSScriptRoot 'ux.ps1')
. (Join-Path $PSScriptRoot 'releases.ps1')
. (Join-Path $PSScriptRoot 'update.ps1')
$script:ThemeFile=Join-Path $env:LOCALAPPDATA 'SpoolmanNativeInstaller\appearance.txt'
$script:Root=Join-Path $env:LOCALAPPDATA 'SpoolmanNative'
$script:App=Join-Path $script:Root 'app'
$script:Data=Join-Path $script:Root 'data'
$script:Backups=Join-Path $script:Root 'backups'
$script:Logs=Join-Path $script:Root 'logs'
$script:TaskName='SpoolmanNative'
$script:Marker=Join-Path $script:Root 'enabled.flag'
$script:Config=Join-Path $script:Root 'config.json'
$script:Version=$null
$script:Ps=Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
$script:Portable=Join-Path $PSScriptRoot 'portable.py'
$script:Service=Join-Path $PSScriptRoot 'service.py'

function Invoke-Checked([string]$Executable,[string[]]$Arguments) {
    $pulseState=[pscustomobject]@{At=-3.0}
    $text=Invoke-SpoolmanNative -Executable $Executable -Arguments $Arguments -OnLine {
        param($line,$stream)
        Write-SetupStage $stream $line
    } -OnPulse {
        param($NativeProcessId,$ElapsedSeconds)
        if($null -ne $ElapsedSeconds -and $ElapsedSeconds-$pulseState.At -ge 3){
            $pulseState.At=$ElapsedSeconds
            Write-SetupStage 'Native running' ("PID={0}; elapsed={1:N0}s; {2}" -f $NativeProcessId,$ElapsedSeconds,$Executable)
        }
        Invoke-SetupPulse -AllowCancel $false
    }
    Invoke-SetupPulse -AllowCancel $true
    return $text
}
function Invoke-SetupPulse([bool]$AllowCancel=$true) {
    if('Windows.Forms.Application' -as [type]){[Windows.Forms.Application]::DoEvents()}
    $cancel=Get-Variable -Name OperationCancelRequested -Scope Script -ErrorAction SilentlyContinue
    if($AllowCancel -and $cancel -and $cancel.Value){throw [OperationCanceledException]::new('Cancellation requested. The current phase has stopped; installed data and recoverable state are retained.')}
}
function Write-SetupStage([string]$Name,[string]$Detail) {
    New-Item -ItemType Directory -Force -Path $script:Logs | Out-Null
    if($Name -notin @('stdout','stderr','Native running')){$script:CurrentStage=$Name}
    $line='[{0}] {1}: {2}' -f (Get-Date -Format 'HH:mm:ss'),$Name,$Detail
    Add-Content -LiteralPath (Join-Path $script:Logs 'setup.log') -Value $line -Encoding UTF8
    Write-Host $line
    if($Name -notin @('stdout','stderr','Native running')){
        $banner=Get-Variable -Name CompletionBanner -Scope Script -ErrorAction SilentlyContinue
        if($banner -and $banner.Value){$banner.Value.Text=$Name+': '+$Detail}
    }
    $view=Get-Variable -Name StatusBox -Scope Script -ErrorAction SilentlyContinue
    if($view -and $view.Value){if($view.Value.TextLength -gt 150000){$view.Value.Text=$view.Value.Text.Substring($view.Value.TextLength-100000)}; $view.Value.AppendText($line+"`r`n"); $view.Value.SelectionStart=$view.Value.TextLength; $view.Value.ScrollToCaret()}
    $replacementView=Get-Variable -Name ReplacementReport -Scope Script -ErrorAction SilentlyContinue
    if($replacementView -and $replacementView.Value){$replacementView.Value.AppendText($line+"`r`n"); $replacementView.Value.SelectionStart=$replacementView.Value.TextLength; $replacementView.Value.ScrollToCaret()}
    Invoke-SetupPulse -AllowCancel $false
}
function Set-WizardBusy([bool]$Busy) {
    $script:OperationBusy=$Busy
    $versionChoice=Get-Variable -Name ReleaseVersionBox -Scope Script -ErrorAction SilentlyContinue
    if($versionChoice -and $versionChoice.Value){$versionChoice.Value.Enabled=(-not $Busy)}
    $buttons=Get-Variable -Name ActionButtons -Scope Script -ErrorAction SilentlyContinue
    if($buttons -and $buttons.Value){
        if($Busy){$script:PreBusyButtonStates=@{};foreach($button in $buttons.Value){$script:PreBusyButtonStates[[string]$button.AccessibleName]=[bool]$button.Enabled;$button.Enabled=$false}}
        elseif((Get-Variable -Name PreBusyButtonStates -Scope Script -ErrorAction SilentlyContinue) -and $script:PreBusyButtonStates){foreach($button in $buttons.Value){$key=[string]$button.AccessibleName;if($script:PreBusyButtonStates.ContainsKey($key)){$button.Enabled=[bool]$script:PreBusyButtonStates[$key]}};$script:PreBusyButtonStates=$null}
    }
    $cancel=Get-Variable -Name CancelButton -Scope Script -ErrorAction SilentlyContinue
    if($cancel){$cancel.Value.Enabled=$Busy}
    $export=Get-Variable -Name ExportButton -Scope Script -ErrorAction SilentlyContinue
    $source=Get-Variable -Name backupSource -Scope Script -ErrorAction SilentlyContinue
    if($export -and $source){$export.Value.Enabled=(-not $Busy -and $source.Value.SelectedIndex -ge 0)}
}
function Get-BrowserOrigin([string]$Url) {
    $uri=$null
    if(-not [Uri]::TryCreate($Url,[UriKind]::Absolute,[ref]$uri) -or $uri.Scheme -notin @('http','https') -or $uri.UserInfo -or $uri.Host.Contains('*')){throw 'Use a complete http(s) printer/Fluidd URL without credentials.'}
    return $uri.GetLeftPart([UriPartial]::Authority)
}
function Test-PrivateIPv4([string]$Address) {
    $ip=$null
    if(-not [Net.IPAddress]::TryParse($Address,[ref]$ip) -or $ip.AddressFamily -ne [Net.Sockets.AddressFamily]::InterNetwork){return $false}
    $b=$ip.GetAddressBytes()
    return ($b[0] -eq 10 -or ($b[0] -eq 172 -and $b[1] -ge 16 -and $b[1] -le 31) -or ($b[0] -eq 192 -and $b[1] -eq 168))
}
function Get-LocalIPv4Choices {
    $preferred=-1
    try{$route=Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction Stop | Sort-Object RouteMetric | Select-Object -First 1; if($route){$preferred=$route.InterfaceIndex}}catch{}
    try{Get-NetIPAddress -AddressFamily IPv4 -ErrorAction Stop | Where-Object {Test-PrivateIPv4 $_.IPAddress} | Sort-Object @{Expression={if($_.InterfaceIndex -eq $preferred){0}else{1}}},IPAddress | Select-Object -ExpandProperty IPAddress -Unique}catch{}
}
function Receive-SetupDownload([string]$Url,[string]$Path) {
    Invoke-SetupPulse -AllowCancel $true
    Write-SetupStage 'Download' $Url
    $client=New-Object Net.WebClient
    try {
        $task=$client.DownloadFileTaskAsync([Uri]$Url,$Path); $last=Get-Date
        while(-not $task.IsCompleted) {
            Invoke-SetupPulse -AllowCancel $false
            $cancel=Get-Variable -Name OperationCancelRequested -Scope Script -ErrorAction SilentlyContinue
            if($cancel -and $cancel.Value){$client.CancelAsync()}
            if((Get-Date)-$last -gt [TimeSpan]::FromSeconds(3)) {
                $bytes=if(Test-Path -LiteralPath $Path){(Get-Item -LiteralPath $Path).Length}else{0}
                Write-SetupStage 'Downloading' "$bytes bytes received; network operation still active."
                $last=Get-Date
            }
            Start-Sleep -Milliseconds 100
        }
        [void]$task.GetAwaiter().GetResult()
        Invoke-SetupPulse -AllowCancel $true
    } finally {$client.Dispose()}
}
function Get-SetupDiagnostics {
    $rows=New-Object 'Collections.Generic.List[string]'
    $rows.Add('Spoolman companion diagnostics (paths/account identifiers only; no environment dump)')
    $rows.Add('Current stage: '+$script:CurrentStage)
    try {
        $c=Get-Config
        if($c){
            $rows.Add(('Saved version={0}; port={1}; bind={2}; data={3}' -f $c.version,$c.port,($c.bind_addresses -join ','),$c.data))
            try{$rows.Add('Configured base interpreter='+$c.base_python+'; canonical='+(Get-SpoolmanCanonicalPath $c.base_python))}catch{$rows.Add('Interpreter identity unavailable: '+$_.Exception.Message)}
            try{$rows.Add('Exact owned startup action='+[string](Test-OwnedTask $c))}catch{$rows.Add('Task validation: '+$_.Exception.Message)}
            $task=Get-ScheduledTask -TaskName $script:TaskName -ErrorAction SilentlyContinue
            if($task){$rows.Add('Task state='+$task.State)}
            foreach($line in @(Get-ListenerReport ([int]$c.port) @($c.bind_addresses))){$rows.Add($line)}
            foreach($process in @(Get-OwnedProcesses)){$rows.Add(('Owned PID={0}; exe={1}' -f $process.ProcessId,$process.ExecutablePath))}
        } else {$rows.Add('No validated config; fresh or interrupted pre-registration setup.')}
    } catch {$rows.Add('Config/identity diagnostic: '+$_.Exception.Message)}
    foreach($name in @('setup.log','service.log')){
        $path=Join-Path $script:Logs $name
        $rows.Add('--- '+$name+' ---')
        if(Test-Path -LiteralPath $path){foreach($line in @(Get-Content -LiteralPath $path -Tail 35)){$rows.Add([string]$line)}}
    }
    return ($rows -join "`r`n")
}
function Get-ListenerReport([int]$Port,[string[]]$Addresses) {
    foreach($row in @(Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue | Where-Object {$_.LocalAddress -in $Addresses})) {
        $process=Get-CimInstance Win32_Process -Filter ('ProcessId = {0}' -f $row.OwningProcess) -ErrorAction SilentlyContinue
        $exe='not visible'; $canonical='unavailable'; $commandMatch=$false
        if($process){
            $exe=$process.ExecutablePath
            try{$canonical=Get-SpoolmanCanonicalPath $exe}catch{}
            if($process.CommandLine){$commandMatch=Test-SpoolmanServiceCommand $process.CommandLine (Join-Path $script:App 'installer\service.py') $script:Config}
        }
        'PID {0}; address {1}:{2}; exe={3}; canonical={4}; exact service/config command={5}' -f $row.OwningProcess,$row.LocalAddress,$Port,$exe,$canonical,$commandMatch
    }
}
function Test-PortAvailable([int]$Port,[string[]]$Addresses=@('127.0.0.1')) {
    $rows=@(Get-ListenerReport $Port $Addresses)
    if($rows.Count){throw "Configured listener conflict on $($Addresses -join ','):$Port. Observed: $($rows -join ' | ')"}
}
function Resolve-AccountSid([string]$Account) {
    if($Account -match '^S-\d-'){try{return ([Security.Principal.SecurityIdentifier]$Account).Value}catch{return $null}}
    try { return ([Security.Principal.NTAccount]$Account).Translate([Security.Principal.SecurityIdentifier]).Value }
    catch { return $null }
}
function Test-OwnedTask($Config) {
    $task=Get-ScheduledTask -TaskName $script:TaskName -ErrorAction SilentlyContinue
    if(-not $task){return $false}
    $expectedExe=Join-Path $script:Root '.venv\Scripts\pythonw.exe'
    $expectedArgs='"'+(Join-Path $script:App 'installer\service.py')+'" --supervise "'+$script:Config+'"'
    if(@($task.Actions).Count -ne 1){throw 'Task must have exactly the expected action; refusing changes.'}
    $action=@($task.Actions)[0]; $sid=Resolve-AccountSid ([string]$task.Principal.UserId)
    if(-not $sid -or $sid -ne $Config.owner_sid){throw "Task '$script:TaskName' principal '$($task.Principal.UserId)' does not resolve to config owner SID; refusing changes."}
    if([IO.Path]::GetFullPath([string]$action.Execute) -ine [IO.Path]::GetFullPath($expectedExe) -or [string]$action.Arguments -cne $expectedArgs) { throw "Task '$script:TaskName' action mismatch. Expected $expectedExe $expectedArgs; observed $($action.Execute) $($action.Arguments)." }
    return $true
}
function Get-CurrentUserSid { return [Security.Principal.WindowsIdentity]::GetCurrent().User.Value }
function Get-Config {
    if(-not (Test-Path -LiteralPath $script:Config -PathType Leaf)){return $null}
    if((Get-Item -LiteralPath $script:Config).Length -gt 65536){throw 'Private config is too large; refused.'}
    try{$cfg=Get-Content -LiteralPath $script:Config -Raw -Encoding UTF8 | ConvertFrom-Json}catch{throw 'Private config JSON is invalid; preserved for diagnosis.'}
    foreach($name in @('format','owner_sid','version','app','data','marker','logs','backups','base_python','bind_addresses','port')){
        if(-not $cfg.PSObject.Properties[$name]){throw "Private config is missing $name; preserved, not replaced."}
    }
    if($cfg.format -ne 'spoolman-native-config-v1' -or [string]$cfg.version -notmatch '^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$' -or $cfg.owner_sid -ne (Get-CurrentUserSid)){throw 'Config format, version or current account SID differs; refusing changes.'}
    foreach($entry in @(@('app',(Join-Path $script:App 'upstream')),@('data',$script:Data),@('marker',$script:Marker),@('logs',$script:Logs),@('backups',$script:Backups))){
        $value=[string]$cfg.($entry[0])
        if(-not [IO.Path]::IsPathRooted($value) -or [IO.Path]::GetFullPath($value) -ine [IO.Path]::GetFullPath($entry[1])){throw "Config path $($entry[0]) is outside this fixed private installation; refusing changes."}
    }
    $script:Version=[string]$cfg.version
    return $cfg
}
function Prepare-OwnedFreshAttempt {
    $receipt=Join-Path $script:Root 'setup-owner.json'
    $current=Get-CurrentUserSid
    $hasInputs=(Test-Path -LiteralPath $script:App) -or (Test-Path -LiteralPath (Join-Path $script:Root '.venv')) -or (Test-Path -LiteralPath (Join-Path $script:Root 'staging'))
    if(Test-Path -LiteralPath $receipt){
        $saved=Get-Content -LiteralPath $receipt -Raw | ConvertFrom-Json
        if($saved.owner_sid -ne $current){throw 'Interrupted setup owner differs; preserving all files.'}
        if($saved.version -ne $script:Version -and (Test-Path -LiteralPath (Join-Path $script:Data 'spoolman.db'))){throw 'A database exists from another setup version. Preserved; changing application versions requires a matching backup/compatibility path.'}
    } elseif($hasInputs){throw 'Unrecognised pre-config files have no setup-owner receipt. Preserved; use Diagnose rather than overwriting unknown files.'}
    New-Item -ItemType Directory -Force -Path $script:Root | Out-Null
    if(-not (Test-Path -LiteralPath $receipt)){
        [IO.File]::WriteAllText($receipt,(@{owner_sid=$current;version=$script:Version}|ConvertTo-Json),(New-Object Text.UTF8Encoding($false)))
    }
    if($hasInputs){
        $prefix=$script:Root.TrimEnd([IO.Path]::DirectorySeparatorChar)+[IO.Path]::DirectorySeparatorChar
        $active=@(Get-CimInstance Win32_Process -ErrorAction Stop | Where-Object {$_.ExecutablePath -and $_.ExecutablePath.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)})
        if($active.Count){throw 'A process under the incomplete private installation is still active; no files were moved. Wait for it to finish and retry.'}
        $archive=Join-Path $script:Root ('recovery\'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'-'+[guid]::NewGuid().ToString('N'))
        foreach($pair in @(@($script:App,'app'),@((Join-Path $script:Root '.venv'),'venv'),@((Join-Path $script:Root 'staging'),'staging'),@((Join-Path $script:Root 'tools\uv'),'uv'))){
            if(Test-Path -LiteralPath $pair[0]){New-Item -ItemType Directory -Force -Path $archive|Out-Null; Move-Item -LiteralPath $pair[0] -Destination (Join-Path $archive $pair[1])}
        }
        Write-SetupStage 'Resume' "Archived only incomplete app/venv/staging inputs at $archive; inventory and private Python retained."
    }
    Write-ReplacementJson $receipt ([pscustomobject]@{owner_sid=$current;version=$script:Version})
}
function Get-OwnedProcesses {
    $c=Get-Config
    if(-not $c){return}
    $known=@((Join-Path $script:Root '.venv\Scripts\pythonw.exe'),(Join-Path $script:Root '.venv\Scripts\python.exe'),$c.base_python,(Join-Path (Split-Path -Parent $c.base_python) 'pythonw.exe'))
    $canonical=@(foreach($path in $known){try{Get-SpoolmanCanonicalPath $path}catch{}})
    $service=Join-Path $script:App 'installer\service.py'
    foreach($process in @(Get-CimInstance Win32_Process -ErrorAction Stop)) {
        if(-not $process.ExecutablePath -or -not $process.CommandLine){continue}
        if(-not (Test-SpoolmanServiceCommand $process.CommandLine $service $script:Config)){continue}
        try { $actual=Get-SpoolmanCanonicalPath $process.ExecutablePath } catch { continue }
        if($actual -in $canonical){$process}
    }
}
function Test-Api {
    $c=Get-Config
    if (-not $c) { return $null }
    try { return Invoke-RestMethod -Uri ("http://127.0.0.1:{0}/api/v1/info" -f $c.port) -TimeoutSec 2 }
    catch { return $null }
}
function Stop-OwnedRuntime {
    $c=Get-Config; if(-not $c){return}
    $taskOwned=Test-OwnedTask $c
    if(Test-Path -LiteralPath $script:Marker){Remove-Item -LiteralPath $script:Marker -Force}
    Write-SetupStage 'Stopping' 'Waiting for this installation worker/supervisor to exit; other listeners are never stopped.'
    $deadline=(Get-Date).AddSeconds(30)
    while(@(Get-OwnedProcesses).Count) {
        if((Get-Date) -ge $deadline){throw 'Owned worker did not stop in 30 seconds. No process was killed and no replacement was started.'}
        Invoke-SetupPulse -AllowCancel $false
        Start-Sleep -Milliseconds 200
    }
    if($taskOwned) {
        $task=Get-ScheduledTask -TaskName $script:TaskName -ErrorAction SilentlyContinue
        if($task -and $task.State -eq 'Running'){Stop-ScheduledTask -TaskName $script:TaskName}
    }
    Write-SetupStage 'Stopped' 'Owned processes exited. Inventory and startup registration retained.'
}
function Register-OwnedTask($Config) {
    if(Test-OwnedTask $Config){return}
    # Get-Config has already checked current SID and private installation paths.
    if(Get-ScheduledTask -TaskName $script:TaskName -ErrorAction SilentlyContinue){throw 'A foreign task exists; registration refused.'}
    $exe=Join-Path $script:Root '.venv\Scripts\pythonw.exe'
    $args='"'+(Join-Path $script:App 'installer\service.py')+'" --supervise "'+$script:Config+'"'
    $action=New-ScheduledTaskAction -Execute $exe -Argument $args -WorkingDirectory $Config.app
    $trigger=New-ScheduledTaskTrigger -AtLogOn -User $Config.owner_sid
    $principal=New-ScheduledTaskPrincipal -UserId $Config.owner_sid -LogonType Interactive -RunLevel Limited
    $settings=New-ScheduledTaskSettingsSet -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1) -ExecutionTimeLimit ([TimeSpan]::Zero) -StartWhenAvailable -Hidden -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -MultipleInstances IgnoreNew
    Register-ScheduledTask -TaskName $script:TaskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Description 'Unofficial per-user Spoolman; starts at sign-in.' | Out-Null
    if(-not (Test-OwnedTask $Config)){throw 'Task registration readback failed.'}
    Write-SetupStage 'Startup' 'Registered and read back this account startup action.'
}
function Assert-ReadyOwnership($Config,$Api) {
    if($Api.version -ne $Config.version -or $Api.data_dir -ine $Config.data){throw "API identity mismatch: expected version $($Config.version) and data $($Config.data); observed $($Api.version), $($Api.data_dir)."}
    $ownedIds=@(Get-OwnedProcesses | ForEach-Object ProcessId)
    $listeners=@(Get-NetTCPConnection -LocalPort ([int]$Config.port) -State Listen -ErrorAction SilentlyContinue | Where-Object {$_.LocalAddress -in @($Config.bind_addresses)})
    if(-not $listeners.Count){throw 'API answered but no configured-address listener is visible.'}
    foreach($row in $listeners) {
        if($row.OwningProcess -notin $ownedIds) {
            $report=@(Get-ListenerReport ([int]$Config.port) @($Config.bind_addresses)) -join ' | '
            throw "Listener ownership rejected: $report. Expected canonical interpreters from $($Config.base_python) / private venv, exact service.py + config command; recognized PIDs=[$($ownedIds -join ',')]. Use Diagnose; no foreign process will be stopped."
        }
    }
    foreach($address in @($Config.bind_addresses)) {
        if(-not @($listeners | Where-Object {$_.LocalAddress -eq $address}).Count){throw "Configured address $address has no owned listener."}
    }
}
function Start-OwnedRuntime {
    $c=Get-Config; if(-not $c){throw 'Install Spoolman first.'}
    if(-not (Test-OwnedTask $c)){Register-OwnedTask $c}
    $api=Test-Api
    if($api){Assert-ReadyOwnership $c $api; Write-SetupStage 'Ready' "Already running and ownership verified on port $($c.port)."; return $api}
    $started=$false
    if(@(Get-OwnedProcesses).Count -eq 0) {
        Test-PortAvailable ([int]$c.port) @($c.bind_addresses)
        Set-Content -LiteralPath $script:Marker -Value 'enabled' -Encoding ASCII
        Write-SetupStage 'Starting' "Starting existing owned task on $($c.bind_addresses -join ','):$($c.port)."
        $started=$true
        try{Start-ScheduledTask -TaskName $script:TaskName}catch{Remove-Item -LiteralPath $script:Marker -Force -ErrorAction SilentlyContinue; throw}
    } else {Write-SetupStage 'Waiting' 'An owned startup is already in progress; not creating another worker.'}
    try {
        $deadline=(Get-Date).AddSeconds(90); $lastReport=(Get-Date).AddSeconds(-5)
        do {
            Invoke-SetupPulse -AllowCancel $true
            $api=Test-Api
            if($api){Assert-ReadyOwnership $c $api; Write-SetupStage 'Ready' "API, inventory path and listener ownership verified on port $($c.port)."; return $api}
            $task=Get-ScheduledTask -TaskName $script:TaskName -ErrorAction SilentlyContinue
            if((Get-Date) - $lastReport -gt [TimeSpan]::FromSeconds(3)) {
                Write-SetupStage 'Waiting for API' "Port $($c.port); task=$($task.State). Worker detail is in service.log."
                $lastReport=Get-Date
            }
            if($task -and $task.State -ne 'Running' -and (Get-Date) -gt $deadline.AddSeconds(-80)){throw 'Task ended before API readiness; inspect service.log in Diagnose.'}
            Start-Sleep -Milliseconds 200
        } while((Get-Date) -lt $deadline)
        throw 'API readiness timed out after 90 seconds; inspect service.log in Diagnose.'
    } catch {
        $failure=$_
        if($started) {
            Remove-Item -LiteralPath $script:Marker -Force -ErrorAction SilentlyContinue
            try{Stop-OwnedRuntime}catch{Write-SetupStage 'Cleanup pending' $_.Exception.Message}
        }
        throw $failure
    }
}
function Get-V4([string]$Value,[string]$Label) {
    $ip=$null
    if (-not [Net.IPAddress]::TryParse($Value,[ref]$ip) -or $ip.AddressFamily -ne [Net.Sockets.AddressFamily]::InterNetwork) { throw "$Label must be a valid IPv4 address." }
    return $ip.ToString()
}
function Install-Spoolman([int]$Port,[bool]$Lan,[string]$LocalIp,[string]$PrinterIp,[string]$Origin) {
    if ($Port -lt 1024 -or $Port -gt 65535) { throw 'Port must be 1024–65535.' }
    $existing=Get-Config
    $existingTask=Get-ScheduledTask -TaskName $script:TaskName -ErrorAction SilentlyContinue
    if($existing) {
        if([int]$existing.port -ne $Port) { throw "Existing owned config uses port $($existing.port); refusing to replace it with $Port. Change Advanced settings only after explicit repair review." }
        if(-not (Test-OwnedTask $existing)) { Register-OwnedTask $existing }
        $ready=Test-Api
        if($ready){Assert-ReadyOwnership $existing $ready; Write-SetupStage 'Ready' 'Existing installation is already healthy and ownership verified; no restart or helper overwrite.'; return "Already running on port $($existing.port); no changes made."}
        Write-SetupStage 'Recovery' 'Validated existing config and exact per-user scheduled-task action; preserving inventory and port.'
        Stop-OwnedRuntime
        $installerDir=Join-Path $script:App 'installer'
        if(-not (Test-Path -LiteralPath (Join-Path $script:App 'upstream\spoolman\main.py'))) { throw 'Installed upstream app input is missing; existing data/task preserved for diagnosis.' }
        New-Item -ItemType Directory -Force -Path $installerDir | Out-Null
        Copy-Item -LiteralPath $script:Portable -Destination (Join-Path $installerDir 'portable.py') -Force
        Copy-Item -LiteralPath $script:Service -Destination (Join-Path $installerDir 'service.py') -Force
        Write-SetupStage 'Recovery' 'Updated companion helper files only; app, config, task, port and data preserved.'
        if(-not (Test-Api)) { [void](Start-OwnedRuntime) }
        return "Resumed/checked existing Spoolman on port $($existing.port); data and task preserved."
    }
    if($existingTask) { throw "Task '$script:TaskName' exists without a validated owned config. Refusing to overwrite or delete it; inspect and retry after repair." }
    Test-PortAvailable $Port @('127.0.0.1')
    if (Test-Api) { throw 'A Spoolman API is already responding on localhost. No changes were made.' }
    $release=Get-SpoolmanTargetRelease
    $script:Version=$release.Version
    Prepare-OwnedFreshAttempt
    if (Test-Path -LiteralPath (Join-Path $script:Root 'config.json')) { throw 'A prior config exists but was not loadable as an owned install. Preserved; refusing overwrite.' }
    $bind=@('127.0.0.1'); $cors=$null; $firewall=$false
    if ($Lan) {
        $LocalIp=Get-V4 $LocalIp 'Local LAN address'
        $localSet=@(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction Stop | ForEach-Object IPAddress)
        if ($LocalIp -notin $localSet -or $LocalIp -eq '127.0.0.1') { throw 'The selected LAN address is not assigned to this PC.' }
        if(-not (Test-PrivateIPv4 $LocalIp)){throw 'LAN binding must be a private RFC1918 IPv4 on this PC.'}
        if([string]::IsNullOrWhiteSpace($Origin)){$cors=$null}else{$cors=Get-BrowserOrigin $Origin}
        if($cors -and $cors -ne $Origin.TrimEnd('/')){throw 'Advanced CORS override must be a single exact origin with no path/query/fragment.'}
        $bind+=@($LocalIp)
        $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
        $principal=New-Object Security.Principal.WindowsPrincipal($identity)
        if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw 'Narrow LAN firewall setup requires this same Windows account to launch the wizard elevated. No automatic account/elevation switch is attempted. Localhost setup does not require elevation.' }
        $firewall=$true
    }
    $stage=Join-Path $script:Root 'staging'
    New-Item -ItemType Directory -Force -Path $stage,$script:Data,$script:Backups,$script:Logs | Out-Null
    $uvZip=Join-Path $stage 'uv.zip'; $appZip=Join-Path $stage 'spoolman.zip'
    $oldTls=[Net.ServicePointManager]::SecurityProtocol
    try {
        [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12
        Receive-SetupDownload 'https://github.com/astral-sh/uv/releases/download/0.12.5/uv-x86_64-pc-windows-msvc.zip' $uvZip
        $uvHash=(Get-FileHash -LiteralPath $uvZip -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($uvHash -ne '4c4d49d8738847d9b71ba319e49a5688c93eac0fe6204b1df24e98528dddf39a') { throw "uv download SHA-256 mismatch: $uvHash" }
        Receive-SetupDownload $release.Url $appZip
        $appHash=(Get-FileHash -LiteralPath $appZip -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($appHash -cne $release.Sha256) { throw "Spoolman download SHA-256 mismatch: $appHash" }
    } finally { [Net.ServicePointManager]::SecurityProtocol=$oldTls }
    $tools=Join-Path $script:Root 'tools'; $uvDir=Join-Path $tools 'uv'; $pythonHome=Join-Path $tools 'python'; $venv=Join-Path $script:Root '.venv'
    New-Item -ItemType Directory -Force -Path $uvDir,$pythonHome | Out-Null
    Write-SetupStage 'Verified inputs' 'Release asset digest and pinned bootstrap-tool checksum verified; extracting uv.'
    [IO.Compression.ZipFile]::ExtractToDirectory($uvZip,$uvDir)
    $uv=Get-ChildItem -LiteralPath $uvDir -Filter 'uv.exe' -Recurse | Select-Object -First 1 -ExpandProperty FullName
    if (-not $uv) { throw 'Pinned uv archive had no uv.exe.' }
    $upstream=Expand-SpoolmanRelease $appZip (Join-Path $stage 'upstream')
    $pythonRequest=Get-SpoolmanPythonRequest $upstream
    $oldPy=$env:UV_PYTHON_INSTALL_DIR; $oldCache=$env:UV_CACHE_DIR
    try {
        $env:UV_PYTHON_INSTALL_DIR=$pythonHome; $env:UV_CACHE_DIR=Join-Path $script:Root 'cache'
        Write-SetupStage 'Private Python' ("Installing private Python matching upstream requirement "+$pythonRequest)
        Invoke-Checked $uv @('--no-config','python','install',$pythonRequest,'--install-dir',$pythonHome,'--no-bin','--no-registry') | Out-Null
        $basePython=(Invoke-Checked $uv @('--no-config','python','find','--managed-python',$pythonRequest)).Trim()
        if (-not (Test-Path -LiteralPath $basePython -PathType Leaf) -or -not ([IO.Path]::GetFullPath($basePython).StartsWith([IO.Path]::GetFullPath($pythonHome).TrimEnd('\')+'\',[StringComparison]::OrdinalIgnoreCase))) { throw 'uv did not return an interpreter inside the private Python runtime.' }
        $pythonVersion=(Invoke-Checked $basePython @('-c','import platform;print(platform.python_version())')).Trim()
        $appDir=Join-Path $script:App 'upstream'; New-Item -ItemType Directory -Force -Path $script:App | Out-Null
        Move-Item -LiteralPath $upstream -Destination $appDir
        $installerDir=Join-Path $script:App 'installer'; New-Item -ItemType Directory -Force -Path $installerDir | Out-Null
        Copy-Item -LiteralPath $script:Portable -Destination (Join-Path $installerDir 'portable.py')
        Copy-Item -LiteralPath $script:Service -Destination (Join-Path $installerDir 'service.py')
        Invoke-Checked $uv @('--no-config','venv','--python',$basePython,$venv) | Out-Null
        Write-SetupStage 'Dependencies' 'Installing selected upstream wheels; live native output follows.'
        Invoke-Checked $uv @('--no-config','pip','install','--python',(Join-Path $venv 'Scripts\python.exe'),'--only-binary=:all:','--requirement',(Join-Path $appDir 'requirements.txt')) | Out-Null
        $appLicense=Join-Path $script:App 'UPSTREAM-LICENSE.txt'
        Copy-Item -LiteralPath (Join-Path $appDir 'LICENSE') -Destination $appLicense
        $licenseText=Get-Content -LiteralPath $appLicense -Raw
        if ($licenseText -notmatch 'MIT License' -or $licenseText -notmatch 'Daniel Hultgren') { throw 'Upstream MIT license attribution did not match the reviewed release.' }
    } finally {
        if ($null -eq $oldPy) { Remove-Item Env:UV_PYTHON_INSTALL_DIR -ErrorAction SilentlyContinue } else { $env:UV_PYTHON_INSTALL_DIR=$oldPy }
        if ($null -eq $oldCache) { Remove-Item Env:UV_CACHE_DIR -ErrorAction SilentlyContinue } else { $env:UV_CACHE_DIR=$oldCache }
    }
    $sid=Get-CurrentUserSid
    $cfg=[ordered]@{format='spoolman-native-config-v1';version=$release.Version;release_tag=$release.Tag;release_sha256=$release.Sha256;port=$Port;bind_addresses=$bind;cors_origin=$cors;app=(Join-Path $script:App 'upstream');data=$script:Data;logs=$script:Logs;backups=$script:Backups;marker=$script:Marker;log=(Join-Path $script:Logs 'service.log');owner_sid=$sid;python_version=$pythonVersion;uv_version='0.12.5';base_python=$basePython;firewall_rule=($(if($Lan){'SpoolmanNative-LAN-'+$Port}else{$null}))}
    $tmpConfig=Join-Path $stage 'config.json'; $configText=$cfg | ConvertTo-Json -Depth 5
    [IO.File]::WriteAllText($tmpConfig,$configText,(New-Object System.Text.UTF8Encoding($false)))
    Move-Item -LiteralPath $tmpConfig -Destination $script:Config
    if ($Lan) {
        New-NetFirewallRule -Name $cfg.firewall_rule -DisplayName 'Spoolman Native (explicit private LAN access)' -Direction Inbound -Action Allow -Protocol TCP -LocalPort $Port -LocalAddress $LocalIp -RemoteAddress LocalSubnet -Profile Private -Program (Get-SpoolmanCanonicalPath $basePython) | Out-Null
        $rule=Get-NetFirewallRule -Name $cfg.firewall_rule -ErrorAction Stop
        $addresses=$rule | Get-NetFirewallAddressFilter
        $ports=$rule | Get-NetFirewallPortFilter
        $program=$rule | Get-NetFirewallApplicationFilter
        if(@($rule).Count -ne 1 -or [string]$rule.Enabled -ne 'True' -or @($addresses.RemoteAddress).Count -eq 0 -or [string]$ports.Protocol -notin @('TCP','6') -or [string]$rule.Profile -ne 'Private' -or [string]$rule.Direction -ne 'Inbound' -or [string]$rule.Action -ne 'Allow' -or @($addresses.RemoteAddress | Where-Object {$_ -notin @('LocalSubnet','LocalSubnet4','LocalSubnet6')}).Count -or $addresses.LocalAddress -notcontains $LocalIp -or [string]$ports.LocalPort -ne [string]$Port -or $program.Program -ine (Get-SpoolmanCanonicalPath $basePython)) { throw 'Private LAN rule readback differs from requested profile/address/port/program; startup refused.' }
        Write-SetupStage 'LAN rule verified' 'Explicit LocalSubnet access on the Private profile only; no wildcard bind or CORS.'
    }
    $action=New-ScheduledTaskAction -Execute (Join-Path $venv 'Scripts\pythonw.exe') -Argument ('"'+(Join-Path $script:App 'installer\service.py')+'" --supervise "'+$script:Config+'"') -WorkingDirectory (Join-Path $script:App 'upstream')
    $trigger=New-ScheduledTaskTrigger -AtLogOn -User $sid
    $principal=New-ScheduledTaskPrincipal -UserId $sid -LogonType Interactive -RunLevel Limited
    $settings=New-ScheduledTaskSettingsSet -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1) -ExecutionTimeLimit ([TimeSpan]::Zero) -StartWhenAvailable -Hidden -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -MultipleInstances IgnoreNew
    Register-ScheduledTask -TaskName $script:TaskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Description ('Unofficial Spoolman '+$release.Version+' per-user native service; starts at sign-in.') | Out-Null
    $api=Start-OwnedRuntime
    if ($api.version -ne $script:Version) { throw 'Post-install API version verification failed.' }
    Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue
    return "Installed Spoolman $($api.version) at http://127.0.0.1:$Port (sign-in startup, limited user). Data is separate at $script:Data."
}
function Export-Database([string]$DbPath,[string]$OutputPath) {
    $py=Join-Path $script:Root '.venv\Scripts\python.exe'
    if (-not (Test-Path -LiteralPath $py -PathType Leaf)) {
        $py=Join-Path $env:LOCALAPPDATA 'SpoolmanNativeTrial\.venv\Scripts\python.exe'
    }
    if (-not (Test-Path -LiteralPath $py -PathType Leaf)) { throw 'Export needs the private Python runtime or the earlier native trial runtime. Install this helper on an unused port first if neither is present.' }
    return Invoke-Checked $py @($script:Portable,'export',$DbPath,$OutputPath,$script:Version)
}
function Import-Backup([string]$Archive) {
    $c=Get-Config; if (-not $c) { throw 'Install Spoolman first.' }
    $py=Join-Path $script:Root '.venv\Scripts\python.exe'; $db=Join-Path $script:Data 'spoolman.db'
    [void](Invoke-Checked $py @((Join-Path $script:App 'installer\portable.py'),'inspect',$Archive,$script:Version))
    $api=Test-Api; if($api){Assert-ReadyOwnership $c $api}
    $wasRunning=[bool]$api -or (@(Get-OwnedProcesses).Count -gt 0)
    if($wasRunning){Stop-OwnedRuntime}
    $rollback=$null
    try {
        if (Test-Path -LiteralPath $db) {
            $rollback=Join-Path $script:Backups ('pre-restore-'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'.zip')
            [void](Export-Database $db $rollback)
            [void](Invoke-Checked $py @((Join-Path $script:App 'installer\portable.py'),'restore',$Archive,$db,$script:Version,'--overwrite'))
        } else {
            [void](Invoke-Checked $py @((Join-Path $script:App 'installer\portable.py'),'restore',$Archive,$db,$script:Version))
        }
        if ($wasRunning) { $api=Start-OwnedRuntime; if ($api.version -ne $script:Version) { throw 'Restored instance API version mismatch.' } }
        return "Restore validated and installed. Previous live DB rollback archive: $rollback"
    } catch {
        $failure=$_
        if ($rollback -and (Test-Path -LiteralPath $rollback)) {
            try { Stop-OwnedRuntime; [void](Invoke-Checked $py @((Join-Path $script:App 'installer\portable.py'),'restore',$rollback,$db,$script:Version,'--overwrite')); if($wasRunning){[void](Start-OwnedRuntime)} }
            catch { throw "Restore failed: $failure`r`nAUTOMATIC ROLLBACK ALSO FAILED: $_. Previous DB is preserved at $rollback" }
        }
        throw $failure
    }
}
function Remove-InstallerRuntime {
    $c=Get-Config
    if (-not $c) { return 'This installer has no owned configuration; no task or data was changed.' }
    $task=Get-ScheduledTask -TaskName $script:TaskName -ErrorAction SilentlyContinue
    if($task){[void](Test-OwnedTask $c)}
    if ($c -and $c.owner_sid -ne [Security.Principal.WindowsIdentity]::GetCurrent().User.Value) { throw 'Config owner SID differs from current account; refusing cross-account changes.' }
    if ($c) {
        Stop-OwnedRuntime
        if ($c.firewall_rule) {
            if($c.firewall_rule -notin @(('SpoolmanNative-LAN-'+$c.port),('SpoolmanNative-Printer-'+$c.port))){throw 'Unexpected firewall-rule name; it was not removed.'}
            $rule=Get-NetFirewallRule -Name $c.firewall_rule -ErrorAction SilentlyContinue
            if($rule){$filter=$rule | Get-NetFirewallApplicationFilter; if($filter.Program -ine (Get-SpoolmanCanonicalPath $c.base_python) -and $filter.Program -ine $c.base_python){throw 'Firewall program differs; rule was not removed.'}; Remove-NetFirewallRule -Name $c.firewall_rule; if(Get-NetFirewallRule -Name $c.firewall_rule -ErrorAction SilentlyContinue){throw 'Firewall removal readback failed.'}}
        }
    }
    Unregister-ScheduledTask -TaskName $script:TaskName -Confirm:$false -ErrorAction SilentlyContinue
    if(Get-ScheduledTask -TaskName $script:TaskName -ErrorAction SilentlyContinue){throw 'Startup-task removal readback failed; data retained.'}
    Remove-Item -LiteralPath $script:Marker -Force -ErrorAction SilentlyContinue
    # Preserve all state, portable backups, logs, config and runtime for recovery/reinstall. No data deletion.
    return "Startup task removed. Existing inventory and all local files remain at $script:Root."
}

function Get-StartupEnabled {
    $c=Get-Config; if(-not $c){return $false}
    if(-not (Test-OwnedTask $c)){return $false}
    $task=Get-ScheduledTask -TaskName $script:TaskName -ErrorAction Stop
    return ($task.State -ne 'Disabled' -and @($task.Triggers | Where-Object {$_.Enabled}).Count -gt 0)
}
function Set-StartupEnabled([bool]$Enabled) {
    $c=Get-Config; if(-not $c){throw 'Install Spoolman first.'}
    if(-not (Test-OwnedTask $c)){
        if(-not $Enabled){return 'Start at sign-in is already disabled.'}
        Register-OwnedTask $c
    }
    $task=Get-ScheduledTask -TaskName $script:TaskName -ErrorAction Stop
    $triggers=@($task.Triggers)
    if($triggers.Count -ne 1){throw 'Unexpected startup-trigger layout; no trigger was changed.'}
    $triggers[0].Enabled=$Enabled
    Set-ScheduledTask -TaskName $script:TaskName -Trigger $triggers | Out-Null
    if($Enabled -and $task.State -eq 'Disabled'){Enable-ScheduledTask -TaskName $script:TaskName | Out-Null}
    if((Get-StartupEnabled) -ne $Enabled){throw 'Startup setting readback failed.'}
    $state=if($Enabled){'enabled'}else{'disabled'}
    Write-SetupStage 'Startup setting' "Start at sign-in $state. Runtime, inventory and firewall were not changed."
    return "Start at sign-in is $state. Use Start/Stop separately to control Spoolman now."
}
function Update-StartupButton {
    $button=Get-Variable -Name StartupButton -Scope Script -ErrorAction SilentlyContinue
    if(-not $button -or -not $button.Value){return}
    try{$button.Value.Text=if(Get-StartupEnabled){'Disable startup'}else{'Enable startup'}}catch{$button.Value.Text='Startup unavailable'}
}
function Get-ExportSources {
    $seen=New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $c=Get-Config
    if($c){
        $db=Join-Path $c.data 'spoolman.db'
        if(Test-Path -LiteralPath $db -PathType Leaf){[void]$seen.Add([IO.Path]::GetFullPath($db)); [pscustomobject]@{Label="This installation (port $($c.port)) - $db";Database=$db}}
    }
    $legacy=Join-Path $env:LOCALAPPDATA 'SpoolmanNativeTrial\native-config.json'
    if(Test-Path -LiteralPath $legacy -PathType Leaf){
        if((Get-Item -LiteralPath $legacy).Length -gt 65536){throw 'Earlier installation config is too large; choose its database manually.'}
        $old=Get-Content -LiteralPath $legacy -Raw -Encoding UTF8 | ConvertFrom-Json
        $db=Join-Path $old.data 'spoolman.db'
        if((Test-Path -LiteralPath $db -PathType Leaf) -and $seen.Add([IO.Path]::GetFullPath($db))){[pscustomobject]@{Label="Earlier installation (port $($old.port)) - $db";Database=$db}}
    }
}
function Update-ExportSources {
    $script:ExportSources=@(Get-ExportSources)
    $backupSource.Items.Clear()
    foreach($source in $script:ExportSources){[void]$backupSource.Items.Add($source.Label)}
    [void]$backupSource.Items.Add('Choose another database...')
    if($script:ExportSources.Count -eq 1){$backupSource.SelectedIndex=0}else{$backupSource.SelectedIndex=-1}
}
function Export-SelectedInventory {
    if($backupSource.SelectedIndex -lt 0){throw 'Choose an inventory source in the Backup source list first. Both installations have separate inventories.'}
    $db=$null
    if($backupSource.SelectedIndex -lt $script:ExportSources.Count){$db=$script:ExportSources[$backupSource.SelectedIndex].Database}
    else {
        $dialog=New-Object Windows.Forms.OpenFileDialog
        try{$dialog.Title='Choose a different inventory database'; $dialog.Filter='Spoolman database|spoolman.db|SQLite database|*.db'; if($dialog.ShowDialog() -ne 'OK'){return 'Backup cancelled.'}; $db=$dialog.FileName}finally{$dialog.Dispose()}
    }
    $save=New-Object Windows.Forms.SaveFileDialog
    try {
        $save.Title='Save inventory backup'; $save.Filter='Inventory backup ZIP|*.zip'; $save.DefaultExt='zip'; $save.AddExtension=$true; $save.OverwritePrompt=$true
        $save.FileName='spoolman-backup-'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'.zip'
        if($save.ShowDialog() -ne 'OK'){return 'Backup cancelled.'}
        $output=[IO.Path]::GetFullPath($save.FileName)
        if($output -ieq [IO.Path]::GetFullPath($db)){throw 'Backup destination must not be the source database.'}
        [void](Export-Database $db $output)
        if(-not (Test-Path -LiteralPath $output -PathType Leaf)){throw 'Backup helper returned but no ZIP was created.'}
        [Windows.Forms.MessageBox]::Show("Backup saved to:`r`n$output`r`n`r`nOriginal inventory unchanged.",'Backup complete','OK','Information')|Out-Null
        return "Backup saved: $output`r`nSource: $db`r`nOriginal inventory unchanged."
    } finally {$save.Dispose()}
}
function Show-SetupCompletion {
    $c=Get-Config; $api=Test-Api
    if(-not $c -or -not $api){throw 'Setup finished but Spoolman is not responding. Use Diagnose.'}
    Assert-ReadyOwnership $c $api
    $url='http://127.0.0.1:'+$c.port
    $text="Setup complete - Spoolman is running on port $($c.port)."
    $script:CompletionBanner.Text=$text
    Update-StartupButton
    Update-ExportSources
    $startup=if(Get-StartupEnabled){'Enabled'}else{'Disabled'}
    [Windows.Forms.MessageBox]::Show("Spoolman is running at:`r`n$url`r`n`r`nStart at sign-in: $startup`r`n`r`nYou can close the installer. Spoolman will keep running.",'Setup complete','OK','Information')|Out-Null
}

function Invoke-NativeReplacement {return Show-NativeReplacementWindow}

# Declarative layout is shared with the portable layout regression test.
function Get-SpoolmanUiLayout {
    @(
        [pscustomobject]@{Page='Home'; Actions=@('Install / repair','Start','Stop','Open web UI','Startup...','Check for updates','Update Spoolman','Recover interrupted update'); Purpose='Setup and local service control'},
        [pscustomobject]@{Page='Backups'; Actions=@('Export backup ZIP','Restore ZIP'); Purpose='Choose source, export destination, or restore over existing inventory'},
        [pscustomobject]@{Page='Recovery'; Actions=@('Replace existing...'); Purpose='Guided native replacement and recovery'},
        [pscustomobject]@{Page='Advanced & help'; Actions=@('Diagnose','Copy report','Open logs','Open live log'); Purpose='Optional diagnostics and startup controls'}
    )
}
function Get-SpoolmanUiGuidance {
    @{
        LanWarning='LAN access has no login: trusted devices on the private network can view and change inventory.'
        LocalEndpoint='This PC only: http://127.0.0.1:<port>. LAN access is optional and is not internet exposure.'
        Fluidd='Optional: Fluidd browser page URL used only to allow its Spoolman panel through browser origin checks.'
        Restore='Restore replaces the selected installation inventory. The current inventory is first preserved as a rollback ZIP.'
        Export='Export reads the selected inventory and writes a separate ZIP; it does not change the source database.'
    }
}

$script:OperationBusy=$false; $script:OperationCancelRequested=$false; $script:CurrentStage='Idle';$script:UpdateDiscovery=$null
$script:ActionButtons=New-Object Collections.ArrayList
$form=New-Object Windows.Forms.Form
$form.Text='Spoolman Windows Companion (0.5.2)'
$form.StartPosition='CenterScreen'; $form.Size=New-Object Drawing.Size(680,660); $form.MinimumSize=New-Object Drawing.Size(660,500); $form.AutoScroll=$true
$form.Font=New-Object Drawing.Font('Segoe UI',9)
$label=New-Object Windows.Forms.Label; $label.Location=New-Object Drawing.Point(18,12); $label.Size=New-Object Drawing.Size(400,45); $label.Text='Spoolman Windows Companion - unofficial'; $form.Controls.Add($label)
$trustNote=New-Object Windows.Forms.Label; $trustNote.Location=New-Object Drawing.Point(20,52); $trustNote.Size=New-Object Drawing.Size(625,18); $trustNote.Text='No Spoolman account/login is added. LAN mode allows trusted private-network devices to change inventory.'; $trustNote.AccessibleName='LAN security notice'; $form.Controls.Add($trustNote)
$themeLabel=New-Object Windows.Forms.Label; $themeLabel.Text='Appearance'; $themeLabel.Location=New-Object Drawing.Point(470,10); $themeLabel.Size=New-Object Drawing.Size(165,20); $form.Controls.Add($themeLabel)
$themeBox=New-Object Windows.Forms.ComboBox; $themeBox.Location=New-Object Drawing.Point(470,32); $themeBox.Size=New-Object Drawing.Size(165,24); $themeBox.DropDownStyle='DropDownList'; $themeBox.AccessibleName='Appearance mode'
$themeBox.Items.AddRange([object[]]@('System','Dark','Light')); $themeBox.SelectedItem=Read-SpoolmanThemePreference -Path $script:ThemeFile; $form.Controls.Add($themeBox)
$summary=New-Object Windows.Forms.Label; $summary.Location=New-Object Drawing.Point(20,68); $summary.Size=New-Object Drawing.Size(625,40); $form.Controls.Add($summary); $script:CompletionBanner=$summary
$urlLabel=New-Object Windows.Forms.Label; $urlLabel.Text='Optional Fluidd page URL (for Fluidd Spoolman panel browser access only)'; $urlLabel.Location=New-Object Drawing.Point(20,110); $urlLabel.Size=New-Object Drawing.Size(490,20); $urlLabel.AccessibleDescription=(Get-SpoolmanUiGuidance).Fluidd; $form.Controls.Add($urlLabel)
$urlBox=New-Object Windows.Forms.TextBox; $urlBox.Location=New-Object Drawing.Point(20,133); $urlBox.Size=New-Object Drawing.Size(470,24); $form.Controls.Add($urlBox)
$advancedToggle=New-Object Windows.Forms.Button; $advancedToggle.Text='Advanced...'; $advancedToggle.Location=New-Object Drawing.Point(505,130); $advancedToggle.Size=New-Object Drawing.Size(140,28); $form.Controls.Add($advancedToggle)
$lanBox=New-Object Windows.Forms.CheckBox; $lanBox.Text='Allow private-LAN devices (no login/authentication; admin required)'; $lanBox.Location=New-Object Drawing.Point(20,162); $lanBox.Size=New-Object Drawing.Size(625,24); $form.Controls.Add($lanBox)
$advanced=New-Object Windows.Forms.GroupBox; $advanced.Text='Advanced overrides - existing installations keep their saved settings'; $advanced.Location=New-Object Drawing.Point(20,193); $advanced.Size=New-Object Drawing.Size(625,85); $advanced.Visible=$false; $form.Controls.Add($advanced)
$localLabel=New-Object Windows.Forms.Label; $localLabel.Text='PC IPv4'; $localLabel.Location=New-Object Drawing.Point(10,23); $localLabel.Size=New-Object Drawing.Size(65,20); $advanced.Controls.Add($localLabel)
$localBox=New-Object Windows.Forms.ComboBox; $localBox.Location=New-Object Drawing.Point(80,20); $localBox.Size=New-Object Drawing.Size(190,24); $localBox.DropDownStyle='DropDownList'; $advanced.Controls.Add($localBox)
$choices=@(Get-LocalIPv4Choices); if($choices.Count){$localBox.Items.AddRange([object[]]$choices); $localBox.SelectedIndex=0}
$portLabel=New-Object Windows.Forms.Label; $portLabel.Text='Port'; $portLabel.Location=New-Object Drawing.Point(295,23); $portLabel.Size=New-Object Drawing.Size(45,20); $advanced.Controls.Add($portLabel)
$portBox=New-Object Windows.Forms.TextBox; $portBox.Location=New-Object Drawing.Point(345,20); $portBox.Size=New-Object Drawing.Size(85,24); $portBox.Text='7913'; $advanced.Controls.Add($portBox)
$originLabel=New-Object Windows.Forms.Label; $originLabel.Text='CORS override'; $originLabel.Location=New-Object Drawing.Point(10,55); $originLabel.Size=New-Object Drawing.Size(100,20); $advanced.Controls.Add($originLabel)
$originBox=New-Object Windows.Forms.TextBox; $originBox.Location=New-Object Drawing.Point(120,51); $originBox.Size=New-Object Drawing.Size(490,24); $advanced.Controls.Add($originBox)
$help=New-Object Windows.Forms.Label; $help.Location=New-Object Drawing.Point(20,197); $help.Size=New-Object Drawing.Size(625,70); $help.Text='Default: this PC only. LAN uses the detected private IPv4 and permits LocalSubnet clients on the Private Windows network profile only. CORS is derived from your Fluidd URL. Advanced exposes the selected interface, port and exact-origin override.'; $form.Controls.Add($help)
$advancedToggle.Add_Click({if(-not $script:OperationBusy){$advanced.Visible=(-not $advanced.Visible); $help.Visible=(-not $advanced.Visible)}})
$status=New-Object Windows.Forms.TextBox; $status.Location=New-Object Drawing.Point(20,290); $status.Size=New-Object Drawing.Size(625,110); $status.Multiline=$true; $status.ReadOnly=$true; $status.ScrollBars='Vertical'; $status.AccessibleName='Operation status and next step'; $status.Text='Ready. Start or repair from the main actions. Local endpoint is http://127.0.0.1:7913. Full progress is also written to logs/setup.log.'; $form.Controls.Add($status); $script:StatusBox=$status
function Show-Result([string]$Text) {$status.AppendText($Text.TrimEnd()+"`r`n"); [Windows.Forms.Application]::DoEvents()}
function Show-SpoolmanUpdateCheck {
    try{$cfg=Get-Config;Update-SpoolmanVersionChoices;$release=Get-SpoolmanTargetRelease;$installed=if($cfg){[string]$cfg.version}else{''}
        if($cfg){Set-SpoolmanUpdateDiscovery -State 'Checked' -InstalledVersion $installed -TargetVersion $release.Version -TargetTag $release.Tag -TargetUrl $release.Url -TargetDigest $release.Sha256}else{Set-SpoolmanUpdateDiscovery -State 'Idle'}
        $message=if(-not $cfg){'Not installed. Install / repair uses latest stable.'}elseif([version]$release.Version -gt [version]$installed){"Installed: $installed`r`nUpdate to $($release.Version) is available."}else{"Installed: $installed`r`nUp to date ($($release.Version))."}
        [Windows.Forms.MessageBox]::Show($message,'Spoolman Windows Companion - updates','OK','Information')|Out-Null;return $message
    }catch{Set-SpoolmanUpdateDiscovery -State 'Failed';throw}
}
function Show-SpoolmanUpdate {
    $receipt=Get-SpoolmanUpdateReceipt
    if($receipt -and $receipt.State -notin @('Committed','RolledBack')){throw 'An interrupted update must be handled with Recover interrupted update.'}
    $cfg=Get-Config;if(-not $cfg){throw 'Install Spoolman first.'}
    $discovery=$script:UpdateDiscovery
    if(-not $discovery -or $discovery.State -ne 'Checked' -or [string]::IsNullOrWhiteSpace($discovery.TargetTag)){throw 'Check for updates and confirm an available version first.'}
    if([string]$cfg.version -cne [string]$discovery.InstalledVersion){Invalidate-SpoolmanUpdateDiscovery;throw 'Installed version changed since discovery. Check for updates again; installed files are unchanged.'}
    $release=Get-SpoolmanTargetRelease
    if($release.Tag -cne $discovery.TargetTag -or $release.Version -cne $discovery.TargetVersion -or $release.Url -cne $discovery.TargetUrl -or $release.Sha256 -cne $discovery.TargetDigest){Invalidate-SpoolmanUpdateDiscovery;throw 'Selected release identity changed since discovery. Check for updates again; installed files are unchanged.'}
    if([version]$release.Version -lt [version]$cfg.version){throw 'Selected version is older than installed. Automatic database downgrades are not supported; installed files are unchanged.'}
    if([version]$release.Version -eq [version]$cfg.version){return ('Already on Spoolman '+$cfg.version+'; no newer stable release is available.')}
    $message="Update Spoolman $($cfg.version) to $($release.Version)?`r`n`r`nKeep the printer idle and do not edit inventory until this finishes. A verified inventory backup and the previous runtime will be retained. The service will pause; its port, LAN settings and sign-in startup choice will remain unchanged. A failed switch will attempt rollback."
    if([Windows.Forms.MessageBox]::Show($message,'Update Spoolman','YesNo','Warning') -ne 'Yes'){return 'Update cancelled; installed runtime and inventory unchanged.'}
    return Invoke-SpoolmanUpdate -Release $release -PrinterIdle
}
function Add-Button([string]$Text,[int]$X,[int]$Y,[scriptblock]$Action) {
    $b=New-Object Windows.Forms.Button; $b.Text=$Text; $b.AccessibleName=$Text; $b.Location=New-Object Drawing.Point($X,$Y); $b.Size=New-Object Drawing.Size(145,30); $b.Tag=$Action
    $b.Add_Click({
        param($sender,$eventArgs)
        $busy=Get-Variable -Name OperationBusy -Scope Script -ErrorAction SilentlyContinue
        if($busy -and $busy.Value){return}
        $uiForm=$sender.FindForm(); $script:OperationCancelRequested=$false
        try {
            if((Get-Command Get-ReplacementReceipt -ErrorAction SilentlyContinue) -and $sender.AccessibleName -notin @('Replace existing...','Diagnose','Copy report','Open logs','Open live log')){$recovery=Get-ReplacementReceipt; if($recovery -and $recovery.State -notin @('Committed','RolledBack','CleanedUp')){throw 'An interrupted replacement requires recovery in Replace existing before other changes.'}}
            if((Get-Command Get-SpoolmanUpdateReceipt -ErrorAction SilentlyContinue) -and $sender.AccessibleName -notin @('Update Spoolman','Check for updates','Recover interrupted update','Diagnose','Copy report','Open logs','Open live log')){$pending=Get-SpoolmanUpdateReceipt;if($pending -and $pending.State -notin @('Committed','RolledBack')){throw 'An interrupted update requires recovery through Recover interrupted update before other changes.'}}
            Set-WizardBusy $true; $uiForm.UseWaitCursor=$true
            Write-SetupStage 'Action' $sender.Text
            $actionToRun=[scriptblock]$sender.Tag; $result=& $actionToRun
            Show-Result ([string]$result)
            Write-SetupStage 'Complete' 'Action finished. Full stage history remains in setup.log.'
            if($sender.Text -eq 'Install / repair' -and [string]$result -notmatch 'cancelled'){Set-WizardBusy $false; $uiForm.UseWaitCursor=$false; Show-SetupCompletion}
            else{$banner=Get-Variable -Name CompletionBanner -Scope Script -ErrorAction SilentlyContinue; if($banner -and $banner.Value){$banner.Value.Text=$sender.Text+' - finished.'}}
        } catch {
            $failure=$_.Exception.Message
            $cancel=Get-Variable -Name OperationCancelRequested -Scope Script -ErrorAction SilentlyContinue
            $state=if($cancel -and $cancel.Value){'Cancelled'}else{'Failed'}
            Write-SetupStage $state $failure
            Show-Result ('ERROR: '+$failure)
            [Windows.Forms.MessageBox]::Show($failure,'Spoolman Windows Companion','OK','Error')|Out-Null
        } finally {Set-WizardBusy $false; $uiForm.UseWaitCursor=$false; if(Get-Command Update-StartupButton -ErrorAction SilentlyContinue){Update-StartupButton}; if(Get-Command Update-SpoolmanHomeStatus -ErrorAction SilentlyContinue){Update-SpoolmanHomeStatus}}
    })
    $form.Controls.Add($b)
    $list=Get-Variable -Name ActionButtons -Scope Script -ErrorAction SilentlyContinue
    if($list){[void]$list.Value.Add($b)}
}
$backupLabel=New-Object Windows.Forms.Label; $backupLabel.Text='Backup source'; $backupLabel.Location=New-Object Drawing.Point(20,414); $backupLabel.Size=New-Object Drawing.Size(105,20); $form.Controls.Add($backupLabel)
$backupSource=New-Object Windows.Forms.ComboBox; $backupSource.Location=New-Object Drawing.Point(130,410); $backupSource.Size=New-Object Drawing.Size(515,24); $backupSource.DropDownStyle='DropDownList'; $backupSource.DropDownWidth=950; $backupSource.AccessibleName='Choose an inventory source'; $form.Controls.Add($backupSource)
try{Update-ExportSources}catch{$status.Text='Could not list inventory sources: '+$_.Exception.Message}
Add-Button 'Install / repair' 20 450 {
    $port=0; if(-not [int]::TryParse($portBox.Text,[ref]$port)){throw 'Port must be numeric.'}
    $origin=[string]$originBox.Text
    if($lanBox.Checked -and [string]::IsNullOrWhiteSpace($origin) -and -not [string]::IsNullOrWhiteSpace($urlBox.Text)){$origin=Get-BrowserOrigin $urlBox.Text}
    if($lanBox.Checked -and -not (Get-Config)) {
        if([Windows.Forms.MessageBox]::Show('Any device on your private local network can access/modify Spoolman: it has no login. Continue with a Private-profile LocalSubnet firewall rule?','Allow private LAN','YesNo','Warning') -ne 'Yes'){return 'LAN setup cancelled before installation.'}
    }
    Install-Spoolman $port $lanBox.Checked ([string]$localBox.Text) '' $origin
}
Add-Button 'Start' 180 450 {Start-OwnedRuntime | Out-String}
Add-Button 'Stop' 340 450 {Stop-OwnedRuntime; 'Owned service stopped; data and startup registration retained.'}
Add-Button 'Open web UI' 500 450 {$c=Get-Config; if(-not $c){throw 'Install first.'}; Start-Process ('http://127.0.0.1:'+$c.port)|Out-Null; 'Opened configured local endpoint.'}
Add-Button 'Check for updates' 20 530 {Show-SpoolmanUpdateCheck}
Add-Button 'Update Spoolman' 180 530 {Show-SpoolmanUpdate}
Add-Button 'Recover interrupted update' 400 530 {$r=Get-SpoolmanUpdateReceipt;if(-not $r -or $r.State -in @('Committed','RolledBack')){return 'No interrupted update needs recovery.'};if([Windows.Forms.MessageBox]::Show('Restore the saved application, environment, configuration and inventory for this interrupted update?','Recover Spoolman update','YesNo','Warning') -ne 'Yes'){return 'Update recovery cancelled; retained backup and receipt unchanged.'};Restore-SpoolmanUpdate}
Add-Button 'Export backup ZIP' 20 490 {Export-SelectedInventory}
$script:ExportButton=@($script:ActionButtons | Where-Object {$_.Text -eq 'Export backup ZIP'})[0]
$script:ExportButton.Enabled=($backupSource.SelectedIndex -ge 0)
$backupSource.Add_SelectedIndexChanged({$script:ExportButton.Enabled=(-not $script:OperationBusy -and $backupSource.SelectedIndex -ge 0)})
Add-Button 'Restore ZIP' 180 490 {
    $dlg=New-Object Windows.Forms.OpenFileDialog; $dlg.Filter='Portable backup|*.zip'; if($dlg.ShowDialog() -ne 'OK'){return 'Restore cancelled.'}
    if([Windows.Forms.MessageBox]::Show('Restore this ZIP into the current Spoolman inventory? This REPLACES its contents. A rollback ZIP of the current inventory is created first.','Restore inventory','YesNo','Warning') -ne 'Yes'){return 'Restore cancelled; current inventory unchanged.'}
    Import-Backup $dlg.FileName
}
Add-Button 'Open logs' 340 490 {New-Item -ItemType Directory -Force -Path $script:Logs|Out-Null; Start-Process explorer.exe $script:Logs|Out-Null; $script:Logs}
Add-Button 'Startup...' 500 490 {$enabled=Get-StartupEnabled; $result=Set-StartupEnabled (-not $enabled); Update-StartupButton; return $result}
$script:StartupButton=@($script:ActionButtons | Where-Object {$_.Text -eq 'Startup...'})[0]
Update-StartupButton
Add-Button 'Replace existing...' 20 570 {Invoke-NativeReplacement}
Add-Button 'Diagnose' 20 530 {Get-SetupDiagnostics}
Add-Button 'Copy report' 180 530 {$report=Get-SetupDiagnostics; [Windows.Forms.Clipboard]::SetText($report); 'Copied current diagnostics to clipboard.'}
Add-Button 'Open live log' 515 530 {if(-not (Get-Command Show-SpoolmanDiagnosticConsole -ErrorAction SilentlyContinue)){throw 'Live diagnostic console is not available in this build.'}; Show-SpoolmanDiagnosticConsole -LogPath (Join-Path $script:Logs 'setup.log'); 'Opened read-only live setup log. Closing its window does not stop Spoolman.'}
$cancelButton=New-Object Windows.Forms.Button; $cancelButton.Text='Cancel after phase'; $cancelButton.Location=New-Object Drawing.Point(340,530); $cancelButton.Size=New-Object Drawing.Size(170,30); $cancelButton.Enabled=$false; $form.Controls.Add($cancelButton); $script:CancelButton=$cancelButton
$cancelButton.Add_Click({$script:OperationCancelRequested=$true; Write-SetupStage 'Cancel requested' 'Waiting for the current native command to finish; no inventory is deleted.'})
$form.Add_FormClosing({param($sender,$e) if($script:OperationBusy){$e.Cancel=$true; $script:OperationCancelRequested=$true; Write-SetupStage 'Close requested' 'Cancelling at a safe phase boundary. Close again after the operation finishes.'}})
try {
    $c=Get-Config
    if($c){
        $portBox.Text=[string]$c.port; $portBox.ReadOnly=$true
        $lanBox.Checked=(@($c.bind_addresses).Count -gt 1); $lanBox.Enabled=$false
        $urlBox.Text=[string]$c.cors_origin; $urlBox.ReadOnly=$true; $originBox.Text=[string]$c.cors_origin; $originBox.ReadOnly=$true; $localBox.Enabled=$false
        if(@($c.bind_addresses).Count -gt 1){if($localBox.Items -notcontains $c.bind_addresses[1]){[void]$localBox.Items.Add($c.bind_addresses[1])}; $localBox.SelectedItem=$c.bind_addresses[1]}
        $summary.Text="Existing installation: port $($c.port). Install / repair reuses its saved settings, task and inventory. No fresh database is created."
        $status.Text="Data: $($c.data)`r`nReady to resume/repair. Diagnose records interpreter aliases, task and listener details."
    } else {$summary.Text='New per-user installation. Default: this PC only, port 7913. Advanced is optional.'}
} catch {$summary.Text='Existing state needs diagnosis; no automatic overwrite.'; $status.Text=$_.Exception.Message}
function Update-SpoolmanAppearance {
    $palette=Get-SpoolmanThemePalette -Mode ([string]$themeBox.SelectedItem) -SystemDark (Get-SpoolmanSystemDark) -HighContrast ([Windows.Forms.SystemInformation]::HighContrast)
    Set-SpoolmanControlTheme -Control $form -Palette $palette; Set-SpoolmanWindowFrame -Form $form -Palette $palette
    $navigation=Get-Variable -Name UiNavigation -Scope Script -ErrorAction SilentlyContinue
    if($navigation -and $navigation.Value){Set-SpoolmanActivePage $navigation.Value $navigation.Value.SelectedPage}
}
$themeBox.Add_SelectedIndexChanged({Update-SpoolmanAppearance; try{Write-SpoolmanThemePreference -Path $script:ThemeFile -Mode ([string]$themeBox.SelectedItem)}catch{$themeBox.AccessibleDescription='Preference could not be saved; theme is session-only.'}})
$form.Add_Activated({Update-SpoolmanAppearance})
$versionLabel=New-Object Windows.Forms.Label;$versionLabel.Text='Spoolman version';$form.Controls.Add($versionLabel)
$versionBox=New-Object Windows.Forms.ComboBox;$versionBox.DropDownStyle='DropDownList';$versionBox.DisplayMember='Label';$versionBox.DropDownWidth=480;$versionBox.AccessibleName='Target Spoolman release; latest stable by default'
$versionBox.Items.AddRange([object[]]@([pscustomobject]@{Tag='latest';Label='Latest stable (default)'},[pscustomobject]@{Tag='v0.27.1';Label='0.27.1 - last tested with this Companion'}));$versionBox.SelectedIndex=0;$form.Controls.Add($versionBox);$script:ReleaseVersionBox=$versionBox
$versionBox.Add_SelectedIndexChanged({Invalidate-SpoolmanUpdateDiscovery; Update-SpoolmanHomeStatus})
$script:UiNavigation=Apply-SpoolmanUiLayout -Form $form -Map @{
    Title=$label;Trust=$trustNote;Summary=$summary;Lan=$lanBox;UrlLabel=$urlLabel;Url=$urlBox;Help=$help
    AdvancedToggle=$advancedToggle;Advanced=$advanced;ThemeLabel=$themeLabel;Theme=$themeBox
    VersionLabel=$versionLabel;Version=$versionBox;BackupLabel=$backupLabel;BackupSource=$backupSource;Status=$status;Cancel=$cancelButton;Port=$portBox
} -Actions $script:ActionButtons -StartupButton $script:StartupButton
Update-SpoolmanHomeStatus
Update-SpoolmanAppearance
$form.Add_Shown({param($sender,$eventArgs) $sender.WindowState='Normal';$sender.ShowInTaskbar=$true;$sender.Activate();$sender.BringToFront();try{[void](Write-SpoolmanLaunchFailure 'Controller window shown')}catch{}})
try{[void](Write-SpoolmanLaunchFailure 'Controller ready; entering dialog')}catch{}
[void]$form.ShowDialog()

