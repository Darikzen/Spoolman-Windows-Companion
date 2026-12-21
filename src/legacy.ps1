# Read-only validation and narrowly scoped migration adapters for SpoolmanNativeTrial.
# Windows PowerShell 5.1 compatible. All privileged effects are behind native cmdlet seams.
function Get-LegacyNativeRoot { Join-Path $env:LOCALAPPDATA 'SpoolmanNativeTrial' }
function Get-LegacyNativeCurrentSid { Get-CurrentUserSid }
function Get-LegacyTask([string]$Name) { Get-ScheduledTask -TaskName $Name -ErrorAction SilentlyContinue }
function Get-LegacyProcessesRaw { Get-CimInstance Win32_Process -ErrorAction Stop }
function Get-LegacyFirewallRule([string]$Name) { Get-NetFirewallRule -Name $Name -ErrorAction SilentlyContinue }
function Get-LegacyFirewallAddress($Rule) { $Rule | Get-NetFirewallAddressFilter }
function Get-LegacyFirewallPort($Rule) { $Rule | Get-NetFirewallPortFilter }
function Get-LegacyFirewallProgram($Rule) { return [string]($Rule | Get-NetFirewallApplicationFilter).Program }
function Get-LegacyIsAdministrator {
    try { ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) } catch { $false }
}
function Assert-LegacySafePath([string]$Path) {
    $walk=[IO.Path]::GetFullPath($Path)
    while($walk){
        if(Test-Path -LiteralPath $walk){$i=Get-Item -LiteralPath $walk -Force -ErrorAction Stop; if($i.Attributes -band [IO.FileAttributes]::ReparsePoint){throw "Reparse point refused: $walk"}}
        $parent=Split-Path -Parent $walk; if($parent -eq $walk){break}; $walk=$parent
    }
}
function Assert-LegacySafeTree([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return }
    Assert-LegacySafePath $Path
    $item=Get-Item -LiteralPath $Path -Force
    if ($item.PSIsContainer) {
        foreach($child in Get-ChildItem -LiteralPath $Path -Force) { Assert-LegacySafeTree $child.FullName }
    }
}
function Test-LegacyIPv4([string]$Address) {
    if ($Address -eq '127.0.0.1') { return $true }
    $ip=$null
    if (-not [Net.IPAddress]::TryParse($Address,[ref]$ip) -or $ip.AddressFamily -ne [Net.Sockets.AddressFamily]::InterNetwork) { return $false }
    $b=$ip.GetAddressBytes()
    return ($b[0] -eq 10 -or ($b[0] -eq 172 -and $b[1] -ge 16 -and $b[1] -le 31) -or ($b[0] -eq 192 -and $b[1] -eq 168))
}
function Test-LegacyKnownEnv($Env) {
    if($null -eq $Env -or $Env -isnot [pscustomobject]){return $false}
    foreach($p in $Env.PSObject.Properties){
        if($p.Name -notin @('SPOOLMAN_DIR_DATA','SPOOLMAN_DIR_LOGS','SPOOLMAN_DIR_BACKUPS','SPOOLMAN_CORS_ORIGIN')){return $false}
        if($p.Name -eq 'SPOOLMAN_CORS_ORIGIN'){
            $u=$null
            if(-not [Uri]::TryCreate([string]$p.Value,[UriKind]::Absolute,[ref]$u) -or $u.Scheme -notin @('http','https') -or $u.UserInfo -or $u.Host.Contains('*') -or $u.GetLeftPart([UriPartial]::Authority) -ne ([string]$p.Value).TrimEnd('/')){return $false}
        }elseif(-not [IO.Path]::IsPathRooted([string]$p.Value)){return $false}
    }
    return $true
}
function Get-LegacyFirewallSnapshot($Rule) {
    $af=Get-LegacyFirewallAddress $Rule; $pf=Get-LegacyFirewallPort $Rule
    return [pscustomobject]@{Name=[string]$Rule.Name;Direction=[string]$Rule.Direction;Action=[string]$Rule.Action;Profile=[string]$Rule.Profile;RemoteAddress=@($af.RemoteAddress);LocalAddress=@($af.LocalAddress);LocalPort=[string]$pf.LocalPort;RemotePort=[string]$pf.RemotePort;Protocol=[string]$pf.Protocol;Enabled=[string]$Rule.Enabled;Program=(Get-LegacyFirewallProgram $Rule)}
}
function Assert-LegacyFirewallScope($Legacy,$Scope) {
    if(-not $Scope -or $Scope.Name -cne ('SpoolmanNative-Printer'+$Legacy.Config.port) -or $Scope.Direction -ne 'Inbound' -or $Scope.Action -ne 'Allow' -or $Scope.Enabled -ne 'True' -or $Scope.Protocol -notin @('TCP','6') -or $Scope.LocalPort -ne [string]$Legacy.Config.port -or $Scope.RemotePort -ne 'Any' -or $Scope.Profile -notin @('Any','Private','Public','Domain')){throw 'Earlier firewall intent is not the recognised native rule.'}
    if(@($Scope.LocalAddress).Count -ne 1 -or $Scope.LocalAddress[0] -notin @($Legacy.Config.addresses) -or $Scope.LocalAddress[0] -eq '127.0.0.1' -or @($Scope.RemoteAddress).Count -ne 1 -or -not (Test-LegacyIPv4 $Scope.RemoteAddress[0])){throw 'Earlier firewall address scope is not a single identified LAN/printer pair.'}
    if($Scope.Program -and $Scope.Program -notin @('Any','*')){if((Get-SpoolmanCanonicalPath $Scope.Program) -notin @($Legacy.KnownPython)){throw 'Earlier firewall program is not owned.'}}
}
function Test-LegacyTask($Task,[string]$Pythonw,[string]$Runner,[string]$Sid) {
    if (-not $Task) { return $false }
    if (@($Task.Actions).Count -ne 1) { throw 'Legacy task action count mismatch.' }
    $a=@($Task.Actions)[0]; $actualSid=Resolve-AccountSid ([string]$Task.Principal.UserId)
    if (-not $actualSid -or $actualSid -ne $Sid) { throw 'Legacy task belongs to another account.' }
    $exec=Get-SpoolmanCanonicalPath ([string]$a.Execute); $expected=Get-SpoolmanCanonicalPath $Pythonw
    if ($exec -ine $expected) { throw 'Legacy task executable mismatch.' }
    if([string]$Task.Principal.RunLevel -notin @('Limited','0')){throw 'Unexpected legacy task privilege level.'}
    $arg=[string]$a.Arguments
    $pattern='^(?:"'+[regex]::Escape($Runner)+'"|'+[regex]::Escape($Runner)+')$'
    if (-not [regex]::IsMatch($arg,$pattern,[Text.RegularExpressions.RegexOptions]::IgnoreCase)) { throw 'Legacy task runner arguments mismatch.' }
    return $true
}
function Get-LegacyNativeContext {
    $root=Get-LegacyNativeRoot; $cfgPath=Join-Path $root 'native-config.json'; $marker=Join-Path $root 'native-enabled'; $runner=Join-Path $root 'run-native.py'; $taskName='Spoolman Native'
    foreach($p in @($root,(Join-Path $root 'app'),(Join-Path $root '.venv'),$runner,$cfgPath,$marker)) { Assert-LegacySafePath $p }
    if (-not (Test-Path -LiteralPath $root -PathType Container) -or -not (Test-Path -LiteralPath $runner -PathType Leaf) -or -not (Test-Path -LiteralPath $cfgPath -PathType Leaf)) { throw 'Legacy runtime is incomplete.' }
    if((Get-Item -LiteralPath $cfgPath).Length -gt 65536){throw 'Legacy config is too large.'}
    $cfg=Get-Content -LiteralPath $cfgPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $app=Join-Path $root 'app'
    if ([IO.Path]::GetFullPath([string]$cfg.app) -ine [IO.Path]::GetFullPath($app)) { throw 'Legacy app path mismatch.' }
    $data=[IO.Path]::GetFullPath([string]$cfg.data); $db=Join-Path $data 'spoolman.db'
    if (-not [IO.Path]::IsPathRooted([string]$cfg.data) -or -not (Test-Path -LiteralPath $db -PathType Leaf)) { throw 'Legacy database path is invalid.' }
    if ([IO.Path]::GetFullPath($data) -ieq [IO.Path]::GetFullPath((Join-Path (Split-Path $root -Parent) 'SpoolmanNative\data'))) { throw 'Legacy and replacement data roots must differ.' }
    $port=[int]$cfg.port; if ($port -lt 1024 -or $port -gt 65535) { throw 'Legacy port invalid.' }
    $addresses=@($cfg.addresses); if (-not $addresses.Count -or @($addresses | Where-Object { -not (Test-LegacyIPv4 ([string]$_)) }).Count) { throw 'Legacy bind address rejected.' }
    $assigned=@(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction Stop|ForEach-Object IPAddress)
    if('127.0.0.1' -notin $addresses -or @($addresses|Where-Object {$_ -ne '127.0.0.1' -and $_ -notin $assigned}).Count){throw 'A legacy bind address is no longer assigned to this PC.'}
    foreach($entry in @($data,$db)){Assert-LegacySafePath $entry}
    if($cfg.env.PSObject.Properties['SPOOLMAN_DIR_DATA'] -and [IO.Path]::GetFullPath([string]$cfg.env.SPOOLMAN_DIR_DATA) -ine $data){throw 'Legacy data directory/environment differs.'}
    if (-not (Test-LegacyKnownEnv $cfg.env)) { throw 'Legacy environment contains unsupported keys or values.' }
    $pythonw=Join-Path $root '.venv\Scripts\pythonw.exe'; $python=Join-Path $root '.venv\Scripts\python.exe'
    $known=@($pythonw,$python)
    $venvCfg=Join-Path $root '.venv\pyvenv.cfg'
    if (Test-Path -LiteralPath $venvCfg -PathType Leaf) {
        $text=Get-Content -LiteralPath $venvCfg -Raw
        if ($text -match '(?im)^home\s*=\s*(.+)$') { $base=[IO.Path]::GetFullPath($Matches[1].Trim()); $known+=Join-Path $base 'python.exe'; $known+=Join-Path $base 'pythonw.exe' }
        if ($text -match '(?im)^executable\s*=\s*(.+)$') { $known+=[IO.Path]::GetFullPath($Matches[1].Trim()) }
    }
    $task=Get-LegacyTask $taskName; $sid=Get-LegacyNativeCurrentSid
    if(-not $task){throw 'Earlier native startup registration is missing; identify/recover it before replacement.'}
    $owned=$false; $xml=$null; $enabled=$false; $triggers=@()
    if ($task) { $owned=Test-LegacyTask $task $pythonw $runner $sid; $xml=Export-ScheduledTask -TaskName $taskName; $enabled=([string]$task.State -ne 'Disabled'); $triggers=@($task.Triggers|ForEach-Object {[pscustomobject]@{Enabled=[bool]$_.Enabled}}) }
    $canonical=@(foreach($p in $known){try{Get-SpoolmanCanonicalPath $p}catch{}})
    $proc=Get-LegacyProcessesRaw | Where-Object { $_.ExecutablePath -and $_.CommandLine }
    $running=@($proc | Where-Object { try{(Get-SpoolmanCanonicalPath $_.ExecutablePath) -in $canonical -and (Test-LegacyRunnerCommand $_.CommandLine $runner)}catch{$false} }).Count -gt 0
    $fwName='SpoolmanNative-Printer'+$port; $fw=$null
    if (@($addresses | Where-Object { $_ -ne '127.0.0.1' }).Count) {
        $r=Get-LegacyFirewallRule $fwName
        if ($r) { $fw=Get-LegacyFirewallSnapshot $r }
    }
    if(@($addresses|Where-Object {$_ -ne '127.0.0.1'}).Count -and -not $fw){throw 'Earlier LAN firewall rule cannot be identified; no replacement was attempted.'}
    if ($task -and -not $owned) { throw 'Legacy task ownership could not be established.' }
    if($fw){Assert-LegacyFirewallScope ([pscustomobject]@{Config=$cfg;KnownPython=$canonical}) $fw}
    return [pscustomobject]@{Root=$root;ConfigPath=$cfgPath;Marker=$marker;Runner=$runner;TaskName=$taskName;TaskXml=$xml;TaskEnabled=$enabled;TaskTriggers=$triggers;Config=$cfg;Pythonw=$pythonw;PythonExe=$python;KnownPython=$canonical;Firewall=$fw;Running=$running;MarkerExists=(Test-Path -LiteralPath $marker -PathType Leaf)}
}
function Test-LegacyRunnerCommand([string]$Command,[string]$Runner) {
    $r=[regex]::Escape($Runner); return [regex]::IsMatch($Command,'^(?:"[^"]+"|\S+)\s+"?'+$r+'"?(?:\s+--serve)?\s*$',[Text.RegularExpressions.RegexOptions]::IgnoreCase)
}
function Get-LegacyNativeProcesses($Legacy) {
    foreach($p in Get-LegacyProcessesRaw) { if (-not $p.ExecutablePath -or -not $p.CommandLine) {continue}; try{$exe=Get-SpoolmanCanonicalPath $p.ExecutablePath}catch{continue}; if($exe -in $Legacy.KnownPython -and (Test-LegacyRunnerCommand $p.CommandLine $Legacy.Runner)){$p} }
}
function Assert-LegacyContext($Legacy) {
    if ([IO.Path]::GetFullPath($Legacy.Root) -ine [IO.Path]::GetFullPath((Get-LegacyNativeRoot))) { throw 'Legacy root changed.' }
    $task=Get-LegacyTask $Legacy.TaskName
    if ($task) { [void](Test-LegacyTask $task $Legacy.Pythonw (Join-Path $Legacy.Root 'run-native.py') (Get-LegacyNativeCurrentSid)) }
    return $task
}
function Stop-LegacyNative($Legacy) {
    $task=Assert-LegacyContext $Legacy
    if (Test-Path -LiteralPath $Legacy.Marker) { Remove-Item -LiteralPath $Legacy.Marker -Force }
    $deadline=(Get-Date).AddSeconds(30)
    while (@(Get-LegacyNativeProcesses $Legacy).Count) { if ((Get-Date) -ge $deadline) { throw 'Legacy worker did not stop; it was not killed.' }; if (Get-Command Invoke-SetupPulse -ErrorAction SilentlyContinue) { Invoke-SetupPulse -AllowCancel $false }; Start-Sleep -Milliseconds 200 }
    if ($task -and $task.State -eq 'Running') { Stop-ScheduledTask -TaskName $Legacy.TaskName | Out-Null }
    if ($task -and $Legacy.TaskEnabled) { Disable-ScheduledTask -TaskName $Legacy.TaskName | Out-Null; $check=Get-LegacyTask $Legacy.TaskName; if (-not $check -or [string]$check.State -ne 'Disabled') { throw 'Legacy task disable readback failed.' } }
}
function Restore-LegacyNative($Legacy) {
    $task=Assert-LegacyContext $Legacy
    if (-not $task) { throw 'Legacy task is missing; refusing automatic restore.' }
    if ($Legacy.TaskEnabled) { Enable-ScheduledTask -TaskName $Legacy.TaskName | Out-Null } else { Disable-ScheduledTask -TaskName $Legacy.TaskName | Out-Null }
    if ($Legacy.MarkerExists) { [IO.File]::WriteAllText($Legacy.Marker,'enabled',[Text.Encoding]::ASCII) } else { if(Test-Path $Legacy.Marker){Remove-Item $Legacy.Marker -Force} }
    if ($Legacy.Running) { if(-not $Legacy.TaskEnabled){Enable-ScheduledTask -TaskName $Legacy.TaskName|Out-Null}; Start-ScheduledTask -TaskName $Legacy.TaskName|Out-Null; if(-not $Legacy.TaskEnabled){Disable-ScheduledTask -TaskName $Legacy.TaskName|Out-Null} }
}
function New-ReplacementFirewall($Legacy,[string]$NewPython) {
    if (-not $Legacy.Firewall) { return $null }
    $old=$Legacy.Firewall; $port=[int]$Legacy.Config.port
    Assert-LegacyFirewallScope $Legacy $old
    $current=Get-LegacyFirewallRule $old.Name; if(-not $current){throw 'Earlier firewall rule disappeared; refused.'}
    $snapshot=Get-LegacyFirewallSnapshot $current; Assert-LegacyFirewallScope $Legacy $snapshot
    if(($snapshot|ConvertTo-Json -Compress) -cne ($old|ConvertTo-Json -Compress)){throw 'Earlier firewall intent changed since review; refused.'}
    if ($old.Name -cne ('SpoolmanNative-Printer'+$port) -or $old.Protocol -notin @('TCP','6') -or $old.LocalPort -ne [string]$port -or $old.Enabled -ne 'True' -or -not $old.Profile -or @($old.RemoteAddress).Count -eq 0 -or @($old.LocalAddress).Count -eq 0) { throw 'Legacy firewall scope is not recognised; refusing migration.' }
    if (-not (Get-LegacyIsAdministrator)) { throw 'Administrator rights are required to create an inbound firewall rule.' }
    $canonical=Get-SpoolmanCanonicalPath $NewPython; $newRoot=[IO.Path]::GetFullPath((Join-Path (Split-Path $Legacy.Root -Parent) 'SpoolmanNative'))
    $prefix=$newRoot.TrimEnd([IO.Path]::DirectorySeparatorChar,[IO.Path]::AltDirectorySeparatorChar)+[IO.Path]::DirectorySeparatorChar
    if (-not $canonical.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase) -or -not (Test-Path $canonical -PathType Leaf)) { throw 'Replacement Python must be inside the private runtime.' }
    $name='SpoolmanNative-Migrated-'+$port; $existing=Get-LegacyFirewallRule $name
    if ($existing) { throw 'Replacement firewall name is already occupied.' }
    $created=$false
    try {
        New-NetFirewallRule -Name $name -DisplayName 'Spoolman native - migrated printer scope' -Direction Inbound -Action Allow -Program $canonical -Protocol TCP -LocalPort $old.LocalPort -LocalAddress @($old.LocalAddress) -RemoteAddress @($old.RemoteAddress) -Profile $old.Profile | Out-Null; $created=$true
        $r=Get-LegacyFirewallRule $name; $af=Get-LegacyFirewallAddress $r; $pf=Get-LegacyFirewallPort $r
        if (-not $r -or [string]$r.Action -ne 'Allow' -or [string]$r.Direction -ne 'Inbound' -or (Get-LegacyFirewallProgram $r) -ine $canonical -or [string]$r.Enabled -ne 'True' -or [string]$r.Profile -cne $old.Profile -or [string]$pf.Protocol -notin @('TCP','6') -or [string]$pf.LocalPort -ne $old.LocalPort -or (@($af.LocalAddress)-join ',') -cne (@($old.LocalAddress)-join ',') -or (@($af.RemoteAddress)-join ',') -cne (@($old.RemoteAddress)-join ',')) { throw 'Replacement firewall readback failed.' }
        return $name
    } catch { if($created){try{$r=Get-LegacyFirewallRule $name; if($r -and (Get-LegacyFirewallProgram $r) -ieq $canonical){Remove-NetFirewallRule -Name $name}}catch{}}; throw }
}
function Remove-ReplacementFirewall([string]$Name,[string]$NewPython,[int]$Port) {
    if ($Name -cne ('SpoolmanNative-Migrated-'+$Port)) { throw 'Replacement firewall name mismatch.' }
    $r=Get-LegacyFirewallRule $Name; if(-not $r){return}
    $canonical=Get-SpoolmanCanonicalPath $NewPython
    if((Get-LegacyFirewallProgram $r) -ine $canonical){throw 'Replacement firewall program mismatch.'}
    $af=Get-LegacyFirewallAddress $r; $pf=Get-LegacyFirewallPort $r
    if([string]$pf.LocalPort -ne [string]$Port -or [string]$pf.Protocol -notin @('TCP','6') -or -not @($af.LocalAddress).Count -or -not @($af.RemoteAddress).Count){throw 'Replacement firewall scope mismatch.'}
    if(-not (Get-LegacyIsAdministrator)){throw 'Administrator rights are required to remove firewall rules.'}
    Remove-NetFirewallRule -Name $Name
    if(Get-LegacyFirewallRule $Name){throw 'Firewall removal readback failed.'}
}
function Get-ReplacementBootStamp {
    $value=(Get-CimInstance Win32_OperatingSystem -ErrorAction Stop).LastBootUpTime
    if($value -is [DateTime]){return $value.ToUniversalTime().ToString('o')}
    return ([Management.ManagementDateTimeConverter]::ToDateTime([string]$value)).ToUniversalTime().ToString('o')
}
function Remove-LegacyNativeRuntime($Legacy) {
    $task=Assert-LegacyContext $Legacy
    if (@(Get-LegacyNativeProcesses $Legacy).Count) { throw 'Legacy runner remains active.' }
    if ([IO.Path]::GetFullPath($Legacy.Root) -ieq [IO.Path]::GetFullPath((Join-Path (Split-Path $Legacy.Root -Parent) 'SpoolmanNative'))) { throw 'Legacy root equals replacement root.' }
    $data=[IO.Path]::GetFullPath([string]$Legacy.Config.data); $root=[IO.Path]::GetFullPath($Legacy.Root).TrimEnd([IO.Path]::DirectorySeparatorChar)+[IO.Path]::DirectorySeparatorChar
    if ($data.StartsWith($root,[StringComparison]::OrdinalIgnoreCase)) { throw 'Legacy data is under runtime root and will not be deleted.' }
    foreach($rel in @('app','.venv','run-native.py','native-enabled')) { $p=Join-Path $Legacy.Root $rel; if(Test-Path -LiteralPath $p){Assert-LegacySafeTree $p} }
    if ($task) { Unregister-ScheduledTask -TaskName $Legacy.TaskName -Confirm:$false; if(Get-LegacyTask $Legacy.TaskName){throw 'Legacy task removal readback failed.'} }
    $rule=if($Legacy.Firewall){Get-LegacyFirewallRule $Legacy.Firewall.Name}else{$null}
    if($rule){$snapshot=Get-LegacyFirewallSnapshot $rule; Assert-LegacyFirewallScope $Legacy $snapshot; if(($snapshot|ConvertTo-Json -Compress) -cne ($Legacy.Firewall|ConvertTo-Json -Compress)){throw 'Earlier firewall changed; preserved.'}; if(-not (Get-LegacyIsAdministrator)){throw 'Administrator rights required for legacy firewall removal.'}; Remove-NetFirewallRule -Name $Legacy.Firewall.Name; if(Get-LegacyFirewallRule $Legacy.Firewall.Name){throw 'Legacy firewall removal readback failed.'}}
    $removed=New-Object 'Collections.Generic.List[string]'
    foreach($rel in @('app','.venv','run-native.py','native-enabled')) { $p=Join-Path $Legacy.Root $rel; if(Test-Path -LiteralPath $p){Remove-Item -LiteralPath $p -Recurse -Force -ErrorAction Stop; if(Test-Path -LiteralPath $p){throw 'Old runtime removal readback failed.'}; $removed.Add($rel)} }
    return [pscustomobject]@{Removed=@($removed);RetainedData=$data;TaskRemoved=($null -ne $task);FirewallRemoved=($null -ne $rule)}
}
