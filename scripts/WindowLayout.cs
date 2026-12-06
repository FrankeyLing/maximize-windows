using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

namespace WindowLayoutSkill
{
    public sealed class MonitorInfo
    {
        public int index { get; internal set; }
        public string device { get; internal set; }
        public bool primary { get; internal set; }
        public int left { get; internal set; }
        public int top { get; internal set; }
        public int right { get; internal set; }
        public int bottom { get; internal set; }
        public int workLeft { get; internal set; }
        public int workTop { get; internal set; }
        public int workRight { get; internal set; }
        public int workBottom { get; internal set; }
        internal IntPtr Handle;
    }

    public sealed class WindowResult
    {
        public string handle { get; internal set; }
        public int processId { get; internal set; }
        public string status { get; internal set; }
        public string reason { get; internal set; }
        internal IntPtr Handle;
        internal uint ThreadId;
    }

    public sealed class RunResult
    {
        public string mode { get; internal set; }
        public string target { get; internal set; }
        public int matched { get; internal set; }
        public int changed { get; internal set; }
        public int alreadyMaximized { get; internal set; }
        public int failed { get; internal set; }
        public int skippedUnsupported { get; internal set; }
        public List<WindowResult> windows { get; private set; }
        internal RunResult() { windows = new List<WindowResult>(); }
    }

    public static class Desktop
    {
        private const int ShowNormalWithoutActivation = 4, ShowMaximized = 3;
        private const int Style = -16, ExtendedStyle = -20;
        private const int MaximizeBox = 0x10000, ChildWindow = 0x40000000;
        private const int ToolWindow = 0x80, AppWindow = 0x40000, NoActivate = 0x08000000;
        private const int Owner = 4, Cloaked = 14;
        private const uint NoZOrder = 0x0004, NoActivation = 0x0010;
        private const uint NoOwnerZOrder = 0x0200, AsyncWindowPosition = 0x4000;
        private const int StageTimeoutMs = 1500;

        [StructLayout(LayoutKind.Sequential)]
        private struct Rectangle { internal int Left, Top, Right, Bottom; }

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        private struct NativeMonitor
        {
            internal int Size;
            internal Rectangle Bounds, Work;
            internal uint Flags;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)]
            internal string Device;
        }

        private delegate bool MonitorCallback(IntPtr monitor, IntPtr dc, IntPtr rect, IntPtr data);
        private delegate bool WindowCallback(IntPtr window, IntPtr data);

        [DllImport("user32.dll", SetLastError = true)]
        private static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool EnumDisplayMonitors(IntPtr dc, IntPtr clip, MonitorCallback callback, IntPtr data);
        [DllImport("user32.dll", EntryPoint = "GetMonitorInfoW", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern bool GetMonitorInfo(IntPtr monitor, ref NativeMonitor info);
        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool EnumWindows(WindowCallback callback, IntPtr data);
        [DllImport("user32.dll")]
        private static extern bool IsWindowVisible(IntPtr window);
        [DllImport("user32.dll")]
        private static extern bool IsIconic(IntPtr window);
        [DllImport("user32.dll")]
        private static extern bool IsZoomed(IntPtr window);
        [DllImport("user32.dll")]
        private static extern IntPtr GetShellWindow();
        [DllImport("user32.dll")]
        private static extern IntPtr GetWindow(IntPtr window, uint command);
        [DllImport("user32.dll", EntryPoint = "GetWindowLongW", SetLastError = true)]
        private static extern int GetWindowLong(IntPtr window, int index);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        private static extern int GetClassName(IntPtr window, StringBuilder name, int capacity);
        [DllImport("user32.dll")]
        private static extern uint GetWindowThreadProcessId(IntPtr window, out uint process);
        [DllImport("dwmapi.dll")]
        private static extern int DwmGetWindowAttribute(IntPtr window, uint attribute, out int value, int length);
        [DllImport("user32.dll")]
        private static extern IntPtr MonitorFromWindow(IntPtr window, uint fallback);
        [DllImport("user32.dll")]
        private static extern bool ShowWindowAsync(IntPtr window, int command);
        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool GetWindowRect(IntPtr window, out Rectangle rect);
        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool SetWindowPos(IntPtr window, IntPtr after, int x, int y, int width, int height, uint flags);
        [DllImport("user32.dll")]
        private static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")]
        private static extern bool SetForegroundWindow(IntPtr window);

        // Monitor bounds and window rectangles must be read on the same, per-monitor-aware thread.
        private sealed class DpiScope : IDisposable
        {
            private readonly IntPtr previous;
            internal DpiScope()
            {
                previous = SetThreadDpiAwarenessContext(new IntPtr(-4)); // Per-monitor v2
                if (previous == IntPtr.Zero)
                    previous = SetThreadDpiAwarenessContext(new IntPtr(-3)); // Per-monitor v1
                if (previous == IntPtr.Zero) throw new Win32Exception(Marshal.GetLastWin32Error());
            }
            public void Dispose() { SetThreadDpiAwarenessContext(previous); }
        }

        public static MonitorInfo[] ListMonitors()
        {
            using (new DpiScope()) return ReadMonitors();
        }

        private static MonitorInfo[] ReadMonitors()
        {
            if (!Environment.UserInteractive)
                throw new InvalidOperationException("Run in the signed-in user's interactive Windows desktop session.");
            List<MonitorInfo> monitors = new List<MonitorInfo>();
            bool enumerated = EnumDisplayMonitors(IntPtr.Zero, IntPtr.Zero, delegate(IntPtr handle, IntPtr dc, IntPtr rect, IntPtr data)
            {
                NativeMonitor native = new NativeMonitor();
                native.Size = Marshal.SizeOf(typeof(NativeMonitor));
                if (!GetMonitorInfo(handle, ref native)) return false;
                monitors.Add(new MonitorInfo {
                    Handle = handle, device = native.Device, primary = (native.Flags & 1) != 0,
                    left = native.Bounds.Left, top = native.Bounds.Top,
                    right = native.Bounds.Right, bottom = native.Bounds.Bottom,
                    workLeft = native.Work.Left, workTop = native.Work.Top,
                    workRight = native.Work.Right, workBottom = native.Work.Bottom
                });
                return true;
            }, IntPtr.Zero);
            if (!enumerated || monitors.Count == 0)
                throw new InvalidOperationException("Could not read the active monitor layout from this desktop session.");
            monitors.Sort(delegate(MonitorInfo a, MonitorInfo b) {
                int order = b.primary.CompareTo(a.primary);
                return order != 0 ? order : StringComparer.OrdinalIgnoreCase.Compare(a.device, b.device);
            });
            for (int i = 0; i < monitors.Count; i++) monitors[i].index = i + 1;
            return monitors.ToArray();
        }

        private static MonitorInfo SelectMonitor(string selector, MonitorInfo[] monitors)
        {
            string name = (selector ?? "").Trim();
            foreach (MonitorInfo monitor in monitors)
            {
                if (String.Equals(name, "primary", StringComparison.OrdinalIgnoreCase) && monitor.primary) return monitor;
                if (String.Equals(name, monitor.device, StringComparison.OrdinalIgnoreCase) ||
                    String.Equals(@"\\.\" + name, monitor.device, StringComparison.OrdinalIgnoreCase) ||
                    name == monitor.index.ToString(CultureInfo.InvariantCulture)) return monitor;
            }
            throw new ArgumentException("Unknown monitor '" + selector + "'. List the monitors to see the current choices.");
        }

        private static bool IsApplicationWindow(IntPtr window, IntPtr shell)
        {
            if (window == shell || !IsWindowVisible(window)) return false;
            int extended = GetWindowLong(window, ExtendedStyle);
            if ((extended & (ToolWindow | NoActivate)) != 0 || (GetWindowLong(window, Style) & ChildWindow) != 0) return false;
            if ((extended & AppWindow) == 0 && GetWindow(window, Owner) != IntPtr.Zero) return false;
            StringBuilder name = new StringBuilder(256);
            if (GetClassName(window, name, name.Capacity) == 0) return false;
            switch (name.ToString())
            {
                case "Progman":
                case "WorkerW":
                case "Shell_TrayWnd":
                case "Shell_SecondaryTrayWnd": return false;
            }
            return true;
        }

        private static bool SameWindow(WindowResult item)
        {
            uint process;
            uint thread = GetWindowThreadProcessId(item.Handle, out process);
            return thread != 0 && thread == item.ThreadId && process == (uint)item.processId;
        }

        private static bool IsComplete(IntPtr window, MonitorInfo target)
        {
            return !IsIconic(window) && IsZoomed(window) && MonitorFromWindow(window, 0) == target.Handle;
        }

        private static bool WaitFor(WindowResult item, Func<bool> reached)
        {
            Stopwatch timer = Stopwatch.StartNew();
            do
            {
                if (!SameWindow(item)) return false;
                if (reached()) return true;
                Thread.Sleep(20);
            } while (timer.ElapsedMilliseconds < StageTimeoutMs);
            return SameWindow(item) && reached();
        }

        private static string LastError(string operation)
        {
            int error = Marshal.GetLastWin32Error();
            return operation + " failed (" + error + "): " + new Win32Exception(error).Message;
        }

        private static string Maximize(WindowResult item, MonitorInfo target)
        {
            IntPtr window = item.Handle;
            if (!SameWindow(item)) return "Window closed or changed owner.";
            if (MonitorFromWindow(window, 0) != target.Handle)
            {
                // Restoring a window minimized from maximized can reveal the maximized state first.
                if (IsIconic(window))
                {
                    if (!ShowWindowAsync(window, ShowNormalWithoutActivation)) return "Windows rejected the unminimize request.";
                    if (!WaitFor(item, delegate { return !IsIconic(window); }))
                        return "Could not verify that the window was unminimized before moving.";
                }
                if (IsZoomed(window))
                {
                    if (!ShowWindowAsync(window, ShowNormalWithoutActivation)) return "Windows rejected the restore request.";
                    if (!WaitFor(item, delegate { return !IsIconic(window) && !IsZoomed(window); }))
                        return "Could not verify restoration before moving.";
                }
                Rectangle current;
                if (!GetWindowRect(window, out current)) return LastError("GetWindowRect");
                // SetWindowPos uses screen coordinates, including negative coordinates left of the primary monitor.
                int areaWidth = target.workRight - target.workLeft, areaHeight = target.workBottom - target.workTop;
                int width = Math.Min(areaWidth, Math.Max(1, current.Right - current.Left));
                int height = Math.Min(areaHeight, Math.Max(1, current.Bottom - current.Top));
                int x = target.workLeft + (areaWidth - width) / 2;
                int y = target.workTop + (areaHeight - height) / 2;
                if (!SameWindow(item)) return "Window closed or changed owner.";
                if (!SetWindowPos(window, IntPtr.Zero, x, y, width, height,
                    NoActivation | NoZOrder | NoOwnerZOrder | AsyncWindowPosition)) return LastError("SetWindowPos");
                if (!WaitFor(item, delegate { return MonitorFromWindow(window, 0) == target.Handle; }))
                    return "Could not verify movement to the target monitor.";
            }
            if (!SameWindow(item)) return "Window closed or changed owner.";
            if (!ShowWindowAsync(window, ShowMaximized)) return "Windows rejected the maximize request.";
            if (!WaitFor(item, delegate { return IsComplete(window, target); }))
                return "Could not verify a maximized window on the target monitor.";
            return null;
        }

        public static RunResult Run(string monitor, int processId, bool preview)
        {
            if (processId < 0) throw new ArgumentOutOfRangeException("processId");
            using (new DpiScope())
            {
                MonitorInfo target = SelectMonitor(monitor, ReadMonitors());
                if (target.workRight <= target.workLeft || target.workBottom <= target.workTop)
                    throw new InvalidOperationException("The target monitor has no usable work area.");
                RunResult result = new RunResult { mode = preview ? "preview" : "apply", target = target.device };
                List<IntPtr> snapshot = new List<IntPtr>();
                if (!EnumWindows(delegate(IntPtr handle, IntPtr data) { snapshot.Add(handle); return true; }, IntPtr.Zero))
                    throw new Win32Exception(Marshal.GetLastWin32Error());
                IntPtr shell = GetShellWindow(), foreground = GetForegroundWindow();
                // Process the frontmost windows last because native maximization can activate each window.
                snapshot.Reverse();
                if (snapshot.Remove(foreground)) snapshot.Add(foreground);
                HashSet<IntPtr> touched = new HashSet<IntPtr>();
                foreach (IntPtr window in snapshot)
                {
                    uint process;
                    uint thread = GetWindowThreadProcessId(window, out process);
                    if (thread == 0 || (processId != 0 && process != (uint)processId) || !IsApplicationWindow(window, shell))
                        continue;
                    int cloaked;
                    int hr = DwmGetWindowAttribute(window, Cloaked, out cloaked, sizeof(int));
                    if (hr == 0 && cloaked != 0) continue;
                    if ((GetWindowLong(window, Style) & MaximizeBox) == 0 && !IsZoomed(window))
                    {
                        result.skippedUnsupported++;
                        continue;
                    }
                    WindowResult item = new WindowResult {
                        Handle = window, ThreadId = thread, handle = "0x" + window.ToInt64().ToString("X"),
                        processId = (int)process
                    };
                    result.windows.Add(item);
                    result.matched++;
                    if (hr != 0)
                        item.reason = "Could not check desktop visibility (0x" + hr.ToString("X8") + ").";
                    else if (!SameWindow(item)) item.reason = "Window closed or changed owner.";
                    else if (IsComplete(window, target))
                    {
                        item.status = "alreadyMaximized";
                        result.alreadyMaximized++;
                        continue;
                    }
                    else if (preview)
                    {
                        item.status = "wouldMaximize";
                        continue;
                    }
                    else
                    {
                        touched.Add(window);
                        item.reason = Maximize(item, target);
                    }
                    if (item.reason == null)
                    {
                        item.status = "changed";
                        result.changed++;
                    }
                    else
                    {
                        item.status = "failed";
                        result.failed++;
                    }
                }
                // Leave a newly selected, unrelated foreground application alone.
                IntPtr current = GetForegroundWindow();
                if (current != foreground && touched.Contains(current) && IsWindowVisible(foreground) && !IsIconic(foreground))
                    SetForegroundWindow(foreground);
                return result;
            }
        }
    }
}
