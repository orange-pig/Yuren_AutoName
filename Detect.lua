-- Yuren_AutoName - Detection, crowd and FPS sampling
local addonName, ns = ...

local Detect = {}
ns.Detect = Detect

local function isSecretValue(value)
    local fn = rawget(_G, "issecretvalue")
    if type(fn) ~= "function" then fn = rawget(_G, "isSecret") end
    if type(fn) ~= "function" then return false end
    local ok, result = pcall(fn, value)
    return ok and result == true
end
Detect.IsSecret = isSecretValue

local function getCVarGetter()
    local cc = rawget(_G, "C_CVar")
    if cc ~= nil then
        local ok, fn = pcall(function() return cc.GetCVar end)
        if ok and type(fn) == "function" then return fn end
    end
    local fn = rawget(_G, "GetCVar")
    if type(fn) == "function" then return fn end
    return nil
end

local function getCVarSetter()
    local cc = rawget(_G, "C_CVar")
    if cc ~= nil then
        local ok, fn = pcall(function() return cc.SetCVar end)
        if ok and type(fn) == "function" then return fn end
    end
    local fn = rawget(_G, "SetCVar")
    if type(fn) == "function" then return fn end
    return nil
end

function Detect.GetCVar(name)
    if type(name) ~= "string" then return nil end
    local get = getCVarGetter()
    if not get then return nil end
    local ok, value = pcall(get, name)
    if not ok or value == nil or isSecretValue(value) then return nil end
    local valueType = type(value)
    if valueType == "string" then return value end
    if valueType == "boolean" then return value and "1" or "0" end
    if valueType == "number" then return tostring(value) end
    return nil
end

function Detect.SetCVar(name, value)
    if type(name) ~= "string" then return false end
    local set = getCVarSetter()
    if not set then return false end
    if value == nil then value = "" end
    if type(value) ~= "string" then value = tostring(value) end
    local ok = pcall(set, name, value)
    return ok and true or false
end

function Detect.Now()
    local fn = rawget(_G, "GetTime")
    if type(fn) ~= "function" then return 0 end
    local ok, value = pcall(fn)
    if not ok or isSecretValue(value) or type(value) ~= "number" then return 0 end
    return value
end

function Detect.IsInInstance()
    local fn = rawget(_G, "IsInInstance")
    if type(fn) ~= "function" then return false end
    local ok, value = pcall(fn)
    if not ok or isSecretValue(value) then return false end
    return value == true or value == 1
end

function Detect.IsInCombat()
    local fn = rawget(_G, "InCombatLockdown")
    if type(fn) ~= "function" then return false end
    local ok, value = pcall(fn)
    if not ok or isSecretValue(value) then return false end
    return value == true
end

function Detect.IsInRaid()
    local fn = rawget(_G, "IsInRaid")
    if type(fn) ~= "function" then return false end
    local ok, value = pcall(fn)
    if not ok or isSecretValue(value) then return false end
    return value == true
end

function Detect.UnitExists(unit)
    local fn = rawget(_G, "UnitExists")
    if type(fn) ~= "function" then return false end
    local ok, value = pcall(fn, unit)
    if not ok or isSecretValue(value) then return false end
    return value == true
end

function Detect.IsUnitPlayer(unit)
    local fn = rawget(_G, "UnitIsUnit")
    if type(fn) ~= "function" then return false end
    local ok, value = pcall(fn, unit, "player")
    if not ok or isSecretValue(value) then return false end
    return value == true
end

local function trim(text)
    if type(text) ~= "string" then return "" end
    return string.match(text, "^%s*(.-)%s*$") or ""
end
Detect.Trim = trim

local cachedLocale = nil
function Detect.GetLocale()
    if cachedLocale then return cachedLocale end
    local fn = rawget(_G, "GetLocale")
    local result = "enUS"
    if type(fn) == "function" then
        local ok, value = pcall(fn)
        if ok and not isSecretValue(value) and type(value) == "string" and value ~= "" then
            result = value
        end
    end
    cachedLocale = result
    return result
end

local CITY_MAP_IDS = {
    [84] = true,   -- Stormwind City
    [85] = true,   -- Orgrimmar
    [86] = true,   -- Orgrimmar sub-map
    [87] = true,   -- Ironforge
    [88] = true,   -- Thunder Bluff
    [89] = true,   -- Darnassus
    [90] = true,   -- Undercity
    [103] = true,  -- The Exodar
    [110] = true,  -- Silvermoon City
    [111] = true,  -- Shattrath City
    [125] = true,  -- Dalaran (Northrend)
    [126] = true,  -- The Underbelly
    [501] = true,  -- Dalaran (Eastern Kingdoms)
    [502] = true,  -- Dalaran (Eastern Kingdoms)
}
Detect.CITY_MAP_IDS = CITY_MAP_IDS

local CITY_NAMES = {
    enUS = {
        ["stormwind city"] = true,
        ["orgrimmar"] = true,
        ["ironforge"] = true,
        ["thunder bluff"] = true,
        ["darnassus"] = true,
        ["undercity"] = true,
        ["the exodar"] = true,
        ["exodar"] = true,
        ["silvermoon city"] = true,
        ["silvermoon"] = true,
        ["shattrath city"] = true,
        ["shattrath"] = true,
        ["dalaran"] = true,
    },
    zhCN = {
        ["暴风城"] = true,
        ["奥格瑞玛"] = true,
        ["铁炉堡"] = true,
        ["雷霆崖"] = true,
        ["达纳苏斯"] = true,
        ["幽暗城"] = true,
        ["埃索达"] = true,
        ["银月城"] = true,
        ["沙塔斯城"] = true,
        ["沙塔斯"] = true,
        ["达拉然"] = true,
    },
    zhTW = {
        ["暴風城"] = true,
        ["奧格瑪"] = true,
        ["奧格瑞瑪"] = true,
        ["鐵爐堡"] = true,
        ["雷霆崖"] = true,
        ["達納蘇斯"] = true,
        ["幽暗城"] = true,
        ["艾克索達"] = true,
        ["銀月城"] = true,
        ["撒塔斯城"] = true,
        ["沙塔斯城"] = true,
        ["達拉然"] = true,
    },
}
Detect.CITY_NAMES = CITY_NAMES

local function zoneText(fnName)
    local fn = rawget(_G, fnName)
    if type(fn) ~= "function" then return nil end
    local ok, value = pcall(fn)
    if not ok or isSecretValue(value) or type(value) ~= "string" then return nil end
    return value
end

function Detect.GetZoneInfo()
    local realZone = zoneText("GetRealZoneText")
    local zone = zoneText("GetZoneText")
    local subZone = zoneText("GetSubZoneText")
    local pvpType = nil
    local cPvP = rawget(_G, "C_PvP")
    if cPvP ~= nil then
        local okFn, fn = pcall(function() return cPvP.GetZonePVPInfo end)
        if okFn and type(fn) == "function" then
            local ok, info = pcall(fn)
            if ok and not isSecretValue(info) then
                if type(info) == "string" then
                    pvpType = info
                elseif type(info) == "table" then
                    local okType, value = pcall(function() return info.type end)
                    if okType and not isSecretValue(value) and type(value) == "string" then
                        pvpType = value
                    end
                end
            end
        end
    end
    return {
        realZone = realZone,
        zone = zone,
        subZone = subZone,
        pvpType = pvpType,
    }
end

function Detect.GetMapChain()
    local chain = {}
    local bestMapID = nil
    local cMap = rawget(_G, "C_Map")
    if cMap == nil then return chain, bestMapID end
    local okBest, getBest = pcall(function() return cMap.GetBestMapForUnit end)
    local okInfo, getInfo = pcall(function() return cMap.GetMapInfo end)
    if not okBest or type(getBest) ~= "function" or not okInfo or type(getInfo) ~= "function" then
        return chain, bestMapID
    end
    local ok, id = pcall(getBest, "player")
    if not ok or isSecretValue(id) or type(id) ~= "number" or id <= 0 then
        return chain, nil
    end
    bestMapID = id
    local current = id
    local seen = {}
    for _ = 1, 8 do
        if seen[current] then break end
        seen[current] = true
        local okMap, info = pcall(getInfo, current)
        if not okMap or isSecretValue(info) or type(info) ~= "table" then break end
        local name = info.name
        if isSecretValue(name) or type(name) ~= "string" or name == "" then name = nil end
        local mapType = info.mapType
        if isSecretValue(mapType) or type(mapType) ~= "number" then mapType = nil end
        local parent = info.parentMapID
        if isSecretValue(parent) or type(parent) ~= "number" or parent <= 0 then parent = nil end
        chain[#chain + 1] = {
            id = current,
            name = name,
            mapType = mapType,
            parentMapID = parent,
        }
        if not parent then break end
        current = parent
    end
    return chain, bestMapID
end

local function findExtraLabelForMap(extraCityMaps, mapID)
    if type(extraCityMaps) ~= "table" then return nil end
    for i = 1, #extraCityMaps do
        local entry = extraCityMaps[i]
        if type(entry) == "table" and entry.mapID == mapID
            and type(entry.label) == "string" and entry.label ~= "" then
            return entry.label
        end
    end
    return nil
end

function Detect.DetectLocation(extraCityMaps)
    local chain, bestMapID = Detect.GetMapChain()
    local realZone = zoneText("GetRealZoneText")
    local zone = zoneText("GetZoneText")
    local subZone = zoneText("GetSubZoneText")
    local realTrim = realZone and trim(realZone) or nil
    if realTrim == "" then realTrim = nil end
    local zoneTrim = zone and trim(zone) or nil
    if zoneTrim == "" then zoneTrim = nil end
    local realLower = realTrim and string.lower(realTrim) or nil
    local zoneLower = zoneTrim and string.lower(zoneTrim) or nil

    local result = {
        inCity = false,
        cityKey = nil,
        cityName = nil,
        source = nil,
        bestMapID = bestMapID,
        mapChain = chain,
        realZone = realZone,
        zone = zone,
        subZone = subZone,
    }

    local function chainLayerName(id)
        for i = 1, #chain do
            if chain[i].id == id and chain[i].name and chain[i].name ~= "" then
                return chain[i].name
            end
        end
        return nil
    end

    -- Primary: built-in city map IDs on any layer of the parent chain.
    -- Walk from the highest ancestor down so sub-maps (e.g. Orgrimmar's Cleft of
    -- Shadow) resolve to the capital city map rather than the sub-map.
    for i = #chain, 1, -1 do
        local layer = chain[i]
        if CITY_MAP_IDS[layer.id] then
            result.inCity = true
            result.cityKey = "map:" .. tostring(layer.id)
            result.source = "map"
            result.cityName = (layer.name and layer.name ~= "" and layer.name)
                or findExtraLabelForMap(extraCityMaps, layer.id)
                or realTrim
                or zoneTrim
            return result
        end
    end

    -- Best map ID fallback when GetMapInfo was unavailable but the ID is known.
    if bestMapID and CITY_MAP_IDS[bestMapID] then
        result.inCity = true
        result.cityKey = "map:" .. tostring(bestMapID)
        result.source = "map"
        result.cityName = findExtraLabelForMap(extraCityMaps, bestMapID) or realTrim or zoneTrim
        return result
    end

    -- User-defined extra city maps (map ID key or zone name key).
    if type(extraCityMaps) == "table" then
        for i = 1, #extraCityMaps do
            local entry = extraCityMaps[i]
            if type(entry) == "table" then
                local matchedMap = nil
                if type(entry.mapID) == "number" then
                    if bestMapID == entry.mapID then
                        matchedMap = entry.mapID
                    else
                        for j = 1, #chain do
                            if chain[j].id == entry.mapID then
                                matchedMap = entry.mapID
                                break
                            end
                        end
                    end
                end
                local matchedZone = false
                if not matchedMap and type(entry.zone) == "string" and entry.zone ~= "" then
                    local entryZone = string.lower(entry.zone)
                    if (realLower and realLower == entryZone) or (zoneLower and zoneLower == entryZone) then
                        matchedZone = true
                    end
                end
                if matchedMap then
                    result.inCity = true
                    result.cityKey = "map:" .. tostring(matchedMap)
                    result.source = "extraMap"
                    result.cityName = chainLayerName(matchedMap)
                        or (type(entry.label) == "string" and entry.label ~= "" and entry.label)
                        or realTrim
                        or zoneTrim
                    return result
                elseif matchedZone then
                    result.inCity = true
                    result.cityKey = "zone:" .. string.lower(entry.zone)
                    result.source = "extraZone"
                    result.cityName = (type(entry.label) == "string" and entry.label ~= "" and entry.label)
                        or realTrim
                        or zoneTrim
                    return result
                end
            end
        end
    end

    -- Fallback: localized zone name table (no English-only reliance).
    local locale = Detect.GetLocale()
    local localNames = CITY_NAMES[locale]
    local enNames = CITY_NAMES.enUS
    local function matchesCityName(lower)
        if not lower then return false end
        if localNames and localNames[lower] then return true end
        if enNames and enNames[lower] then return true end
        return false
    end
    if matchesCityName(realLower) or matchesCityName(zoneLower) then
        result.inCity = true
        result.cityKey = "zone:" .. tostring(realLower or zoneLower)
        result.source = "zoneName"
        result.cityName = realTrim or zoneTrim
        return result
    end

    return result
end

function Detect.CountNameplatePlayers()
    local fn = rawget(_G, "UnitGUID")
    if type(fn) ~= "function" then return 0 end
    local count = 0
    for i = 1, 40 do
        local ok, guid = pcall(fn, "nameplate" .. i)
        if ok and not isSecretValue(guid) and type(guid) == "string"
            and string.sub(guid, 1, 7) == "Player-" then
            count = count + 1
        end
    end
    if count > 40 then count = 40 end
    return count
end

-- Crowd rule state -------------------------------------------------------

local crowdState = {
    suppressed = false,
    count = 0,
    enterStreak = 0,
    exitStreak = 0,
    enteredAt = 0,
    lastSampleAt = nil,
}

function Detect.CrowdReset()
    local previous = crowdState.suppressed
    crowdState.suppressed = false
    crowdState.count = 0
    crowdState.enterStreak = 0
    crowdState.exitStreak = 0
    crowdState.enteredAt = 0
    crowdState.lastSampleAt = nil
    return previous ~= false
end

function Detect.CrowdSample(now, cfg, inInstance)
    local previous = crowdState.suppressed
    if inInstance then
        Detect.CrowdReset()
        return previous ~= false
    end
    now = tonumber(now) or Detect.Now()
    local sampleInterval = tonumber(cfg and cfg.sampleInterval) or 2
    if sampleInterval < 0.1 then sampleInterval = 0.1 end
    if crowdState.lastSampleAt ~= nil and (now - crowdState.lastSampleAt) < sampleInterval then
        return false
    end
    crowdState.lastSampleAt = now

    local count = Detect.CountNameplatePlayers()
    crowdState.count = count

    local enterThreshold = tonumber(cfg and cfg.enter) or 10
    local exitThreshold = tonumber(cfg and cfg.exit) or 5
    local confirmSamples = tonumber(cfg and cfg.confirmSamples) or 2
    local exitConfirmSamples = tonumber(cfg and cfg.exitConfirmSamples) or 3
    local minHold = tonumber(cfg and cfg.minHoldSeconds) or 5
    if confirmSamples < 1 then confirmSamples = 1 end
    if exitConfirmSamples < 1 then exitConfirmSamples = 1 end
    if minHold < 0 then minHold = 0 end

    if not crowdState.suppressed then
        crowdState.exitStreak = 0
        if count >= enterThreshold then
            crowdState.enterStreak = crowdState.enterStreak + 1
        else
            crowdState.enterStreak = 0
        end
        if crowdState.enterStreak >= confirmSamples then
            crowdState.suppressed = true
            crowdState.enteredAt = now
            crowdState.enterStreak = 0
            crowdState.exitStreak = 0
        end
    else
        crowdState.enterStreak = 0
        if count <= exitThreshold then
            crowdState.exitStreak = crowdState.exitStreak + 1
        else
            crowdState.exitStreak = 0
        end
        if (now - crowdState.enteredAt) >= minHold and crowdState.exitStreak >= exitConfirmSamples then
            crowdState.suppressed = false
            crowdState.exitStreak = 0
        end
    end

    return previous ~= crowdState.suppressed
end

function Detect.IsCrowdSuppressed()
    return crowdState.suppressed == true
end

function Detect.GetCrowdState()
    return crowdState.count, crowdState.suppressed == true
end

-- FPS rule state ---------------------------------------------------------

local fpsState = {
    ewma = nil,
    baseline = nil,
    suppressed = false,
    lowSince = nil,
    highSince = nil,
    enteredAt = nil,
    lastExitAt = nil,
    currentHold = nil,
    warmupStart = nil,
    lastSampleAt = nil,
    lastSample = nil,
}

function Detect.FPSReset(now)
    local previous = fpsState.suppressed
    fpsState.ewma = nil
    fpsState.baseline = nil
    fpsState.suppressed = false
    fpsState.lowSince = nil
    fpsState.highSince = nil
    fpsState.enteredAt = nil
    fpsState.lastExitAt = nil
    fpsState.currentHold = nil
    fpsState.warmupStart = tonumber(now) or Detect.Now()
    fpsState.lastSampleAt = nil
    fpsState.lastSample = nil
    return previous ~= false
end

function Detect.FPSSample(now, cfg, inInstance)
    local previous = fpsState.suppressed
    if inInstance then
        Detect.FPSReset(now)
        return previous ~= false
    end
    now = tonumber(now) or Detect.Now()
    if fpsState.warmupStart == nil then
        fpsState.warmupStart = now
    end

    -- Minimum spacing between samples is 0.5s; tolerate timer jitter.
    if fpsState.lastSampleAt ~= nil and (now - fpsState.lastSampleAt) < 0.4 then
        return false
    end

    -- Gap guard: a large jump means the timer/frames were paused or throttled
    -- (e.g. minimized window), so discard this sample and restart warmup.
    if fpsState.lastSampleAt ~= nil then
        local gap = now - fpsState.lastSampleAt
        if gap > 1.25 then
            fpsState.lowSince = nil
            fpsState.highSince = nil
            fpsState.warmupStart = now
            fpsState.lastSampleAt = now
            return false
        end
    end

    local getFPS = rawget(_G, "GetFramerate")
    if type(getFPS) ~= "function" then return false end
    local ok, value = pcall(getFPS)
    if not ok or isSecretValue(value) or type(value) ~= "number" or value <= 0 then
        return false
    end

    -- Background FPS cap guard: if the game caps framerate while in background
    -- and the raw sample sits near that cap, skip the sample and restart warmup.
    local useBkRaw = Detect.GetCVar("useMaxFPSBk")
    local useBk = false
    if useBkRaw ~= nil then
        local lowered = string.lower(useBkRaw)
        if lowered == "1" or lowered == "true" then
            useBk = true
        else
            local numeric = tonumber(useBkRaw)
            if numeric ~= nil and numeric ~= 0 then useBk = true end
        end
    end
    if useBk then
        local cap = tonumber(Detect.GetCVar("maxFPSBk"))
        if cap == nil or cap <= 0 then cap = 30 end
        if math.abs(value - cap) <= 3 then
            fpsState.lowSince = nil
            fpsState.highSince = nil
            fpsState.warmupStart = now
            fpsState.lastSampleAt = now
            fpsState.lastSample = value
            return false
        end
    end

    fpsState.lastSampleAt = now
    fpsState.lastSample = value

    local alpha = tonumber(cfg and cfg.alpha) or 0.2
    if alpha <= 0 or alpha > 1 then alpha = 0.2 end
    if fpsState.ewma == nil then
        fpsState.ewma = value
    else
        fpsState.ewma = fpsState.ewma + alpha * (value - fpsState.ewma)
    end

    local warmupSeconds = tonumber(cfg and cfg.warmupSeconds) or 8
    if (now - fpsState.warmupStart) < warmupSeconds then
        return false
    end

    if fpsState.baseline == nil then
        fpsState.baseline = fpsState.ewma
        if fpsState.baseline <= 0 then fpsState.baseline = 1 end
        return false
    end

    local ruleEnabled = not (cfg and cfg.enabled == false)
    if not ruleEnabled then
        fpsState.lowSince = nil
        fpsState.highSince = nil
        if fpsState.suppressed then
            fpsState.suppressed = false
            return true
        end
        return false
    end

    local baselineAlpha = tonumber(cfg and cfg.baselineAlpha) or 0.05
    if baselineAlpha < 0 then baselineAlpha = 0 end
    if baselineAlpha > 1 then baselineAlpha = 1 end
    local dropRatio = tonumber(cfg and cfg.dropRatio) or 0.55
    local recoverRatio = tonumber(cfg and cfg.recoverRatio) or 0.9
    local triggerSeconds = tonumber(cfg and cfg.triggerSeconds) or 5
    local minHold = tonumber(cfg and cfg.minHoldSeconds) or 30
    local maxHold = tonumber(cfg and cfg.maxHoldSeconds) or 300
    local recoverSeconds = tonumber(cfg and cfg.recoverSeconds) or 10
    local backoffWindow = tonumber(cfg and cfg.backoffWindowSeconds) or 60
    local minFps = tonumber(cfg and cfg.minFps) or 75
    if maxHold < minHold then maxHold = minHold end
    if triggerSeconds < 0 then triggerSeconds = 0 end
    if recoverSeconds < 0 then recoverSeconds = 0 end

    -- Stable healthy baseline maintenance (only while not suppressed).
    if not fpsState.suppressed and fpsState.baseline > 0
        and fpsState.ewma >= fpsState.baseline * 0.9 then
        fpsState.baseline = fpsState.baseline + baselineAlpha * (fpsState.ewma - fpsState.baseline)
    end

    if not fpsState.suppressed then
        fpsState.highSince = nil
        local threshold = fpsState.baseline * dropRatio
        if fpsState.ewma > minFps then
            -- Smooth FPS above the absolute floor: treat as fluid, do not trigger.
            fpsState.lowSince = nil
        elseif fpsState.ewma < threshold then
            if fpsState.lowSince == nil then fpsState.lowSince = now end
            if (now - fpsState.lowSince) >= triggerSeconds then
                fpsState.suppressed = true
                fpsState.enteredAt = now
                fpsState.lowSince = nil
                fpsState.highSince = nil
                if fpsState.lastExitAt ~= nil and (now - fpsState.lastExitAt) <= backoffWindow then
                    local previousHold = fpsState.currentHold or minHold
                    fpsState.currentHold = math.min(previousHold * 2, maxHold)
                else
                    fpsState.currentHold = minHold
                end
                if fpsState.currentHold > maxHold then fpsState.currentHold = maxHold end
                if fpsState.currentHold < minHold then fpsState.currentHold = minHold end
            end
        else
            fpsState.lowSince = nil
        end
    else
        fpsState.lowSince = nil
        local hold = fpsState.currentHold or minHold
        if fpsState.enteredAt ~= nil and (now - fpsState.enteredAt) >= hold then
            local recoverThreshold = fpsState.baseline * recoverRatio
            if fpsState.ewma >= recoverThreshold then
                if fpsState.highSince == nil then fpsState.highSince = now end
                if (now - fpsState.highSince) >= recoverSeconds then
                    fpsState.suppressed = false
                    fpsState.lastExitAt = now
                    fpsState.highSince = nil
                end
            else
                fpsState.highSince = nil
            end
        else
            fpsState.highSince = nil
        end
    end

    return previous ~= fpsState.suppressed
end

function Detect.IsFPSSuppressed()
    return fpsState.suppressed == true
end

function Detect.GetFPSState()
    return fpsState.ewma, fpsState.baseline, fpsState.suppressed == true
end
