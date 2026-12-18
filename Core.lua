-- Yuren_AutoName - Core logic
local addonName, ns = ...

local L = ns.L
local Detect = ns.Detect

local MANAGED_CVARS = {
    "UnitNameFriendlyPlayerName",
    "UnitNameEnemyPlayerName",
    "UnitNameFriendlyPetName",
    "UnitNameEnemyPetName",
    "UnitNameFriendlyGuardianName",
    "UnitNameEnemyGuardianName",
    "UnitNameFriendlyTotemName",
    "UnitNameEnemyTotemName",
    "UnitNameFriendlyMinionName",
    "UnitNameEnemyMinionName",
}
local HIDDEN_VALUE = "0"

local managedLookup = {}
for i = 1, #MANAGED_CVARS do
    managedLookup[string.lower(MANAGED_CVARS[i])] = MANAGED_CVARS[i]
end

local DB = nil
local eventFrame = nil

local selfWriting = false
local forcedHidden = false
local lastAppliedSuppress = false
local pendingHide = false
local pendingRestore = false
local lastPendingRetryAt = -1000

local cityState = {
    inCity = false,
    cityKey = nil,
    cityName = nil,
    source = nil,
    bestMapID = nil,
    mapChain = {},
    realZone = nil,
    zone = nil,
    subZone = nil,
}
local cityInitialized = false
local lastInCity = false
local lastCityKey = nil
local lastCityName = nil
local lastCityCheckAt = 0
local lastInstanceState = nil

local loadGen = 0
local zoneGen = 0
local tickerStarted = false
local fallbackAcc = 0
local fallbackTimers = {}

local expActive = false
local expRefreshGen = 0
local lastExpReviewAt = -1000
local touchedList = {}
local touchedSet = {}
local expUpdateNameGuard = false
local expHooked = false

-- Shared init callback registry (UI registers its minimap button builder here).
ns.initCallbacks = ns.initCallbacks or {}
function ns.RegisterInit(fn)
    if type(fn) == "function" then
        ns.initCallbacks[#ns.initCallbacks + 1] = fn
    end
end

local PREFIX = "|cff33ff99" .. L("TIP_TITLE") .. "|r: "

function ns.Notify(message)
    if message == nil then return end
    local text = PREFIX .. tostring(message)
    local chatFrame = rawget(_G, "DEFAULT_CHAT_FRAME")
    if chatFrame ~= nil then
        local ok = pcall(function()
            if chatFrame.AddMessage then
                chatFrame:AddMessage(text)
            else
                error("no AddMessage")
            end
        end)
        if ok then return end
    end
    local printFn = rawget(_G, "print")
    if type(printFn) == "function" then
        pcall(printFn, text)
    end
end

local function NotifyUI()
    if ns.UI and type(ns.UI.Refresh) == "function" then
        pcall(ns.UI.Refresh)
    end
end

-- Screen notice -----------------------------------------------------------

local SCREEN_NOTICE_DURATION = 3.2
local screenNoticeFrame = nil
local screenNoticeText = nil
local screenNoticeHideAt = nil

local function UpdateScreenNotice()
    if screenNoticeFrame == nil or screenNoticeHideAt == nil then return end
    local remain = screenNoticeHideAt - Detect.Now()
    if remain <= 0 then
        screenNoticeHideAt = nil
        pcall(function()
            screenNoticeFrame:Hide()
            screenNoticeFrame:SetScript("OnUpdate", nil)
        end)
        return
    end
    local alpha = 1
    if remain < 1 then alpha = remain end
    pcall(function()
        screenNoticeFrame:SetAlpha(alpha)
    end)
end

local function EnsureScreenNoticeFrame()
    if screenNoticeFrame ~= nil then return screenNoticeFrame end
    local createFrameFn = rawget(_G, "CreateFrame")
    if type(createFrameFn) ~= "function" then return nil end
    local parent = rawget(_G, "UIParent")
    if parent == nil then return nil end
    local ok, frame = pcall(createFrameFn, "Frame", nil, parent)
    if not ok or frame == nil then return nil end
    screenNoticeFrame = frame
    pcall(function()
        frame:SetSize(900, 44)
        frame:SetPoint("TOP", parent, "TOP", 0, -120)
        frame:SetFrameStrata("HIGH")
        frame:EnableMouse(false)
        frame:Hide()
    end)
    local okText, text = pcall(function()
        return frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    end)
    if not okText or text == nil then return frame end
    screenNoticeText = text
    pcall(function()
        text:SetPoint("CENTER")
        text:SetJustifyH("CENTER")
        if type(text.GetFont) == "function" then
            local font = text:GetFont()
            if font ~= nil then
                text:SetFont(font, 22, "OUTLINE")
            end
        end
        text:SetShadowColor(0, 0, 0, 1)
        text:SetShadowOffset(1, -1)
    end)
    return frame
end

local function ShowScreenNotice(text, r, g, b)
    if text == nil then return end
    local frame = EnsureScreenNoticeFrame()
    if frame == nil or screenNoticeText == nil then return end
    pcall(function()
        screenNoticeText:SetText(tostring(text))
        screenNoticeText:SetTextColor(r or 1, g or 1, b or 1)
    end)
    pcall(function()
        frame:SetAlpha(1)
        frame:Show()
    end)
    screenNoticeHideAt = Detect.Now() + SCREEN_NOTICE_DURATION
    pcall(function()
        frame:SetScript("OnUpdate", UpdateScreenNotice)
    end)
end

ns.ShowScreenNotice = ShowScreenNotice

local function ScheduleAfter(delay, fn)
    if type(fn) ~= "function" then return end
    local wrapped = function()
        pcall(fn)
    end
    local cTimer = rawget(_G, "C_Timer")
    if cTimer ~= nil then
        local okGet, after = pcall(function() return cTimer.After end)
        if okGet and type(after) == "function" then
            if pcall(after, tonumber(delay) or 0, wrapped) then
                return
            end
        end
    end
    fallbackTimers[#fallbackTimers + 1] = {
        at = Detect.Now() + (tonumber(delay) or 0),
        fn = wrapped,
    }
end

local function ProcessFallbackTimers(now)
    if #fallbackTimers == 0 then return end
    local due = {}
    local keep = {}
    for i = 1, #fallbackTimers do
        local item = fallbackTimers[i]
        if item.at <= now then
            due[#due + 1] = item.fn
        else
            keep[#keep + 1] = item
        end
    end
    fallbackTimers = keep
    for i = 1, #due do
        pcall(due[i])
    end
end

-- Database and baseline management --------------------------------------

local function InitializeDB()
    if type(YurenAutoNameDB) ~= "table" then
        YurenAutoNameDB = {}
    end
    DB = YurenAutoNameDB
    ns.DB = DB

    if type(DB.baseline) ~= "table" then DB.baseline = {} end
    if type(DB.extraCityMaps) ~= "table" then DB.extraCityMaps = {} end
    if type(DB.crowd) ~= "table" then DB.crowd = {} end
    if type(DB.fps) ~= "table" then DB.fps = {} end
    if type(DB.minimap) ~= "table" then DB.minimap = {} end

    if DB.enabled == nil then DB.enabled = true end
    if DB.notifyCity == nil then DB.notifyCity = true end
    if DB.experimentalKeepGroupNames == nil then DB.experimentalKeepGroupNames = false end
    if DB.applied == nil then DB.applied = false end

    local crowd = DB.crowd
    if crowd.enter == nil then crowd.enter = 10 end
    if crowd.exit == nil then crowd.exit = 5 end
    if crowd.confirmSamples == nil then crowd.confirmSamples = 2 end
    if crowd.exitConfirmSamples == nil then crowd.exitConfirmSamples = 3 end
    if crowd.sampleInterval == nil then crowd.sampleInterval = 2 end
    if crowd.minHoldSeconds == nil then crowd.minHoldSeconds = 5 end

    local fps = DB.fps
    if fps.enabled == nil then fps.enabled = true end
    if fps.triggerSeconds == nil then fps.triggerSeconds = 5 end
    if fps.dropRatio == nil then fps.dropRatio = 0.65 end
    if fps.recoverRatio == nil then fps.recoverRatio = 0.9 end
    if fps.minHoldSeconds == nil then fps.minHoldSeconds = 30 end
    if fps.maxHoldSeconds == nil then fps.maxHoldSeconds = 300 end
    if fps.recoverSeconds == nil then fps.recoverSeconds = 10 end
    if fps.backoffWindowSeconds == nil then fps.backoffWindowSeconds = 60 end
    if fps.warmupSeconds == nil then fps.warmupSeconds = 5 end
    if fps.alpha == nil then fps.alpha = 0.2 end
    if fps.baselineAlpha == nil then fps.baselineAlpha = 0.05 end

    if DB.minimap.angle == nil then DB.minimap.angle = 225 end

    for i = 1, #MANAGED_CVARS do
        local cvar = MANAGED_CVARS[i]
        local value = DB.baseline[cvar]
        if value ~= nil then
            local valueType = type(value)
            if valueType == "number" or valueType == "boolean" then
                DB.baseline[cvar] = tostring(value)
            elseif valueType ~= "string" then
                DB.baseline[cvar] = nil
            end
        end
    end

    local cleaned = {}
    for i = 1, #DB.extraCityMaps do
        local entry = DB.extraCityMaps[i]
        if type(entry) == "table"
            and (type(entry.mapID) == "number" or type(entry.zone) == "string") then
            cleaned[#cleaned + 1] = entry
        end
    end
    DB.extraCityMaps = cleaned
end

local function CaptureMissingBaseline()
    if not DB then return end
    for i = 1, #MANAGED_CVARS do
        local cvar = MANAGED_CVARS[i]
        if DB.baseline[cvar] == nil then
            local value = Detect.GetCVar(cvar)
            if value ~= nil then
                DB.baseline[cvar] = value
            end
        end
    end
end

local function VerifyAllHidden()
    for i = 1, #MANAGED_CVARS do
        if Detect.GetCVar(MANAGED_CVARS[i]) ~= HIDDEN_VALUE then
            return false
        end
    end
    return true
end

local function HideAll()
    if not DB then return false end
    CaptureMissingBaseline()
    selfWriting = true
    for i = 1, #MANAGED_CVARS do
        local cvar = MANAGED_CVARS[i]
        if Detect.GetCVar(cvar) ~= HIDDEN_VALUE then
            Detect.SetCVar(cvar, HIDDEN_VALUE)
        end
    end
    selfWriting = false

    local allOk = VerifyAllHidden()
    if allOk then
        pendingHide = false
        DB.applied = true
    else
        pendingHide = true
        if not DB.applied then
            -- Keep applied set if any managed CVar already carries the forced value,
            -- so logout/load recovery still restores it.
            for i = 1, #MANAGED_CVARS do
                if Detect.GetCVar(MANAGED_CVARS[i]) == HIDDEN_VALUE then
                    DB.applied = true
                    break
                end
            end
        end
    end
    return allOk
end

local function RestoreAll()
    if not DB then return false end
    selfWriting = true
    for i = 1, #MANAGED_CVARS do
        local cvar = MANAGED_CVARS[i]
        local base = DB.baseline[cvar]
        if type(base) == "string" then
            local current = Detect.GetCVar(cvar)
            if current ~= base then
                Detect.SetCVar(cvar, base)
            end
        end
    end
    selfWriting = false

    local allOk = true
    for i = 1, #MANAGED_CVARS do
        local cvar = MANAGED_CVARS[i]
        local base = DB.baseline[cvar]
        if type(base) == "string" then
            if Detect.GetCVar(cvar) ~= base then
                allOk = false
                break
            end
        end
    end
    if allOk then
        pendingRestore = false
        DB.applied = false
    else
        pendingRestore = true
        DB.applied = true
    end
    return allOk
end

local function CheckPollutionWarning()
    if not DB or DB.pollutionWarned then return end
    local allZero = true
    for i = 1, #MANAGED_CVARS do
        if Detect.GetCVar(MANAGED_CVARS[i]) ~= HIDDEN_VALUE then
            allZero = false
            break
        end
    end
    if allZero then
        DB.pollutionWarned = true
        ns.Notify(L("BASELINE_WARNING"))
    end
end

local function InitializeOnLoad()
    InitializeDB()
    if DB.applied == true then
        forcedHidden = false
        lastAppliedSuppress = false
        RestoreAll()
    end
    CaptureMissingBaseline()
    CheckPollutionWarning()
end

local function ComputeSuppress()
    if not DB then return false, false, false, false, false end
    local inInstance = Detect.IsInInstance()
    local inCity = cityState ~= nil and cityState.inCity == true
    local crowd = (not inInstance) and Detect.IsCrowdSuppressed() or false
    local fps = (not inInstance) and Detect.IsFPSSuppressed() or false
    local suppress = DB.enabled == true and (inCity or crowd or fps)
    return suppress, inCity, crowd, fps, inInstance
end

local function UpdateState(now, suppress)
    if not DB then return end
    if suppress == nil then
        suppress = ComputeSuppress()
    end
    if suppress == lastAppliedSuppress then return end
    lastAppliedSuppress = suppress
    if suppress then
        forcedHidden = true
        pendingRestore = false
        HideAll()
    else
        forcedHidden = false
        pendingHide = false
        RestoreAll()
    end
    NotifyUI()
end

local function RetryPending(now)
    if not DB then return end
    if pendingHide and lastAppliedSuppress then
        HideAll()
    end
    if pendingRestore and not lastAppliedSuppress then
        RestoreAll()
    end
end

local function ReassertCVars()
    if not DB then return end
    CaptureMissingBaseline()
    local now = Detect.Now()
    local suppress = ComputeSuppress()
    if suppress ~= lastAppliedSuppress then
        UpdateState(now, suppress)
    elseif suppress then
        HideAll()
    elseif DB.applied or pendingRestore then
        RestoreAll()
    end
end

-- City detection state and notifications ---------------------------------

local function NormalizeZoneName(text)
    if type(text) ~= "string" then return nil end
    local trimmed = Detect.Trim(text)
    if trimmed == "" then return nil end
    return string.lower(trimmed)
end

local function CurrentZoneKeys()
    local info = Detect.GetZoneInfo()
    local realLower = NormalizeZoneName(info.realZone)
    local zoneLower = NormalizeZoneName(info.zone)
    return realLower, zoneLower, info
end

local function UpdateLocation(now)
    if not DB then return nil end
    local result = Detect.DetectLocation(DB.extraCityMaps)
    cityState = result
    local trans = nil
    if not cityInitialized then
        cityInitialized = true
        lastInCity = result.inCity == true
        lastCityKey = result.cityKey
        lastCityName = result.cityName
        if lastInCity then
            trans = { kind = "initial", cityName = result.cityName or result.cityKey or "" }
        end
    elseif (result.inCity == true) ~= lastInCity then
        if result.inCity then
            lastInCity = true
            lastCityKey = result.cityKey
            lastCityName = result.cityName
            trans = { kind = "enter", cityName = result.cityName or result.cityKey or "" }
        else
            local leftName = lastCityName or lastCityKey or ""
            lastInCity = false
            lastCityKey = nil
            lastCityName = nil
            trans = { kind = "leave", cityName = leftName }
        end
    else
        if result.inCity then
            lastCityKey = result.cityKey
            lastCityName = result.cityName
        end
    end
    return trans
end

local function EmitCityTransition(trans, suppress)
    if not trans or not DB then return end
    if not (DB.enabled == true and DB.notifyCity == true) then return end
    if trans.kind == "initial" then
        local msg = L("LOGIN_IN_CITY", trans.cityName)
        ns.Notify(msg)
        ns.ShowScreenNotice(msg, 0.55, 1, 0.65)
    elseif trans.kind == "enter" then
        local msg = L("CITY_ENTER", trans.cityName)
        ns.Notify(msg)
        ns.ShowScreenNotice(msg, 0.55, 1, 0.65)
    elseif trans.kind == "leave" then
        local inInstance = Detect.IsInInstance()
        local crowd = (not inInstance) and Detect.IsCrowdSuppressed() or false
        local fps = (not inInstance) and Detect.IsFPSSuppressed() or false
        if DB.enabled == true and (crowd or fps) then
            local msg = L("CITY_LEAVE_STILL_HIDDEN", trans.cityName)
            ns.Notify(msg)
            ns.ShowScreenNotice(msg, 1, 0.72, 0.4)
        else
            local msg = L("CITY_LEAVE_RESTORED", trans.cityName)
            ns.Notify(msg)
            ns.ShowScreenNotice(msg, 1, 0.85, 0.4)
        end
    end
end

-- Experimental group name keep -------------------------------------------

local function SafeIndex(obj, key)
    if obj == nil then return nil end
    local ok, value = pcall(function() return obj[key] end)
    if not ok or Detect.IsSecret(value) then return nil end
    return value
end

local function SafeSet(obj, key, value)
    if obj == nil then return false end
    local ok = pcall(function() obj[key] = value end)
    return ok and true or false
end

local function IsGroupUnit(unit)
    if type(unit) ~= "string" then return false end
    if not (string.match(unit, "^raid%d+$") or string.match(unit, "^party%d+$")) then
        return false
    end
    if not Detect.UnitExists(unit) then return false end
    if Detect.IsUnitPlayer(unit) then return false end
    return true
end

local function CallUpdateName(unitFrame)
    local fn = rawget(_G, "CompactUnitFrame_UpdateName")
    if type(fn) ~= "function" or unitFrame == nil then return end
    expUpdateNameGuard = true
    pcall(fn, unitFrame)
    expUpdateNameGuard = false
end

local function TouchFrame(unitFrame)
    if unitFrame == nil then return false end
    local name = SafeIndex(unitFrame, "name")
    if name == nil or Detect.IsSecret(name) then return false end
    local okType, objType = pcall(function()
        if name.GetObjectType then
            return name:GetObjectType()
        end
        return nil
    end)
    if okType and objType ~= nil and objType ~= "FontString" then
        return false
    end
    if not SafeSet(unitFrame, "forceShowUnitName", true) then
        return false
    end
    if not touchedSet[unitFrame] then
        touchedSet[unitFrame] = true
        touchedList[#touchedList + 1] = unitFrame
    end
    return true
end

local function ClearAllTouched()
    local list = touchedList
    touchedList = {}
    touchedSet = {}
    for i = 1, #list do
        local unitFrame = list[i]
        SafeSet(unitFrame, "forceShowUnitName", nil)
        CallUpdateName(unitFrame)
    end
end

local function GetPlateForUnit(unit)
    local namePlate = rawget(_G, "C_NamePlate")
    if namePlate == nil then return nil end
    local okGet, getPlate = pcall(function() return namePlate.GetNamePlateForUnit end)
    if not okGet or type(getPlate) ~= "function" then return nil end
    local ok, plate = pcall(getPlate, unit)
    if not ok or plate == nil or Detect.IsSecret(plate) then return nil end
    return plate
end

local function GetPlateUnitFrame(plate)
    if plate == nil then return nil end
    local unitFrame = SafeIndex(plate, "UnitFrame")
    if unitFrame == nil then
        unitFrame = SafeIndex(plate, "unitFrame")
    end
    if unitFrame == nil or Detect.IsSecret(unitFrame) then return nil end
    return unitFrame
end

local function GetGroupUnits()
    local units = {}
    local seen = {}
    local function add(unit)
        if seen[unit] then return end
        seen[unit] = true
        if Detect.UnitExists(unit) and not Detect.IsUnitPlayer(unit) then
            units[#units + 1] = unit
        end
    end
    if Detect.IsInRaid() then
        local count = 0
        local getNum = rawget(_G, "GetNumGroupMembers")
        if type(getNum) == "function" then
            local ok, value = pcall(getNum)
            if ok and not Detect.IsSecret(value) and type(value) == "number" then
                count = value
            end
        end
        if count <= 0 then count = 40 end
        if count > 40 then count = 40 end
        for i = 1, count do
            add("raid" .. i)
        end
    else
        for i = 1, 4 do
            add("party" .. i)
        end
    end
    return units
end

local function RefreshExperimental()
    if not expActive then return end
    if not DB or not DB.experimentalKeepGroupNames then return end
    if Detect.IsInInstance() or Detect.IsInCombat() then return end

    local units = GetGroupUnits()
    local current = {}
    local frames = {}
    for i = 1, #units do
        local plate = GetPlateForUnit(units[i])
        local unitFrame = GetPlateUnitFrame(plate)
        if unitFrame ~= nil and not current[unitFrame] then
            current[unitFrame] = true
            frames[#frames + 1] = unitFrame
        end
    end

    local oldList = touchedList
    local removeSet = {}
    local hasRemoval = false
    for i = 1, #oldList do
        local unitFrame = oldList[i]
        if not current[unitFrame] then
            removeSet[unitFrame] = true
            hasRemoval = true
        end
    end
    if hasRemoval then
        local newList = {}
        for i = 1, #oldList do
            local unitFrame = oldList[i]
            if removeSet[unitFrame] then
                touchedSet[unitFrame] = nil
                SafeSet(unitFrame, "forceShowUnitName", nil)
                CallUpdateName(unitFrame)
            else
                newList[#newList + 1] = unitFrame
            end
        end
        touchedList = newList
    end

    for i = 1, #frames do
        local unitFrame = frames[i]
        if TouchFrame(unitFrame) then
            CallUpdateName(unitFrame)
        end
    end
end

local function HookedUpdateName(unitFrame)
    if expUpdateNameGuard then return end
    if not expActive then return end
    if not DB or not DB.experimentalKeepGroupNames then return end
    if unitFrame == nil then return end
    if Detect.IsInInstance() or Detect.IsInCombat() then return end

    local touched = touchedSet[unitFrame] == true
    if not touched then
        local unit = SafeIndex(unitFrame, "unit")
        if IsGroupUnit(unit) then
            touched = TouchFrame(unitFrame)
        end
    end
    if touched then
        if SafeSet(unitFrame, "forceShowUnitName", true) then
            CallUpdateName(unitFrame)
        end
    end
end

local function EnsureExperimentalHook()
    if expHooked then return end
    local fn = rawget(_G, "CompactUnitFrame_UpdateName")
    local hookFn = rawget(_G, "hooksecurefunc")
    if type(fn) ~= "function" or type(hookFn) ~= "function" then return end
    local ok = pcall(hookFn, "CompactUnitFrame_UpdateName", HookedUpdateName)
    if ok then
        expHooked = true
    end
end

local function EvaluateExpConditions()
    if not DB then return false, "nodata" end
    if not DB.experimentalKeepGroupNames then return false, "disabled" end
    if not lastAppliedSuppress or not forcedHidden then return false, "not_suppressed" end
    if Detect.IsInInstance() then return false, "instance" end
    if Detect.IsInCombat() then return false, "combat" end
    if Detect.GetCVar("UnitNameFriendlyPlayerName") ~= HIDDEN_VALUE then
        return false, "cvar"
    end
    return true, "active"
end

local function ScheduleExperimentalRefresh(delay)
    if not expActive then return end
    expRefreshGen = expRefreshGen + 1
    local gen = expRefreshGen
    ScheduleAfter(delay or 0.1, function()
        if gen ~= expRefreshGen or not DB then return end
        if expActive then
            RefreshExperimental()
        end
    end)
end

local function UpdateExperimental(now)
    if not DB then return end
    local ok = EvaluateExpConditions()
    if ok then
        EnsureExperimentalHook()
        if not expActive then
            expActive = true
            lastExpReviewAt = tonumber(now) or Detect.Now()
            RefreshExperimental()
            NotifyUI()
        end
    else
        if expActive then
            expActive = false
            expRefreshGen = expRefreshGen + 1
            ClearAllTouched()
            NotifyUI()
        end
    end
end

-- Rule evaluation and state application ---------------------------------

local function EvaluateRules(now)
    local inInstance = Detect.IsInInstance()
    local crowdChanged = Detect.CrowdSample(now, DB.crowd, inInstance)
    local fpsChanged = Detect.FPSSample(now, DB.fps, inInstance)
    local instanceChanged = (lastInstanceState ~= inInstance)
    lastInstanceState = inInstance
    return crowdChanged or fpsChanged or instanceChanged
end

local function EvaluateAll(now, doLocation)
    if not DB then return end
    now = tonumber(now) or Detect.Now()
    local trans = nil
    if doLocation then
        trans = UpdateLocation(now)
        lastCityCheckAt = now
    end
    EvaluateRules(now)
    local suppress = ComputeSuppress()
    UpdateState(now, suppress)
    if trans then
        EmitCityTransition(trans, suppress)
        NotifyUI()
    end
    UpdateExperimental(now)
end

-- Public API used by UI ------------------------------------------------

function ns.GetDB()
    return DB
end

function ns.GetManagedCVars()
    return MANAGED_CVARS
end

function ns.GetState()
    local suppress, inCity, crowd, fps, inInstance = ComputeSuppress()
    local ewma, baseline, fpsSuppressed = Detect.GetFPSState()
    local crowdCount, crowdSuppressed = Detect.GetCrowdState()
    local expCondition = EvaluateExpConditions()
    return {
        enabled = DB ~= nil and DB.enabled == true,
        suppress = suppress == true,
        inCity = inCity == true,
        cityName = cityState and cityState.cityName or nil,
        cityKey = cityState and cityState.cityKey or nil,
        citySource = cityState and cityState.source or nil,
        crowdCount = crowdCount or 0,
        crowdSuppressed = crowdSuppressed == true,
        fpsSuppressed = fpsSuppressed == true,
        fpsEwma = ewma,
        fpsBaseline = baseline,
        inInstance = inInstance == true,
        applied = DB ~= nil and DB.applied == true,
        pendingHide = pendingHide == true,
        pendingRestore = pendingRestore == true,
        experimentalEnabled = DB ~= nil and DB.experimentalKeepGroupNames == true,
        experimentalActive = expActive == true,
        experimentalCondition = expCondition == true,
        touchedPlates = #touchedList,
        inCombat = Detect.IsInCombat(),
        friendlyNameHidden = Detect.GetCVar("UnitNameFriendlyPlayerName") == HIDDEN_VALUE,
    }
end

function ns.GetDebugData()
    local chain, bestMapID = Detect.GetMapChain()
    local zoneInfo = Detect.GetZoneInfo()
    return {
        bestMapID = bestMapID,
        mapChain = chain,
        zoneInfo = zoneInfo,
        state = ns.GetState(),
    }
end

function ns.AddExtraCity(label)
    if not DB then return end
    local chain, bestMapID = Detect.GetMapChain()
    local realLower, zoneLower, info = CurrentZoneKeys()
    local trimmedLabel = nil
    if type(label) == "string" then
        local t = Detect.Trim(label)
        if t ~= "" then trimmedLabel = t end
    end

    if bestMapID then
        local existing = nil
        for i = 1, #DB.extraCityMaps do
            local entry = DB.extraCityMaps[i]
            if type(entry) == "table" and entry.mapID == bestMapID then
                existing = entry
                break
            end
        end
        local mapName = nil
        for i = 1, #chain do
            if chain[i].id == bestMapID and chain[i].name and chain[i].name ~= "" then
                mapName = chain[i].name
                break
            end
        end
        local defaultLabel = mapName or info.realZone or info.zone or tostring(bestMapID)
        local entry = existing
        if entry then
            entry.label = trimmedLabel or entry.label or defaultLabel
        else
            entry = { mapID = bestMapID, label = trimmedLabel or defaultLabel }
            DB.extraCityMaps[#DB.extraCityMaps + 1] = entry
        end
        ns.Notify(L("CITY_ADDED", entry.label, bestMapID))
        if DB.enabled then
            EvaluateAll(Detect.Now(), true)
        end
    else
        local zoneKey = realLower or zoneLower
        if not zoneKey then
            ns.Notify(L("CITY_NONE_FOUND"))
            return
        end
        local existing = nil
        for i = 1, #DB.extraCityMaps do
            local entry = DB.extraCityMaps[i]
            if type(entry) == "table" and type(entry.zone) == "string"
                and string.lower(entry.zone) == zoneKey then
                existing = entry
                break
            end
        end
        local defaultLabel = info.realZone or info.zone or zoneKey
        local entry = existing
        if entry then
            entry.label = trimmedLabel or entry.label or defaultLabel
        else
            entry = { zone = zoneKey, label = trimmedLabel or defaultLabel }
            DB.extraCityMaps[#DB.extraCityMaps + 1] = entry
        end
        ns.Notify(L("CITY_ADDED_ZONE", entry.label, zoneKey))
        if DB.enabled then
            EvaluateAll(Detect.Now(), true)
        end
    end
end

function ns.RemoveExtraCity()
    if not DB then return end
    local chain, bestMapID = Detect.GetMapChain()
    local realLower, zoneLower = CurrentZoneKeys()
    local matchIndex = nil
    for i = 1, #DB.extraCityMaps do
        local entry = DB.extraCityMaps[i]
        if type(entry) == "table" then
            if type(entry.mapID) == "number" then
                if entry.mapID == bestMapID then
                    matchIndex = i
                else
                    for j = 1, #chain do
                        if chain[j].id == entry.mapID then
                            matchIndex = i
                            break
                        end
                    end
                end
            elseif type(entry.zone) == "string" then
                local entryZone = string.lower(entry.zone)
                if (realLower and realLower == entryZone) or (zoneLower and zoneLower == entryZone) then
                    matchIndex = i
                end
            end
            if matchIndex then break end
        end
    end
    if not matchIndex then
        ns.Notify(L("CITY_REMOVE_NOT_FOUND"))
        return
    end
    local removed = table.remove(DB.extraCityMaps, matchIndex)
    local label = (type(removed) == "table" and removed.label) or "?"
    ns.Notify(L("CITY_REMOVED", label))
    if DB.enabled then
        EvaluateAll(Detect.Now(), true)
    end
end

function ns.ListExtraCities()
    if not DB then return end
    if #DB.extraCityMaps == 0 then
        ns.Notify(L("CITY_LIST_EMPTY"))
        return
    end
    ns.Notify(L("CITY_LIST_HEADER"))
    for i = 1, #DB.extraCityMaps do
        local entry = DB.extraCityMaps[i]
        if type(entry) == "table" then
            local label = entry.label or "?"
            if type(entry.mapID) == "number" then
                ns.Notify(L("CITY_LIST_MAP", label, entry.mapID))
            elseif type(entry.zone) == "string" then
                ns.Notify(L("CITY_LIST_ZONE", label, entry.zone))
            end
        end
    end
end

function ns.SetEnabled(enabled)
    if not DB then return end
    local newEnabled = enabled and true or false
    local wasHidden = forcedHidden or DB.applied == true
    DB.enabled = newEnabled
    if not newEnabled then
        forcedHidden = false
        pendingHide = false
        lastAppliedSuppress = false
        if wasHidden or pendingRestore then
            RestoreAll()
        end
        UpdateExperimental(Detect.Now())
        NotifyUI()
        ns.Notify(L("DISABLED"))
        ns.ShowScreenNotice(L("DISABLED"), 1, 0.55, 0.55)
    else
        local now = Detect.Now()
        EvaluateAll(now, true)
        RetryPending(now)
        UpdateExperimental(now)
        NotifyUI()
        ns.Notify(L("ENABLED"))
        ns.ShowScreenNotice(L("ENABLED"), 0.55, 1, 0.65)
    end
end

function ns.ToggleEnabled()
    local enabled = DB ~= nil and DB.enabled == true
    ns.SetEnabled(not enabled)
end

function ns.ResetBaseline()
    if not DB then return end
    for i = 1, #MANAGED_CVARS do
        DB.baseline[MANAGED_CVARS[i]] = "1"
    end
    if forcedHidden and lastAppliedSuppress then
        pendingHide = false
        HideAll()
    else
        selfWriting = true
        for i = 1, #MANAGED_CVARS do
            local cvar = MANAGED_CVARS[i]
            if Detect.GetCVar(cvar) ~= "1" then
                Detect.SetCVar(cvar, "1")
            end
        end
        selfWriting = false
        pendingRestore = false
        DB.applied = false
        for i = 1, #MANAGED_CVARS do
            if Detect.GetCVar(MANAGED_CVARS[i]) ~= "1" then
                pendingRestore = true
                break
            end
        end
    end
    ns.Notify(L("BASELINE_RESET_DONE"))
    NotifyUI()
end

function ns.SetCrowdThreshold(which, value)
    if not DB or type(DB.crowd) ~= "table" then return false, "invalid" end
    local n = tonumber(value)
    if not n or n ~= math.floor(n) or n < 0 or n > 40 then
        return false, "invalid"
    end
    if which == "enter" then
        if n < 1 then return false, "invalid" end
        if n <= (tonumber(DB.crowd.exit) or 5) then return false, "order" end
        DB.crowd.enter = n
        return true
    elseif which == "exit" then
        if n >= (tonumber(DB.crowd.enter) or 10) then return false, "order" end
        DB.crowd.exit = n
        return true
    end
    return false, "invalid"
end

function ns.SetFPSRuleEnabled(enabled)
    if not DB then return end
    DB.fps.enabled = enabled and true or false
    local now = Detect.Now()
    EvaluateAll(now, false)
    NotifyUI()
end

local function FriendlyNameplatesDetected()
    local value = Detect.GetCVar("nameplateShowFriendlyPlayers")
    if value == nil then
        value = Detect.GetCVar("nameplateShowFriends")
    end
    if value == nil then return false end
    return value == "1" or value == "true" or value == "on"
end

function ns.SetExperimental(enabled)
    if not DB then return end
    local newValue = enabled and true or false
    DB.experimentalKeepGroupNames = newValue
    if newValue then
        ns.Notify(L("EXPERIMENTAL_ON"))
        if not FriendlyNameplatesDetected() then
            ns.Notify(L("EXPERIMENTAL_NEED_PLATE"))
        end
    else
        ns.Notify(L("EXPERIMENTAL_OFF"))
    end
    UpdateExperimental(Detect.Now())
    NotifyUI()
end

-- Ticker -----------------------------------------------------------------

local function OnTick()
    if not DB then return end
    local now = Detect.Now()
    ProcessFallbackTimers(now)
    local doLocation = false
    if DB.enabled == true and (now - lastCityCheckAt) >= 5 then
        doLocation = true
    end
    EvaluateAll(now, doLocation)
    if (pendingHide or pendingRestore) and (now - lastPendingRetryAt) >= 1 then
        lastPendingRetryAt = now
        RetryPending(now)
        UpdateExperimental(now)
    end
    if expActive and (now - lastExpReviewAt) >= 1 then
        lastExpReviewAt = now
        RefreshExperimental()
    end
end

local function SafeTick()
    if not DB then return end
    pcall(OnTick)
end

local function FallbackOnUpdate(_, elapsed)
    if not DB then return end
    fallbackAcc = fallbackAcc + (tonumber(elapsed) or 0)
    if fallbackAcc >= 0.5 then
        fallbackAcc = fallbackAcc - 0.5
        pcall(OnTick)
    end
    if #fallbackTimers > 0 then
        ProcessFallbackTimers(Detect.Now())
    end
end

local function StartTicker()
    if tickerStarted then return end
    local cTimer = rawget(_G, "C_Timer")
    local newTicker = nil
    if cTimer ~= nil then
        local ok, fn = pcall(function() return cTimer.NewTicker end)
        if ok then newTicker = fn end
    end
    if type(newTicker) == "function" then
        if pcall(newTicker, 0.5, SafeTick) then
            tickerStarted = true
            return
        end
    end
    if eventFrame ~= nil then
        pcall(function() eventFrame:Show() end)
        eventFrame:SetScript("OnUpdate", FallbackOnUpdate)
        tickerStarted = true
    end
end

-- Event handlers ---------------------------------------------------------

local function HandleCVarUpdate(cvarName)
    if not DB or selfWriting then return end
    if Detect.IsSecret(cvarName) or type(cvarName) ~= "string" then return end
    local cvar = managedLookup[string.lower(cvarName)]
    if not cvar then return end
    local value = Detect.GetCVar(cvar)
    if value == nil then return end

    if forcedHidden and DB.enabled == true then
        if value ~= HIDDEN_VALUE then
            DB.baseline[cvar] = value
            selfWriting = true
            Detect.SetCVar(cvar, HIDDEN_VALUE)
            selfWriting = false
            if Detect.GetCVar(cvar) ~= HIDDEN_VALUE then
                pendingHide = true
            end
        end
    else
        local base = DB.baseline[cvar]
        if not (pendingRestore and value == HIDDEN_VALUE
            and type(base) == "string" and base ~= HIDDEN_VALUE) then
            DB.baseline[cvar] = value
        end
    end
end

local function HandleLogout()
    if not DB then return end
    expActive = false
    expRefreshGen = expRefreshGen + 1
    ClearAllTouched()
    forcedHidden = false
    pendingHide = false
    lastAppliedSuppress = false
    RestoreAll()
end

local function HandleEvent(event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= addonName then return end
        InitializeOnLoad()
        if type(ns.initCallbacks) == "table" then
            for i = 1, #ns.initCallbacks do
                pcall(ns.initCallbacks[i])
            end
        end
        EnsureExperimentalHook()
        lastCityCheckAt = Detect.Now()
        StartTicker()
        loadGen = loadGen + 1
        local gen = loadGen
        ScheduleAfter(0.5, function()
            if gen ~= loadGen or not DB then return end
            ReassertCVars()
        end)
        ScheduleAfter(1.0, function()
            if gen ~= loadGen or not DB then return end
            EvaluateAll(Detect.Now(), true)
        end)
        ScheduleAfter(1.5, function()
            if gen ~= loadGen or not DB then return end
            EvaluateAll(Detect.Now(), true)
            ReassertCVars()
        end)
        return
    end

    if not DB then return end

    if event == "PLAYER_ENTERING_WORLD" then
        local now = Detect.Now()
        Detect.FPSReset(now)
        EvaluateAll(now, false)
        if expActive then
            ScheduleExperimentalRefresh(0.1)
        end
        loadGen = loadGen + 1
        local gen = loadGen
        ScheduleAfter(0.5, function()
            if gen ~= loadGen or not DB then return end
            ReassertCVars()
        end)
        ScheduleAfter(1.0, function()
            if gen ~= loadGen or not DB then return end
            EvaluateAll(Detect.Now(), true)
        end)
        ScheduleAfter(1.5, function()
            if gen ~= loadGen or not DB then return end
            EvaluateAll(Detect.Now(), true)
            ReassertCVars()
        end)
        return
    end

    if event == "ZONE_CHANGED_NEW_AREA"
        or event == "ZONE_CHANGED"
        or event == "ZONE_CHANGED_INDOORS" then
        if event == "ZONE_CHANGED_NEW_AREA" then
            local now = Detect.Now()
            Detect.FPSReset(now)
            EvaluateAll(now, false)
        end
        zoneGen = zoneGen + 1
        local gen = zoneGen
        ScheduleAfter(0.5, function()
            if gen ~= zoneGen or not DB then return end
            EvaluateAll(Detect.Now(), true)
        end)
        ScheduleAfter(1.2, function()
            if gen ~= zoneGen or not DB then return end
            EvaluateAll(Detect.Now(), true)
        end)
        return
    end

    if event == "CVAR_UPDATE" then
        HandleCVarUpdate(arg1)
        return
    end

    if event == "PLAYER_LOGOUT" then
        HandleLogout()
        return
    end

    if event == "PLAYER_REGEN_ENABLED" then
        local now = Detect.Now()
        RetryPending(now)
        EvaluateAll(now, false)
        if expActive then
            ScheduleExperimentalRefresh(0.05)
        end
        return
    end

    if event == "PLAYER_REGEN_DISABLED" then
        UpdateExperimental(Detect.Now())
        return
    end

    if event == "NAME_PLATE_UNIT_ADDED"
        or event == "NAME_PLATE_UNIT_REMOVED"
        or event == "GROUP_ROSTER_UPDATE"
        or event == "COMPACT_UNIT_FRAME_PROFILE_AUTOACTIVATEPVE" then
        if expActive then
            ScheduleExperimentalRefresh(0.1)
        end
        return
    end
end

-- Frame creation and event registration ---------------------------------

eventFrame = CreateFrame("Frame", nil, UIParent)

local REGISTERED_EVENTS = {
    "ADDON_LOADED",
    "PLAYER_ENTERING_WORLD",
    "ZONE_CHANGED_NEW_AREA",
    "ZONE_CHANGED",
    "ZONE_CHANGED_INDOORS",
    "CVAR_UPDATE",
    "PLAYER_LOGOUT",
    "PLAYER_REGEN_ENABLED",
    "PLAYER_REGEN_DISABLED",
    "NAME_PLATE_UNIT_ADDED",
    "NAME_PLATE_UNIT_REMOVED",
    "GROUP_ROSTER_UPDATE",
    "COMPACT_UNIT_FRAME_PROFILE_AUTOACTIVATEPVE",
}
for i = 1, #REGISTERED_EVENTS do
    pcall(function()
        eventFrame:RegisterEvent(REGISTERED_EVENTS[i])
    end)
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
    pcall(HandleEvent, event, ...)
end)
