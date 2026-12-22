// The small icon next to the clock. It holds no list and runs no timer: it only waits for a click
// or Ctrl+Alt+R, and starts the full window (RamRelief.ps1) as a separate process that ends when closed.
using System;
using System.ComponentModel;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;

[assembly: AssemblyTitle("RAM Relief")]

class Tray : NativeWindow {
    [StructLayout(LayoutKind.Sequential)]
    class MEMORYSTATUSEX {
        public uint Length = 64;
        public uint LoadPercent;
        public ulong TotalPhys, AvailPhys, TotalPageFile, AvailPageFile, TotalVirtual, AvailVirtual, AvailExtended;
    }

    [DllImport("kernel32.dll")] static extern bool GlobalMemoryStatusEx([In, Out] MEMORYSTATUSEX status);
    [DllImport("kernel32.dll")] static extern IntPtr OpenProcess(uint access, bool inherit, int pid);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr handle);
    [DllImport("psapi.dll")] static extern bool EmptyWorkingSet(IntPtr process);
    [DllImport("user32.dll")] static extern bool RegisterHotKey(IntPtr window, int id, uint modifiers, uint key);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern IntPtr FindWindowEx(IntPtr parent, IntPtr after, string cls, string title);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window, out int pid);
    [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr window);
    [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr window, int command);
    [DllImport("user32.dll")] static extern bool IsIconic(IntPtr window);

    const int WM_HOTKEY = 0x0312;
    static Process started; // the window we last started
    readonly NotifyIcon icon = new NotifyIcon();
    readonly System.Windows.Forms.Timer settle = new System.Windows.Forms.Timer();

    [STAThread]
    static void Main(string[] args) {
        // Signing in starts it with --tray; opening it from the Start menu also shows the window.
        if (Array.IndexOf(args, "--tray") < 0) OpenWindow();
        bool first;
        using (Mutex mutex = new Mutex(true, "RamReliefTray", out first)) {
            if (!first) return;
            Tray tray = new Tray();
            Application.Run();
            tray.icon.Dispose();
        }
    }

    Tray() {
        CreateHandle(new CreateParams());
        // MOD_ALT | MOD_CONTROL | MOD_NOREPEAT. Fails if another program already uses the shortcut.
        bool hotkey = RegisterHotKey(Handle, 1, 0x4003, (uint)Keys.R);

        ContextMenu menu = new ContextMenu();
        MenuItem open = menu.MenuItems.Add(hotkey ? "Open RAM Relief\tCtrl+Alt+R" : "Open RAM Relief", delegate { OpenWindow(); settle.Start(); });
        open.DefaultItem = true;
        menu.MenuItems.Add("Light clean now", delegate { LightClean(); });
        menu.MenuItems.Add("Full clean (admin)", delegate { StartWindow(true); settle.Start(); });
        menu.MenuItems.Add("-");
        menu.MenuItems.Add("Quit", delegate { icon.Visible = false; Application.Exit(); });

        icon.Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
        icon.ContextMenu = menu;
        icon.MouseClick += delegate(object sender, MouseEventArgs e) { if (e.Button == MouseButtons.Left) { OpenWindow(); settle.Start(); } };
        icon.MouseMove += delegate { UpdateText(); }; // read only while the mouse is over the icon
        UpdateText();
        icon.Visible = true;

        // Runs once after starting up and after each use, to hand back the memory that took.
        settle.Interval = 3000;
        settle.Tick += delegate { settle.Stop(); TrimSelf(); };
        settle.Start();
    }

    protected override void WndProc(ref Message m) {
        if (m.Msg == WM_HOTKEY) { OpenWindow(); settle.Start(); }
        base.WndProc(ref m);
    }

    void UpdateText() {
        string text = "RAM Relief - " + ReadMemory().LoadPercent + "% used";
        if (icon.Text != text) icon.Text = text;
    }

    static MEMORYSTATUSEX ReadMemory() {
        MEMORYSTATUSEX memory = new MEMORYSTATUSEX();
        GlobalMemoryStatusEx(memory);
        return memory;
    }

    static IntPtr FindOpenWindow() {
        IntPtr window = IntPtr.Zero;
        while ((window = FindWindowEx(IntPtr.Zero, window, null, "RAM Relief")) != IntPtr.Zero) {
            // A folder window can have the same title, so check who owns it.
            int pid;
            GetWindowThreadProcessId(window, out pid);
            try {
                using (Process owner = Process.GetProcessById(pid))
                    if (owner.ProcessName.Equals("powershell", StringComparison.OrdinalIgnoreCase)) return window;
            } catch (ArgumentException) { } // it just closed
        }
        return IntPtr.Zero;
    }

    static void OpenWindow() {
        IntPtr window = FindOpenWindow();
        if (window != IntPtr.Zero) {
            if (IsIconic(window)) ShowWindow(window, 9); // SW_RESTORE
            SetForegroundWindow(window);
        } else if (started == null || started.HasExited) { // otherwise it is still opening
            StartWindow(false);
        }
    }

    static void StartWindow(bool fullClean) {
        // conhost keeps the console hidden when Windows Terminal is the default.
        ProcessStartInfo start = new ProcessStartInfo("conhost.exe",
            "powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File \""
            + Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "RamRelief.ps1") + "\"" + (fullClean ? " -Full" : ""));
        start.UseShellExecute = fullClean; // only the admin prompt needs the shell, which costs memory
        if (fullClean) start.Verb = "runas";
        try {
            Process process = Process.Start(start);
            if (!fullClean) started = process;
        } catch (Win32Exception) { } // admin prompt declined
    }

    void LightClean() {
        ulong before = ReadMemory().AvailPhys;
        foreach (Process process in Process.GetProcesses()) {
            using (process) {
                IntPtr handle = OpenProcess(0x1100, false, process.Id); // SET_QUOTA | QUERY_LIMITED_INFORMATION
                if (handle == IntPtr.Zero) continue;
                EmptyWorkingSet(handle);
                CloseHandle(handle);
            }
        }
        Thread.Sleep(700);
        long gained = ((long)ReadMemory().AvailPhys - (long)before) / (1024 * 1024);
        icon.ShowBalloonTip(4000, "Light clean",
            gained > 0 ? "Available RAM went up by " + gained + " MB" : "Available RAM did not go up this time", ToolTipIcon.None);
        settle.Start();
    }

    static void TrimSelf() {
        GC.Collect();
        using (Process self = Process.GetCurrentProcess()) EmptyWorkingSet(self.Handle);
    }
}
