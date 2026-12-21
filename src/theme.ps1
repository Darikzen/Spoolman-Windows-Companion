# Appearance-only helpers. No Spoolman/runtime/network settings are changed here.
function Get-SpoolmanSystemDark {
    try {
        $key=Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -ErrorAction Stop
        if ($null -eq $key) { return $false }
        $value=$key.PSObject.Properties['AppsUseLightTheme']
        if ($null -eq $value) { return $false }
        return ([int]$value.Value -eq 0)
    } catch { return $false }
}
function Read-SpoolmanThemePreference([string]$Path) {
    try {
        if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return 'System' }
        if ((Get-Item -LiteralPath $Path).Length -gt 128) { return 'System' }
        $value=([IO.File]::ReadAllText($Path)).Trim().ToLowerInvariant()
        $modes=@{system='System';dark='Dark';light='Light'}
        if ($modes.ContainsKey($value)) { return $modes[$value] }
    } catch {}
    return 'System'
}
function Write-SpoolmanThemePreference([string]$Path,[ValidateSet('System','Dark','Light')][string]$Mode) {
    $parent=Split-Path -Parent $Path
    New-Item -ItemType Directory -Force -Path $parent | Out-Null
    $temporary=$Path+'.'+[guid]::NewGuid().ToString()+'.tmp'
    try {
        [IO.File]::WriteAllText($temporary,$Mode,(New-Object Text.UTF8Encoding($false)))
        if (Test-Path -LiteralPath $Path) { [IO.File]::Replace($temporary,$Path,[NullString]::Value) }
        else { [IO.File]::Move($temporary,$Path) }
    } finally { if (Test-Path -LiteralPath $temporary) { Remove-Item -LiteralPath $temporary -Force } }
}
function Get-SpoolmanThemePalette([ValidateSet('System','Dark','Light')][string]$Mode,[bool]$SystemDark,[bool]$HighContrast) {
    if ($HighContrast) {
        return [pscustomobject]@{IsDark=$false;HighContrast=$true;Background=[Drawing.SystemColors]::Control;Foreground=[Drawing.SystemColors]::ControlText;Field=[Drawing.SystemColors]::Window;FieldText=[Drawing.SystemColors]::WindowText;Button=[Drawing.SystemColors]::Control;Border=[Drawing.SystemColors]::WindowFrame}
    }
    $dark=($Mode -eq 'Dark' -or ($Mode -eq 'System' -and $SystemDark))
    if ($dark) {
        return [pscustomobject]@{IsDark=$true;HighContrast=$false;Background=[Drawing.Color]::FromArgb(32,32,32);Foreground=[Drawing.Color]::FromArgb(235,235,235);Field=[Drawing.Color]::FromArgb(43,43,43);FieldText=[Drawing.Color]::FromArgb(235,235,235);Button=[Drawing.Color]::FromArgb(51,51,51);Border=[Drawing.Color]::FromArgb(94,94,94)}
    }
    return [pscustomobject]@{IsDark=$false;HighContrast=$false;Background=[Drawing.Color]::FromArgb(245,245,245);Foreground=[Drawing.Color]::FromArgb(25,25,25);Field=[Drawing.Color]::White;FieldText=[Drawing.Color]::FromArgb(25,25,25);Button=[Drawing.Color]::FromArgb(240,240,240);Border=[Drawing.Color]::FromArgb(160,160,160)}
}
function Set-SpoolmanControlTheme($Control,$Palette) {
    $Control.BackColor=$Palette.Background; $Control.ForeColor=$Palette.Foreground
    switch ($Control.GetType().Name) {
        'TextBox' {
            $Control.BackColor=$Palette.Field; $Control.ForeColor=$Palette.FieldText
            $Control.BorderStyle=if($Palette.IsDark){'FixedSingle'}else{'Fixed3D'}
        }
        'ComboBox' {
            $Control.BackColor=$Palette.Field; $Control.ForeColor=$Palette.FieldText
            $Control.FlatStyle=if($Palette.IsDark){'Flat'}else{'Standard'}
        }
        'Button' {
            $Control.UseVisualStyleBackColor=(-not $Palette.IsDark)
            $Control.FlatStyle=if($Palette.IsDark){'Flat'}else{'Standard'}
            if ($Palette.IsDark) { $Control.BackColor=$Palette.Button; $Control.FlatAppearance.BorderColor=$Palette.Border }
        }
        'CheckBox' { $Control.UseVisualStyleBackColor=(-not $Palette.IsDark) }
    }
    foreach ($child in $Control.Controls) { Set-SpoolmanControlTheme -Control $child -Palette $Palette }
}
function Set-SpoolmanWindowFrame($Form,$Palette) {
    # Documented DWM attributes; unsupported Windows versions keep their normal frame.
    if ($env:OS -ne 'Windows_NT') { return }
    try {
        if (-not ('SpoolmanNativeAppearance' -as [type])) {
            Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class SpoolmanNativeAppearance {
    [DllImport("dwmapi.dll", EntryPoint="DwmSetWindowAttribute")]
    public static extern int SetAttribute(IntPtr window, int attribute, ref int value, int size);
}
'@
        }
        $handle=$Form.Handle
        $dark=[int]$Palette.IsDark
        [void][SpoolmanNativeAppearance]::SetAttribute($handle,20,[ref]$dark,4)
        $caption=-1; $text=-1
        if (-not $Palette.HighContrast) {
            $caption=[int]([int]$Palette.Background.R -bor ([int]$Palette.Background.G -shl 8) -bor ([int]$Palette.Background.B -shl 16))
            $text=[int]([int]$Palette.Foreground.R -bor ([int]$Palette.Foreground.G -shl 8) -bor ([int]$Palette.Foreground.B -shl 16))
        }
        [void][SpoolmanNativeAppearance]::SetAttribute($handle,35,[ref]$caption,4)
        [void][SpoolmanNativeAppearance]::SetAttribute($handle,36,[ref]$text,4)
    } catch { } # Frame coloring must never prevent opening/using the wizard.
}
