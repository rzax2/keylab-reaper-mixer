-- Run as a REAPER action or through the optional installed startup hook.
local folder = debug.getinfo(1, "S").source:match("^@(.+[\\/])")
local profile = reaper.GetResourcePath()
local function normalizePath(path)
    return path:gsub("/", "\\"):gsub("\\+$", ""):lower()
end

if not folder or not reaper.GetOS():match("^Win")
    or normalizePath(folder) ~= normalizePath(profile .. "/Scripts/KeyLab Mixer") then
    return
end
local portFile = io.open(folder .. "midi-port.txt", "r")
local midiPort = portFile and portFile:read("*l")
if portFile then portFile:close() end
if not midiPort or not midiPort:match("^KeyLab %d%d mk3 DAW$")
    or not ({ ["KeyLab 49 mk3 DAW"] = true, ["KeyLab 61 mk3 DAW"] = true, ["KeyLab 88 mk3 DAW"] = true })[midiPort] then
    return
end

local function findAction(sectionID, names)
    local section = reaper.SectionFromUniqueID(sectionID)
    for index = 0, math.huge do
        local command, name = reaper.kbd_enumerateActions(section, index)
        if command <= 0 then return nil end
        if name and names[name:lower()] then return command end
    end
end

local packets = dofile(folder .. "KeyLab Display Packets.lua")
local project = reaper.EnumProjects(-1, "")
local temp = os.getenv("TEMP")
local sessionId = reaper.genGuid(""):gsub("[^0-9a-fA-F]", "")
if not temp or #sessionId ~= 32 then
    return
end

local function appendTo(path, line)
    local file = io.open(path, "r+b")
    if not file then return false end
    local written = file:seek("end") and file:write(line, "\n")
    return file:close() and written
end

local namespace = "KeyLabReaperMixer"
local previous = reaper.GetExtState(namespace, "session")
local prefix = temp .. "\\keylab-"
if #previous == 32 and previous:match("^%x+$") and appendTo(prefix .. previous .. ".midiqueue", "STOP") then
    return
end
local trace = io.open(folder .. "KeyLab Mixer.log", "w")
local function log(message)
    if trace then trace:write(message, "\n"); trace:flush() end
end
local queuePath = prefix .. sessionId .. ".midiqueue"
local statusPath = queuePath .. ".status"
local queue = io.open(queuePath, "wb")
if not queue then log("Could not create the MIDI queue."); if trace then trace:close() end; return end
queue:close()
local function append(line) return appendTo(queuePath, line) end
reaper.SetExtState(namespace, "session", sessionId, false)
local finishMIDI
reaper.atexit(function()
    if finishMIDI then finishMIDI() else append("STOP") end
    if reaper.GetExtState(namespace, "session") == sessionId then reaper.DeleteExtState(namespace, "session", false) end
    if trace then trace:close() end
end)

local mainWindow = tostring(reaper.GetMainHwnd()):match("(%x+)$")
local windowArgument = mainWindow and (" -ReaperWindow " .. mainWindow) or ""
if not reaper.ExecProcess('powershell.exe -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned'
    .. ' -WindowStyle Hidden -File "' .. folder .. 'KeyLab MIDI.ps1" -SessionId '
    .. sessionId .. ' -MidiPort "' .. midiPort .. '"' .. windowArgument, -2) then
    os.remove(queuePath)
    log("Could not start the Windows MIDI connection.")
    return
end

local function send(packet)
    local bytes = {}
    for index = 1, #packet do bytes[index] = ("%02X"):format(packet:byte(index)) end
    return append(table.concat(bytes, " "))
end

local readOffset, partialLine = 0, ""
local function recentInput()
    local file = io.open(queuePath .. ".input", "rb")
    if not file then return {} end
    file:seek("set", readOffset)
    local bytes = file:read("*a")
    file:close()
    if bytes == "" then return {} end
    readOffset = readOffset + #bytes

    local messages = {}
    local data = partialLine .. bytes
    partialLine = data:match("([^\n]*)$") or ""
    for line in data:gmatch("([^\n]*)\n") do
        local status, first, second, focus = line:match("^(%x%x) (%x%x) (%x%x) ?(F?)$")
        if status then
            messages[#messages + 1] = string.char(tonumber(status, 16), tonumber(first, 16), tonumber(second, 16)) .. focus
        end
    end
    return messages
end

local master = reaper.GetMasterTrack(project)
local function selectedTrack()
    return reaper.GetSelectedTrack2(project, 0, true)
end

local function selectedTrackNumber()
    local track = selectedTrack()
    if track == master then return reaper.CountTracks(project) + 1 end
    return track and math.floor(reaper.GetMediaTrackInfo_Value(track, "IP_TRACKNUMBER")) or 0
end

local function selectTrack(number)
    local track = reaper.GetTrack(project, number - 1) or master
    reaper.SetOnlyTrackSelected(track)
    if track ~= master then reaper.SetMixerScroll(track) end
end

local function bankStart(number)
    return math.floor(math.max(0, number - 1) / 8) * 8 + 1
end

local function bankTarget(number, count, direction)
    number = math.max(1, math.min(number, count))
    local nextStart = bankStart(number) + direction * 8
    if nextStart >= 1 and nextStart <= count then
        return math.min(number + direction * 8, count)
    end
end

-- Active colors match the stock REAPER 7 mixer controls.
local buttons = {
    { slot = 1, cc = 0x31, label = "Mute", field = "B_MUTE", apply = reaper.CSurf_OnMuteChangeEx, color = "\x5F\x26\x20" },
    { slot = 2, cc = 0x32, label = "Solo", field = "I_SOLO", apply = reaper.CSurf_OnSoloChangeEx, color = "\x5F\x57\x20" },
    { slot = 3, cc = 0x33, label = "Arm", field = "I_RECARM", apply = reaper.CSurf_OnRecArmChangeEx, color = "\x7F\x00\x00" },
    { slot = 7, cc = 0x2F, label = "Bank -", direction = -1, color = "\x63\x63\x63" },
    { slot = 8, cc = 0x30, label = "Bank +", direction = 1, color = "\x63\x63\x63" },
}

local tapAction = findAction(0, { ["transport: tap tempo"] = true })
local quantizeAction = findAction(32060, {
    ["edit: quantize..."] = true,
    ["edit: quantize notes..."] = true,
    ["edit: quantize events..."] = true,
    ["quantize..."] = true,
    ["quantize notes..."] = true,
    ["quantize events..."] = true,
})
if not tapAction then log("REAPER's Transport: Tap tempo action was not found.") end

local function fxWindows(track)
    local floating = {}
    for index = 0, reaper.TrackFX_GetCount(track) - 1 do
        if reaper.TrackFX_GetFloatingWindow(track, index) then
            floating[#floating + 1] = index
        end
    end
    return reaper.TrackFX_GetChainVisible(track) ~= -1, floating
end

local function monitorMode(track)
    if not track or track == master then return -1 end
    return reaper.GetMediaTrackInfo_Value(track, "I_RECMON")
end

local monitorDisplay = {
    [-1] = { label = "Monitor", active = false },
    [0] = { label = "Mon Off", active = false },
    [1] = { label = "Mon On", active = true, color = "\x42\x68\x7F" },
    [2] = { label = "Auto", active = true, color = "\x7F\x57\x24" },
}

local tapHeld = false
local handlers = {
    [0x15] = function(value) if value == 0x7F then reaper.OnPlayButtonEx(project) end end,
    [0x14] = function(value) if value == 0x7F then reaper.OnStopButtonEx(project) end end,
    [0x17] = function(value)
        if value == 0x7F or value == 0 then
            tapHeld = value == 0x7F
            log(tapHeld and "Tap pressed (CC23)." or "Tap released (CC23).")
            if tapHeld and tapAction then reaper.Main_OnCommandEx(tapAction, 0, project) end
        end
    end,
    [0x2A] = function(value)
        if value ~= 0x7F then return end
        local editor = reaper.MIDIEditor_GetActive()
        if editor and quantizeAction then
            reaper.MIDIEditor_OnCommand(editor, quantizeAction)
        else
            log(editor and "REAPER's MIDI Quantize action was not found." or "Quantize needs an open MIDI editor.")
        end
    end,
    [0x2D] = function(value)
        if value ~= 0x7F then return end
        local track = selectedTrack()
        if track and reaper.TrackFX_GetCount(track) > 0 then
            local chain, floating = fxWindows(track)
            if chain or #floating > 0 then
                for _, index in ipairs(floating) do reaper.TrackFX_Show(track, index, 2) end
                if chain then reaper.TrackFX_Show(track, 0, 0) end
                log("Closed FX windows for the selected track.")
            else
                reaper.TrackFX_Show(track, 0, 1)
                log("Opened the selected track's FX chain.")
            end
        end
    end,
    [0x2E] = function(value)
        if value ~= 0x7F then return end
        local track = selectedTrack()
        if track and reaper.TrackFX_GetCount(track) > 0 then
            local enable = reaper.GetMediaTrackInfo_Value(track, "I_FXEN") == 0
            reaper.SetMediaTrackInfo_Value(track, "I_FXEN", enable and 1 or 0)
            log(enable and "Enabled the selected track's FX chain." or "Bypassed the selected track's FX chain.")
        end
    end,
    [0x34] = function(value)
        if value ~= 0x7F then return end
        local track = selectedTrack()
        local mode = monitorMode(track)
        if mode >= 0 then
            reaper.CSurf_OnInputMonitorChangeEx(track, (mode + 1) % 3, false)
            log("Input monitoring mode for selected track: " .. monitorMode(track))
        end
    end,
    [0x74] = function(value)
        if value == 0x40 then return end
        local number = selectedTrackNumber()
        local target = math.max(1, math.min(number + (value > 0x40 and 1 or -1), reaper.CountTracks(project) + 1))
        if target ~= number then selectTrack(target) end
    end,
}

-- Native DAW-mode CCs from the installed Arturia KeyLab mk3 script.
local transportActions = {
    [0x16] = { 1013, "record" },
    [0x18] = { 1068, "repeat" },
    [0x19] = { 40172, "previous marker" },
    [0x1A] = { 40173, "next marker" },
    [0x1B] = { 40364, "metronome" },
    [0x29] = { 40026, "save project" },
    [0x2B] = { 40029, "undo" },
    [0x2C] = { 40030, "redo" },
}
for cc, action in pairs(transportActions) do
    local command, name = action[1], action[2]
    if (reaper.kbd_getTextFromCmd(command, 0) or ""):lower():find(name, 1, true) then
        handlers[cc] = function(value)
            if value == 0x7F then
                reaper.Main_OnCommandEx(command, 0, project)
                log("Transport action sent: " .. name)
            end
        end
    else
        log("Could not verify REAPER transport action: " .. name)
    end
end

for _, button in ipairs(buttons) do
    handlers[button.cc] = function(value)
        if value ~= 0x7F then return end
        if button.field then
            local track = selectedTrack()
            if track and (track ~= master or button.field == "B_MUTE") then
                button.apply(track, reaper.GetMediaTrackInfo_Value(track, button.field) == 0 and 1 or 0, false)
                local enabled = reaper.GetMediaTrackInfo_Value(track, button.field) ~= 0
                log(button.label .. (enabled and " enabled" or " disabled") .. " on track " .. selectedTrackNumber() .. ".")
            end
        else
            local target = bankTarget(selectedTrackNumber(), reaper.CountTracks(project), button.direction)
            if target then
                selectTrack(target)
                log(button.label .. " selected track " .. target .. ".")
            end
        end
    end
end

local modes = dofile(folder .. "KeyLab Mixer Modes.lua")(folder, profile .. "/KeyLab FX Maps.tsv",
    project, selectedTrack, handlers, log)

local function mixerValues(track)
    local get = reaper.GetMediaTrackInfo_Value
    local gain = get(track, "D_VOL")
    local level = gain > 0 and ("%+.1f dB"):format(20 * math.log(gain, 10)) or "-inf dB"
    local pan = get(track, "D_PAN")
    local percent = math.floor(math.abs(pan) * 100 + 0.5)
    local balance = percent == 0 and "C" or (pan < 0 and "L" or "R") .. percent
    return level, balance
end

local function stripTarget(strip)
    if strip == 9 then return master end
    local start = bankStart(math.min(selectedTrackNumber(), reaper.CountTracks(project)))
    return reaper.GetTrack(project, start + strip - 2)
end

local readout = dofile(folder .. "KeyLab Strip Controls.lua")(handlers, stripTarget, mixerValues, packets, nil, modes)

local createPads = dofile(folder .. "KeyLab Pad Actions.lua")
local padNotice, noticeUntil
local function notifyPad(number, label, detail, color)
    padNotice = packets.mixerTrack(label, detail, color)
    noticeUntil = reaper.time_precise() + 1.1
end

-- Keep optional assignments outside the installer-managed directory.
local function loadAssignments()
    local path = profile .. "/KeyLab Pad Assignments.lua"
    if not reaper.file_exists(path) then return {} end
    local overrides = assert(loadfile(path, "t", {}))()
    assert(type(overrides) == "table", "Expected a table of pad assignments")
    for _, override in pairs(overrides) do
        assert(type(override) == "table" and (override.label == nil or type(override.label) == "string"),
            "Invalid pad assignment or label")
    end
    return overrides
end
local function projectPads()
    padNotice, noticeUntil = nil, nil
    local ok, actions = pcall(function()
        return createPads(project, packets, notifyPad, loadAssignments())
    end)
    if ok then return actions end
    log("Using default pads. Check KeyLab Pad Assignments.lua. " .. tostring(actions))
    return createPads(project, packets, notifyPad, {})
end
local padActions = projectPads()

local function trackColor(track)
    local native = reaper.GetTrackColor(track)
    if native == 0 then return nil end
    local red, green, blue = reaper.ColorFromNative(native % 0x1000000)
    return string.char(math.floor(red * 127 / 255 + 0.5), math.floor(green * 127 / 255 + 0.5), math.floor(blue * 127 / 255 + 0.5))
end

local launchTime = reaper.time_precise()
local waitStarted, nextHeartbeat = nil, launchTime
local connectedAt, nextDisplay, previousTrack, previousName, previousMixer
local buttonFeedback = {}
local previousPlaying
local connectionConfirmed = false
local lastTransportLights = {}
local commandLightStates = {}
finishMIDI = function()
    append("STOP")
    os.remove(statusPath)
end

local function update()
    local activeProject = reaper.EnumProjects(-1, "")
    if activeProject ~= project then
        project, master = activeProject, reaper.GetMasterTrack(activeProject)
        modes.setProject(activeProject)
        padActions = projectPads()
        previousTrack, previousName, previousMixer = nil, nil, nil
        buttonFeedback, lastTransportLights = {}, {}
    end
    local now = reaper.time_precise()
    local state = io.open(statusPath, "r")
    if state then
        local message = state:read("*l")
        state:close()
        if message == "READY" and not waitStarted then
            waitStarted = now
        elseif message == "ACTIVE" and not connectionConfirmed then
            connectionConfirmed = true
            log("Windows confirmed the KeyLab display connection.")
        elseif message == "DISCONNECTED" or message == "DISCONNECTED TIMEOUT" then
            if message == "DISCONNECTED TIMEOUT" then
                log("Windows completed DAW disconnect after REAPER stopped sending its heartbeat.")
            else
                log("Windows completed DAW disconnect. You can close the test window.")
            end
            return
        elseif message and message:sub(1, 6) == "ERROR " then
            log(message:sub(7))
            return
        end
    end
    if not waitStarted then
        if now - launchTime < 10 then reaper.defer(update)
        else log("Windows MIDI connection did not start. No handshake sent.") end
        return
    end
    if now >= nextHeartbeat then
        nextHeartbeat = now + 2
        if not append("PING") then
            log("Windows MIDI connection ended. Close the test window before returning to regular REAPER.")
            return
        end
    end
    local messages = recentInput()
    if not connectedAt then
        if not send(packets.connect) then
            log("DAW output disappeared. No MIDI sent.")
            return
        end
        connectedAt, nextDisplay = now, now + 1
        previousPlaying = reaper.GetPlayStateEx(project) % 2 == 1
        log("Activating the KeyLab mixer.")
        reaper.defer(update)
        return
    end

    for _, message in ipairs(messages) do
        local status, control, value = message:byte(1, 3)
        padActions.input(status, control, value, now, message:sub(4) == "F")
        local handle = handlers[control]
        if status == 0xB0 and packets.momentaryLightIds[control] and (value == 0x7F or value == 0) then
            local pressed = value == 0x7F
            if commandLightStates[control] ~= pressed and not send(packets.momentaryLight(control, pressed)) then
                return
            end
            commandLightStates[control] = pressed
        end
        if status == 0xB0 and handle then handle(value) end
    end
    modes.tick()
    if now >= connectedAt + 0.45 and not padActions.tick(now, send) then
        log("Could not update DAW pad lights.")
        return
    end
    local popup, deferBase = readout(now)
    if popup and not send(popup) then return end
    local playState = reaper.GetPlayStateEx(project)
    local playing = playState % 2 == 1
    if now >= connectedAt + 1 then
        for control in pairs(packets.momentaryLightIds) do
            if commandLightStates[control] == nil then
                if not send(packets.momentaryLight(control, false)) then return end
                commandLightStates[control] = false
            end
        end
        local looping = reaper.GetSetRepeatEx(project, -1) == 1
        local metronome = reaper.GetToggleCommandStateEx(0, 40364) == 1
        local lights = { packets.transportLights(playState % 4 ~= 0, playState % 8 >= 4, looping, metronome, tapHeld) }
        for index, packet in ipairs(lights) do
            if packet ~= lastTransportLights[index] and not send(packet) then
                log("DAW output disappeared. Ending test.")
                return
            end
        end
        lastTransportLights = lights
    end
    if playing ~= previousPlaying then log(playing and "REAPER started playing." or "REAPER stopped playing.") end
    previousPlaying = playing
    if now >= nextDisplay then
        nextDisplay = now + 0.10
        local track = selectedTrack()
        local name = track and select(2, reaper.GetTrackName(track, "")) or "No track selected"
        if track ~= previousTrack or name ~= previousName then
            log("Queued track display: " .. name)
        end
        local mode, learning, details = modes.display()
        local mixer = packets.track(name)
        if track then
            local volume, balance = mixerValues(track)
            mixer = packets.mixerTrack(name, details or ("Vol " .. volume .. "   Pan " .. balance), trackColor(track))
        end
        if padNotice and now < noticeUntil then mixer = padNotice end
        if not deferBase and mixer ~= previousMixer then
            if not send(mixer) then
                log("DAW output disappeared. Ending test.")
                return
            end
            previousMixer = mixer
        end
        local fxOpen, fxBypassed = false, false
        if track and reaper.TrackFX_GetCount(track) > 0 then
            local chain, floating = fxWindows(track)
            fxOpen = chain or #floating > 0
            fxBypassed = reaper.GetMediaTrackInfo_Value(track, "I_FXEN") == 0
        end
        local monitoring = monitorMode(track)
        local monitor = monitorDisplay[monitoring] or monitorDisplay[-1]
        local extraButtons = {
            { slot = 4, label = monitor.label, state = monitoring, active = monitor.active, color = monitor.color },
            packets.modeButton(mode, learning),
            packets.fxButton(fxOpen, fxBypassed),
        }
        for _, button in ipairs(extraButtons) do
            if buttonFeedback[button.slot] ~= button.state then
                if not send(packets.contextButton(button.slot, button.label, button.active, button.color or "\x63\x63\x63", button.idleColor)) then
                    log("DAW output disappeared. Ending test.")
                    return
                end
                buttonFeedback[button.slot] = button.state
            end
        end
        local number = selectedTrackNumber()
        local count = reaper.CountTracks(project)
        for _, button in ipairs(buttons) do
            local active
            if button.field then
                active = track ~= nil and (track ~= master or button.field == "B_MUTE")
                    and reaper.GetMediaTrackInfo_Value(track, button.field) ~= 0
            else
                active = modes.canBank(button.direction)
                if active == nil then active = bankTarget(number, count, button.direction) ~= nil end
            end
            if active ~= buttonFeedback[button.slot] then
                if not send(packets.contextButton(button.slot, button.label, active, button.color)) then
                    log("DAW output disappeared. Ending test.")
                    return
                end
                buttonFeedback[button.slot] = active
            end
        end
        previousTrack, previousName = track, name
    end
    reaper.defer(update)
end

log("Opening the KeyLab DAW input and output through Windows.")
update()
