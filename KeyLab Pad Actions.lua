-- The connected DAW bank sends notes 0-11 on DAW channel 10.
-- The musical input is handled independently by REAPER.
return function(project, packets, notify, assignments)
    local r = reaper
    local green, yellow, orange = "\x05\x7F\x22", "\x7F\x58\x00", "\x7F\x24\x00"
    local red, violet, blue, cyan = "\x7F\x04\x06", "\x53\x0E\x7F", "\x05\x25\x7F", "\x00\x7F\x74"
    local pads = {
        {label="Marker", color=green},
        {label="Loop In", color=yellow, action=40222},
        {label="Loop Out", color=yellow, action=40223},
        {label="4 Bars", color=yellow, holdSeconds=0.8},
        {label="Capture MIDI", color=red},
        {label="Count-In", color=orange},
        {label="Previous Take", color=violet},
        {label="Next Take", color=violet},
        {label="Mixer", color=blue, action=40078},
        {label="Routing", color=blue},
        {label="MIDI Editor", color=cyan},
        {label="Media Explorer", color=cyan, action=50124},
    }
    local function run(command)
        r.Main_OnCommandEx(command, 0, project)
    end

    local function position()
        if r.GetPlayStateEx(project) & 1 ~= 0 then return r.GetPlayPositionEx(project) end
        return r.GetCursorPositionEx(project)
    end

    local function loopRange()
        return r.GetSet_LoopTimeRange2(project, false, true, 0, 0, false)
    end

    local function loopLabel()
        local start, finish = loopRange()
        if finish <= start then return "Set other end" end
        return r.format_timestr_pos(start, "", 2) .. " - " .. r.format_timestr_pos(finish, "", 2)
    end

    local function measure()
        local _, index = r.TimeMap2_timeToBeats(project, position())
        return index
    end

    -- Find the first entry at the cursor, then skip any co-located regions.
    -- Never delete by proximity or by the displayed marker number.
    local function markerAt(time)
        local n = r.CountProjectMarkers(project)
        local lo, hi = 0, n
        while lo < hi do
            local mid = (lo + hi) // 2
            local _, _, pos = r.EnumProjectMarkers3(project, mid)
            if pos < time then lo = mid + 1 else hi = mid end
        end
        local index, number
        for i = lo, n - 1 do
            local found, region, pos, _, _, id = r.EnumProjectMarkers3(project, i)
            if found == 0 or pos ~= time then break end
            if not region then
                if index then return index, number, "Multiple markers" end
                if r.GetRegionOrMarker then
                    local marker = r.GetRegionOrMarker(project, i, "")
                    if not marker or r.GetRegionOrMarkerInfo_Value(project, marker, "B_VISIBLE") == 0 then
                        return i, id, "Hidden marker"
                    end
                end
                index, number = i, id
            end
        end
        return index, number
    end
    local markerPad = pads[1]
    markerPad.idleColor = function()
        if r.GetPlayStateEx(project) ~= 0 then return green end
        local index, _, blocked = markerAt(r.GetCursorPositionEx(project))
        return index and not blocked and red or green
    end
    markerPad.perform = function()
        local stopped = r.GetPlayStateEx(project) == 0
        local time = position()
        local index, id, blocked = markerAt(time)
        markerPad.color = green
        if blocked then return blocked end
        if index and not stopped then return "Already here #" .. id end
        local label, ok
        r.Undo_BeginBlock2(project)
        if index then
            markerPad.color = red
            label = "Marker Removed"
            ok = r.DeleteProjectMarkerByIndex(project, index)
        else
            label = "Marker Added"
            id = r.AddProjectMarker2(project, false, time, 0, "", -1, 0)
            ok = id >= 0
        end
        r.Undo_EndBlock2(project, "KeyLab: " .. label, -1)
        if not ok then return "No change" end
        r.UpdateTimeline()
        return "Marker #" .. id, label
    end
    pads[2].result, pads[3].result = loopLabel, loopLabel
    pads[4].hold = function()
        run(40634)
        local first, last = loopRange()
        local title = last <= first and "Loop Cleared" or "Loop Locked"
        notify(4, title, "Pad 4", pads[4].color)
    end
    pads[4].perform = function()
        local bar = measure()
        local start = r.TimeMap_GetMeasureInfo(project, bar)
        local finish = r.TimeMap_GetMeasureInfo(project, bar + 4)
        r.GetSet_LoopTimeRange2(project, true, true, start, finish, false)
        return loopLabel()
    end

    pads[5].perform = function()
        if r.GetPlayStateEx(project) & 4 ~= 0 then return "Recording" end
        local ready = false
        for i = 0, r.CountSelectedTracks(project) - 1 do
            local track = r.GetSelectedTrack(project, i)
            if r.GetMediaTrackInfo_Value(track, "I_RECARM") > 0
                and r.GetMediaTrackInfo_Value(track, "I_RECINPUT") >= 4096 then
                ready = true
                break
            end
        end
        if not ready then return "Select armed MIDI track" end
        local before = r.GetProjectStateChangeCount(project)
        run(40211)
        if r.GetProjectStateChangeCount(project) == before then return "No recent MIDI" end
        return "Recent performance"
    end

    -- projmetroen bit 16 is count-in before recording. Persist=0 edits
    -- this project's in-memory value without changing project defaults.
    local function metronomeFlags()
        local ok, value = r.get_config_var_string("projmetroen")
        if ok then return tonumber(value) end
    end
    pads[6].active = function()
        local flags = metronomeFlags()
        return flags and flags & 16 ~= 0
    end
    pads[6].perform = function()
        local flags = metronomeFlags()
        if not flags or not r.set_config_var_string then return "Unavailable" end
        local updated = flags ~ 16
        if r.set_config_var_string("projmetroen", tostring(updated), 0) ~= 2
            or metronomeFlags() ~= updated then return "Unavailable" end
        r.MarkProjectDirty(project)
        return updated & 16 ~= 0 and "On for recording" or "Off for recording"
    end

    local function cycleTake(command)
        local target
        for i = 0, r.CountSelectedMediaItems(project) - 1 do
            local item = r.GetSelectedMediaItem(project, i)
            if r.CountTakes(item) > 1 then target = item; break end
        end
        if not target then return "Select multi-take item" end
        run(command)
        local take = r.GetActiveTake(target)
        if not take then return "Empty take" end
        local index = r.GetMediaItemTakeInfo_Value(take, "IP_TAKENUMBER")
        return ("Take %d of %d"):format(index + 1, r.CountTakes(target))
    end
    pads[7].perform = function() return cycleTake(42350) end
    pads[8].perform = function() return cycleTake(42349) end

    pads[10].perform = function(focused)
        if not focused then return "Focus REAPER" end
        local track = r.GetSelectedTrack2(project, 0, true)
        if not track then return "Select a track" end
        local _, name = r.GetTrackName(track, "")
        if track == r.GetMasterTrack(project) then
            run(42235)
        else
            run(40914) -- Target the first selected track, including jog selections.
            run(40293)
        end
        return name
    end
    local lastEditor
    local function currentEditor()
        local editor = r.MIDIEditor_GetActive()
        if editor then lastEditor = editor end
        if lastEditor and r.MIDIEditor_GetMode(lastEditor) == -1 then lastEditor = nil end
        return lastEditor
    end
    pads[11].perform = function()
        local editor = currentEditor()
        local edited = editor and r.MIDIEditor_GetTake(editor)
        local hasMIDI = false
        for i = 0, r.CountSelectedMediaItems(project) - 1 do
            local take = r.GetActiveTake(r.GetSelectedMediaItem(project, i))
            if take and r.TakeIsMIDI(take) then
                hasMIDI = true
                if take == edited then
                    if not r.MIDIEditor_OnCommand(editor, 2) then return "Could not close" end
                    lastEditor = nil
                    return "Closed"
                end
            end
        end
        if not hasMIDI then return "Select a MIDI item" end
        run(40153)
        lastEditor = r.MIDIEditor_GetActive()
        return "Selected MIDI"
    end
    pads[11].active = function() return currentEditor() ~= nil end

    for number, override in pairs(assignments) do
        local original = assert(pads[number], "Pad number must be 1-12")
        local id = override.action
        if type(id) == "string" then id = r.NamedCommandLookup(id) end
        local name = type(id) == "number" and id > 0 and r.kbd_getTextFromCmd(id, 0)
        assert(name and name ~= "", "Unknown Main action on pad " .. number)
        pads[number] = {label=override.label or name, color=original.color, action=id}
    end
    local function isActive(pad)
        if pad.active then return pad.active() end
        if pad.action then
            local state = r.GetToggleCommandStateEx(0, pad.action)
            if state >= 0 then return state == 1 end
        end
    end
    local function execute(number, pad, focused)
        local result, title
        if pad.perform then
            result, title = pad.perform(focused)
        else
            run(pad.action)
            local state = isActive(pad)
            if pad.result then result = pad.result()
            elseif state ~= nil then result = state and "On" or "Off"
            else result = "Pad " .. number end
        end
        notify(number, title or pad.label, result, pad.color)
    end

    local api = {}
    local function checkHold(pad, now)
        if pad.hold and not pad.consumed and now >= pad.down + pad.holdSeconds then
            pad.consumed = true
            pad.hold()
        end
    end
    function api.input(status, note, velocity, now, focused)
        if status ~= 0x99 and status ~= 0x89 then return end
        local number = note + 1
        local pad = pads[number]
        if not pad then return end
        if status == 0x99 and velocity > 0 then
            if pad.down then return end
            pad.down, pad.flash, pad.preview, pad.consumed = now, now + 0.16, false, false
            -- Timeline actions need the exact press position.
            if number <= 3 then execute(number, pad, focused) end
        elseif pad.down then
            -- A release can arrive between the threshold and the next tick.
            checkHold(pad, now)
            pad.down = nil
            if number > 3 and not pad.consumed then execute(number, pad, focused) end
        end
    end
    function api.tick(now, send)
        for number, pad in ipairs(pads) do
            if pad.down and pad.hold then
                checkHold(pad, now)
            elseif pad.down and number > 3 and not pad.preview and now - pad.down >= 0.35 then
                pad.preview = true
                notify(number, pad.label, "Release to run", pad.color)
            end
            local level = 13
            if pad.down or now < (pad.flash or 0) then level = 127
            elseif isActive(pad) then level = 55 end
            -- Keep the action's original color during the press and flash.
            local color = level ~= 127 and pad.idleColor and pad.idleColor() or pad.color
            if level ~= pad.level or color ~= pad.lastColor then
                if not send(packets.padLight(number, color, level)) then return false end
                pad.level, pad.lastColor = level, color
            end
        end
        return true
    end
    return api
end
