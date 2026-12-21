local packets = {}

local header = "\xF0\x00\x20\x6B\x7F\x42"
local screen = header .. "\x00\x02\x04"

packets.connect = header .. "\x00\x02\x05\x01\xF7"
packets.disconnect = header .. "\x00\x02\x05\x00\xF7"

function packets.transportLights(playing, recording, looping, metronome, tapHeld)
    local led = header .. "\x04\x02\x03"
    local play = playing and 0x7F or 0x0D
    local record = recording and 0x7F or 0x0D
    local loopRed, loopGreen = 0x0D, 0x0A
    if looping then loopRed, loopGreen = 0x7F, 0x48 end
    local click = metronome and 0x7F or 0x0D
    local tap = tapHeld and 0x7F or 0x0D
    return led .. string.char(6, 0, play, 0, 0, 0xF7),
        led .. string.char(5, record, 0, 0, 0, 0xF7),
        led .. string.char(8, loopRed, loopGreen, 0, 0, 0xF7),
        led .. string.char(11, click, click, click, 0, 0xF7),
        led .. string.char(4, tap, tap, tap, 0, 0xF7)
end

packets.momentaryLightIds = {
    [0x14] = 0x07, -- Stop
    [0x19] = 0x09, -- Rewind
    [0x1A] = 0x0A, -- Fast Forward
    [0x29] = 0x0F, -- Save
    [0x2A] = 0x0E, -- Quantize
    [0x2B] = 0x0D, -- Undo
    [0x2C] = 0x0C, -- Redo
}

function packets.momentaryLight(control, pressed)
    local rgb = pressed and 0x7F or 0x0D
    return header .. "\x04\x02\x03"
        .. string.char(packets.momentaryLightIds[control], rgb, rgb, rgb, 0, 0xF7)
end

function packets.padLight(pad, color, brightness)
    assert(pad >= 1 and pad <= 12)
    local function scale(component)
        return (color:byte(component) * brightness + 63) // 127
    end
    return header .. "\x00\x02\x03" .. string.char(0x52 + pad - 1,
        scale(1), scale(2), scale(3), 0, 0xF7)
end

local function displayText(text, limit)
    text = (text or ""):gsub("[\194-\244][\128-\191]+", "?")
    return text:gsub("[^ -~]", "?"):sub(1, limit)
end

function packets.track(name)
    return screen .. "\x0A\x00" .. displayText(name, 24)
        .. "\x00\x01\x00\x00\x02\x7F\x7F\x7F\x00\xF7"
end

function packets.mixerTrack(name, details, color)
    -- Match the installed Bitwig extension's persistent two-line track screen.
    return screen .. "\x0D\x00" .. displayText(name, 24)
        .. "\x00\x01\x01\x00\x02" .. (color or "\x7F\x7F\x7F") .. "\x00\x03" .. displayText(details, 24)
        .. "\x00\x04\x01\x00\x05\x55\x70\x7F\x00\xF7"
end

-- Touch-sensitive KeyLab readouts. The firmware handles dismissal.
function packets.stripReadout(isPan, name, value, position)
    local layout = isPan and "\x1C" or "\x1D"
    local scaled = math.floor(math.max(0, math.min(127, position)) + 0.5)
    return screen .. layout .. "\x00" .. displayText(value, 16)
        .. "\x00\x01" .. displayText(name, 12) .. "\x00\x02" .. string.char(scaled)
        .. "\x00\x04\x00\x6C\x7A\x00\xF7"
end

function packets.contextButton(slot, label, active, rgb, idleRgb)
    local kind = active and 0x03 or 0x02
    local color = active and rgb or idleRgb or "\x22\x22\x22"
    return screen .. string.char(slot, 0, kind, 0, 3, 0, 0, 4)
        .. color .. "\x00\x05" .. displayText(label, 12) .. "\x00\xF7"
end

-- The screen label and physical context LED share field 04.
local modeColors = {FX = "\x59\x24\x7F", Sends = "\x00\x70\x7F"}
function packets.modeButton(mode, learning)
    if learning then
        return {slot=6, label="Done", state="Done", active=true, color="\x7F\x7F\x7F"}
    end
    local rgb = modeColors[mode]
    return {slot=6, label=mode=="FX" and "FX Mode" or mode, state=mode,
        active=rgb~=nil, color=rgb}
end

function packets.fxButton(open, bypassed)
    local label = bypassed and "FX Off" or "FX"
    return {slot=5, label=label, state=tostring(open) .. label, active=open,
          color=bypassed and "\x7F\x57\x24" or "\x20\x5F\x4A",
          idleColor=bypassed and "\x2C\x1A\x06" or nil}
end

return packets
