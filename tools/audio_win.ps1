# Windows audio control for the on-device beat probe.
#
#   audio_win.ps1 list
#   audio_win.ps1 get                       -> "<deviceId>|<volumeScalar>|<muted>"
#   audio_win.ps1 set <deviceId> <0..1>
#   audio_win.ps1 play <path-to-wav>        (blocks until the file is over)
#
# WHY IT EXISTS. The probe measures the phone's MICROPHONE, so the signal has to
# come out of a real speaker. The operator may be wearing a headset, which is
# then the default endpoint and the phone hears nothing. This switches the
# default endpoint to the speakers for the duration of a run and puts it back
# afterwards, so a sweep does not silently measure a quiet room.

param(
  [Parameter(Mandatory = $true)][string]$Action,
  [string]$Arg1,
  [string]$Arg2
)

$ErrorActionPreference = 'Stop'

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

[Guid("5CDF2C82-841E-4546-9722-0CF74078229A"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface IAudioEndpointVolume {
  int RegisterControlChangeNotify(IntPtr n);
  int UnregisterControlChangeNotify(IntPtr n);
  int GetChannelCount(out uint c);
  int SetMasterVolumeLevel(float d, ref Guid ctx);
  int SetMasterVolumeLevelScalar(float level, ref Guid ctx);
  int GetMasterVolumeLevel(out float d);
  int GetMasterVolumeLevelScalar(out float level);
  int SetChannelVolumeLevel(uint ch, float d, ref Guid ctx);
  int SetChannelVolumeLevelScalar(uint ch, float level, ref Guid ctx);
  int GetChannelVolumeLevel(uint ch, out float d);
  int GetChannelVolumeLevelScalar(uint ch, out float level);
  int SetMute([MarshalAs(UnmanagedType.Bool)] bool mute, ref Guid ctx);
  int GetMute([MarshalAs(UnmanagedType.Bool)] out bool mute);
}

[Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface IMMDevice {
  int Activate(ref Guid iid, uint ctx, IntPtr p, [MarshalAs(UnmanagedType.IUnknown)] out object o);
  int OpenPropertyStore(uint access, out IntPtr store);
  int GetId([MarshalAs(UnmanagedType.LPWStr)] out string id);
  int GetState(out uint state);
}

[Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface IMMDeviceEnumerator {
  int EnumAudioEndpoints(int flow, uint mask, out IntPtr col);
  int GetDefaultAudioEndpoint(int flow, int role, out IMMDevice dev);
  int GetDevice([MarshalAs(UnmanagedType.LPWStr)] string id, out IMMDevice dev);
}

// Undocumented but stable since Vista: the only in-process way to change the
// default endpoint. The vtable order below is the whole contract.
[Guid("F8679F50-850A-41CF-9C72-430F290290C8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface IPolicyConfig {
  int GetMixFormat(string id, out IntPtr f);
  int GetDeviceFormat(string id, bool def, out IntPtr f);
  int ResetDeviceFormat(string id);
  int SetDeviceFormat(string id, IntPtr e, IntPtr m);
  int GetProcessingPeriod(string id, bool def, out long a, out long b);
  int SetProcessingPeriod(string id, ref long p);
  int GetShareMode(string id, IntPtr m);
  int SetShareMode(string id, IntPtr m);
  int GetPropertyValue(string id, bool store, IntPtr key, IntPtr v);
  int SetPropertyValue(string id, bool store, IntPtr key, IntPtr v);
  int SetDefaultEndpoint([MarshalAs(UnmanagedType.LPWStr)] string id, int role);
  int SetEndpointVisibility(string id, bool visible);
}

[ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")] public class MMDeviceEnumeratorComObject { }
[ComImport, Guid("870AF99C-171D-4F9E-AF0D-E63DF40C2BC9")] public class PolicyConfigComObject { }

public static class WinAudio {
  const int eRender = 0;
  static Guid IID_Vol = typeof(IAudioEndpointVolume).GUID;
  static Guid NoEvent = Guid.Empty;

  static IMMDeviceEnumerator Enumerator() {
    return (IMMDeviceEnumerator)(new MMDeviceEnumeratorComObject());
  }

  static IAudioEndpointVolume VolumeOf(IMMDevice d) {
    object o; Guid iid = IID_Vol;
    d.Activate(ref iid, 23 /* CLSCTX_ALL */, IntPtr.Zero, out o);
    return (IAudioEndpointVolume)o;
  }

  public static string DefaultId() {
    IMMDevice d; string id;
    // role 1 = eMultimedia, which is what a media player follows.
    Enumerator().GetDefaultAudioEndpoint(eRender, 1, out d);
    d.GetId(out id);
    return id;
  }

  public static float DefaultVolume() {
    IMMDevice d; Enumerator().GetDefaultAudioEndpoint(eRender, 1, out d);
    float lvl; VolumeOf(d).GetMasterVolumeLevelScalar(out lvl);
    return lvl;
  }

  public static bool DefaultMuted() {
    IMMDevice d; Enumerator().GetDefaultAudioEndpoint(eRender, 1, out d);
    bool m; VolumeOf(d).GetMute(out m);
    return m;
  }

  public static void MakeDefault(string id) {
    IPolicyConfig pc = (IPolicyConfig)(new PolicyConfigComObject());
    // All three roles, or a media player may keep using the old endpoint.
    for (int role = 0; role < 3; role++) pc.SetDefaultEndpoint(id, role);
  }

  public static void SetVolume(string id, float level) {
    IMMDevice d; Enumerator().GetDevice(id, out d);
    IAudioEndpointVolume v = VolumeOf(d);
    Guid ctx = NoEvent;
    v.SetMute(false, ref ctx);
    v.SetMasterVolumeLevelScalar(level, ref ctx);
  }
}
'@

switch ($Action) {
  'list' {
    Get-PnpDevice -Class AudioEndpoint -Status OK |
      Where-Object { $_.FriendlyName -notmatch 'Microphone|Stereo Mix' } |
      ForEach-Object {
        # The endpoint id the COM API wants is the tail of the PnP instance id.
        $id = ($_.InstanceId -split '\\')[-1]
        "$id`t$($_.FriendlyName)"
      }
  }
  'get' {
    "$([WinAudio]::DefaultId())|$([WinAudio]::DefaultVolume())|$([WinAudio]::DefaultMuted())"
  }
  'set' {
    [WinAudio]::MakeDefault($Arg1)
    if ($Arg2) { [WinAudio]::SetVolume($Arg1, [float]$Arg2) }
    "ok"
  }
  'play' {
    $p = (Resolve-Path $Arg1).Path
    # PlaySync blocks for the length of the file, which is what the caller's
    # timing depends on; Play() would return immediately and the sweep would
    # measure silence.
    (New-Object Media.SoundPlayer $p).PlaySync()
    "played"
  }
  default { throw "unknown action: $Action" }
}
