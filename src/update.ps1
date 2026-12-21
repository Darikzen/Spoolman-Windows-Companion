# Explicit update journal. All paths are fixed owned paths; intent is durable BEFORE each mutation.
function Get-SpoolmanUpdatePaths([string]$Id) {
    $session=Join-Path (Join-Path $script:Root 'updates') $Id
    return @{Session=$session;OldApp=(Join-Path $session 'old-upstream');OldVenv=(Join-Path $session 'old-venv');NewApp=(Join-Path $script:App 'upstream');NewVenv=(Join-Path $script:Root '.venv');DbBackup=(Join-Path $session 'before.zip');StagedApp=(Join-Path $session 'staged-upstream');StagedVenv=(Join-Path $session 'staged-venv');FailedApp=(Join-Path $session 'failed-upstream');FailedVenv=(Join-Path $session 'failed-venv')}
}
function Get-SpoolmanUpdateReceipt {
    $p=Join-Path $script:Root 'update-receipt.json'
    if(-not (Test-Path -LiteralPath $p)){return $null}
    Assert-ReplacementPlainPath $p
    if((Get-Item -LiteralPath $p).Length -gt 1048576){throw 'Update receipt too large.'}
    $r=Get-Content -LiteralPath $p -Raw -Encoding UTF8|ConvertFrom-Json
    if($r.Format -ne 'spoolman-update-v2' -or $r.Owner -ne (Get-CurrentUserSid) -or $r.Id -cnotmatch '^[a-f0-9]{32}$'){throw 'Invalid update receipt identity.'}
    if($r.State -notin @('Stopping','BackingUp','MoveOldApp','MoveOldVenv','InstallApp','InstallVenv','WriteConfig','Starting','Verifying','Committing','Committed','RollingBack','RolledBack')){throw 'Invalid update recovery state.'}
    $paths=Get-SpoolmanUpdatePaths $r.Id
    foreach($key in $paths.Keys){
        if([IO.Path]::GetFullPath([string]$r.$key) -ine [IO.Path]::GetFullPath($paths[$key])){throw ('Unsafe update receipt path: '+$key)}
        Assert-ReplacementPlainPath $paths[$key]
    }
    if($r.OldConfig.owner_sid -ne (Get-CurrentUserSid) -or $r.OldConfig.app -ine $paths.NewApp -or $r.OldConfig.data -ine $script:Data){throw 'Update original configuration ownership differs.'}
    foreach($name in @('BackupReady','DbMayChange','AppRestoreIntent','VenvRestoreIntent','WasRunning')){if($r.$name -isnot [bool]){throw 'Invalid recovery flag.'}}
    return $r
}
function Save-SpoolmanUpdateReceipt($Receipt){Write-ReplacementJson (Join-Path $script:Root 'update-receipt.json') $Receipt}
function Set-SpoolmanUpdatePhase($Receipt,[string]$Phase){$Receipt.State=$Phase;Save-SpoolmanUpdateReceipt $Receipt}
function Get-SpoolmanUpdateFingerprint([string]$Database,[string]$Python=(Join-Path $script:Root '.venv\Scripts\python.exe')){return Invoke-Checked $Python @($script:Portable,'fingerprint',$Database)|ConvertFrom-Json}
function Assert-SpoolmanUpdateStopped {
    if(@(Get-OwnedProcesses).Count -or (Test-Api)){throw 'Runtime/API still active; refusing application/database replacement.'}
}
function Move-SpoolmanUpdateDirectory([string]$Source,[string]$Destination) {
    Assert-ReplacementPlainPath $Source;Assert-ReplacementPlainPath $Destination
    if(Test-Path -LiteralPath $Destination){throw ('Update destination already exists: '+$Destination)}
    [IO.Directory]::Move($Source,$Destination)
}
function Invoke-SpoolmanUpdate([Parameter(Mandatory=$true)]$Release,[switch]$PrinterIdle) {
    if(-not $PrinterIdle){throw 'Explicit printer-idle/no-edit confirmation is required.'}
    $lock=Enter-ReplacementLock
    try{
        $prior=Get-SpoolmanUpdateReceipt
        if($prior -and $prior.State -notin @('Committed','RolledBack')){throw 'An unfinished update exists; recover through Update Spoolman first.'}
        $replacement=Get-ReplacementReceipt
        if($replacement -and $replacement.State -notin @('Committed','RolledBack','CleanedUp')){throw 'An unfinished replacement must be recovered before updating.'}
        $cfg=Get-Config;if(-not $cfg -or -not (Test-OwnedTask $cfg)){throw 'An exact owned installation/task is required; foreign or missing task refused.'}
        if([string]$Release.Version -notmatch '^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$'){throw 'Invalid target version.'}
        if([version]$Release.Version -le [version]$cfg.version){if([version]$Release.Version -eq [version]$cfg.version){return 'Already at selected version; no runtime changes made.'};throw 'Downgrade refused: a newer database cannot be paired blindly with older code.'}
        $api=Test-Api;if($api){Assert-ReadyOwnership $cfg $api}
        $id=[guid]::NewGuid().ToString('N');$paths=Get-SpoolmanUpdatePaths $id
        foreach($p in $paths.Values){Assert-ReplacementPlainPath $p}
        New-Item -ItemType Directory -Force -Path $paths.Session|Out-Null
        $payload=Prepare-SpoolmanUpdatePayload -Release $Release -Session $paths.Session -Config $cfg
        foreach($pair in @(@('Upstream','StagedApp'),@('Venv','StagedVenv'))){
            if([IO.Path]::GetFullPath([string]$payload.($pair[0])) -ine [IO.Path]::GetFullPath($paths[$pair[1]]) -or -not (Test-Path -LiteralPath $paths[$pair[1]] -PathType Container)){throw 'Prepared runtime outside expected update session.'}
            Assert-ReplacementPlainPath $paths[$pair[1]]
        }
        if([string]$payload.BasePython -ine [string]$cfg.base_python){throw 'Update cannot change base interpreter/firewall ownership.'}
        if(-not (Test-OwnedTask (Get-Config))){throw 'Task ownership changed during staging.'}
        $oldConfig=$cfg|ConvertTo-Json -Depth 30|ConvertFrom-Json
        $values=@{Format='spoolman-update-v2';Owner=(Get-CurrentUserSid);Id=$id;State='Stopping';ForwardPhase='';Version=[string]$Release.Version;OldVersion=[string]$cfg.version;OldConfig=$oldConfig;WasRunning=(@(Get-OwnedProcesses).Count -gt 0);BackupReady=$false;DbMayChange=$false;AppRestoreIntent=$false;VenvRestoreIntent=$false;Fingerprint=$null;BackupSha256=''}
        foreach($key in $paths.Keys){$values[$key]=$paths[$key]};$r=[pscustomobject]$values
        Save-SpoolmanUpdateReceipt $r
        try{
            Write-SetupStage 'Update' ('Staged '+$Release.Version+'; stopping owned runtime for a final inventory snapshot.')
            Stop-OwnedRuntime;Assert-SpoolmanUpdateStopped
            Set-SpoolmanUpdatePhase $r 'BackingUp'
            $db=Join-Path $script:Data 'spoolman.db';Assert-ReplacementPlainPath $db
            $r.Fingerprint=Get-SpoolmanUpdateFingerprint $db $oldConfig.base_python
            [void](Invoke-Checked $oldConfig.base_python @($script:Portable,'export',$db,$r.DbBackup,$r.OldVersion))
            $verified=Invoke-Checked $oldConfig.base_python @($script:Portable,'inspect',$r.DbBackup,$r.OldVersion)|ConvertFrom-Json
            if(-not $verified.sha256){throw 'Inventory backup verification failed.'}
            $r.BackupSha256=(Get-FileHash -LiteralPath $r.DbBackup -Algorithm SHA256).Hash;$r.BackupReady=$true;Save-SpoolmanUpdateReceipt $r
            Set-SpoolmanUpdatePhase $r 'MoveOldApp';Move-SpoolmanUpdateDirectory $r.NewApp $r.OldApp
            Set-SpoolmanUpdatePhase $r 'MoveOldVenv';Move-SpoolmanUpdateDirectory $r.NewVenv $r.OldVenv
            Set-SpoolmanUpdatePhase $r 'InstallApp';Move-SpoolmanUpdateDirectory $r.StagedApp $r.NewApp
            Set-SpoolmanUpdatePhase $r 'InstallVenv';Move-SpoolmanUpdateDirectory $r.StagedVenv $r.NewVenv
            Set-SpoolmanUpdatePhase $r 'WriteConfig';$cfg.version=[string]$Release.Version
            # Record verified release provenance when supported by the selected-release resolver.
            foreach($pair in @(@('release_tag','Tag'),@('release_sha256','Sha256'))){if($Release.PSObject.Properties[$pair[1]]){$cfg|Add-Member -NotePropertyName $pair[0] -NotePropertyValue $Release.($pair[1]) -Force}}
            Write-ReplacementJson $script:Config $cfg
            $r.DbMayChange=$true;Set-SpoolmanUpdatePhase $r 'Starting'
            $api=Start-OwnedRuntime
            if(-not $api -or $api.version -ne $r.Version -or $api.data_dir -ine $cfg.data){throw 'Updated API version/data identity differs.'}
            Assert-ReadyOwnership $cfg $api;Set-SpoolmanUpdatePhase $r 'Verifying'
            $after=Get-SpoolmanUpdateFingerprint $db $oldConfig.base_python
            if(($r.Fingerprint.spools|ConvertTo-Json -Compress) -cne ($after.spools|ConvertTo-Json -Compress)){throw 'Spool IDs/weights changed; restoring the verified pre-update snapshot.'}
            if(-not $r.WasRunning){Stop-OwnedRuntime;Assert-SpoolmanUpdateStopped}
            Set-SpoolmanUpdatePhase $r 'Committing';Set-SpoolmanUpdatePhase $r 'Committed'
            return ('Updated Spoolman to '+$r.Version+'. Original runtime state/settings retained; verified backup and previous runtime remain at '+$r.Session)
        }catch{
            $why=$_.Exception.Message
            try{[void](Restore-SpoolmanUpdateCore)}catch{throw ('Update failed: '+$why+'. Recovery incomplete: '+$_.Exception.Message+'. Retained recovery session: '+$r.Session)}
            throw ('Update failed and rolled back: '+$why)
        }
    }finally{$lock.Dispose()}
}
function Restore-SpoolmanUpdateCore {
    $r=Get-SpoolmanUpdateReceipt;if(-not $r){throw 'No update recovery receipt.'}
    if($r.State -eq 'RolledBack'){return 'Update already rolled back.'}
    if($r.State -eq 'Committed'){throw 'Committed updates cannot be blindly rolled back after normal inventory use.'}
    $cfg=Get-Config;if(-not (Test-OwnedTask $cfg)){throw 'Cannot recover an installation with foreign/missing task ownership.'}
    # Stop and prove quiescence BEFORE restoring config, files OR SQLite.
    Stop-OwnedRuntime;Assert-SpoolmanUpdateStopped
    if($r.DbMayChange){
        if(-not $r.BackupReady -or -not (Test-Path -LiteralPath $r.DbBackup) -or (Get-FileHash -LiteralPath $r.DbBackup -Algorithm SHA256).Hash -cne $r.BackupSha256){throw 'Verified recovery backup missing/changed; no restoration attempted.'}
        [void](Invoke-Checked $r.OldConfig.base_python @($script:Portable,'inspect',$r.DbBackup,$r.OldVersion))
    }
    if($r.State -ne 'RollingBack'){$r.ForwardPhase=$r.State}
    $forwardPhase=[string]$r.ForwardPhase;Set-SpoolmanUpdatePhase $r 'RollingBack'
    foreach($kind in @('App','Venv')){
        $live=[string]$r.('New'+$kind);$old=[string]$r.('Old'+$kind);$failed=[string]$r.('Failed'+$kind);$intent=$kind+'RestoreIntent'
        $wasRestoring=[bool]$r.$intent;$r.$intent=$true;Save-SpoolmanUpdateReceipt $r
        if(Test-Path -LiteralPath $old){
            if(Test-Path -LiteralPath $live){Move-SpoolmanUpdateDirectory $live $failed}
            Move-SpoolmanUpdateDirectory $old $live
        }elseif(-not (Test-Path -LiteralPath $live)) {throw ('Original '+$kind+' and live directory both missing; evidence retained.')}
        elseif(-not $wasRestoring){
            $notMoved=if($kind -eq 'App'){$forwardPhase -in @('Stopping','BackingUp','MoveOldApp')}else{$forwardPhase -in @('Stopping','BackingUp','MoveOldApp','MoveOldVenv')}
            if(-not $notMoved){throw ('Expected original '+$kind+' backup is missing; refusing to guess.')}
        }
    }
    Write-ReplacementJson $script:Config $r.OldConfig
    if($r.DbMayChange){
        Assert-SpoolmanUpdateStopped
        [void](Invoke-Checked $r.OldConfig.base_python @($script:Portable,'restore',$r.DbBackup,(Join-Path $script:Data 'spoolman.db'),$r.OldVersion,'--overwrite'))
        $restored=Get-SpoolmanUpdateFingerprint (Join-Path $script:Data 'spoolman.db') $r.OldConfig.base_python
        if($restored.digest -cne $r.Fingerprint.digest){throw 'Restored inventory fingerprint differs; recovery evidence retained.'}
    }
    if($r.WasRunning){$api=Start-OwnedRuntime;Assert-ReadyOwnership $r.OldConfig $api}
    Set-SpoolmanUpdatePhase $r 'RolledBack'
    return 'Original application, environment, configuration, inventory and running/stopped state restored.'
}
function Restore-SpoolmanUpdate {
    $lock=Enter-ReplacementLock
    try{return Restore-SpoolmanUpdateCore}finally{$lock.Dispose()}
}
