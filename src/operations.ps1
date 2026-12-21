function Invoke-SpoolmanNative {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)][string]$Executable,
        [Parameter(Mandatory=$true)][AllowEmptyCollection()][AllowEmptyString()][string[]]$Arguments,
        [Parameter(Mandatory=$true)][scriptblock]$OnLine,
        [Parameter(Mandatory=$true)][scriptblock]$OnPulse,
        [int]$TimeoutSeconds = 1800
    )

    if ($TimeoutSeconds -le 0) { throw 'TimeoutSeconds must be positive.' }
    $resolved = $null
    if ([IO.Path]::IsPathRooted($Executable) -or $Executable.Contains([IO.Path]::DirectorySeparatorChar) -or $Executable.Contains([IO.Path]::AltDirectorySeparatorChar)) {
        if (Test-Path -LiteralPath $Executable -PathType Leaf) { $resolved = (Resolve-Path -LiteralPath $Executable).ProviderPath }
    } else {
        $cmd = Get-Command -Name $Executable -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($cmd) { $resolved = $cmd.Source }
    }
    if (-not $resolved) { throw "Native executable not found: $Executable" }

    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = $resolved
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    # Windows ProcessStartInfo accepts one command-line string. Quote using CommandLineToArgvW/CRT rules.
    $quoted = foreach ($arg in $Arguments) {
        if ($null -eq $arg) { $arg = '' }
        if ($arg.Length -gt 0 -and $arg -notmatch '[\s"]') { $arg; continue }
        $sb = New-Object Text.StringBuilder
        [void]$sb.Append('"'); $slashes = 0
        foreach ($ch in $arg.ToCharArray()) {
            if ($ch -eq '\') { $slashes++; continue }
            if ($ch -eq '"') { [void]$sb.Append(('\' * (2 * $slashes + 1))); [void]$sb.Append('"'); $slashes = 0; continue }
            if ($slashes) { [void]$sb.Append(('\' * $slashes)); $slashes = 0 }
            [void]$sb.Append($ch)
        }
        if ($slashes) { [void]$sb.Append(('\' * (2 * $slashes))) }
        [void]$sb.Append('"'); $sb.ToString()
    }
    $psi.Arguments = ($quoted -join ' ')
    $process = New-Object Diagnostics.Process
    $process.StartInfo = $psi
    $stdoutTask = $null; $stderrTask = $null
    $stdout = New-Object Text.StringBuilder
    $stderrTail = New-Object 'System.Collections.Generic.Queue[string]'
    $tailChars = 0
    $watch = [Diagnostics.Stopwatch]::StartNew(); $started=$false
    try {
        $started=$process.Start()
        if (-not $started) { throw "Failed to start native executable: $Executable" }
        # Task-based readers only enqueue. Callbacks run exclusively in this polling/runspace thread.
        $stdoutTask = $process.StandardOutput.ReadLineAsync()
        $stderrTask = $process.StandardError.ReadLineAsync()
        $stdoutDone = $false; $stderrDone = $false
        while (-not $process.HasExited -or -not $stdoutDone -or -not $stderrDone) {
            if ($watch.Elapsed.TotalSeconds -ge $TimeoutSeconds) { throw "Native process timed out after $TimeoutSeconds seconds: $Executable" }
            & $OnPulse $process.Id $watch.Elapsed.TotalSeconds
            foreach ($stream in @('stdout','stderr')) {
                $task = if ($stream -eq 'stdout') { $stdoutTask } else { $stderrTask }
                $done = if ($stream -eq 'stdout') { $stdoutDone } else { $stderrDone }
                if (-not $done -and $task.IsCompleted) {
                    $line = $task.Result
                    if ($null -eq $line) { if ($stream -eq 'stdout') { $stdoutDone=$true } else { $stderrDone=$true }; continue }
                    if ($stream -eq 'stdout') { [void]$stdout.AppendLine($line); & $OnLine $line 'stdout' }
                    else {
                        & $OnLine $line 'stderr'
                        $stderrTail.Enqueue($line); $tailChars += $line.Length
                        while ($stderrTail.Count -gt 40 -or $tailChars -gt 8192) { $old=$stderrTail.Dequeue(); $tailChars -= $old.Length }
                    }
                    if ($stream -eq 'stdout') { $stdoutTask=$process.StandardOutput.ReadLineAsync() } else { $stderrTask=$process.StandardError.ReadLineAsync() }
                }
            }
            if (-not $process.HasExited -or -not $stdoutDone -or -not $stderrDone) { [Threading.Thread]::Sleep(20) }
        }
        $process.WaitForExit()
        if ($process.ExitCode -ne 0) { throw "Native executable '$Executable' exited with code $($process.ExitCode). Stderr tail: $($stderrTail -join [Environment]::NewLine)" }
        return $stdout.ToString()
    } catch {
        if ($started -and -not $process.HasExited) { try { $process.Kill(); $process.WaitForExit() } catch {} }
        throw
    } finally { $process.Dispose() }
}
