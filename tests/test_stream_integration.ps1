# Full production Invoke-Checked -> real native process -> log + UI-pump integration.
$ErrorActionPreference='Stop'; Set-StrictMode -Version 2
Add-Type -TypeDefinition @'
using System;
namespace Windows.Forms {
 public static class Application {
  public static int Pulses;
  public static Action OnPulse;
  public static void DoEvents(){Pulses++; if(OnPulse!=null) OnPulse();}
 }
}
public class StageView {
 public string Text="";
 public int TextLength {get{return Text.Length;}}
 public int SelectionStart {get;set;}
 public void AppendText(string value){Text+=value;}
 public void ScrollToCaret(){}
}
'@
& {
 $projectRoot=Split-Path -Parent $PSScriptRoot
 . (Join-Path $projectRoot 'src/operations.ps1')
 $ast=[System.Management.Automation.Language.Parser]::ParseFile((Join-Path $projectRoot 'src/wizard.ps1'),[ref]$null,[ref]$null)
 foreach($fn in $ast.FindAll({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst]},$true)){Invoke-Expression $fn.Extent.Text}
 $scratch=if($env:TMPDIR){$env:TMPDIR}else{[IO.Path]::GetTempPath()}
 $script:Logs=Join-Path $scratch ('stream-integrated-'+[guid]::NewGuid()); $script:StatusBox=New-Object StageView; $script:OperationCancelRequested=$false
 $python=(Get-Command python3 -ErrorAction Stop).Source
 try {
  $output=Invoke-Checked $python @('-u','-c','import sys,time; print("early",flush=True); print("warning",file=sys.stderr,flush=True); time.sleep(.2); print("done",flush=True)')
  if($output -notmatch 'early' -or $output -notmatch 'done' -or $output -match 'warning'){throw 'Production wrapper did not return stdout only'}
  $log=Get-Content (Join-Path $script:Logs 'setup.log') -Raw
  if($log -notmatch 'stderr: warning' -or $script:StatusBox.Text -notmatch 'stdout: early' -or [Windows.Forms.Application]::Pulses -lt 2){throw 'Native lines were not persisted and pumped into UI on caller thread'}
  'PASS: production wrapper streams real stdout/stderr into persistent log and UI while returning stdout only, in child scope'
  # Simulate clicking Cancel while a native phase is active. It must finish safely,
  # then cancel at the boundary, not abandon its child halfway through a file write.
  [Windows.Forms.Application]::OnPulse=[Action]{$script:OperationCancelRequested=$true}
  $cancelled=$false
  try{Invoke-Checked $python @('-u','-c','import time; print("phase-entered",flush=True); time.sleep(.2); print("phase-completed",flush=True)')|Out-Null}catch{$cancelled=$_.Exception.Message -like '*Cancellation requested*'}
  [Windows.Forms.Application]::OnPulse=$null
  $log=Get-Content (Join-Path $script:Logs 'setup.log') -Raw
  if(-not $cancelled -or $log -notmatch 'phase-completed'){throw 'Cancellation did not wait for a safe native phase boundary'}
  'PASS: cancellation leaves no interrupted native phase; stage completion is logged before cancellation returns'
 } finally {[Windows.Forms.Application]::OnPulse=$null; if(Test-Path $script:Logs){Remove-Item -LiteralPath $script:Logs -Recurse -Force}}
}
