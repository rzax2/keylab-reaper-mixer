[CmdletBinding(DefaultParameterSetName = 'Run')]
param(
    [Parameter(Mandatory, ParameterSetName = 'Run')]
    [ValidatePattern('\A[0-9A-Fa-f]{32}\z')][string]$SessionId,
    [Parameter(Mandatory, ParameterSetName = 'Run')]
    [ValidateSet('KeyLab 49 mk3 DAW','KeyLab 61 mk3 DAW','KeyLab 88 mk3 DAW')][string]$MidiPort,
    [Parameter(ParameterSetName = 'Run')][ValidatePattern('\A[0-9A-Fa-f]{1,16}\z')][string]$ReaperWindow,
    [Parameter(Mandatory, ParameterSetName = 'Verify')][switch]$Verify
)

$ErrorActionPreference = 'Stop'
if (-not ('KeyLabMidiSession' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Concurrent;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;

public static class KeyLabMidiSession
{
    private const string Connect = "F0 00 20 6B 7F 42 00 02 05 01 F7";
    private const string Disconnect = "F0 00 20 6B 7F 42 00 02 05 00 F7";
    private static readonly Regex DisplayPacket = new Regex(
        @"\AF0 00 20 6B 7F 42 (?:00 02 04 (?:(?:0A|1[CD])(?: [0-7][0-9A-F]){1,45}|0D(?: [0-7][0-9A-F]){1,68}|0[1-8](?: [0-7][0-9A-F]){1,30})|00 02 03 5[2-9A-D](?: [0-7][0-9A-F]){3} 00|04 02 03 (?:06 00 (?:0D|7F) 00|05 (?:0D|7F) 00 00|08 (?:0D 0A|7F 48) 00|0[479A-F] (?:0D 0D 0D|7F 7F 7F)) 00) F7\z");

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct OutputCaps
    {
        public ushort Manufacturer, Product;
        public uint DriverVersion;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string Name;
        public ushort Technology, Voices, Notes, ChannelMask;
        public uint Support;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct InputCaps
    {
        public ushort Manufacturer, Product;
        public uint DriverVersion;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string Name;
        public uint Support;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct MidiHeader
    {
        public IntPtr Data;
        public uint BufferLength, BytesRecorded;
        public IntPtr User;
        public uint Flags;
        public IntPtr Next, Reserved;
        public uint Offset;
        [MarshalAs(UnmanagedType.ByValArray, SizeConst = 8)] public IntPtr[] ReservedArray;
    }

    [DllImport("winmm.dll")] private static extern uint midiOutGetNumDevs();
    [DllImport("winmm.dll", ExactSpelling = true)]
    private static extern uint midiOutGetDevCapsW(UIntPtr id, out OutputCaps caps, uint size);
    [DllImport("winmm.dll", ExactSpelling = true, CharSet = CharSet.Unicode)]
    private static extern uint midiOutGetErrorTextW(uint error, StringBuilder text, uint size);
    [DllImport("winmm.dll")]
    private static extern uint midiOutOpen(out IntPtr output, uint id, IntPtr callback, IntPtr instance, uint flags);
    [DllImport("winmm.dll")] private static extern uint midiOutClose(IntPtr output);
    [DllImport("winmm.dll")] private static extern uint midiOutPrepareHeader(IntPtr output, IntPtr header, uint size);
    [DllImport("winmm.dll")] private static extern uint midiOutLongMsg(IntPtr output, IntPtr header, uint size);
    [DllImport("winmm.dll")] private static extern uint midiOutUnprepareHeader(IntPtr output, IntPtr header, uint size);
    [UnmanagedFunctionPointer(CallingConvention.Winapi)]
    private delegate void MidiInCallback(IntPtr input, uint message, UIntPtr instance, UIntPtr data, UIntPtr timestamp);
    [DllImport("winmm.dll")] private static extern uint midiInGetNumDevs();
    [DllImport("winmm.dll", ExactSpelling = true)]
    private static extern uint midiInGetDevCapsW(UIntPtr id, out InputCaps caps, uint size);
    [DllImport("winmm.dll")]
    private static extern uint midiInOpen(out IntPtr input, uint id, MidiInCallback callback, UIntPtr instance, uint flags);
    [DllImport("winmm.dll")] private static extern uint midiInStart(IntPtr input);
    [DllImport("winmm.dll")] private static extern uint midiInStop(IntPtr input);
    [DllImport("winmm.dll")] private static extern uint midiInClose(IntPtr input);

    private static void Check(uint result, string operation)
    {
        if (result == 0) return;
        var text = new StringBuilder(256);
        midiOutGetErrorTextW(result, text, (uint)text.Capacity);
        throw new InvalidOperationException(operation + " failed (" + result + "). " + text);
    }

    private static void SendPacket(IntPtr output, string label, string hex)
    {
        byte[] bytes = Array.ConvertAll(hex.Split(' '), part => Convert.ToByte(part, 16));
        int size = Marshal.SizeOf(typeof(MidiHeader));
        var data = Marshal.AllocHGlobal(bytes.Length);
        var header = Marshal.AllocHGlobal(size);
        bool prepared = false;
        try
        {
            Marshal.Copy(bytes, 0, data, bytes.Length);
            Marshal.StructureToPtr(new MidiHeader {
                Data = data, BufferLength = (uint)bytes.Length, ReservedArray = new IntPtr[8]
            }, header, false);
            Check(midiOutPrepareHeader(output, header, (uint)size), "Prepare " + label);
            prepared = true;
            uint sent = midiOutLongMsg(output, header, (uint)size);
            if (sent == 0)
            {
                int flagsOffset = Marshal.OffsetOf(typeof(MidiHeader), "Flags").ToInt32();
                var timer = Stopwatch.StartNew();
                while ((Marshal.ReadInt32(header, flagsOffset) & 1) == 0) // MHDR_DONE
                {
                    if (timer.ElapsedMilliseconds >= 2000)
                        throw new TimeoutException("Windows did not complete " + label + ". Exit this PowerShell before reopening REAPER.");
                    Thread.Sleep(10);
                }
            }
            Check(midiOutUnprepareHeader(output, header, (uint)size), "Release " + label);
            prepared = false;
            Check(sent, "Send " + label);
            Console.WriteLine("Windows completed " + label + ".");
        }
        finally
        {
            // Keep driver-owned buffers valid until the process exits on failure.
            if (!prepared)
            {
                Marshal.FreeHGlobal(header);
                Marshal.FreeHGlobal(data);
            }
        }
    }

    private static bool Follow(Stream input, Action<string> send, Action poll = null)
    {
        var timer = Stopwatch.StartNew();
        var line = new StringBuilder();
        bool connected = false;
        while (timer.ElapsedMilliseconds < (poll == null ? 40000 : 15000))
        {
            int next = input.ReadByte();
            if (next < 0)
            {
                if (poll != null) poll();
                Thread.Sleep(25);
                continue;
            }
            if (next != '\n')
            {
                if (line.Length >= 240) throw new InvalidDataException("Oversized MIDI packet.");
                line.Append((char)next);
                continue;
            }

            string packet = line.ToString();
            line.Clear();
            if (packet == "STOP") return true;
            if (poll != null && packet == "PING")
            {
                timer.Restart();
                continue;
            }
            if (connected ? !DisplayPacket.IsMatch(packet) : packet != Connect)
                throw new InvalidDataException("Unexpected KeyLab MIDI packet.");
            send(packet);
            connected = true;
            if (poll != null) poll();
            Thread.Sleep(poll == null ? 100 : 20);
        }
        return false;
    }

    private static uint FindInput(string name)
    {
        uint? port = null;
        uint count = midiInGetNumDevs();
        for (uint i = 0; i < count; i++)
        {
            InputCaps caps;
            if (midiInGetDevCapsW(new UIntPtr(i), out caps, (uint)Marshal.SizeOf(typeof(InputCaps))) != 0) continue;
            if (!string.Equals(caps.Name, name, StringComparison.OrdinalIgnoreCase)) continue;
            if (port.HasValue) throw new InvalidOperationException("Multiple inputs are named " + name + ".");
            port = i;
        }
        if (!port.HasValue) throw new InvalidOperationException("Windows did not list an input named " + name + ".");
        return port.Value;
    }

    private static MidiInCallback CreateReceiver(ConcurrentQueue<uint> messages)
    {
        return (handle, type, instance, data, timestamp) => {
            if (type != 0x3C3) return; // MIM_DATA
            uint midi = (uint)data.ToUInt64();
            uint status = midi & 0xFF;
            if (status >= 0x80 && status < 0xF0) messages.Enqueue(midi);
        };
    }

    [DllImport("user32.dll")] private static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr window, out uint processId);
    public static IntPtr ReaperWindow { get; set; }

    private static bool IsRoutingReleaseInForeground(uint midi)
    {
        // Physical pad 10 is DAW note 9 on channel 10. Only tag its release.
        uint status = midi & 0xFF;
        if (((midi >> 8) & 0xFF) != 9) return false;
        if (status != 0x89 && !(status == 0x99 && ((midi >> 16) & 0xFF) == 0)) return false;
        uint host, foreground;
        return ReaperWindow != IntPtr.Zero &&
            GetWindowThreadProcessId(ReaperWindow, out host) != 0 &&
            GetWindowThreadProcessId(GetForegroundWindow(), out foreground) != 0 &&
            host == foreground;
    }

    private static void FollowNative(IntPtr output, string name, string followFile)
    {
        var messages = new ConcurrentQueue<uint>();
        MidiInCallback receive = CreateReceiver(messages);
        IntPtr input;
        Check(midiInOpen(out input, FindInput(name), receive, UIntPtr.Zero, 0x30000), "Open input " + name);
        bool connected = false;
        bool heartbeatExpired = false;
        try
        {
            using (var queue = new FileStream(followFile, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
            using (var inputFile = new FileStream(followFile + ".input", FileMode.CreateNew, FileAccess.Write, FileShare.ReadWrite))
            using (var events = new StreamWriter(inputFile, Encoding.ASCII) { NewLine = "\n" })
            {
                Check(midiInStart(input), "Start input capture");
                File.WriteAllText(followFile + ".status", "READY\n");
                heartbeatExpired = !Follow(queue, packet => {
                    if (packet == Connect) connected = true;
                    SendPacket(output, "REAPER display feedback", packet);
                    if (packet == Connect)
                        File.WriteAllText(followFile + ".status", "ACTIVE\n");
                }, () => {
                    uint midi;
                    while (messages.TryDequeue(out midi))
                        events.WriteLine("{0:X2} {1:X2} {2:X2}{3}", midi & 0xFF, (midi >> 8) & 0xFF,
                            (midi >> 16) & 0xFF, IsRoutingReleaseInForeground(midi) ? " F" : "");
                    events.Flush();
                });
            }
        }
        finally
        {
            midiInStop(input);
            midiInClose(input);
            GC.KeepAlive(receive);
            if (connected) SendPacket(output, "DAW disconnect", Disconnect);
            File.WriteAllText(followFile + ".status", heartbeatExpired ? "DISCONNECTED TIMEOUT\n" : "DISCONNECTED\n");
        }
    }


    public static void Run(string name, string queuePath)
    {
        using (var owner = new Mutex(false, @"Local\KeyLabReaperMixer-" + name.Replace(' ', '-')))
        {
            bool acquired;
            try { acquired = owner.WaitOne(0); }
            catch (AbandonedMutexException) { acquired = true; }
            if (!acquired) throw new InvalidOperationException("The KeyLab mixer is already running for " + name + ".");
            try
            {
                uint? port = null;
                for (uint i = 0; i < midiOutGetNumDevs(); i++)
                {
                    OutputCaps caps;
                    if (midiOutGetDevCapsW(new UIntPtr(i), out caps, (uint)Marshal.SizeOf(typeof(OutputCaps))) != 0 ||
                        !string.Equals(caps.Name, name, StringComparison.OrdinalIgnoreCase)) continue;
                    if (port.HasValue) throw new InvalidOperationException("Multiple outputs are named " + name + ".");
                    port = i;
                }
                if (!port.HasValue) throw new InvalidOperationException("Windows did not list the DAW output " + name + ".");
                IntPtr output;
                Check(midiOutOpen(out output, port.Value, IntPtr.Zero, IntPtr.Zero, 0), "Open " + name);
                try { FollowNative(output, name, queuePath); }
                finally { midiOutClose(output); }
            }
            finally { owner.ReleaseMutex(); }
        }
    }
}
'@
}
if ($Verify) { 'KeyLab MIDI helper compiled.'; return }
$queue = Join-Path $env:TEMP "keylab-$SessionId.midiqueue"
try {
    if ($ReaperWindow) {
        [KeyLabMidiSession]::ReaperWindow = [IntPtr]::new([Convert]::ToInt64($ReaperWindow, 16))
    }
    [KeyLabMidiSession]::Run($MidiPort, $queue)
} catch {
    $message = $_.Exception.GetBaseException().Message -replace '[\r\n]+', ' '
    [IO.File]::WriteAllText("$queue.status", "ERROR $message" + [Environment]::NewLine)
    throw
} finally {
    [IO.File]::Delete($queue)
    [IO.File]::Delete("$queue.input")
}
