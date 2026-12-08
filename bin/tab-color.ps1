param([Parameter(Mandatory)][ValidateSet('alert', 'reset')][string]$Mode)

# Windows Terminal tab progress indicator: OSC 9;4;2;100 shows a full red error bar on the tab, OSC 9;4;0 clears it.
# A hook's stdout is captured, so write straight to the console buffer instead.
$esc = [char]27
$seq = if ($Mode -eq 'alert') { "$esc]9;4;2;100$esc\" } else { "$esc]9;4;0$esc\" }

Add-Type -Namespace Native -Name Con -MemberDefinition @'
[DllImport("kernel32.dll", SetLastError = true)] public static extern bool FreeConsole();
[DllImport("kernel32.dll", SetLastError = true)] public static extern bool AttachConsole(int pid);
[DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
public static extern IntPtr CreateFileW(string name, uint access, uint share, IntPtr sa, uint disp, uint flags, IntPtr tmpl);
[DllImport("kernel32.dll", SetLastError = true)]
public static extern bool WriteFile(IntPtr h, byte[] buf, int n, out int written, IntPtr ov);
[DllImport("kernel32.dll")] public static extern bool CloseHandle(IntPtr h);
'@

function Write-Console([string]$text) {
    $h = [Native.Con]::CreateFileW('CONOUT$', 0x40000000, 3, [IntPtr]::Zero, 3, 0, [IntPtr]::Zero)
    if ($h -eq [IntPtr](-1)) { return $false }
    $bytes = [Text.Encoding]::UTF8.GetBytes($text)
    $n = 0
    $ok = [Native.Con]::WriteFile($h, $bytes, $bytes.Length, [ref]$n, [IntPtr]::Zero)
    [void][Native.Con]::CloseHandle($h)
    return $ok
}

# A hook runs with its own hidden console, so writing to our own CONOUT$ never reaches the tab.
# Write to every ancestor process's console instead; the one owned by Claude Code is the visible tab.
$procId = $PID
while ($procId) {
    $procId = (Get-CimInstance Win32_Process -Filter "ProcessId=$procId" -ErrorAction SilentlyContinue).ParentProcessId
    if (-not $procId) { break }
    [void][Native.Con]::FreeConsole()
    if ([Native.Con]::AttachConsole($procId)) { [void](Write-Console $seq) }
}