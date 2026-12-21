# Guided native-to-native replacement. Privileged Windows seams are in legacy.ps1.
function Assert-ReplacementPlainPath([string]$Path) {
    $walk=[IO.Path]::GetFullPath($Path)
    while($walk){
        if(Test-Path -LiteralPath $walk){$item=Get-Item -LiteralPath $walk -Force; if($item.Attributes -band [IO.FileAttributes]::ReparsePoint){throw "Linked/reparse path refused: $walk"}}
        $parent=Split-Path -Parent $walk; if($parent -eq $walk){break}; $walk=$parent
    }
}
function Invoke-ReplacementFileReplace([string]$Source,[string]$Destination) {
    [IO.File]::Replace($Source,$Destination,[NullString]::Value)
}
function Write-ReplacementJson([string]$Path,$Value) {
    Assert-ReplacementPlainPath $Path
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Path)|Out-Null
    $temp=$Path+'.'+[guid]::NewGuid().ToString('N')+'.tmp'
    try{
        [IO.File]::WriteAllText($temp,($Value|ConvertTo-Json -Depth 30),(New-Object Text.UTF8Encoding($false)))
        if(Test-Path -LiteralPath $Path){
            for($attempt=1;$attempt -le 5;$attempt++){
                try{Invoke-ReplacementFileReplace $temp $Path; break}
                catch{
                    $native=$_.Exception
                    while($native.InnerException){$native=$native.InnerException}
                    $code=$native.HResult -band 65535
                    # ERROR_UNABLE_TO_REMOVE_REPLACED leaves BOTH names unchanged (ReplaceFileW).
                    # Retry only that specific result, never delete first or relax permissions.
                    if($code -eq 1175 -and $attempt -lt 5 -and (Test-Path -LiteralPath $temp) -and (Test-Path -LiteralPath $Path)){
                        if(Get-Command Write-SetupStage -ErrorAction SilentlyContinue){Write-SetupStage 'Replacement file wait' ("Destination=$Path; Win32=$code; attempt=$attempt/5")}
                        Start-Sleep -Milliseconds 250
                        continue
                    }
                    throw "JSON replacement failed: destination=$Path; Win32=$code; attempts=$attempt. $($native.Message)"
                }
            }
        }else{[IO.File]::Move($temp,$Path)}
    }finally{if(Test-Path -LiteralPath $temp){Remove-Item -LiteralPath $temp -Force}}
}
function Get-ReplacementDirectory {return Join-Path $script:Root 'replacement'}
function Get-ReplacementSession($Receipt){return Join-Path (Join-Path (Get-ReplacementDirectory) 'transactions') $Receipt.Id}
function Assert-ReplacementNewConfig($Config) {
    if($Config.format -ne 'spoolman-native-config-v1' -or $Config.owner_sid -ne (Get-CurrentUserSid) -or $Config.version -ne $script:Version){throw 'Replacement config owner/format/version differs.'}
    foreach($pair in @(@('app',(Join-Path $script:App 'upstream')),@('data',$script:Data),@('logs',$script:Logs),@('backups',$script:Backups),@('marker',$script:Marker))){
        if([IO.Path]::GetFullPath([string]$Config.($pair[0])) -ine [IO.Path]::GetFullPath($pair[1])){throw 'Replacement receipt contains an unsafe destination path.'}
        Assert-ReplacementPlainPath ([string]$Config.($pair[0]))
    }
    if([int]$Config.port -lt 1024 -or [int]$Config.port -gt 65535){throw 'Invalid replacement port.'}
}
function Get-ReplacementReceipt {
    $path=Join-Path (Get-ReplacementDirectory) 'receipt.json'
    if(-not (Test-Path -LiteralPath $path)){return $null}
    Assert-ReplacementPlainPath $path
    if((Get-Item -LiteralPath $path).Length -gt 1048576){throw 'Replacement receipt is too large.'}
    $r=Get-Content -LiteralPath $path -Raw -Encoding UTF8|ConvertFrom-Json
    if($r.Format -ne 'spoolman-native-replacement-v1' -or $r.Owner -ne (Get-CurrentUserSid) -or $r.Id -notmatch '^[a-f0-9]{32}$'){throw 'Replacement receipt identity is invalid.'}
    $legacyRoot=Join-Path $env:LOCALAPPDATA 'SpoolmanNativeTrial'
    foreach($pair in @(@('Root',$legacyRoot),@('ConfigPath',(Join-Path $legacyRoot 'native-config.json')),@('Marker',(Join-Path $legacyRoot 'native-enabled')),@('Runner',(Join-Path $legacyRoot 'run-native.py')))){
        if([IO.Path]::GetFullPath([string]$r.Legacy.($pair[0])) -ine [IO.Path]::GetFullPath($pair[1])){throw 'Unsafe legacy identity in replacement receipt.'}
        Assert-ReplacementPlainPath $pair[1]
    }
    if($r.Legacy.TaskName -ne 'Spoolman Native'){throw 'Unsafe legacy task in receipt.'}
    if(-not (Test-Path -LiteralPath $r.Legacy.ConfigPath -PathType Leaf) -or (Get-FileHash -LiteralPath $r.Legacy.ConfigPath -Algorithm SHA256).Hash -ne $r.LegacyConfigHash){throw 'Earlier config changed since the migration record. Automatic recovery/cleanup is refused; inspect the preserved backups first.'}
    Assert-ReplacementNewConfig $r.NewConfig
    Assert-ReplacementPlainPath (Get-ReplacementSession $r)
    return $r
}
function Save-ReplacementReceipt($Receipt,[string]$State) {
    $Receipt.State=$State; $Receipt.UpdatedUtc=[DateTime]::UtcNow.ToString('o')
    Write-ReplacementJson (Join-Path (Get-ReplacementDirectory) 'receipt.json') $Receipt
    Write-SetupStage 'Replacement' $State
}
function Enter-ReplacementLock {
    $path=Join-Path (Get-ReplacementDirectory) 'operation.lock'; Assert-ReplacementPlainPath $path
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $path)|Out-Null
    try{return New-Object IO.FileStream($path,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)}catch{throw 'Another replacement operation owns the recovery lock.'}
}
function Invoke-ReplacementPortable([string[]]$Arguments) {
    $python=Join-Path $script:Root '.venv\Scripts\python.exe'
    return (Invoke-Checked $python (@($script:Portable)+$Arguments)|ConvertFrom-Json)
}
function Get-ReplacementFingerprint([string]$Database){return Invoke-ReplacementPortable @('fingerprint',$Database)}
function Export-ReplacementSnapshot([string]$Database,[string]$Archive) {
    [void](Invoke-ReplacementPortable @('export',$Database,$Archive,$script:Version))
    return Invoke-ReplacementPortable @('inspect',$Archive,$script:Version)
}
function Restore-ReplacementSnapshot([string]$Archive,[string]$Database) {
    [void](Invoke-ReplacementPortable @('restore',$Archive,$Database,$script:Version,'--overwrite'))
}
function Assert-LegacyReplacementReady($Legacy) {
    $info=Invoke-RestMethod -Uri ('http://127.0.0.1:'+$Legacy.Config.port+'/api/v1/info') -TimeoutSec 3
    if($info.version -ne $script:Version -or $info.data_dir -ine $Legacy.Config.data){throw 'Earlier API version/data identity differs; replacement refused.'}
    $pids=@(Get-LegacyNativeProcesses $Legacy|ForEach-Object ProcessId)
    $rows=@(Get-NetTCPConnection -LocalPort ([int]$Legacy.Config.port) -State Listen -ErrorAction SilentlyContinue)
    foreach($address in @($Legacy.Config.addresses)){
        $bound=@($rows|Where-Object {$_.LocalAddress -eq $address})
        if(-not $bound.Count -or @($bound|Where-Object {$_.OwningProcess -notin $pids}).Count){throw "Earlier listener identity differs at $address; no process will be killed."}
    }
    if(@($rows|Where-Object {$_.LocalAddress -in @('0.0.0.0','::') -and $_.OwningProcess -notin $pids}).Count){throw 'Foreign wildcard listener on the old port.'}
}
function Get-NativeReplacementPlan {
    $r=Get-ReplacementReceipt
    if($r -and $r.State -notin @('RolledBack')){throw "A replacement record already exists ($($r.State)). Use recovery/status instead of starting another transaction."}
    $new=Get-Config; if(-not $new){throw 'Install the new companion on an unused port and import/review inventory first.'}
    Assert-ReplacementNewConfig $new
    if(-not (Test-OwnedTask $new)){throw 'Use Install / repair to restore the new companion registration first.'}
    $legacy=Get-LegacyNativeContext
    if($legacy.Firewall -and (Get-LegacyFirewallRule ('SpoolmanNative-Migrated-'+$legacy.Config.port))){throw 'A migration firewall name is already occupied without a recoverable active transaction. No services were changed.'}
    if($legacy.Firewall -and -not (Get-LegacyIsAdministrator)){throw 'Replacement preserves a LAN firewall rule. Close this window and run the CMD as administrator using the same Windows account; no services have been changed.'}
    if([int]$new.port -eq [int]$legacy.Config.port){throw 'Old and new configured ports are already equal; diagnose ownership before replacement.'}
    if(-not $legacy.Running){throw 'Start the earlier installation first so its live version, inventory and endpoint can be verified.'}
    Assert-LegacyReplacementReady $legacy
    $api=Test-Api
    if($api){Assert-ReadyOwnership $new $api}else{if(@(Get-OwnedProcesses).Count){throw 'New startup is incomplete; finish it or stop it before replacement.'}; Test-PortAvailable ([int]$new.port) @($new.bind_addresses)}
    $oldDb=Join-Path $legacy.Config.data 'spoolman.db'; $newDb=Join-Path $new.data 'spoolman.db'
    Assert-ReplacementPlainPath $oldDb; Assert-ReplacementPlainPath $newDb
    if([IO.Path]::GetFullPath($oldDb) -ieq [IO.Path]::GetFullPath($newDb)){throw 'Replacement must use separate old/new database files.'}
    $oldPrint=Get-ReplacementFingerprint $oldDb; $newPrint=Get-ReplacementFingerprint $newDb
    return [pscustomobject]@{Legacy=$legacy;NewConfig=$new;OldInventory=$oldPrint;NewInventory=$newPrint;NewRunning=[bool]$api;NewMarkerExists=[bool](Test-Path -LiteralPath $script:Marker);NewStartup=[bool](Get-StartupEnabled);BootBefore=(Get-ReplacementBootStamp);LegacyConfigHash=(Get-FileHash -LiteralPath $legacy.ConfigPath -Algorithm SHA256).Hash;NewConfigHash=(Get-FileHash -LiteralPath $script:Config -Algorithm SHA256).Hash}
}
function Assert-ReplacementBackups($Receipt) {
    $dir=Get-ReplacementSession $Receipt
    foreach($name in @('old.zip','new.zip')){
        $path=Join-Path $dir $name; Assert-ReplacementPlainPath $path
        [void](Invoke-ReplacementPortable @('inspect',$path,$script:Version))
        $expected=if($name -eq 'old.zip'){$Receipt.OldBackupHash}else{$Receipt.NewBackupHash}
        if((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $expected){throw 'Replacement backup no longer matches the recorded verified bytes.'}
    }
}
function Invoke-ReplacementRollback {
    $lock=Enter-ReplacementLock
    try{Restore-ReplacementTransaction}finally{$lock.Dispose()}
}
function Restore-ReplacementTransaction {
    $r=Get-ReplacementReceipt; if(-not $r){throw 'No replacement receipt exists.'}
    if($r.State -in @('CleanedUp','CleanupStarted')){throw 'Old runtime was retired; automatic rollback is no longer available. Inventory backups are retained.'}
    if($r.State -eq 'RolledBack'){return 'Already rolled back.'}
    $dir=Get-ReplacementSession $r
    # Do not silently discard prints/edits made after a successful or interrupted activation.
    if($r.NewDataModified -and $r.State -in @('Committed','Starting','RollbackBlocked')){
        $now=Get-ReplacementFingerprint (Join-Path $script:Data 'spoolman.db')
        if($r.ExpectedInventory -and $now.inventory_digest -ne $r.ExpectedInventory.inventory_digest){
            $safe=Join-Path $dir ('changed-inventory-'+[guid]::NewGuid().ToString('N')+'.zip')
            [void](Export-ReplacementSnapshot (Join-Path $script:Data 'spoolman.db') $safe)
            throw "Inventory changed after activation. Current inventory was backed up to $safe. Automatic rollback is refused until the authoritative inventory is chosen; nothing was stopped or overwritten."
        }
    }
    $savedCancel=$script:OperationCancelRequested; $script:OperationCancelRequested=$false
    Save-ReplacementReceipt $r 'RollingBack'
    try{
        Stop-OwnedRuntime
        if(@(Get-OwnedProcesses).Count){throw 'New workers remain active; rollback cannot replace files or start the old service.'}
        if($r.NewDataModified){Assert-ReplacementBackups $r; Restore-ReplacementSnapshot (Join-Path $dir 'new.zip') (Join-Path $script:Data 'spoolman.db')}
        if($r.ConfigChanged){Write-ReplacementJson $script:Config $r.NewConfig}
        if($r.NewRule){Remove-ReplacementFirewall ([string]$r.NewRule) ([string]$r.NewConfig.base_python) ([int]$r.Legacy.Config.port); $r.NewRule=$null}
        Set-StartupEnabled ([bool]$r.NewStartup)|Out-Null
        Restore-LegacyNative $r.Legacy
        if($r.Legacy.Running){Assert-LegacyReplacementReady $r.Legacy}
        if($r.NewRunning){[void](Start-OwnedRuntime)}elseif($r.NewMarkerExists){Set-Content -LiteralPath $script:Marker -Value 'enabled' -Encoding ASCII}
        Save-ReplacementReceipt $r 'RolledBack'
        return 'Rollback complete. Both pre-migration configurations/inventories and original running/startup states are retained.'
    }catch{$r.RollbackMessage=$_.Exception.Message; Save-ReplacementReceipt $r 'RollbackBlocked'; throw "Rollback needs attention: $($r.RollbackMessage). Recovery files remain at $dir. No force kills were attempted."}finally{$script:OperationCancelRequested=$savedCancel}
}
function Start-NativeReplacement($Plan,[ValidateSet('Old','New')][string]$Inventory,[switch]$PrinterIdle) {
    if(-not $PrinterIdle){throw 'Confirm the printer is idle before replacement.'}
    $lock=Enter-ReplacementLock
    try{
        $existing=Get-ReplacementReceipt
        if($existing -and $existing.State -ne 'RolledBack'){throw 'An existing replacement must be recovered or reviewed first.'}
        $fresh=Get-NativeReplacementPlan
        if($fresh.LegacyConfigHash -ne $Plan.LegacyConfigHash -or $fresh.NewConfigHash -ne $Plan.NewConfigHash -or $fresh.OldInventory.digest -ne $Plan.OldInventory.digest -or $fresh.NewInventory.digest -ne $Plan.NewInventory.digest){throw 'Inventory/config changed since review. Review again; nothing has been stopped.'}
        $r=[pscustomobject]@{Format='spoolman-native-replacement-v1';Id=[guid]::NewGuid().ToString('N');Owner=(Get-CurrentUserSid);State='Preparing';Legacy=$fresh.Legacy;NewConfig=$fresh.NewConfig;NewStartup=$fresh.NewStartup;NewRunning=$fresh.NewRunning;NewMarkerExists=$fresh.NewMarkerExists;BootBefore=$fresh.BootBefore;LegacyConfigHash=$fresh.LegacyConfigHash;Chosen=$Inventory;OldInventory=$fresh.OldInventory;NewInventory=$fresh.NewInventory;ExpectedInventory=$null;OldBackupHash=$null;NewBackupHash=$null;NewDataModified=$false;ConfigChanged=$false;NewRule=$null;IntegrationConfirmed=$false;Failure=$null;RollbackMessage=$null;UpdatedUtc=''}
        $dir=Get-ReplacementSession $r; New-Item -ItemType Directory -Force -Path $dir|Out-Null
        Write-ReplacementJson (Join-Path $dir 'old-config.json') $r.Legacy.Config
        Write-ReplacementJson (Join-Path $dir 'new-config.json') $r.NewConfig
        [IO.File]::WriteAllText((Join-Path $dir 'old-task.xml'),[string]$r.Legacy.TaskXml)
        [IO.File]::WriteAllText((Join-Path $dir 'new-task.xml'),[string](Export-ScheduledTask -TaskName $script:TaskName))
        Write-ReplacementJson (Join-Path $dir 'old-firewall.json') $r.Legacy.Firewall
        Save-ReplacementReceipt $r 'Preparing'
        try{
            Stop-OwnedRuntime
            Stop-LegacyNative $r.Legacy
            if(@(Get-OwnedProcesses).Count -or @(Get-LegacyNativeProcesses $r.Legacy).Count){throw 'Workers remain; no database replacement is allowed.'}
            Test-PortAvailable ([int]$r.Legacy.Config.port) @($r.Legacy.Config.addresses)
            Save-ReplacementReceipt $r 'Stopped'
            $oldDb=Join-Path $r.Legacy.Config.data 'spoolman.db'; $newDb=Join-Path $script:Data 'spoolman.db'
            [void](Export-ReplacementSnapshot $oldDb (Join-Path $dir 'old.zip')); $r.OldBackupHash=(Get-FileHash -LiteralPath (Join-Path $dir 'old.zip') -Algorithm SHA256).Hash
            [void](Export-ReplacementSnapshot $newDb (Join-Path $dir 'new.zip')); $r.NewBackupHash=(Get-FileHash -LiteralPath (Join-Path $dir 'new.zip') -Algorithm SHA256).Hash
            Assert-ReplacementBackups $r
            $oldNow=Get-ReplacementFingerprint $oldDb; $newNow=Get-ReplacementFingerprint $newDb
            if($oldNow.digest -ne $r.OldInventory.digest -or $newNow.digest -ne $r.NewInventory.digest){throw 'Inventory changed during review/stop. Both snapshots are preserved; review again after rollback.'}
            $r.ExpectedInventory=if($Inventory -eq 'Old'){$oldNow}else{$newNow}
            Save-ReplacementReceipt $r 'BackedUp'
            if($r.Legacy.Firewall){$r.NewRule='SpoolmanNative-Migrated-'+$r.Legacy.Config.port}
            Save-ReplacementReceipt $r 'CreatingFirewall'
            $r.NewRule=New-ReplacementFirewall $r.Legacy ([string]$r.NewConfig.base_python)
            Save-ReplacementReceipt $r 'Restoring'
            $r.NewDataModified=$true; Save-ReplacementReceipt $r 'Restoring'
            $selected=if($Inventory -eq 'Old'){'old.zip'}else{'new.zip'}
            Restore-ReplacementSnapshot (Join-Path $dir $selected) $newDb
            $newConfig=$r.NewConfig|ConvertTo-Json -Depth 20|ConvertFrom-Json
            $newConfig.port=[int]$r.Legacy.Config.port; $newConfig.bind_addresses=@($r.Legacy.Config.addresses)
            $origin=$r.Legacy.Config.env.PSObject.Properties['SPOOLMAN_CORS_ORIGIN']; $newConfig.cors_origin=if($origin){[string]$origin.Value}else{$null}
            $newConfig.firewall_rule=$r.NewRule
            $r.ConfigChanged=$true; Save-ReplacementReceipt $r 'Configuring'
            Write-ReplacementJson $script:Config $newConfig
            Save-ReplacementReceipt $r 'Starting'
            $api=Start-OwnedRuntime; Assert-ReadyOwnership $newConfig $api
            $actual=Get-ReplacementFingerprint $newDb
            if($actual.inventory_digest -ne $r.ExpectedInventory.inventory_digest){throw 'Selected inventory IDs/content/weights differ after activation.'}
            if(@(Get-LegacyNativeProcesses $r.Legacy).Count){throw 'An earlier worker reappeared; cutover refused.'}
            Save-ReplacementReceipt $r 'Committed'
            return "Replacement complete. Existing endpoint preserved on port $($newConfig.port). Old installation is stopped/disabled, not deleted. Backups and rollback: $dir. Test integrations, reboot, then validate before cleanup."
        }catch{
            $failure=$_.Exception.Message; $r.Failure=$failure; Save-ReplacementReceipt $r $r.State
            try{$rollback=Restore-ReplacementTransaction}catch{throw "Replacement failed: $failure`r`n$($_.Exception.Message)"}
            throw "Replacement failed: $failure`r`n$rollback"
        }
    }finally{$lock.Dispose()}
}
function Confirm-NativeReplacement([switch]$IntegrationConfirmed) {
    if(-not $IntegrationConfirmed){throw 'Confirm real printer/Fluidd integration after testing it.'}
    $r=Get-ReplacementReceipt; if(-not $r -or $r.State -ne 'Committed'){throw 'Only a committed replacement can be validated.'}
    if(([DateTimeOffset](Get-ReplacementBootStamp)).UtcDateTime -le ([DateTimeOffset]$r.BootBefore).UtcDateTime){throw 'Restart Windows and sign in, then verify the integrations before validating cleanup.'}
    $c=Get-Config; $api=Test-Api; if(-not $api){throw 'New installation is not running after reboot.'}; Assert-ReadyOwnership $c $api
    if([int]$c.port -ne [int]$r.Legacy.Config.port){throw 'The preserved endpoint changed.'}
    Assert-ReplacementBackups $r
    $r.IntegrationConfirmed=$true; Save-ReplacementReceipt $r 'Committed'
    return 'Post-reboot readiness verified and owner integration confirmation recorded. Optional cleanup is now available.'
}
function Clear-NativeReplacementLegacy {
    $lock=Enter-ReplacementLock
    try{
        $r=Get-ReplacementReceipt
        if(-not $r -or $r.State -notin @('Committed','CleanupStarted') -or -not $r.IntegrationConfirmed){throw 'Cleanup requires committed migration, post-reboot validation and explicit integration confirmation.'}
        if(([DateTimeOffset](Get-ReplacementBootStamp)).UtcDateTime -le ([DateTimeOffset]$r.BootBefore).UtcDateTime){throw 'No later Windows boot was observed.'}
        $c=Get-Config; $api=Test-Api; if(-not $api){throw 'New service must be healthy before cleanup.'}; Assert-ReadyOwnership $c $api
        Assert-ReplacementBackups $r
        $dir=Get-ReplacementSession $r
        [void](Export-ReplacementSnapshot (Join-Path $script:Data 'spoolman.db') (Join-Path $dir ('before-cleanup-'+[guid]::NewGuid().ToString('N')+'.zip')))
        # Journal BEFORE destructive cleanup: rollback is no longer promised after this boundary.
        Save-ReplacementReceipt $r 'CleanupStarted'
        try{$result=Remove-LegacyNativeRuntime $r.Legacy; Save-ReplacementReceipt $r 'CleanedUp'; $details=if($result -and $result.PSObject.Properties['RetainedData']){"Old runtime removed: $($result.Removed -join ', '). Original data retained at $($result.RetainedData)."}else{[string]$result}; return "$details`r`nInventory backups remain at $dir. Automatic old-runtime rollback is no longer available."}
        catch{throw "Cleanup interrupted: $($_.Exception.Message). Do not use rollback after cleanup started; retained backup/config/logs remain at $dir."}
    }finally{$lock.Dispose()}
}
