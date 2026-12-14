using Godot;
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;

public partial class TransparentWindow : Node
{
    [DllImport("user32.dll")]
    private static extern int SetWindowLong(IntPtr hWnd, int nIndex, uint dwNewLong);

    [DllImport("user32.dll")]
    private static extern IntPtr GetForegroundWindow();

    [DllImport("user32.dll")]
    private static extern IntPtr GetDesktopWindow();

    [DllImport("user32.dll")]
    private static extern IntPtr GetShellWindow();

    [DllImport("user32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool GetWindowRect(IntPtr hWnd, out WinRect lpRect);

    [DllImport("user32.dll", CharSet = CharSet.Auto)]
    private static extern int GetClassName(IntPtr hWnd, StringBuilder lpClassName, int nMaxCount);

    [DllImport("user32.dll")]
    private static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);

    [DllImport("user32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool GetLastInputInfo(ref LastInputInfo plii);

    [StructLayout(LayoutKind.Sequential)]
    private struct WinRect
    {
        public int Left;
        public int Top;
        public int Right;
        public int Bottom;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct LastInputInfo
    {
        public uint cbSize;
        public uint dwTime;
    }

    private const int GwlExStyle = -20;
    private const int WsExLayered = 0x80000;
    private const int WsExTransparent = 0x20;

    [StructLayout(LayoutKind.Sequential)]
    private struct XRectangle
    {
        public short X;
        public short Y;
        public ushort Width;
        public ushort Height;
    }

    [DllImport("libXext.so.6", CallingConvention = CallingConvention.Cdecl)]
    private static extern int XShapeQueryExtension(IntPtr display, out int eventBase, out int errorBase);

    [DllImport("libXext.so.6", CallingConvention = CallingConvention.Cdecl)]
    private static extern void XShapeCombineRectangles(
        IntPtr display,
        nuint destinationWindow,
        int destinationKind,
        int xOffset,
        int yOffset,
        [In] XRectangle[] rectangles,
        int rectangleCount,
        int operation,
        int ordering);

    [DllImport("libX11.so.6", CallingConvention = CallingConvention.Cdecl)]
    private static extern int XFlush(IntPtr display);

    private const int ShapeInput = 2;
    private const int ShapeSet = 0;
    private const int Unsorted = 0;

    private static readonly HashSet<string> IgnoredShellClasses = new(StringComparer.OrdinalIgnoreCase)
    {
        "Progman",
        "WorkerW",
        "Shell_TrayWnd",
        "Shell_SecondaryTrayWnd",
        "Windows.UI.Core.CoreWindow",
        "XamlExplorerHostIslandWindow",
    };

    private static readonly HashSet<string> IgnoredIdleProcesses = new(StringComparer.OrdinalIgnoreCase)
    {
        "Idle",
        "LockApp",
        "SearchHost",
        "SearchApp",
        "StartMenuExperienceHost",
        "ShellExperienceHost",
        "TextInputHost",
        "dwm",
    };

    private static readonly Dictionary<string, string> FriendlyAppNames = new(StringComparer.OrdinalIgnoreCase)
    {
        ["Code"] = "VS Code",
        ["devenv"] = "Visual Studio",
        ["rider64"] = "JetBrains Rider",
        ["pycharm64"] = "PyCharm",
        ["idea64"] = "IntelliJ IDEA",
        ["chrome"] = "Chrome 浏览器",
        ["msedge"] = "Edge 浏览器",
        ["firefox"] = "Firefox 浏览器",
        ["arc"] = "Arc 浏览器",
        ["WeChat"] = "微信",
        ["Weixin"] = "微信",
        ["QQ"] = "QQ",
        ["TIM"] = "TIM",
        ["feishu"] = "飞书",
        ["Lark"] = "飞书",
        ["DingTalk"] = "钉钉",
        ["WINWORD"] = "Word",
        ["EXCEL"] = "Excel",
        ["POWERPNT"] = "PowerPoint",
        ["wps"] = "WPS Office",
        ["Notion"] = "Notion",
        ["Obsidian"] = "Obsidian",
        ["Typora"] = "Typora",
        ["WindowsTerminal"] = "终端 (Terminal)",
        ["powershell"] = "PowerShell",
        ["pwsh"] = "PowerShell",
        ["cmd"] = "命令提示符",
        ["explorer"] = "文件资源管理器",
        ["cloudmusic"] = "网易云音乐",
        ["QQMusic"] = "QQ音乐",
        ["Spotify"] = "Spotify",
        ["bilibili"] = "哔哩哔哩",
        ["PotPlayerMini64"] = "PotPlayer",
        ["vlc"] = "VLC 播放器",
        ["Photoshop"] = "Photoshop",
        ["Figma"] = "Figma",
        ["Blender"] = "Blender",
        ["Unity"] = "Unity",
    };

    private IntPtr _hWnd;
    private uint _ownPid;
    private bool _isWindows;
    private bool _isX11;
    private bool _xShapeAvailable;
    private IntPtr _xDisplay = IntPtr.Zero;
    private nuint _xWindow;

    private bool _initialized;
    private bool _lastClickthroughState;
    private bool _lowPowerMode;

    private int _maxFPSIdle = 45;
    private int _maxFPSInteract = 60;
    private int _maxFPSLowPower = 15;

    private readonly Dictionary<long, Rect2I> _inputRects = new();
    private bool _inputRectsDirty;

    public override void _Ready()
    {
        _isWindows = OperatingSystem.IsWindows();
        _isX11 = OperatingSystem.IsLinux() && DisplayServer.GetName() == "X11";
        _ownPid = (uint)System.Environment.ProcessId;

        Window window = GetWindow();
        window.Transparent = true;
        window.TransparentBg = true;

        if (_isWindows)
        {
            long rawHandle = DisplayServer.WindowGetNativeHandle(DisplayServer.HandleType.WindowHandle, window.GetWindowId());
            _hWnd = new IntPtr(rawHandle);
            if (_hWnd != IntPtr.Zero)
            {
                SetWindowLong(_hWnd, GwlExStyle, WsExLayered);
            }
            SetClickThrough(true);
            _initialized = true;
            return;
        }

        if (_isX11)
        {
            InitX11InputRegions();
            ApplyTargetFps();
            _initialized = true;
            return;
        }

        window.MousePassthrough = true;
        _lastClickthroughState = true;
        ApplyTargetFps();
        _initialized = true;
    }

    public override void _Process(double _delta)
    {
        if (UsesInputRegions() && _inputRectsDirty)
        {
            ApplyX11InputRegion();
        }
    }

    public bool UsesInputRegions()
    {
        return _isX11 && _xShapeAvailable;
    }

    /// <summary>
    /// 获取距离用户上一次键盘/鼠标操作的系统闲置秒数（纯本地统计，不读取任何按键内容）
    /// </summary>
    public float GetSystemIdleSeconds()
    {
        if (!_isWindows || DisplayServer.GetName() == "headless")
        {
            return 0.0f;
        }

        var info = new LastInputInfo
        {
            cbSize = (uint)Marshal.SizeOf<LastInputInfo>(),
            dwTime = 0,
        };
        if (!GetLastInputInfo(ref info))
        {
            return 0.0f;
        }

        uint nowTicks = unchecked((uint)System.Environment.TickCount);
        uint elapsedMs = unchecked(nowTicks - info.dwTime);
        return elapsedMs / 1000.0f;
    }

    /// <summary>
    /// 获取当前前台活跃应用程序的友好名称（仅读取进程名，绝不读取窗口标题或隐私内容）
    /// </summary>
    public string GetForegroundAppName()
    {
        if (!_isWindows || DisplayServer.GetName() == "headless")
        {
            return "";
        }

        IntPtr fg = GetForegroundWindow();
        if (fg == IntPtr.Zero || fg == _hWnd || fg == GetDesktopWindow() || fg == GetShellWindow())
        {
            return "";
        }

        var classBuilder = new StringBuilder(128);
        int len = GetClassName(fg, classBuilder, classBuilder.Capacity);
        if (len > 0 && IgnoredShellClasses.Contains(classBuilder.ToString()))
        {
            return "";
        }

        _ = GetWindowThreadProcessId(fg, out uint pid);
        if (pid == 0 || pid == _ownPid)
        {
            return "";
        }

        try
        {
            using Process proc = Process.GetProcessById((int)pid);
            string rawName = proc.ProcessName ?? "";
            if (string.IsNullOrWhiteSpace(rawName) || IgnoredIdleProcesses.Contains(rawName))
            {
                return "";
            }
            if (rawName.StartsWith("Godot", StringComparison.OrdinalIgnoreCase))
            {
                return "Godot 引擎";
            }
            if (FriendlyAppNames.TryGetValue(rawName, out string friendly))
            {
                return friendly;
            }
            return rawName;
        }
        catch
        {
            return "";
        }
    }

    /// <summary>
    /// 检测当前显示器上是否有其他前景全屏软件/游戏（排除桌面与任务栏外壳）
    /// </summary>
    public bool IsForegroundFullscreen()
    {
        if (!_isWindows || DisplayServer.GetName() == "headless")
        {
            return false;
        }

        IntPtr fg = GetForegroundWindow();
        if (fg == IntPtr.Zero || fg == _hWnd || fg == GetDesktopWindow() || fg == GetShellWindow())
        {
            return false;
        }

        var classBuilder = new StringBuilder(128);
        int len = GetClassName(fg, classBuilder, classBuilder.Capacity);
        if (len > 0 && IgnoredShellClasses.Contains(classBuilder.ToString()))
        {
            return false;
        }

        if (!GetWindowRect(fg, out WinRect rect))
        {
            return false;
        }

        int screenIndex = DisplayServer.WindowGetCurrentScreen(GetWindow().GetWindowId());
        Vector2I screenPos = DisplayServer.ScreenGetPosition(screenIndex);
        Vector2I screenSize = DisplayServer.ScreenGetSize(screenIndex);
        if (screenSize.X <= 0 || screenSize.Y <= 0)
        {
            return false;
        }

        return rect.Left <= screenPos.X
            && rect.Top <= screenPos.Y
            && rect.Right >= screenPos.X + screenSize.X
            && rect.Bottom >= screenPos.Y + screenSize.Y;
    }

    public void SetFramerateLimits(int idleFps, int interactFps, int lowPowerFps = 15)
    {
        _maxFPSIdle = Math.Clamp(idleFps, 10, 240);
        _maxFPSInteract = Math.Clamp(interactFps, 15, 240);
        _maxFPSLowPower = Math.Clamp(lowPowerFps, 5, 60);
        ApplyTargetFps();
    }

    public void SetLowPowerMode(bool enabled)
    {
        if (_lowPowerMode == enabled)
        {
            return;
        }
        _lowPowerMode = enabled;
        ApplyTargetFps();
    }

    private void ApplyTargetFps()
    {
        if (_lowPowerMode && _lastClickthroughState)
        {
            Engine.MaxFps = _maxFPSLowPower;
            return;
        }
        Engine.MaxFps = _lastClickthroughState ? _maxFPSIdle : _maxFPSInteract;
    }

    private void InitX11InputRegions()
    {
        try
        {
            long displayHandle = DisplayServer.WindowGetNativeHandle(DisplayServer.HandleType.DisplayHandle, GetWindow().GetWindowId());
            long windowHandle = DisplayServer.WindowGetNativeHandle(DisplayServer.HandleType.WindowHandle, GetWindow().GetWindowId());

            _xDisplay = new IntPtr(displayHandle);
            _xWindow = unchecked((nuint)windowHandle);

            if (_xDisplay == IntPtr.Zero || _xWindow == 0)
            {
                GD.PushWarning("Sakura: Could not get X11 display/window handles. Falling back to Godot mouse passthrough.");
                GetWindow().MousePassthrough = true;
                return;
            }

            if (XShapeQueryExtension(_xDisplay, out _, out _) == 0)
            {
                GD.PushWarning("Sakura: XShape is not available. Falling back to Godot mouse passthrough.");
                GetWindow().MousePassthrough = true;
                return;
            }

            _xShapeAvailable = true;
            GetWindow().MousePassthrough = false;

            _inputRectsDirty = true;
            ApplyX11InputRegion();
        }
        catch (DllNotFoundException e)
        {
            GD.PushWarning($"Sakura: X11 input-region library missing: {e.Message}");
            GetWindow().MousePassthrough = true;
        }
        catch (EntryPointNotFoundException e)
        {
            GD.PushWarning($"Sakura: X11 input-region function missing: {e.Message}");
            GetWindow().MousePassthrough = true;
        }
    }

    public void SetInputRect(long id, Rect2 rect, bool enabled)
    {
        if (!UsesInputRegions())
        {
            return;
        }

        if (!enabled || rect.Size.X <= 0.0f || rect.Size.Y <= 0.0f)
        {
            RemoveInputRect(id);
            return;
        }

        int x1 = (int)Math.Floor(rect.Position.X);
        int y1 = (int)Math.Floor(rect.Position.Y);
        int x2 = (int)Math.Ceiling(rect.End.X);
        int y2 = (int)Math.Ceiling(rect.End.Y);

        var pixelRect = new Rect2I(x1, y1, x2 - x1, y2 - y1);
        if (pixelRect.Size.X <= 0 || pixelRect.Size.Y <= 0)
        {
            RemoveInputRect(id);
            return;
        }

        if (_inputRects.TryGetValue(id, out Rect2I oldRect) && oldRect == pixelRect)
        {
            return;
        }

        _inputRects[id] = pixelRect;
        _inputRectsDirty = true;
    }

    public void RemoveInputRect(long id)
    {
        if (!UsesInputRegions())
        {
            return;
        }

        if (_inputRects.Remove(id))
        {
            _inputRectsDirty = true;
        }
    }

    private void ApplyX11InputRegion()
    {
        if (!UsesInputRegions() || _xDisplay == IntPtr.Zero || _xWindow == 0)
        {
            return;
        }

        Vector2I windowSize = GetWindow().Size;
        int windowWidth = Math.Max(windowSize.X, 0);
        int windowHeight = Math.Max(windowSize.Y, 0);

        var rectangles = new List<XRectangle>(_inputRects.Count);

        foreach (Rect2I rect in _inputRects.Values)
        {
            int x1 = Math.Clamp(rect.Position.X, 0, Math.Min(windowWidth, short.MaxValue));
            int y1 = Math.Clamp(rect.Position.Y, 0, Math.Min(windowHeight, short.MaxValue));
            int x2 = Math.Clamp(rect.End.X, 0, windowWidth);
            int y2 = Math.Clamp(rect.End.Y, 0, windowHeight);

            int width = Math.Min(x2 - x1, ushort.MaxValue);
            int height = Math.Min(y2 - y1, ushort.MaxValue);
            if (width <= 0 || height <= 0)
            {
                continue;
            }

            rectangles.Add(new XRectangle
            {
                X = (short)x1,
                Y = (short)y1,
                Width = (ushort)width,
                Height = (ushort)height
            });
        }

        XRectangle[] nativeRectangles = rectangles.ToArray();

        XShapeCombineRectangles(
            _xDisplay,
            _xWindow,
            ShapeInput,
            0,
            0,
            nativeRectangles,
            nativeRectangles.Length,
            ShapeSet,
            Unsorted);

        XFlush(_xDisplay);
        _inputRectsDirty = false;
    }

    public void SetClickThrough(bool clickthrough)
    {
        if (_initialized && clickthrough == _lastClickthroughState)
        {
            return;
        }

        _lastClickthroughState = clickthrough;
        if (_isWindows)
        {
            if (_hWnd != IntPtr.Zero)
            {
                uint newLong = clickthrough ? (uint)(WsExLayered | WsExTransparent) : WsExLayered;
                _ = SetWindowLong(_hWnd, GwlExStyle, newLong);
            }
        }
        else if (!UsesInputRegions())
        {
            GetWindow().MousePassthrough = clickthrough;
        }
        ApplyTargetFps();
    }
}
