# KeyLab mk3 REAPER Mixer

A Windows integration for the standard Arturia KeyLab mk3. Control REAPER from the keyboard’s screen, faders, encoders, buttons and 12 DAW pads.

## Download

Download **KeyLab-REAPER-Mixer-Windows.zip** from the [latest release](https://github.com/rzax2/keylab-reaper-mixer/releases/latest). Extract the full ZIP before running the installer.

## Requirements

- Windows and an up-to-date copy of REAPER 7. The recording count-in shortcut needs a recent REAPER 7 build.
- Standard Arturia KeyLab mk3 with **DAW Protocol** set to **Reaper**. The 49-key model was hardware-tested. The installer also recognizes standard 61- and 88-key DAW ports. KeyLab Essential mk3 uses a different protocol.
- No third-party REAPER extensions or virtual MIDI ports are needed.

## Controls

| Mode | Faders 1–8 | Knobs 1–8 |
| --- | --- | --- |
| Mixer | Track volume | Track pan |
| FX Mode | Learned FX parameters with pickup | Learned FX parameters |
| Sends | Send levels | Send pan |

Fader 9 controls Master volume and knob 9 controls the last-touched FX parameter in every mode. Tap **FX** to open or close the FX window. Hold **FX** to toggle bypass or hold **FX Mode** to learn assignments.

## DAW pads

Use the physical pad bank buttons to select **Pad Bank DAW**. These shortcuts work in all three modes. For velocity-sensitive drums, use **A–D** on the KeyLab MIDI input. From DAW, press the pad bank minus button once for D.

| Left | | | Right |
| --- | --- | --- | --- |
| **1** Marker | **2** Loop In | **3** Loop Out | **4** Four bars / Clear |
| **5** Capture MIDI | **6** Count-In | **7** Previous Take | **8** Next Take |
| **9** Mixer | **10** Routing | **11** MIDI Editor | **12** Media Explorer |

**New in v1.1.1 — Pad 1 adds and removes markers.** Green means you can add a marker at an empty position. With playback stopped, use Rewind or Fast Forward to land exactly on a marker. Pad 1 turns red. Press it to remove the marker, or use Undo to restore it. The screen confirms the action and marker number. Playback, recording and pause are insert-only. Regions and nearby markers stay intact.

- Press **2** and **3** to set loop start and end. Tap **4** for four bars from the current measure, or hold for **0.8 seconds** to clear the loop. The physical Loop button toggles Repeat.
- Pads 5–12 run on release. Select and arm a MIDI track before playing to use **Capture MIDI**. **Count-In** toggles the lead-in before recording. Select a multi-take item for **7–8**.
- With REAPER in front, **10** opens routing for the selected track or Master. Its light is momentary. If another app has focus, the screen shows **Focus REAPER** and skips the command.
- Select a MIDI item and use **11** to open its editor. Press again on the same take to close it.

The pads brighten on press and the screen briefly shows the result. See page 5 of the [manual](KeyLab%20Mixer%20Manual.pdf) for the illustrated pad guide and [README.txt](README.txt) for optional custom Main actions.

## Setup

The [illustrated manual](KeyLab%20Mixer%20Manual.pdf) explains the screen modes, FX pickup, physical transport and editing buttons, and three setup methods. Run from REAPER’s Action List, configure startup by hand, or use the PowerShell installer.

For the installer, connect the KeyLab, open REAPER once to register the ports, then close REAPER. Open PowerShell in the extracted folder and run the following command.

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File ".\Install.ps1"
```

Reopen REAPER after installation. To uninstall, close REAPER and run the following command.

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File ".\Uninstall.ps1"
```

To upgrade an installer-managed copy, run the new package’s uninstaller and then its installer before reopening REAPER. Learned FX mappings survive the upgrade.

See the [plain-text README](README.txt) for portable profiles and troubleshooting. If you report an issue, include your KeyLab model, REAPER version, and steps to reproduce it.

## License

MIT, provided as is. See [LICENSES.txt](LICENSES.txt) for the full terms and third-party acknowledgments.
