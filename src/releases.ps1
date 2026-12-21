# Official latest-stable discovery. Resolve once; keep exact tag/URL/digest through install/update.
function Get-SpoolmanLatestRelease {
    Write-SetupStage 'Check for updates' 'Reading the latest stable release from Donkie/Spoolman.'
    $oldTls=[Net.ServicePointManager]::SecurityProtocol
    try{
        [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12
        $r=Invoke-RestMethod -Uri 'https://api.github.com/repos/Donkie/Spoolman/releases/latest' -Headers @{'User-Agent'='Spoolman-Windows-Companion';Accept='application/vnd.github+json'} -TimeoutSec 30 -ErrorAction Stop
    }catch{throw ('Could not check the official Spoolman release. Installed files are unchanged. '+$_.Exception.Message)}finally{[Net.ServicePointManager]::SecurityProtocol=$oldTls}
    return ConvertTo-SpoolmanRelease $r
}
function ConvertTo-SpoolmanRelease($r) {
    if($r.draft -or $r.prerelease){throw 'Latest release is not a published stable release.'}
    $tag=[string]$r.tag_name
    if($tag -cnotmatch '^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$'){throw 'Unsupported upstream release tag; no input was changed or guessed.'}
    $version=$tag.Substring(1)
    $assets=@($r.assets|Where-Object {$_.name -ceq 'spoolman.zip' -and $_.state -ceq 'uploaded'})
    if($assets.Count -ne 1){throw 'Expected exactly one official spoolman.zip release asset.'}
    $asset=$assets[0];$digest=[string]$asset.digest
    if($digest -cnotmatch '^sha256:[0-9a-f]{64}$'){throw 'The official release asset has no supported SHA-256 digest; refusing an unverified download.'}
    $url='https://github.com/Donkie/Spoolman/releases/download/'+$tag+'/spoolman.zip'
    $html='https://github.com/Donkie/Spoolman/releases/tag/'+$tag
    if([string]$asset.browser_download_url -cne $url -or [string]$r.html_url -cne $html){throw 'Release asset/page URL differs from the official repository and exact validated tag.'}
    return [pscustomobject]@{Version=$version;Tag=$tag;Url=$url;Sha256=$digest.Substring(7);HtmlUrl=$html;Notes=[string]$r.body}
}
function Get-SpoolmanPythonRequest([string]$Upstream) {
    $metadata=Join-Path $Upstream 'pyproject.toml'
    if(-not (Test-Path -LiteralPath $metadata -PathType Leaf)){throw 'Upstream Python metadata missing; refusing to guess runtime compatibility.'}
    $text=Get-Content -LiteralPath $metadata -Raw -Encoding UTF8
    $project=[regex]::Match($text,'(?ms)^\[project\]\s*\r?\n(?<body>.*?)(?=^\[|\z)')
    $match=[regex]::Match($project.Groups['body'].Value,'(?m)^requires-python\s*=\s*["''](?<value>[^"''\r\n]+)["'']\s*$')
    if(-not $match.Success){throw 'Upstream requires-python metadata is missing/unsupported; no runtime was guessed.'}
    $request=$match.Groups['value'].Value
    if($request -notmatch '^(?:\s*(?:>=|<=|==|!=|>|<|~=)\s*[0-9]+(?:\.[0-9]+){0,2}(?:\.\*)?\s*)(?:,\s*(?:>=|<=|==|!=|>|<|~=)\s*[0-9]+(?:\.[0-9]+){0,2}(?:\.\*)?\s*)*$'){throw 'Upstream Python constraint format is unsupported; no executable path or arbitrary request is accepted.'}
    return $request
}
function Expand-SpoolmanRelease([string]$Archive,[string]$Destination) {
    # Reject traversal, rooted paths and duplicate names before extraction.
    $zip=[IO.Compression.ZipFile]::OpenRead($Archive)
    try{
        $seen=@{}
        foreach($entry in $zip.Entries){
            $name=$entry.FullName.Replace('\','/')
            if($name -match '(^/|^[A-Za-z]:|(^|/)\.\.(/|$)|:)'-or $seen.ContainsKey($name)){throw 'Unsafe or duplicate path in upstream archive.'}
            $seen[$name]=$true
        }
    }finally{$zip.Dispose()}
    [IO.Compression.ZipFile]::ExtractToDirectory($Archive,$Destination)
    $entries=@(Get-ChildItem -LiteralPath $Destination -Filter main.py -Recurse|Where-Object {$_.DirectoryName -match '[\\/]spoolman$'})
    if($entries.Count -ne 1){throw 'Upstream archive layout is unsupported: expected exactly one spoolman/main.py.'}
    $upstream=$entries[0].Directory.Parent.FullName
    foreach($name in @('requirements.txt','pyproject.toml','LICENSE')){if(-not (Test-Path -LiteralPath (Join-Path $upstream $name) -PathType Leaf)){throw ('Upstream archive missing '+$name)}}
    $license=Get-Content -LiteralPath (Join-Path $upstream 'LICENSE') -Raw -Encoding UTF8
    if($license -notmatch 'MIT License' -or $license -notmatch 'Daniel Hultgren'){throw 'Upstream license changed; review is required before installation.'}
    return $upstream
}
function Prepare-SpoolmanUpdatePayload($Release,[string]$Session,$Config) {
    $archive=Join-Path $Session 'spoolman.zip';Receive-SetupDownload $Release.Url $archive
    if((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash.ToLowerInvariant() -cne $Release.Sha256){throw 'Spoolman release SHA-256 mismatch; live installation unchanged.'}
    $upstream=Expand-SpoolmanRelease $archive (Join-Path $Session 'extract')
    $request=Get-SpoolmanPythonRequest $upstream
    $uv=Get-ChildItem -LiteralPath (Join-Path $script:Root 'tools\uv') -Filter uv.exe -Recurse|Select-Object -First 1 -ExpandProperty FullName
    if(-not $uv){throw 'This installation has no private uv tool; no running files were changed.'}
    # Resolve ONLY the existing private interpreter for updates: changing interpreter/firewall ownership is separate.
    $oldPythonHome=$env:UV_PYTHON_INSTALL_DIR
    try{
        $env:UV_PYTHON_INSTALL_DIR=Join-Path $script:Root 'tools\python'
        $matching=(Invoke-Checked $uv @('--no-config','--no-python-downloads','python','find','--managed-python',$request)).Trim()
        if((Get-SpoolmanCanonicalPath $matching) -ine (Get-SpoolmanCanonicalPath $Config.base_python)){throw 'New release requires a different Python runtime; update stopped before touching running files or firewall rules.'}
    }finally{if($null -eq $oldPythonHome){Remove-Item Env:UV_PYTHON_INSTALL_DIR -ErrorAction SilentlyContinue}else{$env:UV_PYTHON_INSTALL_DIR=$oldPythonHome}}
    $staged=Join-Path $Session 'staged-upstream';Move-Item -LiteralPath $upstream -Destination $staged
    $venv=Join-Path $Session 'staged-venv'
    Invoke-Checked $uv @('--no-config','venv','--python',$Config.base_python,'--relocatable',$venv)|Out-Null
    Invoke-Checked $uv @('--no-config','pip','install','--python',(Join-Path $venv 'Scripts\python.exe'),'--only-binary=:all:','--requirement',(Join-Path $staged 'requirements.txt'))|Out-Null
    Invoke-Checked (Join-Path $venv 'Scripts\python.exe') @('-m','compileall','-q',(Join-Path $staged 'spoolman'))|Out-Null
    return [pscustomobject]@{Upstream=$staged;Venv=$venv;BasePython=$Config.base_python}
}

function Invoke-SpoolmanReleaseMetadata([string]$Suffix) {
    $oldTls=[Net.ServicePointManager]::SecurityProtocol
    try{
        [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12
        return Invoke-RestMethod -Uri ('https://api.github.com/repos/Donkie/Spoolman/releases'+$Suffix) -Headers @{'User-Agent'='Spoolman-Windows-Companion';Accept='application/vnd.github+json'} -TimeoutSec 30 -ErrorAction Stop
    }finally{[Net.ServicePointManager]::SecurityProtocol=$oldTls}
}
function Get-SpoolmanReleaseByTag([string]$Tag) {
    if($Tag -cnotmatch '^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$'){throw 'Invalid selected upstream version.'}
    $release=ConvertTo-SpoolmanRelease (Invoke-SpoolmanReleaseMetadata ('/tags/'+$Tag))
    if($release.Tag -cne $Tag){throw 'Official response differs from the selected version.'}
    return $release
}
function Get-SpoolmanVersionChoices {
    $choices=New-Object Collections.ArrayList
    [void]$choices.Add([pscustomobject]@{Tag='latest';Label='Latest stable (default)'})
    [void]$choices.Add([pscustomobject]@{Tag='v0.27.1';Label='0.27.1 - last tested with this Companion'})
    $releases=Invoke-SpoolmanReleaseMetadata '?per_page=50'
    foreach($release in $releases){
        if($release.draft -or $release.prerelease -or [string]$release.tag_name -cnotmatch '^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$'){continue}
        $tag=[string]$release.tag_name
        if(@($choices|Where-Object {$_.Tag -ceq $tag}).Count){continue}
        [void]$choices.Add([pscustomobject]@{Tag=$tag;Label=$tag.Substring(1)})
    }
    return $choices.ToArray()
}
function Get-SpoolmanTargetRelease {
    $control=Get-Variable -Name ReleaseVersionBox -Scope Script -ErrorAction SilentlyContinue
    if(-not $control -or -not $control.Value -or -not $control.Value.SelectedItem -or $control.Value.SelectedItem.Tag -ceq 'latest'){return Get-SpoolmanLatestRelease}
    return Get-SpoolmanReleaseByTag ([string]$control.Value.SelectedItem.Tag)
}
function Update-SpoolmanVersionChoices {
    $control=Get-Variable -Name ReleaseVersionBox -Scope Script -ErrorAction SilentlyContinue
    if(-not $control -or -not $control.Value){return}
    $box=$control.Value;$selected=if($box.SelectedItem){[string]$box.SelectedItem.Tag}else{'latest'}
    $choices=@(Get-SpoolmanVersionChoices)
    $box.BeginUpdate()
    try{
        $box.Items.Clear();$box.Items.AddRange([object[]]$choices);$box.SelectedIndex=0
        for($i=0;$i -lt $box.Items.Count;$i++){if($box.Items[$i].Tag -ceq $selected){$box.SelectedIndex=$i;break}}
    }finally{$box.EndUpdate()}
}
