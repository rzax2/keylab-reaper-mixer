-- The original strip handlers remain the default for banked track controls.
return function(folder, mapPath, project, selected, handlers, log, options)
    options = options or {}
    local r = reaper
    local maps = dofile(folder .. "KeyLab FX Maps.lua")(mapPath)
    local sends = dofile(folder .. "KeyLab Send Controls.lua")(selected)
    local query = options.query or r.GetTouchedOrFocusedFX
    local clock = options.clock or r.time_precise
    local mode, learning = "Mixer", false
    local pages, active, holds = {}, {}, {}
    local learnGuid, baseline, notice, untilTime
    local pickups, pickupGuid, pickupPage = {}, nil, nil
    local api = {}
    local function fxLine(name,suffix)
        name = name:gsub("^[^:]+:%s*",""):gsub(" %([^()]*%)$","")
        local room = 24 - #suffix
        if #name > room then
            name = name:gsub("%f[%a]Adjustment%f[%A]","Adjust")
        end
        if #name > room then name = name:gsub("%f[%a]Volume%f[%A]","Vol") end
        if #name > room then
            local prefix = name:sub(1,room-3)
            name = (prefix:match("^(.*)%s+%S*$") or prefix) .. "..."
        end
        return name .. suffix
    end
    local function hint(text)
        notice, untilTime = text, clock() + 1.3
        if log then log(text) end
    end
    local function getFx(which)
        local ok, idx, item, _, fx, param = query(which)
        if not ok or item ~= -1 or idx < -1 or fx < 0 or fx >= 0x1000000 then return end
        local track = idx == -1 and r.GetMasterTrack(project) or r.GetTrack(project, idx)
        if not track or fx >= r.TrackFX_GetCount(track) then return end
        if which == 0 and (param < 0 or param >= r.TrackFX_GetNumParams(track, fx)) then return end
        if which == 1 and param & 1 == 1 then return end
        return track, fx, param
    end
    local function touched()
        local track, fx, param = getFx(0)
        if not track then return end
        local guid = r.TrackFX_GetFXGUID(track, fx)
        local value = r.TrackFX_GetParamNormalized(track, fx, param)
        return track, fx, param, guid .. "/" .. param .. "/" .. tostring(value)
    end
    local function stopLearn()
        learning, learnGuid, baseline = false, nil, nil
    end
    local function resetPickup(guid, page)
        pickups, pickupGuid, pickupPage = {}, guid, page
    end
    function api.setProject(nextProject)
        project = nextProject
        active, holds = {}, {}
        notice = nil
        stopLearn()
        resetPickup()
    end
    local function current()
        local track = selected()
        if not track or r.TrackFX_GetCount(track) == 0 then
            stopLearn()
            resetPickup()
            return
        end
        local owner, focus = getFx(1)
        local visible = r.TrackFX_GetChainVisible(track)
        local last, fx = touched()
        local which
        if owner == track then which = focus
        elseif visible >= 0 and visible < r.TrackFX_GetCount(track) then which = visible
        elseif last == track then which = fx end
        if which then active[track] = r.TrackFX_GetFXGUID(track, which) end
        if not which and active[track] then
            for i=0,r.TrackFX_GetCount(track)-1 do
                if r.TrackFX_GetFXGUID(track,i) == active[track] then which=i; break end
            end
        end
        which = which or 0
        local guid = r.TrackFX_GetFXGUID(track,which)
        if learning and guid ~= learnGuid then stopLearn() end
        local key, name = maps.plugin(track,which)
        local size = maps.size(key)
        local lastPage = math.max(0, (size-1)//8)
        if learning then lastPage = lastPage + 1 end
        pages[key] = math.min(pages[key] or 0, lastPage)
        if pickupGuid ~= guid or pickupPage ~= pages[key] then resetPickup(guid, pages[key]) end
        return {track=track, fx=which, guid=guid, key=key, name=name, size=size,
            page=pages[key], last=lastPage}
    end
    local function toggleLearn()
        resetPickup()
        if learning then stopLearn(); hint("Learn off"); return end
        local fx = current()
        if not fx then hint("No FX on track"); return end
        learning, learnGuid = true, fx.guid
        baseline = select(4,touched())
        notice = nil
        if log then log("Learn enabled for " .. fx.name) end
    end
    local function cycle()
        stopLearn()
        resetPickup()
        mode = ({ Mixer="FX", FX="Sends", Sends="Mixer" })[mode]
        notice = nil
        if log then log("Mode " .. mode) end
    end
    local function gesture(cc, tap, hold)
        handlers[cc] = function(value)
            if value == 127 and not holds[cc] then
                holds[cc] = {start=clock(), action=hold, track=selected(), mode=mode}
            elseif value == 0 and holds[cc] then
                local h = holds[cc]
                holds[cc] = nil
                if not h.done and h.track == selected() and h.mode == mode then
                    if clock()-h.start >= 0.6 then hold() else tap() end
                end
            end
        end
    end
    function api.tick()
        for _,h in pairs(holds) do
            if not h.done and clock()-h.start >= 0.6 then
                h.done = true
                if h.track == selected() and h.mode == mode then h.action() end
            end
        end
    end
    local bypass, windows = handlers[0x2E], handlers[0x2D]
    gesture(0x2D, function() windows(127) end, function() bypass(127) end)
    gesture(0x2E, function()
        if learning then toggleLearn() else cycle() end
    end, function()
        if mode == "FX" then toggleLearn() end
    end)

    function api.canBank(direction)
        if mode == "Mixer" then return nil end
        if mode == "Sends" then return sends.canBank(direction) end
        local fx = current()
        return fx ~= nil and fx.page + direction >= 0 and fx.page + direction <= fx.last
    end
    for cc=0x2F,0x30 do
        local original, direction = handlers[cc], cc == 0x2F and -1 or 1
        handlers[cc] = function(value)
            if mode == "Mixer" then return original(value) end
            if value ~= 127 or not api.canBank(direction) then return end
            if mode == "Sends" then return sends.change(direction) end
            local fx = current()
            pages[fx.key] = fx.page + direction
            resetPickup(fx.guid, pages[fx.key])
            notice = nil
        end
    end

    local function parameterReadout(track, fx, param, position, message)
        local _, name = r.TrackFX_GetParamName(track,fx,param,"")
        if message then return name, message, position*127 end
        local ok, text = r.TrackFX_GetFormattedParamValue(track,fx,param,"")
        if not ok or text == "" then text = ("%.1f%%"):format(position*100) end
        return name, text, position*127
    end
    local function setParameter(track, fx, param, position)
        if not r.TrackFX_SetParamNormalized(track,fx,param,position) then return end
        r.TrackFX_EndParamEdit(track,fx,param)
        return r.TrackFX_GetParamNormalized(track,fx,param)
    end
    local function adjust(track, fx, param, value)
        local pos = r.TrackFX_GetParamNormalized(track, fx, param)
        if value then
            local delta = value - 64
            local stepped, step, _, _, toggle = r.TrackFX_GetParameterStepSizes(track,fx,param)
            local increment = 1/200
            if stepped and toggle then increment = 1
            elseif stepped and step > 0 then
                local _, low, high = r.TrackFX_GetParam(track,fx,param)
                if high > low then increment = math.max(increment, step/(high-low)) end
            end
            local nextPos = math.max(0,math.min(1,pos + delta*increment))
            if nextPos ~= pos then
                local applied = setParameter(track,fx,param,nextPos)
                if not applied then return parameterReadout(track,fx,param,pos,"Read only") end
                pos = applied
            end
        end
        return parameterReadout(track,fx,param,pos)
    end
    local function moveFader(strip, track, fx, param, value)
        local position = r.TrackFX_GetParamNormalized(track,fx,param)
        local pickup = pickups[strip]
        if not pickup or pickup.param ~= param or math.abs(pickup.position-position) > 0.000001 then
            -- A new assignment or an edit from elsewhere needs a fresh pickup.
            pickup = {param=param, position=position}
            pickups[strip] = pickup
        end
        if value == nil then return parameterReadout(track,fx,param,position) end
        local previous = pickup.previous
        pickup.previous = value
        if not pickup.engaged then
            local target = math.floor(position*127 + 0.5)
            local crossed = value == target or
                (previous and math.min(previous,value) <= target and math.max(previous,value) >= target)
            if not crossed then
                local hint = value < target and "Move fader up" or "Move fader down"
                return parameterReadout(track,fx,param,position,hint)
            end
            -- Catch without writing, including when a MIDI packet skips the target.
            pickup.engaged = true
        elseif value ~= previous then
            local applied = setParameter(track,fx,param,value/127)
            if not applied then
                pickups[strip] = nil
                return parameterReadout(track,fx,param,position,"Read only")
            end
            pickup.position, position = applied, applied
        end
        return parameterReadout(track,fx,param,position)
    end
    function api.strip(strip, knob, value)
        if strip <= 8 and mode == "Sends" then return sends.strip(strip,knob,value) end
        if strip == 9 then
            if not knob then return end
            local track, fx, param = touched()
            if not track then return "Last FX","Move FX first",0 end
            return adjust(track, fx, param, value)
        end
        if mode ~= "FX" then return end
        local fx = current()
        if not fx then return "No track FX","Unassigned",0 end
        local slot = fx.page*8 + strip
        local label = (knob and "Knob " or "Fader ") .. slot
        if learning then
            if value then return label,"Learning",0 end
            local owner, index, param, fingerprint = touched()
            if owner ~= fx.track or index ~= fx.fx or fingerprint == baseline then
                return label,"Move FX first",0
            end
            local name, err = maps.learn(owner,index,param,slot,not knob)
            if not name then hint(err); return label,err,0 end
            baseline = fingerprint
            local control = (knob and "K" or "F") .. strip
            hint(control .. " saved  " .. name)
            return name, "Saved " .. control, r.TrackFX_GetParamNormalized(owner,index,param)*127
        end
        local param, err = maps.resolve(fx.track,fx.fx,fx.key,slot,not knob)
        if not param then return label,err,0 end
        if not knob then return moveFader(strip,fx.track,fx.fx,param,value) end
        return adjust(fx.track,fx.fx,param,value)
    end
    function api.display()
        local details
        if mode == "Sends" then
            details = sends.display()
        elseif mode == "FX" then
            local fx = current()
            if not fx then details = "No FX on track"
            elseif learning then
                local track, index, _, fingerprint = touched()
                details = ("P%d %s"):format(fx.page+1, track == fx.track and index == fx.fx and fingerprint ~= baseline
                    and "Touch fader or knob" or "Move FX control")
            else
                local suffix = fx.size == 0 and " Hold Mode" or (" %d-%d"):format(fx.page*8+1,fx.page*8+8)
                details = fxLine(fx.name,suffix)
            end
        end
        if notice and clock() < untilTime then details = notice end
        return mode, learning, details
    end
    return api
end
