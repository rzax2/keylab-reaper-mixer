-- Plain data only. A profile can share mappings between projects without
-- loading executable Lua or using FX chain positions as plugin identifiers.
return function(path)
    local maps = {}
    local function escape(s)
        return (s:gsub("[%%\t\r\n]", function(c) return ("%%%02X"):format(c:byte()) end))
    end
    local function unescape(s)
        return (s:gsub("%%(%x%x)", function(c) return string.char(tonumber(c,16)) end))
    end
    local function slotKey(slot, isFader)
        -- Keep existing numeric knob rows readable. Fader rows use F1, F2, etc.
        return isFader and ("F" .. slot) or slot
    end
    local function add(key, slot, isFader, ident, index, name)
        local map = maps[key] or {size=0}
        maps[key] = map
        map[slotKey(slot, isFader)] = {ident=ident, index=index, name=name}
        map.size = math.max(map.size, slot)
    end
    local file = io.open(path, "r")
    if file then
        for line in file:lines() do
            local key, prefix, number, id, index, name =
                line:match("^([^\t]+)\t(F?)(%d+)\t([^\t]*)\t(%d+)\t([^\t]+)$")
            local slot = tonumber(number)
            if key and slot > 0 and slot < 1000000 then
                add(unescape(key), slot, prefix == "F", unescape(id), tonumber(index), unescape(name))
            end
        end
        file:close()
    end
    local api = {}
    function api.plugin(track, fx)
        local function config(key)
            local ok, value = reaper.TrackFX_GetNamedConfigParm(track, fx, key)
            return ok and value ~= "" and value or nil
        end
        local name = config("original_name") or select(2, reaper.TrackFX_GetFXName(track, fx, ""))
        return (config("fx_type") or "FX") .. "|" .. (config("fx_ident") or name), name
    end
    function api.size(key) return maps[key] and maps[key].size or 0 end
    function api.learn(track, fx, param, slot, isFader)
        local key = api.plugin(track, fx)
        local ok, name = reaper.TrackFX_GetParamName(track, fx, param, "")
        if not ok or name == "" then return nil, "No parameter" end
        local hasId, id = reaper.TrackFX_GetParamIdent(track, fx, param)
        if not hasId or reaper.TrackFX_GetParamFromIdent(track, fx, id) ~= param then id = "" end
        -- Append only on a deliberate assignment. The latest entry wins.
        local out = io.open(path, "a")
        if not out then return nil, "Save failed" end
        local written = out:write(table.concat({escape(key),slotKey(slot, isFader),escape(id),param,escape(name)}, "\t"), "\n")
        if not out:close() or not written then return nil, "Save failed" end
        add(key, slot, isFader, id, param, name)
        return name
    end
    function api.resolve(track, fx, key, slot, isFader)
        local entry = maps[key] and maps[key][slotKey(slot, isFader)]
        if not entry then return nil, "Unassigned" end
        local param = entry.index
        if entry.ident ~= "" then
            param = reaper.TrackFX_GetParamFromIdent(track, fx, entry.ident)
        end
        if param < 0 or param >= reaper.TrackFX_GetNumParams(track, fx) then return nil, "Relearn" end
        if entry.ident == "" then
            local ok, name = reaper.TrackFX_GetParamName(track,fx,param,"")
            if not ok or name ~= entry.name then return nil, "Relearn" end
        end
        return param
    end
    return api
end
