# Exercise production GUI callbacks through real .NET event delegates without Windows Forms.
# These type shims model controls/events only; they are NOT Windows UI acceptance.
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
namespace Windows.Forms {
    public class Application { public static void DoEvents() {} }
    public class MessageBox {
        public static List<string> Errors = new List<string>();
        public static string Show(string text,string title,string buttons,string icon) { Errors.Add(text); return "OK"; }
    }
    public class Form {
        public bool UseWaitCursor {get;set;}
        public Controls Controls {get;private set;}
        public Form() { Controls = new Controls(this); }
    }
    public class Controls {
        private Form owner;
        public List<Button> Items = new List<Button>();
        public Controls(Form value) { owner=value; }
        public void Add(Button value) { value.Parent=owner; Items.Add(value); }
    }
    public class Button {
        public string Text {get;set;}
        public string AccessibleName {get;set;}
        public bool Enabled {get;set;}
        public object Location {get;set;}
        public object Size {get;set;}
        public object Tag {get;set;}
        public Form Parent {get;set;}
        public event EventHandler Click;
        public Form FindForm() { return Parent; }
        public void RaiseClick() { if (Click != null) Click(this,EventArgs.Empty); }
    }
}
'@
# Bootstrap invokes wizard.ps1 as a child script; do not put form/status into global scope.
& {
$root=Split-Path -Parent $PSScriptRoot
$tokens=$null; $errors=$null
$ast=[System.Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'src/wizard.ps1'),[ref]$tokens,[ref]$errors)
if($errors.Count){throw ($errors|Out-String)}
foreach($name in @('Show-Result','Add-Button','Set-WizardBusy')) {
    $definition=$ast.FindAll({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name},$true)[0]
    Invoke-Expression $definition.Extent.Text
}
function Write-SetupStage {param($Name,$Detail)}
$form=New-Object Windows.Forms.Form
$status=[pscustomobject]@{Text=''}
$status|Add-Member -MemberType ScriptMethod -Name AppendText -Value {param($value) $this.Text+=$value}
$script:ObservedBusy=$false
function Read-CallbackFixture { $script:ObservedBusy=$form.UseWaitCursor; 'first callback: script function reachable' }
Add-Button 'First' 0 0 { Read-CallbackFixture }
Add-Button 'Second' 0 40 { 'second callback: own action' }
Add-Button 'Failure' 0 80 { throw 'fixture action failure' }
# Registration function scopes are gone; dispatch via an actual .NET EventHandler delegate.
$form.Controls.Items[0].RaiseClick()
if($status.Text.TrimEnd() -ne 'first callback: script function reachable' -or -not $script:ObservedBusy){throw 'First click lost script scope or busy form identity'}
if($form.UseWaitCursor){throw 'Busy cursor remained enabled after success'}
$form.Controls.Items[1].RaiseClick()
if($status.Text -notmatch 'first callback: script function reachable[\r\n]+second callback: own action'){throw 'Buttons did not retain distinct actions'}
$form.Controls.Items[2].RaiseClick()
if($status.Text -notmatch 'second callback: own action[\r\n]+ERROR: fixture action failure'){throw 'Original action error was masked'}
if($form.UseWaitCursor){throw 'Busy cursor remained enabled after failure'}
if([Windows.Forms.MessageBox]::Errors.Count -ne 1 -or [Windows.Forms.MessageBox]::Errors[0] -ne 'fixture action failure'){throw 'Unexpected or missing action-error dialog'}
'PASS: real .NET click delegates preserve form identity, script functions and per-button actions'
'PASS: action failure is displayed and busy cursor restored without an unhandled finally exception'
}
