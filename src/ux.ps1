# Native task-based navigation. Reparents existing controls; never changes runtime settings.
function New-SpoolmanUiContainer([string]$Kind) {return New-Object ('Windows.Forms.'+$Kind)}
function Set-SpoolmanUiBox($Control,[int]$X,[int]$Y,[int]$Width,[int]$Height,[string]$Anchor='Top, Left') {
    $Control.Location=New-Object Drawing.Point($X,$Y);$Control.Size=New-Object Drawing.Size($Width,$Height);$Control.Anchor=$Anchor
}
function Add-SpoolmanUiText($Parent,[string]$Text,[int]$Y,[int]$Height) {
    $label=New-SpoolmanUiContainer 'Label';$label.Text=$Text;$label.AccessibleName=$Text
    Set-SpoolmanUiBox $label 16 $Y 744 $Height 'Top, Left, Right';$Parent.Controls.Add($label);return $label
}
function Get-SpoolmanHomeMessage([bool]$Installed,[string]$Endpoint,[string]$ServiceState,[bool]$Startup,[bool]$LegacyDetected,[string]$RecoveryState) {
    if($RecoveryState -and $RecoveryState -notin @('Committed','RolledBack','CleanedUp')){return "Recovery needs attention ($RecoveryState). Open Migration & recovery to continue safely. Do not start another migration."}
    if(-not $Installed){
        if($LegacyDetected){return 'Earlier native installation found. Install this companion on a free port (17913 suggested in Advanced), then open Migration & recovery. Do not replace its files manually.'}
        return '1. Keep this-PC-only defaults or enable trusted LAN access. 2. Click Install / repair. 3. Open web UI to manage inventory. Moving from another PC? Install first, then Backups > Restore ZIP.'
    }
    $startupText=if($Startup){'Enabled'}else{'Disabled'}
    return "Service: $ServiceState | $Endpoint`r`nStart at sign-in: $startupText (independent of Start/Stop).`r`nOpen web UI to manage spools. Closing this control window does not stop Spoolman."
}
function Set-SpoolmanActivePage($Navigation,[string]$Page) {
    $Navigation.SelectedPage=$Page
    foreach($key in $Navigation.Pages.Keys){
        $Navigation.Pages[$key].Visible=($key -eq $Page)
        $Navigation.Buttons[$key].Text=$Navigation.Labels[$key]
        $Navigation.Buttons[$key].FlatStyle='Flat'
        $Navigation.Buttons[$key].FlatAppearance.BorderSize=if($key -eq $Page){2}else{0}
    }
}
function Set-SpoolmanCompactGeometry($Navigation) {
    $w=$Navigation.Form.ClientSize.Width;$h=$Navigation.Form.ClientSize.Height
    $footer=$h-64;$reserve=if($Navigation.Output.Visible){138}else{0}
    Set-SpoolmanUiBox $Navigation.Tabs 16 54 ($w-32) 34
    Set-SpoolmanUiBox $Navigation.Content 16 100 ($w-32) ($footer-110-$reserve)
    foreach($page in $Navigation.Pages.Values){Set-SpoolmanUiBox $page 0 0 ($w-32) ($footer-110-$reserve)}
    Set-SpoolmanUiBox $Navigation.Summary 16 $footer ($w-218) 30
    Set-SpoolmanUiBox $Navigation.DetailsButton 16 ($h-32) 130 26
    Set-SpoolmanUiBox $Navigation.Cancel ($w-186) ($h-40) 170 30
    Set-SpoolmanUiBox $Navigation.Output 16 ($footer-138) ($w-32) 128
    Set-SpoolmanUiBox $Navigation.ThemeLabel ($w-242) 16 86 24
    Set-SpoolmanUiBox $Navigation.Theme ($w-156) 12 140 26
}
function Apply-SpoolmanUiLayout($Form,[hashtable]$Map,$Actions,$StartupButton) {
    $Form.Size=New-Object Drawing.Size(860,730);$Form.MinimumSize=New-Object Drawing.Size(820,680);$Form.AutoScroll=$false;$Form.AutoScaleMode='Font'
    # ClientSize is explicit so initial geometry does not depend on border dimensions.
    $Form.ClientSize=New-Object Drawing.Size(844,690)
    $Map.Title.Text='Spoolman Windows Companion';Set-SpoolmanUiBox $Map.Title 16 15 540 25
    $Map.Trust.Visible=$false
    $tabs=New-SpoolmanUiContainer 'Panel';$tabs.AccessibleName='Spoolman navigation';$tabs.TabIndex=0;$Form.Controls.Add($tabs)
    $content=New-SpoolmanUiContainer 'Panel';$content.AccessibleName='Selected task';$Form.Controls.Add($content)
    $pages=@{};$actionMap=@{};$intro=@{};$buttons=@{};$labels=@{}
    $nav=[pscustomobject]@{Form=$Form;Tabs=$tabs;Content=$content;Pages=$pages;HomeHint=$null;Actions=$actionMap;Port=$Map.Port;Buttons=$buttons;Labels=$labels;Output=$Map.Status;Summary=$Map.Summary;Cancel=$Map.Cancel;Theme=$Map.Theme;ThemeLabel=$Map.ThemeLabel;DetailsButton=$null;SelectedPage='Home'}
    $x=0
    foreach($section in @(Get-SpoolmanUiLayout)){
        $key=$section.Page;$page=New-SpoolmanUiContainer 'Panel';$page.Text=if($key -eq 'Recovery'){'Migration & recovery'}else{$key};$page.AutoScroll=$true;$page.AccessibleName=$page.Text
        $content.Controls.Add($page);$pages[$key]=$page;$labels[$key]=$page.Text
        $button=New-SpoolmanUiContainer 'Button';$button.Text=$page.Text;$button.AccessibleName=$page.Text;$button.Tag=[pscustomobject]@{Navigation=$nav;Page=$key}
        $width=if($key -in @('Recovery','Advanced & help')){190}else{114}
        Set-SpoolmanUiBox $button $x 0 $width 32;$x+=$width+6;$tabs.Controls.Add($button);$buttons[$key]=$button
        $button.Add_Click({param($sender,$eventArgs) Set-SpoolmanActivePage -Navigation $sender.Tag.Navigation -Page $sender.Tag.Page})
    }
    [void](Add-SpoolmanUiText $pages.Home 'Latest stable is the default. Check for updates also loads other stable versions. The last-tested label is evidence, not a guarantee on every PC. Updates need an idle printer; automatic database downgrades are refused.' 330 76)
    $intro.Home=Add-SpoolmanUiText $pages.Home 'Preparing installation status...' 14 74;$nav.HomeHint=$intro.Home
    [void](Add-SpoolmanUiText $pages.Backups 'Export creates a new ZIP without changing its source. Restore replaces THIS installation inventory and creates a rollback ZIP first. Install this companion before restoring.' 14 66)
    [void](Add-SpoolmanUiText $pages.Recovery 'Guided replacement: choose inventory > back up both > preserve old address > test/reboot > optional cleanup. This is not a generic Docker/WSL migration tool.' 14 76)
    [void](Add-SpoolmanUiText $pages.'Advanced & help' 'Connection settings apply during new setup. Existing installations retain saved settings. LAN access has no login: trusted private-network devices can change inventory.' 14 54)
    $positions=@{
        'Install / repair'=@('Home',16,150,210);'Open web UI'=@('Home',16,96,210);'Start'=@('Home',242,96,130);'Stop'=@('Home',388,96,130);'Startup...'=@('Home',242,150,210);'Check for updates'=@('Home',16,214,210);'Update Spoolman'=@('Home',242,214,210)
        'Export backup ZIP'=@('Backups',16,176,210);'Restore ZIP'=@('Backups',242,176,210)
        'Replace existing...'=@('Recovery',16,108,260)
        'Open logs'=@('Advanced & help',16,374,172);'Diagnose'=@('Advanced & help',204,374,172);'Copy report'=@('Advanced & help',392,374,172);'Open live log'=@('Advanced & help',580,374,172)
    }
    foreach($button in $Actions){
        $key=if([object]::ReferenceEquals($button,$StartupButton)){'Startup...'}else{[string]$button.Text}
        if(-not $positions.ContainsKey($key)){throw "Action has no visible UI location: $key"}
        $rule=$positions[$key];$pages[$rule[0]].Controls.Add($button);Set-SpoolmanUiBox $button $rule[1] $rule[2] $rule[3] 34
        $button.AccessibleName=$button.Text;$button.TabIndex=$actionMap.Count;$actionMap[$key]=$button
    }
    foreach($name in @('VersionLabel','Version')){$pages.Home.Controls.Add($Map[$name])}
    Set-SpoolmanUiBox $Map.VersionLabel 16 278 124 24
    Set-SpoolmanUiBox $Map.Version 144 274 608 28 'Top, Left, Right'
    foreach($name in @('Lan','UrlLabel','Url','Help','Advanced')){$pages.'Advanced & help'.Controls.Add($Map[$name])}
    Set-SpoolmanUiBox $Map.Lan 16 76 744 28 'Top, Left, Right'
    Set-SpoolmanUiBox $Map.UrlLabel 16 112 744 24 'Top, Left, Right'
    Set-SpoolmanUiBox $Map.Url 16 138 744 26 'Top, Left, Right'
    Set-SpoolmanUiBox $Map.Help 16 178 744 64 'Top, Left, Right'
    $Map.Url.AccessibleName='Optional Fluidd page URL';$Map.Url.TabIndex=8;$Map.Lan.TabIndex=7
    $Map.AdvancedToggle.Visible=$false;$Map.Advanced.Visible=$true;Set-SpoolmanUiBox $Map.Advanced 16 252 744 100 'Top, Left, Right'
    foreach($name in @('ThemeLabel','Theme')){$Form.Controls.Add($Map[$name])}
    foreach($name in @('BackupLabel','BackupSource')){$pages.Backups.Controls.Add($Map[$name])}
    Set-SpoolmanUiBox $Map.BackupLabel 16 111 120 24;Set-SpoolmanUiBox $Map.BackupSource 144 106 616 28 'Top, Left, Right'
    [void](Add-SpoolmanUiText $pages.Backups 'Export: select a source, then choose a NEW filename in Save. Verify the installation/port/path before exporting an older retained copy. Keep backup ZIPs outside this PC; they contain private inventory data.' 230 90)
    [void](Add-SpoolmanUiText $pages.Recovery 'Already migrated? Do not repeat the switch. This button also opens the saved transaction for recovery and post-reboot cleanup. Cleanup is separate, retains inventory backups, and retires automatic old-runtime rollback.' 170 110)
    [void](Add-SpoolmanUiText $pages.'Advanced & help' 'Logs/reports may contain local paths and account identifiers. Review before sharing. The optional live-log viewer is read-only; closing it does not stop Spoolman.' 428 52)
    $Map.Status.Visible=$false;$Map.Status.AccessibleName='Optional operation details - saved to setup.log'
    $Map.Summary.Text='Ready. Closing this window does not stop Spoolman.'
    $details=New-SpoolmanUiContainer 'Button';$details.Text='Show details';$details.AccessibleName='Show or hide operation details';$details.Tag=$nav;$Form.Controls.Add($details);$nav.DetailsButton=$details
    $details.Add_Click({param($sender,$eventArgs) $navigation=$sender.Tag;$navigation.Output.Visible=-not $navigation.Output.Visible;$sender.Text=if($navigation.Output.Visible){'Hide details'}else{'Show details'};Set-SpoolmanCompactGeometry $navigation})
    $Form.Tag=[pscustomobject]@{UiNavigation=$nav}
    $Form.Add_Resize({param($sender,$eventArgs) if($sender.Tag){Set-SpoolmanCompactGeometry $sender.Tag.UiNavigation}})
    Set-SpoolmanCompactGeometry $nav;Set-SpoolmanActivePage $nav 'Home'
    return $nav
}
function Update-SpoolmanHomeStatus {
    $variable=Get-Variable -Name UiNavigation -Scope Script -ErrorAction SilentlyContinue
    if(-not $variable -or -not $variable.Value){return}
    $nav=$variable.Value
    try{
        $cfg=Get-Config;$installed=[bool]$cfg;$healthy=$false;$service='Stopped / not responding';$endpoint='';$startup=$false;$recovery=''
        $legacy=Test-Path -LiteralPath (Join-Path $env:LOCALAPPDATA 'SpoolmanNativeTrial\native-config.json')
        if($cfg){
            $endpoint='http://127.0.0.1:'+$cfg.port;$startup=Get-StartupEnabled
            try{$api=Test-Api;if($api){Assert-ReadyOwnership $cfg $api;$healthy=$true;$service='Running (ownership verified)'}}catch{$service='Needs diagnosis — endpoint ownership not verified'}
        }
        if(Get-Command Get-ReplacementReceipt -ErrorAction SilentlyContinue){$receipt=Get-ReplacementReceipt;if($receipt){$recovery=[string]$receipt.State}}
        $nav.HomeHint.Text=Get-SpoolmanHomeMessage -Installed $installed -Endpoint $endpoint -ServiceState $service -Startup $startup -LegacyDetected $legacy -RecoveryState $recovery
        if($cfg -and $cfg.PSObject.Properties['version']){$nav.HomeHint.Text='Spoolman '+$cfg.version+"`r`n"+$nav.HomeHint.Text}
        foreach($key in @('Start','Stop','Open web UI','Startup...','Restore ZIP','Replace existing...','Update Spoolman')){$nav.Actions[$key].Enabled=($installed -and -not $script:OperationBusy)}
    }catch{$nav.HomeHint.Text='Status needs diagnosis: '+$_.Exception.Message+'. Open Advanced & help > Diagnose. No automatic repair was attempted.'}
}
