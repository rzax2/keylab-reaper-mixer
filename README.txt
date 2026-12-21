KEYLAB MK3 MIXER FOR REAPER ON WINDOWS 1.1.1
=============================================

This folder is the complete package. Keep all of its files together. No
administrator access, SWS, ReaPack, or virtual MIDI ports are needed.
See KeyLab Mixer Manual.pdf for illustrated setup and operation and
LICENSES.txt for terms and acknowledgments.

The screen shows the selected track in its track color. The jog dial
selects tracks and Master. The bottom screen buttons control Mute, Solo,
Arm, and input monitoring. TAP sets the REAPER project tempo. Save, Undo
and Redo run REAPER actions. Quantize requires an open MIDI editor.

Mixer, FX Mode and Sends
------------------------
The second top button cycles modes. Mixer starts in dim white, FX Mode
uses violet, and Sends uses cyan. The physical LED and label match.

In Mixer, faders 1-8 control track volume and knobs 1-8 control track
pan. Bank -/+ move by eight tracks. The bank follows track selection.

In FX Mode, faders 1-8 and knobs 1-8 control learned parameters of the
selected track's FX. Each page has eight fader slots and eight separate
knob slots. Bank -/+ page through assignments. Select the plugin in
REAPER if the track has several FX. Unassigned slots have no effect.

FX faders use pickup. Move the fader in the direction shown on the
KeyLab until it reaches or crosses the plugin's current value. Further
movement adjusts the parameter. Pickup starts again if you switch FX,
change banks or modes, or change that parameter from another control.

In Sends, faders 1-8 control send levels and knobs 1-8 control send pan
for the selected track. Bank -/+ page through its track-to-track sends.
The current page is remembered per track during the REAPER session.
Open the track's ROUTE window to see the send controls in REAPER.

Fader 9 always controls Master volume. Knob 9 adjusts the last touched
track FX parameter in any mode. Move that parameter in REAPER first.
Check the physical fader position before adjusting track volume, send
level, or Master volume during playback.

Touch a control to see its current REAPER value without changing it.
Moving it updates the graphic. The selected track stays selected and
its usual display returns after the temporary readout clears.

DAW pad shortcuts
-----------------
Use the physical pad bank buttons to select Pad Bank DAW while the
mixer is connected. For velocity-sensitive drums, select A, B, C or D
and use the KeyLab MIDI input. From DAW, press the pad Bank - button
once for D. The Bank buttons by the screen page the current mode.

The same shortcuts work in Mixer, FX Mode and Sends. Read each row
left to right, starting at the top left of the pad grid.

   1 Marker       2 Loop In      3 Loop Out        4 Four bars / Clear
   5 Capture MIDI 6 Count-In     7 Previous Take   8 Next Take
   9 Mixer       10 Routing     11 MIDI Editor    12 Media Explorer

Pad 1 adds or removes a project marker as soon as you press it.
   Green - press to add a marker at an empty position.
   Red   - the stopped edit cursor is exactly on a marker. Press to
           remove it. Use Undo to restore its name and number.

Use Rewind or Fast Forward to land exactly on a marker. The screen
shows Marker Added or Marker Removed with the marker number. During
playback, recording or pause, Pad 1 can only add markers. It leaves
regions and nearby markers alone. If the screen shows Hidden marker
or Multiple markers, resolve that position in REAPER.

Press 2 to set the loop start and 3 to set the loop end.
Tap 4 for four bars starting at the current measure. Hold it for 0.8
seconds to clear the loop while still holding it. Release leaves it
cleared. Use the physical Loop button to toggle Repeat separately.

5-12 act on release. Hold for a brief preview, then release to run.
5  Select and arm a MIDI input track, play without recording, then
   press Capture MIDI to insert recent playing. Unavailable in Record.
6  Toggle this project's count-in before recording. If the metronome
   dialog is open, reopen it to see the new checkbox state. Update
   REAPER 7 if the screen says Unavailable.
7/8 Select an item with multiple takes and step backward or forward.
9  Toggle the mixer.
10 Select a track or Master and bring REAPER to the foreground.
   Release the pad to open routing. If another app has focus, the
   screen says Focus REAPER and the command is skipped. The pad light
   is momentary. REAPER handles closing the routing window.
11 Select a MIDI item to open its editor. Press again with the same
   take selected to close the editor.
12 Toggle Media Explorer.

Pads glow dimly at rest and brighten on press. Count-In, Mixer, MIDI
Editor and Media Explorer also show active states. A short message
confirms the action or tells you what to select.

Optional custom actions
-----------------------
Create KeyLab Pad Assignments.lua in the REAPER resource folder, next
to reaper.ini. For example, to put the routing matrix on pad 12, save
these lines and restart the mixer.

   return {
       [12] = { action = 40251, label = "Routing matrix" },
   }

Use a numeric Main action ID or a quoted named command ID from the Main
Action List. A replacement takes over that pad's built-in behavior,
including any special hold or focus check. Omitted pads keep their
defaults. Invalid assignments fall back to the default layout and are
logged in KeyLab Mixer.log. Remove the file and restart the mixer to
restore all defaults. The installer and uninstaller leave it in place.

FX, bypass and Learn
--------------------
Tap the top-left FX button to open or close the track's FX window.
Hold it for about a second to toggle the track's FX bypass. FX Off is
dim amber with the FX window closed and bright amber with it open.

To teach an assignment, enter FX Mode and hold its button until it
shows Done in bright white. Move a parameter in the plugin with your
mouse, then touch a fader or knob from 1-8. Look for Saved F1 or
Saved K1, for example. Use Bank + for an additional page. Tap or hold
Done to finish learning and stay in FX Mode.

Assignments are saved per plugin type in KeyLab FX Maps.tsv in your
REAPER resource folder. Existing knob assignments work with this release.
Assignments work across projects and survive upgrades and uninstall.
To carry over assignments from the isolated test, copy its
KeyLab FX Maps.tsv to your normal REAPER resource folder while REAPER is
closed. If a file is already there, keep a backup before replacing it.

Requirements
------------
Windows, current REAPER 7, and a standard Arturia KeyLab mk3 in DAW mode with
DAW Protocol set to Reaper. The 49-key model was hardware-tested.
The installer accepts standard 61- and 88-key ports, but those models
were not hardware-tested. KeyLab Essential mk3 uses a different protocol.

Which REAPER profile is used?
-----------------------------
Install.ps1 and Uninstall.ps1 default to %APPDATA%\REAPER, the normal
Windows REAPER resource folder. The integration runs from that profile
when you open REAPER normally.

For a portable or custom profile, open that copy of REAPER and choose
Options > Show REAPER resource path in Explorer. Close REAPER and add
-ResourcePath "the folder shown in Explorer" to both commands below.
The scripts use only the specified profile.

Update an existing installation
-------------------------------
Close REAPER. Open PowerShell in this new package folder and run its
Uninstall.ps1 first. Once that succeeds, run Install.ps1 from the same
folder. Keep REAPER closed between commands. If you used -ResourcePath,
use the same path for both commands. Add -Manual to Install.ps1 if you
want to keep starting the mixer manually.

   powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File ".\Uninstall.ps1"
   powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File ".\Install.ps1"

Install
-------
1. Connect the KeyLab and open regular REAPER once so it registers both
   KeyLab ports. Leave the KeyLab on OPEN A DAW and close REAPER.
2. If you received a downloaded ZIP, open its Windows Properties and
   choose Unblock if shown, then extract it. Open PowerShell in the
   extracted folder that contains Install.ps1.
3. Run:

   powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File ".\Install.ps1"

   This execution policy applies only to the command's PowerShell
   process. If more than one standard KeyLab is registered, specify
   -MidiPort "KeyLab 49 mk3 DAW", changing the model number as appropriate.
4. Reopen REAPER. The mixer should replace OPEN A DAW automatically,
   without a button press. Quitting REAPER sends a disconnect to return
   to OPEN A DAW. A watchdog handles an abnormal exit after a short delay.

Setup saves and removes only a stock Mackie Control entry with both
ports matching the selected KeyLab DAW port. The separate KeyLab MIDI
port, musical input, and other REAPER preferences are left alone. If you
use a third-party surface on the same DAW port, disconnect that surface
first. Use only one integration on the DAW port.

Optional manual start
---------------------
Add -Manual to the install command. In REAPER, open the Action List,
choose ReaScript > Load, and load Scripts/KeyLab Mixer/KeyLab Mixer.lua
from the REAPER resource path. Run the action to start the mixer. If
REAPER asks about an already running script, choose Terminate to stop it.

Uninstall
---------
Close REAPER and run from the original extracted folder:

   powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File ".\Uninstall.ps1"

Use the same -ResourcePath if you used one at install time. Uninstall
removes the marked startup block and restores the saved KeyLab MCU
entry using the current port slots. It leaves other startup code and
surfaces in place. If you registered the Lua action manually, remove
its entry from the Action List. You can then delete the extracted folder.

Troubleshooting
---------------
Normal use does not open the ReaScript console. The installed folder
contains KeyLab Mixer.log for startup and MIDI errors. The log starts
fresh each time the mixer starts. If you turn the
keyboard on after REAPER starts, run the action manually or restart
REAPER. If the display is still connected after a REAPER crash, allow
about 15 seconds for the watchdog to disconnect it. If necessary,
power-cycle the KeyLab after closing REAPER.

The custom DAW screen uses the keyboard's host-controlled mode.
Firmware SPLIT and the keyboard-only TAP popup are available on
OPEN A DAW. The custom screen uses REAPER tap tempo and uses the
original SPLIT slot for FX. Normal playing continues on the separate
KeyLab MIDI port.
