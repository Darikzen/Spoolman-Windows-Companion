$ErrorActionPreference='Stop';Set-StrictMode -Version 2
$root=Split-Path -Parent $PSScriptRoot
$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'src/wizard.ps1'),[ref]$null,[ref]$null)
$fn=$ast.FindAll({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Receive-SetupDownload'},$true)[0];Invoke-Expression $fn.Extent.Text
function Write-SetupStage {param($Name,$Detail)}
function Invoke-SetupPulse {param($AllowCancel)}
$dir=Join-Path $env:TMPDIR ('download-contract-'+[guid]::NewGuid().ToString('N'));New-Item -ItemType Directory $dir|Out-Null
try{
 $source=Join-Path $dir 'input.txt';$dest=Join-Path $dir 'output.txt';[IO.File]::WriteAllText($source,'actual async download fixture')
 $uri=(New-Object Uri($source)).AbsoluteUri
 $result=@(Receive-SetupDownload $uri $dest)
 if($result.Count -ne 0){throw 'Async void-task result leaked into payload return value'}
 if([IO.File]::ReadAllText($dest) -cne [IO.File]::ReadAllText($source)){throw 'Downloaded bytes differ'}
 Write-Host 'PASS: actual asynchronous WebClient download copies bytes without leaking a task-result object'
}finally{Remove-Item $dir -Recurse -Force}
