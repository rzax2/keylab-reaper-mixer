# KeyLab mk3 REAPER Mixer

A Windows integration for the standard Arturia KeyLab mk3. Use the keyboard’s screen, faders, encoders, and contextual buttons to control REAPER.

## Download

Download **KeyLab-REAPER-Mixer-Windows.zip** from the [latest release](https://github.com/rzax2/keylab-reaper-mixer/releases/latest). Extract the full ZIP before running the installer.

## Requirements

- Windows and REAPER 7.
- Standard Arturia KeyLab mk3 with **DAW Protocol** set to **Reaper**. The 49-key model was hardware-tested. The installer also recognizes standard 61- and 88-key DAW ports. KeyLab Essential mk3 uses a different protocol.
- No third-party REAPER extensions or virtual MIDI ports are needed.

## Controls

| Mode | Faders 1–8 | Knobs 1–8 |
| --- | --- | --- |
| Mixer | Track volume | Track pan |
| FX Mode | Learned FX parameters with pickup | Learned FX parameters |
| Sends | Send levels | Send pan |

Fader 9 controls Master volume and knob 9 controls the last-touched FX parameter in every mode. Tap **FX** to open or close the FX window. Hold **FX** to toggle bypass or hold **FX Mode** to learn assignments.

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
