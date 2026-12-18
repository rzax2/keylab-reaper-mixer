-- Use REAPER's normal send category (0) throughout. Hardware outputs and
-- receives do not count as slots, even if they appear first in the mixer.
return function(selected)
    local r = reaper
    local pages = {}
    local api = {}
    local function bank()
        local track = selected()
        if not track then return nil,0,0,0 end
        local id = r.GetTrackGUID(track)
        local count = r.GetTrackNumSends(track,0)
        local last = math.max(0,(count-1)//8)
        local page = math.min(pages[id] or 0,last)
        pages[id] = page
        return track, count, page, last
    end
    function api.canBank(direction)
        local _,_,page,last = bank()
        return page+direction >= 0 and page+direction <= last
    end
    function api.change(direction)
        local track,_,page,last = bank()
        if track then pages[r.GetTrackGUID(track)] = math.min(last,math.max(0,page+direction)) end
    end
    function api.display()
        local _,count,page = bank()
        if count == 0 then return "No sends" end
        if count == page*8+1 then return ("Send %d of %d"):format(count,count) end
        return ("Sends %d-%d of %d"):format(page*8+1,math.min(page*8+8,count),count)
    end
    function api.strip(strip,knob,value)
        local track,count,page = bank()
        local index = page*8 + strip-1
        if index >= count then return "Send " .. (index+1),"No send",0 end
        local function get(field) return r.GetTrackSendInfo_Value(track,0,index,field) end
        local dest = get("P_DESTTRACK")
        local label = dest and select(2,r.GetTrackName(dest,"")) or ("Send " .. (index+1))
        local field = knob and "D_PAN" or "D_VOL"
        if value then
            local newValue
            if knob then
                newValue = math.max(-1, math.min(1, get(field)+(value-64)/100))
            else
                newValue = value == 0 and 0 or 10^(r.SLIDER2DB(value*1000/127)/20)
            end
            if not r.SetTrackSendInfo_Value(track,0,index,field,newValue) then
                return label,"Read only",0
            end
        end
        local current = get(field)
        if knob then
            local percent = math.floor(math.abs(current)*100+0.5)
            local balance = percent == 0 and "C" or (current<0 and "L" or "R") .. percent
            return label, "Pan " .. balance, (current+1)*63.5
        end
        if current <= 0 then return label,"-inf dB",0 end
        local db = 20*math.log(current,10)
        return label, ("%+.1f dB"):format(db), r.DB2SLIDER(db)*127/1000
    end
    return api
end
