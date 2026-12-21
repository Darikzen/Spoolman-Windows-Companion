# Focused replacement/recovery window. Button callbacks access controls through sender.FindForm().Tag.
function Get-ReplacementSummary($Plan) {
    $same=$Plan.OldInventory.inventory_digest -eq $Plan.NewInventory.inventory_digest
    return "Earlier installation: $($Plan.Legacy.Root)`r`nOld inventory: $($Plan.Legacy.Config.data)`r`nNew inventory: $($Plan.NewConfig.data)`r`n`r`nEndpoint preserved: $($Plan.Legacy.Config.addresses -join ', ') : $($Plan.Legacy.Config.port)`r`nBrowser origin is inherited; you do not need to enter the printer URL again.`r`nNew sign-in startup retained: $($Plan.NewStartup)`r`n`r`nInventory contents identical: $same`r`nOLD spool IDs/weights:`r`n$($Plan.OldInventory.spools|Format-Table -AutoSize|Out-String)`r`nNEW spool IDs/weights:`r`n$($Plan.NewInventory.spools|Format-Table -AutoSize|Out-String)`r`nChoose explicitly which inventory to keep. Both get verified backups. No integration URL changes are needed."
}
function Sync-ReplacementMainFields {
    $c=Get-Config
    $port=Get-Variable -Name portBox -Scope Script -ErrorAction SilentlyContinue
    if($c -and $port){$port.Value.Text=[string]$c.port; $port.Value.ReadOnly=$true}
    if($c){
        foreach($pair in @(@('lanBox',(@($c.bind_addresses).Count -gt 1)),@('urlBox',[string]$c.cors_origin),@('originBox',[string]$c.cors_origin))){
            $v=Get-Variable -Name $pair[0] -Scope Script -ErrorAction SilentlyContinue
            if($v){if($pair[0] -eq 'lanBox'){$v.Value.Checked=[bool]$pair[1]}else{$v.Value.Text=[string]$pair[1]}}
        }
        $local=Get-Variable -Name localBox -Scope Script -ErrorAction SilentlyContinue
        if($local -and @($c.bind_addresses).Count -gt 1){if($local.Value.Items -notcontains $c.bind_addresses[1]){[void]$local.Value.Items.Add($c.bind_addresses[1])}; $local.Value.SelectedItem=$c.bind_addresses[1]}
        $banner=Get-Variable -Name CompletionBanner -Scope Script -ErrorAction SilentlyContinue
        if($banner){$banner.Value.Text='Current installation: port '+$c.port+'. Network settings loaded from saved configuration.'}
    }
    Update-StartupButton
    Update-ExportSources
}
function Update-ReplacementButtons($State) {
    $r=Get-ReplacementReceipt
    foreach($button in $State.Buttons){
        $ready=-not $State.Busy
        switch($button.Name){
            'Migrate' {$ready=$ready -and $null -ne $State.Plan -and $State.Source.SelectedIndex -ge 0 -and $State.Idle.Checked -and (-not $r -or $r.State -eq 'RolledBack')}
            'Rollback' {$ready=$ready -and $null -ne $r -and $r.State -notin @('RolledBack','CleanupStarted','CleanedUp')}
            'Validate' {$ready=$ready -and $null -ne $r -and $r.State -eq 'Committed' -and $State.Checked.Checked}
            'Cleanup' {$ready=$ready -and $null -ne $r -and $r.State -in @('Committed','CleanupStarted') -and $r.IntegrationConfirmed -and $State.Checked.Checked}
        }
        $button.Enabled=$ready
    }
}
function Show-NativeReplacementWindow {
    $window=New-Object Windows.Forms.Form
    $window.Text='Replace existing Spoolman installation'; $window.StartPosition='CenterParent'; $window.Size=New-Object Drawing.Size(820,680); $window.MinimumSize=New-Object Drawing.Size(800,650); $window.AutoScroll=$true
    $window.Font=New-Object Drawing.Font('Segoe UI',9)
    $title=New-Object Windows.Forms.Label; $title.Text='Review -> choose inventory -> back up and switch -> test/reboot -> optional cleanup'; $title.Location=New-Object Drawing.Point(18,15); $title.Size=New-Object Drawing.Size(765,40); $window.Controls.Add($title)
    $report=New-Object Windows.Forms.TextBox; $report.Location=New-Object Drawing.Point(18,62); $report.Size=New-Object Drawing.Size(765,365); $report.Multiline=$true; $report.ReadOnly=$true; $report.ScrollBars='Both'; $report.WordWrap=$false; $window.Controls.Add($report)
    $source=New-Object Windows.Forms.ComboBox; $source.Location=New-Object Drawing.Point(18,441); $source.Size=New-Object Drawing.Size(765,26); $source.DropDownStyle='DropDownList'; $source.Items.AddRange([object[]]@('Keep earlier installation inventory','Keep the already imported / edited new inventory')); $source.SelectedIndex=-1; $window.Controls.Add($source)
    $idle=New-Object Windows.Forms.CheckBox; $idle.Text='The printer is idle. No prints or inventory edits until replacement finishes.'; $idle.Location=New-Object Drawing.Point(18,477); $idle.Size=New-Object Drawing.Size(765,25); $window.Controls.Add($idle)
    $checked=New-Object Windows.Forms.CheckBox; $checked.Text='After restarting Windows I tested the printer, Fluidd and slicer integration successfully.'; $checked.Location=New-Object Drawing.Point(18,509); $checked.Size=New-Object Drawing.Size(765,25); $window.Controls.Add($checked)
    $state=[pscustomobject]@{Plan=$null;Report=$report;Source=$source;Idle=$idle;Checked=$checked;Busy=$false;Buttons=(New-Object Collections.ArrayList)}
    $window.Tag=$state
    $index=0
    foreach($spec in @(@('Review','Detect / review'),@('Migrate','Back up and replace'),@('Rollback','Roll back'),@('Validate','Validate after reboot'),@('Cleanup','Clean up old runtime'))){
        $button=New-Object Windows.Forms.Button; $button.Name=$spec[0]; $button.Text=$spec[1]; $button.Location=New-Object Drawing.Point((18+($index%3)*255),(551+[int][Math]::Floor($index/3)*36)); $button.Size=New-Object Drawing.Size(245,30); $window.Controls.Add($button); [void]$state.Buttons.Add($button); $index++
        $button.Add_Click({
            param($sender,$eventArgs)
            $w=$sender.FindForm(); $s=$w.Tag
            if($s.Busy){return}; $s.Busy=$true; $script:OperationCancelRequested=$false
            foreach($b in $s.Buttons){$b.Enabled=$false}
            $w.UseWaitCursor=$true
            try{
                switch($sender.Name){
                    'Review' {
                        $r=Get-ReplacementReceipt
                        if($r -and $r.State -ne 'RolledBack'){$s.Report.Text="Recorded replacement state: $($r.State)`r`nRecovery folder: $(Get-ReplacementSession $r)`r`n`r`nCommitted: test integrations, restart Windows, then validate.`r`nInterrupted: use Roll back before other changes.`r`nCleanupStarted/CleanedUp: automatic rollback is no longer available; backups remain."}
                        else{$s.Plan=Get-NativeReplacementPlan; $s.Report.Text=Get-ReplacementSummary $s.Plan}
                    }
                    'Migrate' {
                        if(-not $s.Plan){throw 'Use Detect / review first.'}
                        if($s.Source.SelectedIndex -lt 0){throw 'Choose which inventory to keep; there is no silent default.'}
                        if(-not $s.Idle.Checked){throw 'Confirm the printer is idle.'}
                        $choice=if($s.Source.SelectedIndex -eq 0){'Old'}else{'New'}
                        if([Windows.Forms.MessageBox]::Show('Stop both instances, back up both inventories and take over the earlier address/port? The earlier runtime will remain available for rollback.','Confirm replacement','YesNo','Warning') -ne 'Yes'){break}
                        $s.Report.Text=Start-NativeReplacement $s.Plan $choice -PrinterIdle
                        Sync-ReplacementMainFields
                        [Windows.Forms.MessageBox]::Show('Replacement complete. Existing address and port preserved. Test integrations and restart Windows before optional cleanup.','Replacement complete','OK','Information')|Out-Null
                    }
                    'Rollback' {
                        if([Windows.Forms.MessageBox]::Show('Restore pre-migration configurations and inventories? If inventory changed after activation, rollback will preserve a current backup and refuse automatic overwrite.','Confirm rollback','YesNo','Warning') -ne 'Yes'){break}
                        $s.Report.Text=Invoke-ReplacementRollback; $s.Plan=$null; Sync-ReplacementMainFields
                    }
                    'Validate' {$s.Report.Text=Confirm-NativeReplacement -IntegrationConfirmed:$s.Checked.Checked}
                    'Cleanup' {
                        if(-not $s.Checked.Checked){throw 'Confirm integration testing after reboot first.'}
                        if([Windows.Forms.MessageBox]::Show('Remove only the verified earlier runtime/task/obsolete rule? Inventory backups, original data and config/log receipts are retained. Automatic old-runtime rollback will no longer be available.','Confirm old-runtime cleanup','YesNo','Warning') -ne 'Yes'){break}
                        $s.Report.Text=Clear-NativeReplacementLegacy
                    }
                }
            }catch{$s.Report.AppendText("`r`nERROR: "+$_.Exception.Message); [Windows.Forms.MessageBox]::Show($_.Exception.Message,'Replacement needs attention','OK','Error')|Out-Null}
            finally{$w.UseWaitCursor=$false; $s.Busy=$false; try{Update-ReplacementButtons $s}catch{$s.Report.AppendText("`r`nRecovery validation: "+$_.Exception.Message)}}
        })
    }
    $cancel=New-Object Windows.Forms.Button; $cancel.Text='Cancel safely'; $cancel.Location=New-Object Drawing.Point(528,587); $cancel.Size=New-Object Drawing.Size(245,30); $window.Controls.Add($cancel)
    $cancel.Add_Click({param($sender,$e) $script:OperationCancelRequested=$true; $sender.FindForm().Tag.Report.AppendText("`r`nCancellation requested. The current native phase and required rollback must finish safely.")})
    $window.Add_FormClosing({param($sender,$e) if($sender.Tag.Busy){$e.Cancel=$true; $script:OperationCancelRequested=$true; $sender.Tag.Report.AppendText("`r`nWaiting for safe cancellation/recovery. Close again after it finishes.")}})
    $r=Get-ReplacementReceipt
    if($r -and $r.State -ne 'RolledBack'){$report.Text="Recorded replacement state: $($r.State). Use Detect / review for recovery/status. Backups: $(Get-ReplacementSession $r)"}
    else{$report.Text='Supported: earlier native Windows installation into this installed companion. Docker/WSL/unrecognised layouts are not automatically removed. Detect / review makes no service changes. LAN permissions may require this same account to run the installer as administrator.'}
    $palette=Get-SpoolmanThemePalette -Mode ([string]$themeBox.SelectedItem) -SystemDark (Get-SpoolmanSystemDark) -HighContrast ([Windows.Forms.SystemInformation]::HighContrast)
    Set-SpoolmanControlTheme -Control $window -Palette $palette; Set-SpoolmanWindowFrame -Form $window -Palette $palette
    $source.Add_SelectedIndexChanged({param($sender,$e) Update-ReplacementButtons ($sender.FindForm().Tag)})
    $idle.Add_CheckedChanged({param($sender,$e) Update-ReplacementButtons ($sender.FindForm().Tag)})
    $checked.Add_CheckedChanged({param($sender,$e) Update-ReplacementButtons ($sender.FindForm().Tag)})
    Update-ReplacementButtons $state
    $script:ReplacementReport=$report
    try{[void]$window.ShowDialog($form)}finally{$script:ReplacementReport=$null; $window.Dispose()}
    return 'Replacement window closed. See its recorded state in replacement/receipt.json and setup.log.'
}
