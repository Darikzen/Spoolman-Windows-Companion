# Read-only executable identity. Aliases are resolved, never trusted by basename.
function Get-SpoolmanCanonicalPath([string]$Path) {
    if ([string]::IsNullOrWhiteSpace($Path)) { throw 'Empty executable path.' }
    $full=[IO.Path]::GetFullPath($Path)
    if ($env:OS -eq 'Windows_NT') {
        if (-not ('SpoolmanFileIdentity' -as [type])) {
            Add-Type -TypeDefinition @'
using System;
using System.IO;
using System.Text;
using System.ComponentModel;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;
public static class SpoolmanFileIdentity {
 [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
 private static extern uint GetFinalPathNameByHandle(SafeFileHandle h, StringBuilder value, uint size, uint flags);
 public static string FinalPath(string path) {
  using(var f=new FileStream(path,FileMode.Open,FileAccess.Read,FileShare.ReadWrite|FileShare.Delete)) {
   var b=new StringBuilder(32768);
   uint n=GetFinalPathNameByHandle(f.SafeFileHandle,b,(uint)b.Capacity,0);
   if(n==0 || n>=b.Capacity) throw new Win32Exception(Marshal.GetLastWin32Error());
   string s=b.ToString();
   if(s.StartsWith(@"\\?\UNC\",StringComparison.OrdinalIgnoreCase)) return @"\\"+s.Substring(8);
   if(s.StartsWith(@"\\?\",StringComparison.OrdinalIgnoreCase)) return s.Substring(4);
   return s;
  }
 }
}
'@
        }
        return [SpoolmanFileIdentity]::FinalPath($full)
    }
    # Linux authoring fixture: resolve every path component, including directory links.
    $walk=[IO.Path]::GetPathRoot($full)
    foreach($part in $full.Substring($walk.Length).Split([IO.Path]::DirectorySeparatorChar)) {
        if(-not $part){continue}; $walk=Join-Path $walk $part
        $item=Get-Item -LiteralPath $walk -Force -ErrorAction Stop
        $target=$item.ResolveLinkTarget($true)
        if($null -ne $target){$walk=$target.FullName}
    }
    return $walk
}
function Test-SpoolmanServiceCommand([string]$Command,[string]$Service,[string]$Config) {
    $s=[regex]::Escape($Service); $c=[regex]::Escape($Config)
    $pattern='^(?:"[^"]+"|[^\s"]+)\s+(?:"'+$s+'"|'+$s+')\s+--(?:worker|supervise)\s+(?:"'+$c+'"|'+$c+')\s*$'
    return [regex]::IsMatch($Command,$pattern,[Text.RegularExpressions.RegexOptions]::IgnoreCase)
}
