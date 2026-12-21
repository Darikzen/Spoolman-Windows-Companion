$ErrorActionPreference='Stop';Set-StrictMode -Version 2
$root=Split-Path -Parent $PSScriptRoot
function Check($ok,$msg){if(-not $ok){throw $msg}}
function Write-SetupStage {param($Name,$Detail)}
Check (Test-Path (Join-Path $root 'src/releases.ps1')) 'Latest-release resolver is not implemented'
. (Join-Path $root 'src/releases.ps1')
$script:Response=[pscustomobject]@{tag_name='v0.28.0';draft=$false;prerelease=$false;body='Release notes';html_url='https://github.com/Donkie/Spoolman/releases/tag/v0.28.0';assets=@([pscustomobject]@{name='spoolman.zip';state='uploaded';digest=('sha256:'+('a'*64));browser_download_url='https://github.com/Donkie/Spoolman/releases/download/v0.28.0/spoolman.zip'})}
function Invoke-RestMethod {param($Uri,$Headers,$TimeoutSec,$ErrorAction)
 Check ($Uri -in @('https://api.github.com/repos/Donkie/Spoolman/releases/latest','https://api.github.com/repos/Donkie/Spoolman/releases/tags/v0.28.0','https://api.github.com/repos/Donkie/Spoolman/releases?per_page=50')) 'Resolver does not use official latest-stable endpoint'
 if($Uri -like '*?per_page=50'){return ,@($script:Response)}
 return $script:Response
}
$r=Get-SpoolmanLatestRelease
Check ($r.Version -ceq '0.28.0' -and $r.Sha256 -ceq ('a'*64) -and $r.Tag -ceq 'v0.28.0') 'Resolver is pinned or loses validated release data'
Check ((Get-SpoolmanReleaseByTag 'v0.28.0').Version -ceq '0.28.0') 'Explicit version selection missing'
$choices=@(Get-SpoolmanVersionChoices)
Check (@($choices|Where-Object {$_.Tag -ceq 'v0.28.0'}).Count -eq 1) 'Stable release list was swallowed as a nested REST array'
Check ($choices[0].Tag -ceq 'latest' -and @($choices|Where-Object {$_.Tag -ceq 'v0.27.1' -and $_.Label -match 'last tested'}).Count -eq 1) 'Latest default / tested fallback not identified'
foreach($case in @('draft','prerelease','digest','url','tag','duplicates')){
 $saved=$script:Response|ConvertTo-Json -Depth 10
 switch($case){
  draft {$script:Response.draft=$true}
  prerelease {$script:Response.prerelease=$true}
  digest {$script:Response.assets[0].digest=''}
  url {$script:Response.assets[0].browser_download_url='https://example.invalid/spoolman.zip'}
  tag {$script:Response.tag_name='v0.28.0 extra'}
  duplicates {$script:Response.assets+=@($script:Response.assets[0])}
 }
 $blocked=$false;try{Get-SpoolmanLatestRelease|Out-Null}catch{$blocked=$true}
 Check $blocked ('Unsafe release accepted: '+$case)
 $script:Response=$saved|ConvertFrom-Json
}
$dir=Join-Path $env:TMPDIR ('release-metadata-'+[guid]::NewGuid().ToString('N'));New-Item -ItemType Directory $dir|Out-Null
try{
 [IO.File]::WriteAllText((Join-Path $dir 'pyproject.toml'),"[project]`nrequires-python = `">=3.10,<3.15`"`n")
 Check ((Get-SpoolmanPythonRequest $dir) -ceq '>=3.10,<3.15') 'Python request does not follow verified upstream metadata'
 [IO.File]::WriteAllText((Join-Path $dir 'pyproject.toml'),"[project]`nrequires-python = `"C:/untrusted/python.exe`"`n")
 $blocked=$false;try{Get-SpoolmanPythonRequest $dir|Out-Null}catch{$blocked=$true};Check $blocked 'Untrusted Python request accepted'
 Write-Host 'PASS: dynamic latest stable, official asset/tag/digest validation and upstream Python metadata'
}finally{Remove-Item $dir -Recurse -Force}
