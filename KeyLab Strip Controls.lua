-- Register the movement and capacitive touch CCs separately. A touch only
-- queries REAPER. The KeyLab sends physical fader position on movement.
return function(handlers, target, mixerValues, packets, trace, modes)
    local panCC = {91, 92, 94, 95, 96, 97, 102, 103, 104}
    local faderTouch = {28, 29, 30, 31, 33, 34, 35, 36, 37}
    local encoderTouch = {8, 9, 10, 11, 12, 13, 14, 15, 38}
    local pending, lastPacket, lastSent, holdUntil = nil, nil, -1, -1

    local function bind(strip, pan, movement, touch)
        assert(not handlers[movement] and not handlers[touch], "Duplicate KeyLab CC")
        local control = (pan and "Knob " or "Fader ") .. strip
        local lastMove, lastTrack = -1, nil
        local function feedback(value)
            local track = target(strip)
            local now = reaper.time_precise()
            local action = value and "move" or "touch"
            local report = trace and (not value or now - lastMove > 0.5 or track ~= lastTrack)
            if value then lastMove, lastTrack = now, track end
            local label, text, pos
            if modes then label, text, pos = modes.strip(strip, pan, value) end
            if label then
                -- Mode-specific controls have already applied their movement.
            elseif track then
                if value then
                    if pan then
                        reaper.CSurf_OnPanChangeEx(track, (value - 64) / 100, true, false)
                    else
                        local gain = value == 0 and 0 or 10 ^ (reaper.SLIDER2DB(value * 1000 / 127) / 20)
                        reaper.CSurf_OnVolumeChangeEx(track, gain, false, false)
                    end
                end
                local volume, balance = mixerValues(track)
                local _, name = reaper.GetTrackName(track, "")
                name = strip == 9 and "Master" or name
                label = (pan and "Pan " or "Vol ") .. name
                if pan then
                    pos = (reaper.GetMediaTrackInfo_Value(track, "D_PAN") + 1) * 63.5
                    text = balance
                else
                    local gain = reaper.GetMediaTrackInfo_Value(track, "D_VOL")
                    pos = value or (gain > 0 and reaper.DB2SLIDER(20 * math.log(gain, 10)) * 127 / 1000 or 0)
                    text = volume
                end
            else
                label, text, pos = control, "No track", (pan and 64 or value or 0)
            end
            if report then trace(("%s %s -> %s %s"):format(control, action, label, text)) end
            pending = packets.stripReadout(pan, label, text, pos)
            if not value then lastPacket = nil end
            holdUntil = now + 0.35
        end
        handlers[touch] = function(value)
            if value == 127 then feedback(nil)
            elseif value == 0 then
                if trace then trace(control .. " release") end
                lastMove = -1
            end
        end
        handlers[movement] = function(value)
            if pan and (value == 64 or value == 0) then return end
            feedback(value)
        end
    end

    for i = 1, 9 do
        bind(i, false, 104 + i, faderTouch[i])
        bind(i, true, panCC[i], encoderTouch[i])
    end
    -- Apply every input, but send at most one graphic per update. Delay
    -- the underlying Vol/Pan refresh until the movement has settled.
    return function(now)
        local packet = pending
        pending = nil
        if packet and (packet ~= lastPacket or now - lastSent > 0.25) then
            lastPacket, lastSent = packet, now
            return packet, true
        end
        return nil, now < holdUntil
    end
end
