using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text.RegularExpressions;
using Microsoft.Win32.SafeHandles;

namespace BenchBar.Tray.Core;

/// <summary>Whether an MCP server of BenchBar runs on this PC now, as far as Windows can tell.</summary>
public interface IMcpServerProbe
{
    bool AnyRunning();
}

/// <summary>
/// Looks for <c>benchbar.exe mcp</c> (what a Windows client starts, docs/guides/agents.md) and <c>wsl.exe ... benchbar mcp</c> among
/// this user's processes. One look is a process list and a command line read per <c>benchbar.exe</c> or <c>wsl.exe</c>: no child process,
/// no call into WSL, about a millisecond. A client that runs inside the distro (an agent in a WSL shell) starts nothing on Windows and is
/// not seen here; its requests are found by the slower reads (<see cref="ApprovalWatcher"/>).
/// </summary>
public sealed partial class WindowsMcpServerProbe : IMcpServerProbe
{
    private static readonly string[] Names = ["benchbar", "wsl"];

    public bool AnyRunning()
    {
        foreach (var name in Names)
        {
            Process[] processes;
            try { processes = Process.GetProcessesByName(name); }
            catch (Exception ex) when (ex is InvalidOperationException or System.ComponentModel.Win32Exception) { continue; }
            try
            {
                foreach (var process in processes)
                {
                    if (CommandLine(process.Id) is { } line && IsMcpServer(line)) return true;
                }
            }
            finally
            {
                foreach (var process in processes) process.Dispose();
            }
        }
        return false;
    }

    /// <summary>
    /// Whether a command line starts BenchBar's MCP server: the word <c>benchbar</c> (a path or <c>benchbar.exe</c> too), then any flags,
    /// then <c>mcp</c> as a word of its own. <c>benchbar mcp</c>, <c>"C:\x\benchbar.exe" mcp</c>, <c>wsl.exe -d Ubuntu -- benchbar mcp</c> and
    /// <c>bash -lc "benchbar mcp"</c> match; <c>benchbar approvals</c>, <c>benchbar doctor --mcp</c> and <c>benchbarmcp</c> do not.
    /// </summary>
    public static bool IsMcpServer(string commandLine) => McpLine().IsMatch(commandLine);

    [GeneratedRegex(@"(?:^|[\s/\\""'])benchbar(?:\.exe)?[""']?(?:\s+--?[A-Za-z][\w-]*(?:=\S*)?)*\s+mcp(?=$|[\s""'])", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant)]
    private static partial Regex McpLine();

    /// <summary>The command line of a process of this user, or null when it cannot be read (another user, gone, no rights).</summary>
    internal static string? CommandLine(int pid)
    {
        using var handle = OpenProcess(ProcessQueryLimitedInformation, false, pid);
        if (handle.IsInvalid) return null;
        var size = 0;
        NtQueryInformationProcess(handle, ProcessCommandLineInformation, IntPtr.Zero, 0, out size);
        if (size <= 0 || size > 64 * 1024) return null;
        var buffer = Marshal.AllocHGlobal(size);
        try
        {
            if (NtQueryInformationProcess(handle, ProcessCommandLineInformation, buffer, size, out _) != 0) return null;
            // UNICODE_STRING: Length (bytes), MaximumLength, then the pointer to the text, which lies inside the same buffer
            var length = (ushort)Marshal.ReadInt16(buffer);
            var text = Marshal.ReadIntPtr(buffer, IntPtr.Size);
            return text == IntPtr.Zero ? null : Marshal.PtrToStringUni(text, length / 2);
        }
        finally
        {
            Marshal.FreeHGlobal(buffer);
        }
    }

    private const int ProcessQueryLimitedInformation = 0x1000;
    private const int ProcessCommandLineInformation = 60;

    [LibraryImport("kernel32.dll", SetLastError = true)]
    private static partial SafeProcessHandle OpenProcess(int access, [MarshalAs(UnmanagedType.Bool)] bool inherit, int pid);

    [LibraryImport("ntdll.dll")]
    private static partial int NtQueryInformationProcess(SafeProcessHandle handle, int infoClass, IntPtr info, int length, out int returnLength);
}

/// <summary>A probe that never finds a server (fixtures, tests that do not care).</summary>
public sealed class NoMcpServerProbe : IMcpServerProbe
{
    public bool AnyRunning() => false;
}
