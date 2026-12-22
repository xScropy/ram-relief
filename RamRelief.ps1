param([switch]$Full)

Add-Type -AssemblyName System.Windows.Forms, System.Drawing

function Initialize-RamNative {
    if ('RamNative' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;

public class RamInfo {
    public ulong Total;
    public ulong Available;
    public ulong Cache;
}

public class AppInfo {
    public string Name;
    public string Description;
    public long Bytes;
    public long CpuTicks;
    public List<int> Pids = new List<int>();
    public List<IntPtr> Windows = new List<IntPtr>();
}

public static class RamNative {
    [StructLayout(LayoutKind.Sequential)]
    struct PERFORMANCE_INFORMATION {
        public uint cb;
        public UIntPtr CommitTotal, CommitLimit, CommitPeak, PhysicalTotal, PhysicalAvailable,
                       SystemCache, KernelTotal, KernelPaged, KernelNonpaged, PageSize;
        public uint HandleCount, ProcessCount, ThreadCount;
    }

    [StructLayout(LayoutKind.Sequential, Pack = 4)]
    struct TOKEN_PRIVILEGES {
        public uint Count;
        public long Luid;
        public uint Attributes;
    }

    [DllImport("psapi.dll", SetLastError = true)]
    static extern bool GetPerformanceInfo(out PERFORMANCE_INFORMATION info, uint size);
    [DllImport("psapi.dll", SetLastError = true)]
    static extern bool EmptyWorkingSet(IntPtr process);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern IntPtr OpenProcess(uint access, bool inherit, int pid);
    [DllImport("kernel32.dll")]
    static extern IntPtr GetCurrentProcess();
    [DllImport("kernel32.dll")]
    static extern bool CloseHandle(IntPtr handle);
    [DllImport("ntdll.dll")]
    static extern int NtSetSystemInformation(int infoClass, ref int info, int length);
    [DllImport("advapi32.dll", SetLastError = true)]
    static extern bool OpenProcessToken(IntPtr process, uint access, out IntPtr token);
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool LookupPrivilegeValue(string system, string name, out long luid);
    [DllImport("advapi32.dll", SetLastError = true)]
    static extern bool AdjustTokenPrivileges(IntPtr token, bool disableAll, ref TOKEN_PRIVILEGES state,
                                             uint length, IntPtr previous, IntPtr returnLength);
    [DllImport("user32.dll")]
    public static extern bool SetProcessDPIAware();

    public static RamInfo GetMemory() {
        PERFORMANCE_INFORMATION p;
        if (!GetPerformanceInfo(out p, (uint)Marshal.SizeOf(typeof(PERFORMANCE_INFORMATION))))
            throw new Win32Exception();
        ulong page = p.PageSize.ToUInt64();
        RamInfo info = new RamInfo();
        info.Total = p.PhysicalTotal.ToUInt64() * page;
        info.Available = p.PhysicalAvailable.ToUInt64() * page;
        info.Cache = p.SystemCache.ToUInt64() * page;
        return info;
    }

    delegate bool EnumProc(IntPtr window, IntPtr param);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc callback, IntPtr param);
    [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr parent, EnumProc callback, IntPtr param);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr window);
    [DllImport("user32.dll")] static extern int GetWindowTextLength(IntPtr window);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern int GetClassName(IntPtr window, StringBuilder name, int size);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window, out int pid);
    [DllImport("user32.dll")] static extern bool PostMessage(IntPtr window, uint message, IntPtr w, IntPtr l);
    [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr window, int attribute, ref int value, int size);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)]
    static extern bool QueryFullProcessImageName(IntPtr process, int flags, StringBuilder path, ref int size);
    [DllImport("kernel32.dll")]
    static extern bool GetProcessTimes(IntPtr process, out long created, out long exited, out long kernel, out long user);
    [DllImport("kernel32.dll")] static extern bool GetSystemTimes(out long idle, out long kernel, out long user);

    static readonly Dictionary<string, string> descriptions = new Dictionary<string, string>();

    // Colours the window's title bar (Windows 11; ignored elsewhere). Colours are 0xBBGGRR.
    public static void SetTitleBar(IntPtr window, int background, int text) {
        int dark = 1;
        DwmSetWindowAttribute(window, 20, ref dark, 4);
        DwmSetWindowAttribute(window, 35, ref background, 4);
        DwmSetWindowAttribute(window, 36, ref text, 4);
    }

    // { idle ticks, total ticks } over all cores
    public static long[] GetCpuTimes() {
        long idle, kernel, user;
        GetSystemTimes(out idle, out kernel, out user);
        return new long[] { idle, kernel + user };
    }

    static void AddWindow(Dictionary<int, List<IntPtr>> map, int pid, IntPtr window) {
        if (!map.ContainsKey(pid)) map[pid] = new List<IntPtr>();
        if (!map[pid].Contains(window)) map[pid].Add(window);
    }

    static Dictionary<int, List<IntPtr>> FindWindows() {
        Dictionary<int, List<IntPtr>> map = new Dictionary<int, List<IntPtr>>();
        EnumWindows(delegate(IntPtr window, IntPtr unused) {
            if (!IsWindowVisible(window) || GetWindowTextLength(window) == 0) return true;
            int owner;
            GetWindowThreadProcessId(window, out owner);
            AddWindow(map, owner, window);
            StringBuilder name = new StringBuilder(64);
            GetClassName(window, name, name.Capacity);
            if (name.ToString() == "ApplicationFrameWindow") {
                // Store apps live inside a frame that belongs to another process.
                EnumChildWindows(window, delegate(IntPtr child, IntPtr unused2) {
                    int pid;
                    GetWindowThreadProcessId(child, out pid);
                    if (pid != owner) AddWindow(map, pid, window);
                    return true;
                }, IntPtr.Zero);
            }
            return true;
        }, IntPtr.Zero);
        return map;
    }

    static string Describe(string path, string fallback) {
        string text;
        if (descriptions.TryGetValue(path, out text)) return text;
        try { text = FileVersionInfo.GetVersionInfo(path).FileDescription; } catch { text = null; }
        text = String.IsNullOrWhiteSpace(text) ? fallback : text.Trim();
        descriptions[path] = text;
        return text;
    }

    // The user's own apps, grouped by name. Anything in another session, anything that lives in the
    // Windows folder and anything whose path we cannot read is left out, so it can never be closed.
    public static List<AppInfo> ListApps() {
        string system = Environment.GetFolderPath(Environment.SpecialFolder.Windows).TrimEnd('\\') + "\\";
        Process self = Process.GetCurrentProcess();
        Dictionary<int, List<IntPtr>> windows = FindWindows();
        Dictionary<string, AppInfo> apps = new Dictionary<string, AppInfo>(StringComparer.OrdinalIgnoreCase);
        foreach (Process process in Process.GetProcesses()) {
            using (process) {
                if (process.Id == self.Id || process.SessionId != self.SessionId) continue;
                IntPtr handle = OpenProcess(0x1000, false, process.Id);
                if (handle == IntPtr.Zero) continue;
                StringBuilder path = new StringBuilder(1024);
                int size = path.Capacity;
                long created, exited, kernel = 0, user = 0;
                bool known = QueryFullProcessImageName(handle, 0, path, ref size);
                GetProcessTimes(handle, out created, out exited, out kernel, out user);
                CloseHandle(handle);
                if (!known || path.ToString().StartsWith(system, StringComparison.OrdinalIgnoreCase)) continue;

                AppInfo app;
                if (!apps.TryGetValue(process.ProcessName, out app)) {
                    app = new AppInfo();
                    app.Name = process.ProcessName;
                    app.Description = Describe(path.ToString(), process.ProcessName);
                    apps[app.Name] = app;
                }
                // Skips most shared memory, which would be counted once per process.
                app.Bytes += Math.Min(process.WorkingSet64, process.PrivateMemorySize64);
                app.CpuTicks += kernel + user;
                app.Pids.Add(process.Id);
                if (windows.ContainsKey(process.Id)) app.Windows.AddRange(windows[process.Id]);
            }
        }
        return new List<AppInfo>(apps.Values);
    }

    // Same as pressing X: the app can still ask about unsaved work.
    public static void AskToClose(AppInfo app) {
        foreach (IntPtr window in app.Windows) PostMessage(window, 0x0010, IntPtr.Zero, IntPtr.Zero);
    }

    public static void Kill(AppInfo app) {
        foreach (int pid in app.Pids) {
            try {
                using (Process process = Process.GetProcessById(pid)) {
                    if (String.Equals(process.ProcessName, app.Name, StringComparison.OrdinalIgnoreCase)) process.Kill();
                }
            } catch { } // already gone or not permitted; the caller checks what is still running
        }
    }

    // Asks every process we are allowed to open to give back its idle pages.
    public static int TrimWorkingSets() {
        int count = 0;
        foreach (Process process in Process.GetProcesses()) {
            // PROCESS_SET_QUOTA | PROCESS_QUERY_LIMITED_INFORMATION
            IntPtr handle = OpenProcess(0x1100, false, process.Id);
            process.Dispose();
            if (handle == IntPtr.Zero) continue;
            if (EmptyWorkingSet(handle)) count++;
            CloseHandle(handle);
        }
        return count;
    }

    public static void EnablePrivilege(string name) {
        IntPtr token;
        // TOKEN_ADJUST_PRIVILEGES | TOKEN_QUERY
        if (!OpenProcessToken(GetCurrentProcess(), 0x28, out token)) throw new Win32Exception();
        try {
            TOKEN_PRIVILEGES state = new TOKEN_PRIVILEGES();
            state.Count = 1;
            state.Attributes = 2; // SE_PRIVILEGE_ENABLED
            if (!LookupPrivilegeValue(null, name, out state.Luid)) throw new Win32Exception();
            if (!AdjustTokenPrivileges(token, false, ref state, 0, IntPtr.Zero, IntPtr.Zero))
                throw new Win32Exception();
            int error = Marshal.GetLastWin32Error();
            if (error != 0) throw new Win32Exception(error);
        } finally {
            CloseHandle(token);
        }
    }

    // SystemMemoryListInformation: 3 = flush modified list, 4 = purge standby list
    public static void MemoryListCommand(int command) {
        int status = NtSetSystemInformation(80, ref command, 4);
        if (status < 0) throw new Exception("NtSetSystemInformation 0x" + status.ToString("X8"));
    }
}
'@
}

function Test-Admin {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    ([Security.Principal.WindowsPrincipal]$identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function ConvertTo-GainMB([double]$Bytes) {
    [math]::Max(0, [math]::Round($Bytes / 1MB))
}

function Invoke-LightClean {
    $before = [RamNative]::GetMemory()
    [void][RamNative]::TrimWorkingSets()
    Start-Sleep -Milliseconds 700
    $after = [RamNative]::GetMemory()
    [pscustomobject]@{
        GainedMB = ConvertTo-GainMB ([double]$after.Available - [double]$before.Available)
        CacheMB  = $null
    }
}

function Invoke-FullClean {
    [RamNative]::EnablePrivilege('SeProfileSingleProcessPrivilege')
    $before = [RamNative]::GetMemory()
    [void][RamNative]::TrimWorkingSets()
    [RamNative]::MemoryListCommand(3)
    # Purging the cache does not change "available" memory, so it is measured on its own.
    $beforePurge = [RamNative]::GetMemory()
    [RamNative]::MemoryListCommand(4)
    $afterPurge = [RamNative]::GetMemory()
    Start-Sleep -Milliseconds 700
    $after = [RamNative]::GetMemory()
    [pscustomobject]@{
        GainedMB = ConvertTo-GainMB ([double]$after.Available - [double]$before.Available)
        CacheMB  = ConvertTo-GainMB ([double]$beforePurge.Cache - [double]$afterPurge.Cache)
    }
}

function Format-Result($Result) {
    $text = if ($Result.GainedMB -gt 0) {
        "Available RAM went up by $($Result.GainedMB) MB"
    } else {
        "Available RAM did not go up this time"
    }
    if ($null -ne $Result.CacheMB) { $text += ", and $($Result.CacheMB) MB of cache was cleared" }
    $text
}

# Updaters and helpers that apps leave running. Only suggested while they have no open window.
$suggestedNames = @(
    'AdobeARM', 'AdobeCollabSync', 'CCXProcess', 'CCLibrary', 'Adobe Desktop Service',
    'GoogleUpdate', 'GoogleUpdater', 'MicrosoftEdgeUpdate', 'BraveUpdate', 'opera_autoupdate',
    'jusched', 'jucheck', 'iTunesHelper', 'msedge', 'Widgets', 'WidgetService',
    'GameBar', 'GameBarFTServer', 'XboxPcAppFT', 'XboxGameBarWidgets',
    'PhoneExperienceHost', 'YourPhone', 'CrossDeviceService', 'Cortana'
)

$scriptPath = $PSCommandPath
$dislikedPath = Join-Path $PSScriptRoot 'RamRelief.disliked.txt'
$disliked = @{}
if (Test-Path -LiteralPath $dislikedPath) {
    Get-Content -LiteralPath $dislikedPath -Encoding UTF8 | Where-Object { $_.Trim() } | ForEach-Object { $disliked[$_.Trim()] = $true }
}

$checked = @{}        # app names the user ticked
$script:apps = @()    # what the list shows, in order
$script:filter = 'all'
$script:busy = $false
$script:memory = $null
$script:cpuPercent = 0
$script:cpuTimes = $null
$script:appCpu = @{}

function New-Color($Hex) { [System.Drawing.ColorTranslator]::FromHtml($Hex) }
$colors = @{
    Back = New-Color '#0E1210'; Panel = New-Color '#171E1A'; Line = New-Color '#2A3A31'; Text = New-Color '#DCE8DF'
    Dim = New-Color '#84968B'; Green = New-Color '#98DDA8'; Yellow = New-Color '#DDE39A'; Red = New-Color '#F09090'
    Active = New-Color '#2F6B47'; Cyan = New-Color '#8FD9C4'
}

function Test-Suggested($App) { $App.Windows.Count -eq 0 -and $suggestedNames -contains $App.Name }

function Set-Status($Command, $Text, $Color = $colors.Text) {
    $promptLabel.Text = "$($env:USERNAME)@$($env:COMPUTERNAME):~`$ ramrelief $Command".TrimEnd()
    $statusLabel.ForeColor = $Color
    $statusLabel.Text = $Text
    [System.Windows.Forms.Application]::DoEvents()
}

function Set-Busy([bool]$Value) {
    $script:busy = $Value
    $form.UseWaitCursor = $Value
    $actionPanel.Enabled = -not $Value
    $filterPanel.Enabled = -not $Value
    $grid.Enabled = -not $Value
}

function Update-Meter {
    $script:memory = [RamNative]::GetMemory()
    $now = [RamNative]::GetCpuTimes()
    if ($script:cpuTimes) {
        $total = $now[1] - $script:cpuTimes[1]
        if ($total -gt 0) { $script:cpuPercent = 100 * (1 - ($now[0] - $script:cpuTimes[0]) / $total) }
    }
    $script:cpuElapsed = if ($script:cpuTimes) { $now[1] - $script:cpuTimes[1] } else { 0 }
    $script:cpuTimes = $now
    $meter.Invalidate()
}

# Rows keep their place on automatic refreshes so nothing moves under the mouse; -Sort reorders.
function Update-Apps([switch]$Sort) {
    $order = @{}
    if (-not $Sort) { for ($i = 0; $i -lt $script:apps.Count; $i++) { $order[$script:apps[$i].Name] = $i } }
    $all = @([RamNative]::ListApps())

    $cpu = @{}
    foreach ($app in $all) {
        $percent = 0
        if ($script:cpuElapsed -gt 0 -and $script:appCpu.ContainsKey($app.Name)) {
            $percent = [math]::Max(0, 100 * ($app.CpuTicks - $script:appCpu[$app.Name].Ticks) / $script:cpuElapsed)
        }
        $cpu[$app.Name] = @{ Ticks = $app.CpuTicks; Percent = $percent }
    }
    $script:appCpu = $cpu
    foreach ($name in @($checked.Keys)) { if (-not $cpu.ContainsKey($name)) { $checked.Remove($name) } }

    $shown = switch ($script:filter) {
        'open'       { $all | Where-Object { $_.Windows.Count -gt 0 } }
        'background' { $all | Where-Object { $_.Windows.Count -eq 0 } }
        'suggested'  { $all | Where-Object { Test-Suggested $_ } }
        'disliked'   { $all | Where-Object { $disliked.ContainsKey($_.Name) } }
        default      { $all }
    }
    $script:apps = @($shown | Sort-Object @{ Expression = { if ($order.ContainsKey($_.Name)) { $order[$_.Name] } else { [int]::MaxValue } } },
        @{ Expression = { $_.Bytes }; Descending = $true })
    Show-Apps
}

function Show-Apps {
    $scrollBar.Invalidate()
    while ($grid.Rows.Count -gt $script:apps.Count) { $grid.Rows.RemoveAt($grid.Rows.Count - 1) }
    while ($grid.Rows.Count -lt $script:apps.Count) { [void]$grid.Rows.Add() }
    for ($i = 0; $i -lt $script:apps.Count; $i++) {
        $app = $script:apps[$i]
        $cells = $grid.Rows[$i].Cells
        $mb = $app.Bytes / 1MB
        $isChecked = $checked.ContainsKey($app.Name)
        $title = if ($app.Description -eq $app.Name) { $app.Name } else { "$($app.Description) ($($app.Name))" }
        if ($app.Pids.Count -gt 1) { $title += " x$($app.Pids.Count)" }

        $cells[0].Value = if ($isChecked) { '[x]' } else { '[ ]' }
        $cells[1].Value = $title
        $cells[2].Value = '{0:N0}M' -f $mb
        $cells[3].Value = '{0:N1}%' -f $script:appCpu[$app.Name].Percent
        $cells[4].Value = if ($disliked.ContainsKey($app.Name)) { 'disliked' }
            elseif (Test-Suggested $app) { 'suggested' }
            elseif ($app.Windows.Count) { 'open' } else { 'background' }

        $cells[0].Style.ForeColor = if ($isChecked) { $colors.Green } else { $colors.Dim }
        $cells[2].Style.ForeColor = if ($mb -ge 500) { $colors.Red } elseif ($mb -ge 150) { $colors.Yellow } else { $colors.Green }
        $cells[4].Style.ForeColor = if ($disliked.ContainsKey($app.Name)) { $colors.Red }
            elseif (Test-Suggested $app) { $colors.Yellow }
            elseif ($app.Windows.Count) { $colors.Green } else { $colors.Dim }
    }
}

function Switch-Checked([int]$Index) {
    if ($Index -lt 0 -or $Index -ge $script:apps.Count) { return }
    $name = $script:apps[$Index].Name
    if ($checked.ContainsKey($name)) { $checked.Remove($name) } else { $checked[$name] = $true }
    Show-Apps
}

function Show-Confirm($Message, $OkText) {
    $dialog = New-Object System.Windows.Forms.Form
    $dialog.SuspendLayout()
    $dialog.Text = 'RAM Relief'
    $dialog.FormBorderStyle = 'FixedDialog'
    $dialog.MaximizeBox = $false
    $dialog.MinimizeBox = $false
    $dialog.ShowInTaskbar = $false
    $dialog.StartPosition = 'CenterParent'
    $dialog.BackColor = $colors.Back
    $dialog.ForeColor = $colors.Text
    $dialog.Font = $form.Font

    $text = New-Object System.Windows.Forms.TextBox
    $text.Multiline = $true
    $text.ReadOnly = $true
    $text.TabStop = $false
    $text.BorderStyle = 'None'
    if (($Message -split "`n").Count -gt 11) { $text.ScrollBars = 'Vertical' }
    $text.BackColor = $colors.Back
    $text.ForeColor = $colors.Text
    $text.Text = $Message -replace "`r?`n", "`r`n"
    $text.SetBounds(16, 16, 448, 230)
    $ok = New-FlatButton $OkText
    $ok.Dock = 'None'
    $ok.ForeColor = $colors.Red
    $ok.DialogResult = 'OK'
    $ok.SetBounds(248, 260, 216, 36)
    $cancel = New-FlatButton 'Cancel'
    $cancel.Dock = 'None'
    $cancel.DialogResult = 'Cancel'
    $cancel.SetBounds(16, 260, 216, 36)
    $dialog.Controls.AddRange(@($cancel, $ok, $text))
    $dialog.CancelButton = $cancel
    $dialog.ActiveControl = $cancel

    $dialog.AutoScaleDimensions = New-Object System.Drawing.SizeF(96, 96)
    $dialog.AutoScaleMode = 'Dpi'
    $dialog.ClientSize = New-Object System.Drawing.Size(480, 312)
    $dialog.ResumeLayout($false)
    $dialog.add_HandleCreated({ Set-TitleBar $this })
    $answer = $dialog.ShowDialog($form)
    $dialog.Dispose()
    $answer -eq 'OK'
}

function Get-RunningApps([string[]]$Names) { @([RamNative]::ListApps() | Where-Object { $Names -contains $_.Name }) }

function Wait-Closed([string[]]$Names, [double]$Seconds) {
    $limit = [DateTime]::UtcNow.AddSeconds($Seconds)
    do {
        [System.Windows.Forms.Application]::DoEvents()
        Start-Sleep -Milliseconds 200
        $left = @(Get-RunningApps $Names)
    } while ($left.Count -and [DateTime]::UtcNow -lt $limit)
    $left
}

function Close-Apps([string[]]$Names, $Command) {
    $targets = @(if ($Names) { Get-RunningApps $Names })
    if (-not $targets.Count) { Set-Status $Command 'Nothing running to close' $colors.Yellow; return }

    $open = @($targets | Where-Object { $_.Windows.Count -gt 0 })
    $background = @($targets | Where-Object { $_.Windows.Count -eq 0 })
    $message = ''
    if ($open.Count) {
        $message += "Will be asked to close normally, so they can still ask you to save:`n" + (($open | ForEach-Object { "  - $($_.Description)" }) -join "`n") + "`n`n"
    }
    if ($background.Count) {
        $message += "Running in the background, will be ended right away:`n" + (($background | ForEach-Object { "  - $($_.Description)" }) -join "`n")
    }

    Set-Busy $true
    try {
        if (-not (Show-Confirm $message 'Close them')) { Set-Status $Command 'Cancelled, nothing was closed'; return }
        Set-Status $Command 'Closing...'
        $before = [RamNative]::GetMemory()
        $wasBackground = @($background | ForEach-Object { $_.Name })
        $all = @($targets | ForEach-Object { $_.Name })
        foreach ($app in (Get-RunningApps $all)) {
            # An app that was open when the user agreed is never killed at this step.
            if ($app.Windows.Count) { [RamNative]::AskToClose($app) }
            elseif ($wasBackground -contains $app.Name) { [RamNative]::Kill($app) }
        }
        $left = @(Wait-Closed $all 5)

        if ($left.Count) {
            $message = "Still running. They may be waiting for you to save, or they moved to the tray:`n" +
                (($left | ForEach-Object { "  - $($_.Description)" }) -join "`n") +
                "`n`nIf you force them to close, any unsaved work in them is lost."
            if (Show-Confirm $message 'Force close') {
                $left = @(Get-RunningApps @($left | ForEach-Object { $_.Name }))
                foreach ($app in $left) { [RamNative]::Kill($app) }
                $left = @(Wait-Closed $all 2)
            } else {
                $left = @(Get-RunningApps $all)
            }
        }

        $leftNames = @($left | ForEach-Object { $_.Name })
        $closed = @($all | Where-Object { $leftNames -notcontains $_ })
        foreach ($name in $closed) { $checked.Remove($name) }
        $gained = ConvertTo-GainMB ([double][RamNative]::GetMemory().Available - [double]$before.Available)
        $text = "Closed $($closed.Count) of $($all.Count). Available RAM went up by $gained MB"
        if ($left.Count) { $text += "`nStill running: " + (($left | ForEach-Object { $_.Description }) -join ', ') }
        Set-Status $Command $text $(if ($left.Count) { $colors.Yellow } else { $colors.Green })
    } catch {
        Set-Status $Command "Something went wrong: $($_.Exception.Message)" $colors.Red
    } finally {
        Set-Busy $false
        Update-Meter
        Update-Apps -Sort
    }
}

function Invoke-Clean([switch]$IsFull) {
    $command = if ($IsFull) { '--full' } else { '--light' }
    Set-Busy $true
    Set-Status $command 'Cleaning...'
    try {
        $result = if ($IsFull) { Invoke-FullClean } else { Invoke-LightClean }
        Set-Status $command (Format-Result $result) $colors.Green
    } catch {
        Set-Status $command "The clean did not finish: $($_.Exception.Message)" $colors.Red
    } finally {
        Set-Busy $false
        Update-Meter
        Update-Apps
    }
}

function Start-FullClean {
    if (Test-Admin) { Invoke-Clean -IsFull; return }
    try {
        # conhost keeps -WindowStyle Hidden working when Windows Terminal is the default.
        Start-Process -FilePath 'conhost.exe' -Verb RunAs -ErrorAction Stop -ArgumentList (
            "powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File `"$scriptPath`" -Full")
        $form.Close()
    } catch {
        Set-Status '--full' 'Full clean needs admin rights, and they were not granted' $colors.Yellow
    }
}

function Select-Suggested {
    $names = @([RamNative]::ListApps() | Where-Object { Test-Suggested $_ } | ForEach-Object { $_.Name })
    foreach ($name in $names) { $checked[$name] = $true }
    if ($names.Count) {
        Set-Filter 'suggested'
        Set-Status '--suggest' "Ticked $($names.Count). Review them, then press F9 to close them" $colors.Yellow
    } else {
        Set-Status '--suggest' 'Nothing to suggest right now' $colors.Green
    }
}

function Switch-Disliked {
    $names = @($checked.Keys)
    if (-not $names.Count -and $grid.CurrentRow) { $names = @($script:apps[$grid.CurrentRow.Index].Name) }
    if (-not $names.Count) { return }
    # If all of them are already in the list this takes them out, otherwise it adds the missing ones.
    $remove = -not @($names | Where-Object { -not $disliked.ContainsKey($_) }).Count
    foreach ($name in $names) { if ($remove) { $disliked.Remove($name) } else { $disliked[$name] = $true } }
    try {
        [IO.File]::WriteAllLines($dislikedPath, [string[]]@($disliked.Keys | Sort-Object))
        $verb = if ($remove) { 'Removed from' } else { 'Added to' }
        Set-Status '--dislike' "$verb the disliked list: $($names -join ', ')" $colors.Green
    } catch {
        Set-Status '--dislike' "The list was not saved: $($_.Exception.Message)" $colors.Red
    }
    $checked.Clear()
    Update-Apps
}

function Set-Filter($Name) {
    $script:filter = $Name
    foreach ($button in $filterPanel.Controls) {
        $active = $button.Tag -eq $Name
        $button.BackColor = if ($active) { $colors.Active } else { $colors.Panel }
    }
    Update-Apps -Sort
    if ($grid.Rows.Count) { $grid.FirstDisplayedScrollingRowIndex = 0 }
}

function Set-Scroll([int]$Index) {
    $last = $grid.Rows.Count - $grid.DisplayedRowCount($false)
    if ($last -gt 0) { $grid.FirstDisplayedScrollingRowIndex = [math]::Max(0, [math]::Min($last, $Index)) }
    $scrollBar.Invalidate()
}

function Set-TitleBar($Window) { [RamNative]::SetTitleBar($Window.Handle, 0x10120E, 0xDFE8DC) }

function New-FlatButton($Text) {
    $button = New-Object System.Windows.Forms.Button
    $button.Text = $Text
    $button.Dock = 'Fill'
    $button.FlatStyle = 'Flat'
    $button.FlatAppearance.BorderColor = $colors.Line
    $button.FlatAppearance.MouseOverBackColor = $colors.Line
    $button.BackColor = $colors.Panel
    $button.ForeColor = $colors.Text
    $button.UseVisualStyleBackColor = $false
    $button
}

function New-ButtonPanel($Top, $Height, $Columns, $Rows, $Anchor) {
    $panel = New-Object System.Windows.Forms.TableLayoutPanel
    $panel.SetBounds(12, $Top, 776, $Height)
    $panel.Anchor = $Anchor
    $panel.ColumnCount = $Columns
    $panel.RowCount = $Rows
    1..$Columns | ForEach-Object { [void]$panel.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Percent', (100 / $Columns)))) }
    1..$Rows | ForEach-Object { [void]$panel.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Percent', (100 / $Rows)))) }
    $panel
}

# Draws one htop-style line:  Mem[||||||||||            11.2G/15.2G]
function Show-Bar($Graphics, $Y, $Label, $Percent, $Value) {
    $flags = [System.Windows.Forms.TextFormatFlags]'NoPadding, NoPrefix, SingleLine'
    $font = $meter.Font
    $charWidth = [System.Windows.Forms.TextRenderer]::MeasureText($Graphics, ('|' * 100), $font, [System.Drawing.Size]::Empty, $flags).Width / 100
    $draw = {
        param($Text, $Column, $Color)
        $point = New-Object System.Drawing.Point([int]($Column * $charWidth), [int]$Y)
        [System.Windows.Forms.TextRenderer]::DrawText($Graphics, $Text, $font, $point, $Color, $flags)
    }
    $end = [math]::Floor($meter.ClientSize.Width / $charWidth) - 1
    $room = $end - 5 - $Value.Length - 1
    if ($room -lt 1) { return } # minimized
    $count = [int][math]::Round($room * [math]::Min(100, [math]::Max(0, $Percent)) / 100)
    $color = if ($Percent -ge 85) { $colors.Red } elseif ($Percent -ge 65) { $colors.Yellow } else { $colors.Green }
    & $draw $Label 0 $colors.Cyan
    & $draw '[' 4 $colors.Text
    $brush = New-Object System.Drawing.SolidBrush($color)
    $height = $font.Height * 0.7
    for ($i = 0; $i -lt $count; $i++) {
        $Graphics.FillRectangle($brush, [single]((5.3 + $i) * $charWidth), [single]($Y + $font.Height * 0.2), [single]($charWidth * 0.4), [single]$height)
    }
    $brush.Dispose()
    & $draw $Value ($end - $Value.Length) $colors.Text
    & $draw ']' $end $colors.Text
}

Initialize-RamNative
[void][RamNative]::SetProcessDPIAware()
[System.Windows.Forms.Application]::EnableVisualStyles()

$form = New-Object System.Windows.Forms.Form
$form.SuspendLayout()
$form.Text = 'RAM Relief'
$iconPath = Join-Path $PSScriptRoot 'RamRelief.ico'
if (Test-Path -LiteralPath $iconPath) { $form.Icon = New-Object System.Drawing.Icon($iconPath) }
$form.Font = New-Object System.Drawing.Font('Consolas', 10)
$form.StartPosition = 'CenterScreen'
$form.BackColor = $colors.Back
$form.ForeColor = $colors.Text
$form.KeyPreview = $true
$form.ClientSize = New-Object System.Drawing.Size(800, 640)

$meter = New-Object System.Windows.Forms.PictureBox
$meter.SetBounds(12, 10, 776, 62)
$meter.Anchor = 'Top, Left, Right'
$meter.Font = New-Object System.Drawing.Font('Consolas', 11)
$meter.add_Paint({
    if (-not $script:memory) { return }
    $total = [double]$script:memory.Total
    $used = $total - $script:memory.Available
    $line = $this.ClientSize.Height / 3
    Show-Bar $_.Graphics 0 'Mem' (100 * $used / $total) ('{0:N1}G/{1:N1}G' -f ($used / 1GB), ($total / 1GB))
    Show-Bar $_.Graphics $line 'Cch' (100 * $script:memory.Cache / $total) ('{0:N1}G/{1:N1}G' -f ($script:memory.Cache / 1GB), ($total / 1GB))
    Show-Bar $_.Graphics (2 * $line) 'CPU' $script:cpuPercent ('{0:N1}%' -f $script:cpuPercent)
})
$meter.add_Resize({ $this.Invalidate() })

$filterPanel = New-ButtonPanel 78 36 5 1 'Top, Left, Right'
foreach ($item in @(@('all', 'All'), @('open', 'Open'), @('background', 'Background'), @('suggested', 'Suggested'), @('disliked', 'Disliked'))) {
    $button = New-FlatButton $item[1]
    $button.Tag = $item[0]
    $button.add_Click({ Set-Filter $this.Tag })
    $filterPanel.Controls.Add($button)
}

$grid = New-Object System.Windows.Forms.DataGridView
$grid.SetBounds(15, 120, 756, 366)
$grid.Anchor = 'Top, Bottom, Left, Right'
$grid.GetType().GetProperty('DoubleBuffered', [Reflection.BindingFlags]'Instance, NonPublic').SetValue($grid, $true, $null)
$grid.AllowUserToAddRows = $false
$grid.AllowUserToDeleteRows = $false
$grid.AllowUserToResizeRows = $false
$grid.ReadOnly = $true
$grid.MultiSelect = $false
$grid.SelectionMode = 'FullRowSelect'
$grid.RowHeadersVisible = $false
$grid.AutoSizeColumnsMode = 'Fill'
$grid.BorderStyle = 'None'
$grid.ScrollBars = 'None'
$grid.CellBorderStyle = 'None'
$grid.BackgroundColor = $colors.Back
$grid.EnableHeadersVisualStyles = $false
$grid.ColumnHeadersBorderStyle = 'None'
$grid.ColumnHeadersHeightSizeMode = 'AutoSize'
$grid.ColumnHeadersDefaultCellStyle.BackColor = $colors.Green
$grid.ColumnHeadersDefaultCellStyle.ForeColor = $colors.Back
$grid.ColumnHeadersDefaultCellStyle.SelectionBackColor = $colors.Green
$grid.ColumnHeadersDefaultCellStyle.SelectionForeColor = $colors.Back
$grid.DefaultCellStyle.BackColor = $colors.Back
$grid.DefaultCellStyle.ForeColor = $colors.Text
$grid.DefaultCellStyle.SelectionBackColor = $colors.Line
$grid.RowTemplate.Height = $form.Font.Height + 8
foreach ($column in @(@('', 7), @('App', 51), @('RAM', 14), @('CPU', 10), @('Status', 18))) {
    $index = $grid.Columns.Add("c$($grid.Columns.Count)", $column[0])
    $grid.Columns[$index].FillWeight = $column[1]
    $grid.Columns[$index].SortMode = 'NotSortable'
}
$grid.Columns[0].DefaultCellStyle.Alignment = 'MiddleCenter'
foreach ($i in 2, 3) {
    $grid.Columns[$i].DefaultCellStyle.Alignment = 'MiddleRight'
    $grid.Columns[$i].HeaderCell.Style.Alignment = 'MiddleRight'
}
foreach ($style in $grid.Columns[4].DefaultCellStyle, $grid.Columns[4].HeaderCell.Style) { $style.Padding = New-Object System.Windows.Forms.Padding(20, 0, 0, 0) }
$grid.add_CellClick({ if ($_.RowIndex -ge 0) { Switch-Checked $_.RowIndex } })

# Own scroll bar: the native one stays white on a dark window.
$scrollBar = New-Object System.Windows.Forms.PictureBox
$scrollBar.SetBounds(775, 120, 10, 366)
$scrollBar.Anchor = 'Top, Bottom, Right'
$scrollBar.BackColor = $colors.Panel
$scrollBar.add_Paint({
    $rows = $grid.Rows.Count
    $visible = $grid.DisplayedRowCount($false)
    if ($visible -lt 1 -or $rows -le $visible) { return }
    $height = $this.ClientSize.Height
    $thumb = [math]::Max(24, $height * $visible / $rows)
    $top = ($height - $thumb) * $grid.FirstDisplayedScrollingRowIndex / ($rows - $visible)
    $brush = New-Object System.Drawing.SolidBrush($colors.Active)
    $_.Graphics.FillRectangle($brush, [single]0, [single]$top, [single]$this.ClientSize.Width, [single]$thumb)
    $brush.Dispose()
})
$scrollTo = {
    if ($_.Button -ne 'Left') { return }
    $rows = $grid.Rows.Count
    $visible = $grid.DisplayedRowCount($false)
    if ($visible -lt 1 -or $rows -le $visible) { return }
    $height = $this.ClientSize.Height
    $thumb = [math]::Max(24, $height * $visible / $rows)
    Set-Scroll ([math]::Round(($_.Y - $thumb / 2) / [math]::Max(1, $height - $thumb) * ($rows - $visible)))
}
$scrollBar.add_MouseDown($scrollTo)
$scrollBar.add_MouseMove($scrollTo)
$scrollBar.add_Resize({ $this.Invalidate() })
$grid.add_Scroll({ $scrollBar.Invalidate() })
$grid.add_MouseWheel({ Set-Scroll ($grid.FirstDisplayedScrollingRowIndex - 3 * [math]::Sign($_.Delta)) })

$promptLabel = New-Object System.Windows.Forms.Label
$promptLabel.SetBounds(12, 494, 776, 22)
$promptLabel.Anchor = 'Bottom, Left, Right'
$promptLabel.ForeColor = $colors.Green
$statusLabel = New-Object System.Windows.Forms.Label
$statusLabel.SetBounds(12, 518, 776, 40)
$statusLabel.Anchor = 'Bottom, Left, Right'
$statusLabel.UseMnemonic = $false

$actions = [ordered]@{
    F2  = @('Light clean', { Invoke-Clean })
    F3  = @('Full clean (admin)', { Start-FullClean })
    F4  = @('Tick suggested', { Select-Suggested })
    F5  = @('Refresh + sort', { Update-Meter; Update-Apps -Sort })
    F6  = @('Dislike on/off', { Switch-Disliked })
    F8  = @('Close disliked', { Close-Apps @($disliked.Keys) '--kill-disliked' })
    F9  = @('Close ticked', { Close-Apps @($checked.Keys) '--kill' })
    F10 = @('Quit', { $form.Close() })
}
$actionPanel = New-ButtonPanel 560 74 4 2 'Bottom, Left, Right'
foreach ($key in $actions.Keys) {
    $button = New-FlatButton "$key $($actions[$key][0])"
    $button.Tag = $key
    if ($key -in 'F8', 'F9') { $button.ForeColor = $colors.Red }
    $button.add_Click({ & $actions[$this.Tag][1] })
    $actionPanel.Controls.Add($button)
}

$form.Controls.AddRange(@($meter, $filterPanel, $grid, $scrollBar, $promptLabel, $statusLabel, $actionPanel))
$form.AutoScaleDimensions = New-Object System.Drawing.SizeF(96, 96)
$form.AutoScaleMode = 'Dpi'
$form.ResumeLayout($false)
$form.PerformLayout()
$form.MinimumSize = $form.Size

$form.add_HandleCreated({ Set-TitleBar $this })
$form.add_KeyDown({
    if ($script:busy) { return }
    $key = "$($_.KeyCode)"
    if ($actions.Contains($key) -and -not $_.Alt) {
        $_.Handled = $true
        & $actions[$key][1]
    } elseif ($key -eq 'Space' -and $grid.Focused -and $grid.CurrentRow) {
        $_.Handled = $true
        Switch-Checked $grid.CurrentRow.Index
    }
})
$form.add_FormClosing({ if ($script:busy) { $_.Cancel = $true } })

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 3000
$timer.add_Tick({
    if ($script:busy -or $form.WindowState -eq 'Minimized') { return }
    Update-Meter
    Update-Apps
})

$form.add_Shown({
    $form.Activate()
    $grid.Focus()
    if ($Full -and (Test-Admin)) { Invoke-Clean -IsFull }
})

Update-Meter
Set-Filter 'all'
Set-Status '' 'Tick the apps you want to close, then press F9' $colors.Dim
$timer.Start()
[void]$form.ShowDialog()
$timer.Dispose()
$form.Dispose()