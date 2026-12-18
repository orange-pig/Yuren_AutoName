-- Yuren_AutoName - Minimap button, slash commands and diagnostics
local addonName, ns = ...

local L = ns.L
local Detect = ns.Detect

ns.UI = ns.UI or {}

local minimapButton = nil
local buttonAttachedToMinimap = false

local ICON_ENABLED_TEXTURE = "Interface\\AddOns\\Yuren_AutoName\\Media\\murloc_on"
local ICON_DISABLED_TEXTURE = "Interface\\AddOns\\Yuren_AutoName\\Media\\murloc_off"
local ICON_HIDDEN_TEXTURE = "Interface\\AddOns\\Yuren_AutoName\\Media\\murloc_hidden"

local function Atan2(y, x)
    if math.atan2 then return math.atan2(y, x) end
    if x > 0 then return math.atan(y / x) end
    if x < 0 and y >= 0 then return math.atan(y / x) + math.pi end
    if x < 0 and y < 0 then return math.atan(y / x) - math.pi end
    if x == 0 and y > 0 then return math.pi / 2 end
    if x == 0 and y < 0 then return -math.pi / 2 end
    return 0
end

local function BuildReasonText(state)
    if not state or not state.suppress then return L("REASON_NONE") end
    local parts = {}
    if state.inCity then
        parts[#parts + 1] = L("REASON_CITY")
    end
    if state.crowdSuppressed and not state.inInstance then
        parts[#parts + 1] = L("REASON_CROWD")
    end
    if state.fpsSuppressed and not state.inInstance then
        parts[#parts + 1] = L("REASON_FPS")
    end
    if #parts == 0 then return L("REASON_NONE") end
    return table.concat(parts, ", ")
end

local function PositionMinimapButton()
    if not minimapButton then return end
    local db = ns.GetDB()
    if not db or type(db.minimap) ~= "table" then return end
    local minimap = rawget(_G, "Minimap")
    minimapButton:ClearAllPoints()
    if buttonAttachedToMinimap and minimap ~= nil then
        local angle = math.rad(tonumber(db.minimap.angle) or 225)
        local width, height = 140, 140
        pcall(function()
            width = minimap:GetWidth() or 140
            height = minimap:GetHeight() or 140
        end)
        if type(width) ~= "number" or width <= 0 then width = 140 end
        if type(height) ~= "number" or height <= 0 then height = 140 end
        local radius = (math.min(width, height) / 2) + 8
        minimapButton:SetPoint("CENTER", minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
    else
        if type(db.minimap.x) == "number" and type(db.minimap.y) == "number" then
            minimapButton:SetPoint("CENTER", UIParent, "BOTTOMLEFT", db.minimap.x, db.minimap.y)
        else
            minimapButton:SetPoint("CENTER", UIParent, "TOPRIGHT", -60, -90)
        end
    end
end

local function UpdateMinimapButtonFromCursor()
    if not minimapButton or not buttonAttachedToMinimap then return end
    local minimap = rawget(_G, "Minimap")
    if minimap == nil then return end
    local mx, my
    local okCenter = pcall(function()
        mx, my = minimap:GetCenter()
    end)
    if not okCenter or type(mx) ~= "number" or type(my) ~= "number" then return end
    local scale = 1
    pcall(function()
        scale = UIParent:GetEffectiveScale() or 1
    end)
    if type(scale) ~= "number" or scale <= 0 then scale = 1 end
    local getCursor = rawget(_G, "GetCursorPosition")
    if type(getCursor) ~= "function" then return end
    local okCursor, cx, cy = pcall(getCursor)
    if not okCursor or type(cx) ~= "number" or type(cy) ~= "number" then return end
    cx, cy = cx / scale, cy / scale
    local angle = math.deg(Atan2(cy - my, cx - mx))
    local db = ns.GetDB()
    if db and type(db.minimap) == "table" then
        db.minimap.angle = angle
    end
    PositionMinimapButton()
end

local function UpdateButtonVisual()
    if not minimapButton then return end
    local state = nil
    pcall(function()
        state = ns.GetState()
    end)
    if not state then return end
    local texture = ICON_ENABLED_TEXTURE
    if state.enabled ~= true then
        texture = ICON_DISABLED_TEXTURE
    elseif state.suppress == true then
        texture = ICON_HIDDEN_TEXTURE
    end
    local icon = minimapButton.icon
    if icon then
        pcall(function()
            icon:SetTexture(texture)
            icon:SetVertexColor(1, 1, 1)
            icon:SetAlpha(1)
        end)
    end
end

local function ShowButtonTooltip(button)
    local tooltip = rawget(_G, "GameTooltip")
    if not tooltip or not button then return end
    local state = ns.GetState()
    if not state then return end
    tooltip:SetOwner(button, "ANCHOR_LEFT")
    local titleText = "|cffffd100" .. L("TIP_TITLE") .. "|r"
    local statusText
    if state.enabled then
        statusText = "|cff66ff66" .. L("TIP_STATUS_ENABLED") .. "|r"
    else
        statusText = "|cffff5555" .. L("TIP_STATUS_DISABLED") .. "|r"
    end
    tooltip:AddLine(titleText .. "  " .. statusText, 1, 1, 1)
    tooltip:AddLine(L("TIP_DESC"), 0.9, 0.9, 0.9, true)
    if state.suppress == true then
        tooltip:AddLine(" ")
        tooltip:AddLine(L("TIP_REASON", BuildReasonText(state)), 0.9, 0.9, 0.9)
    end
    tooltip:AddLine(L("TIP_CLICK"), 0.8, 0.8, 0.8)
    tooltip:Show()
end

ns.UI.Refresh = function()
    pcall(UpdateButtonVisual)
    pcall(function()
        if not minimapButton then return end
        local tooltip = rawget(_G, "GameTooltip")
        if not tooltip then return end
        local owned = false
        if type(tooltip.IsOwned) == "function" then
            local ok, result = pcall(tooltip.IsOwned, tooltip, minimapButton)
            if ok then
                owned = result == true
            end
        end
        if not owned and type(tooltip.GetOwner) == "function" then
            local ok, owner = pcall(tooltip.GetOwner, tooltip)
            if ok then
                owned = owner == minimapButton
            end
        end
        if owned then
            ShowButtonTooltip(minimapButton)
        end
    end)
end

local function CreateMinimapButton()
    if minimapButton then return end
    local db = ns.GetDB()
    if not db then return end
    if type(db.minimap) ~= "table" then db.minimap = {} end

    local minimap = rawget(_G, "Minimap")
    local parent = UIParent
    buttonAttachedToMinimap = false
    if minimap ~= nil then
        parent = minimap
        buttonAttachedToMinimap = true
    end

    local button = CreateFrame("Button", nil, parent)
    if not button then return end
    minimapButton = button

    button:SetSize(32, 32)
    button:SetFrameStrata("MEDIUM")
    if buttonAttachedToMinimap and minimap ~= nil then
        local level = 0
        pcall(function()
            level = minimap:GetFrameLevel() or 0
        end)
        button:SetFrameLevel(level + 8)
    else
        button:SetMovable(true)
        button:SetClampedToScreen(true)
    end
    button:EnableMouse(true)
    button:RegisterForClicks("LeftButtonUp")
    button:RegisterForDrag("LeftButton")

    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(54, 54)
    border:SetPoint("TOPLEFT", 0, 0)

    local icon = button:CreateTexture(nil, "BACKGROUND")
    icon:SetTexture(ICON_ENABLED_TEXTURE)
    icon:SetSize(20, 20)
    icon:SetPoint("CENTER", 0, 1)
    icon:SetTexCoord(0.04, 0.96, 0.04, 0.96)
    button.icon = icon

    local highlight = button:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    highlight:SetBlendMode("ADD")
    highlight:SetSize(32, 32)
    highlight:SetPoint("CENTER")

    button:SetScript("OnClick", function(_, mouseButton)
        if mouseButton == nil or mouseButton == "LeftButton" then
            pcall(ns.ToggleEnabled)
        end
    end)

    button:SetScript("OnEnter", function(self)
        pcall(function()
            ShowButtonTooltip(self)
        end)
    end)

    button:SetScript("OnLeave", function()
        pcall(function()
            local tooltip = rawget(_G, "GameTooltip")
            if tooltip then tooltip:Hide() end
        end)
    end)

    if buttonAttachedToMinimap then
        button:SetScript("OnDragStart", function()
            pcall(function()
                button:SetScript("OnUpdate", UpdateMinimapButtonFromCursor)
            end)
        end)
        button:SetScript("OnDragStop", function()
            pcall(function()
                button:SetScript("OnUpdate", nil)
            end)
            pcall(UpdateMinimapButtonFromCursor)
        end)
    else
        button:SetScript("OnDragStart", function(self)
            pcall(function()
                self:StartMoving()
            end)
        end)
        button:SetScript("OnDragStop", function(self)
            pcall(function()
                self:StopMovingOrSizing()
                local cx, cy
                cx, cy = self:GetCenter()
                if type(cx) == "number" and type(cy) == "number" then
                    local scale = UIParent:GetEffectiveScale() or 1
                    if type(scale) ~= "number" or scale <= 0 then scale = 1 end
                    db.minimap.x = cx / scale
                    db.minimap.y = cy / scale
                end
            end)
            PositionMinimapButton()
        end)
    end

    PositionMinimapButton()
    button:Show()
    UpdateButtonVisual()
end

ns.RegisterInit(function()
    local db = ns.GetDB()
    if not db then return end
    if type(db.minimap) ~= "table" then db.minimap = {} end
    CreateMinimapButton()
    UpdateButtonVisual()
end)

-- Slash commands and diagnostics -----------------------------------------

local function FormatNumber(value)
    if type(value) ~= "number" then return "--" end
    return string.format("%.1f", value)
end

local function PrintHelp()
    ns.Notify(L("HELP_TITLE"))
    local keys = {
        "HELP_MAIN",
        "HELP_ONOFF",
        "HELP_STATUS",
        "HELP_DEBUG",
        "HELP_CITY",
        "HELP_BASELINE",
        "HELP_EXPERIMENTAL",
        "HELP_CROWD",
        "HELP_FPS",
    }
    for i = 1, #keys do
        ns.Notify(L(keys[i]))
    end
end

local function PrintStatus()
    local state = nil
    local ok = pcall(function()
        state = ns.GetState()
    end)
    if not ok or not state then return end
    ns.Notify(L("STATUS_TITLE"))
    ns.Notify(L("STATUS_ENABLED") .. ": " .. (state.enabled and L("TEXT_ON") or L("TEXT_OFF")))
    ns.Notify(L("STATUS_IN_CITY") .. ": " .. (state.inCity and L("TEXT_YES") or L("TEXT_NO")))
    local cityText = state.cityName or state.cityKey
    if cityText == nil or cityText == "" then cityText = L("TEXT_NONE") end
    ns.Notify(L("STATUS_CITY") .. ": " .. tostring(cityText))
    ns.Notify(L("STATUS_CROWD_COUNT") .. ": " .. tostring(state.crowdCount or 0))
    ns.Notify(L("STATUS_SUPPRESSED") .. ": " .. (state.suppress and L("TEXT_YES") or L("TEXT_NO")))
    ns.Notify(L("STATUS_REASONS") .. ": " .. BuildReasonText(state))
    ns.Notify(L("STATUS_FPS") .. ": " .. FormatNumber(state.fpsEwma) .. " / " .. FormatNumber(state.fpsBaseline))
    local expState = state.experimentalEnabled and L("TEXT_ON") or L("TEXT_OFF")
    if state.experimentalEnabled then
        expState = expState .. " (" .. (state.experimentalActive and L("TEXT_ACTIVE") or L("TEXT_INACTIVE")) .. ")"
    end
    ns.Notify(L("STATUS_EXPERIMENTAL") .. ": " .. expState)
end

local function PrintBaseline()
    local db = ns.GetDB()
    local list = ns.GetManagedCVars()
    ns.Notify(L("BASELINE_SHOW_HEADER"))
    if not db or not list then return end
    local baseline = db.baseline or {}
    for i = 1, #list do
        local cvar = list[i]
        local current = Detect.GetCVar(cvar)
        local base = baseline[cvar]
        ns.Notify("  " .. L("DEBUG_CVAR_LINE", cvar, current or "--", base or "--"))
    end
end

local function PrintDebug()
    local data = nil
    local ok = pcall(function()
        data = ns.GetDebugData()
    end)
    if not ok or not data then return end
    local state = data.state or {}

    ns.Notify(L("DEBUG_TITLE"))
    ns.Notify(L("DEBUG_BEST_MAP") .. ": " .. tostring(data.bestMapID or L("TEXT_NONE")))

    ns.Notify(L("DEBUG_MAP_CHAIN") .. ":")
    if not data.mapChain or #data.mapChain == 0 then
        ns.Notify("  " .. L("TEXT_NONE"))
    else
        for i = 1, #data.mapChain do
            local layer = data.mapChain[i]
            local layerName = layer.name
            if layerName == nil or layerName == "" then layerName = "--" end
            local mapType = layer.mapType
            if mapType == nil then mapType = "--" end
            ns.Notify("  " .. L("DEBUG_MAP_ITEM", tostring(layer.id), tostring(layerName), tostring(mapType)))
        end
    end

    local zoneInfo = data.zoneInfo or {}
    ns.Notify(L("DEBUG_ZONE_TEXTS") .. ": "
        .. tostring(zoneInfo.zone or "--") .. " / "
        .. tostring(zoneInfo.realZone or "--") .. " / "
        .. tostring(zoneInfo.subZone or "--"))
    ns.Notify(L("DEBUG_PVP") .. ": " .. tostring(zoneInfo.pvpType or "--"))
    ns.Notify(L("DEBUG_INSTANCE") .. ": " .. (state.inInstance and L("TEXT_YES") or L("TEXT_NO")))
    ns.Notify(L("DEBUG_PLATE_COUNT") .. ": " .. tostring(state.crowdCount or 0))
    ns.Notify(L("DEBUG_FPS") .. ": " .. L("DEBUG_FPS_DETAIL",
        FormatNumber(state.fpsEwma),
        FormatNumber(state.fpsBaseline),
        state.fpsSuppressed and L("TEXT_YES") or L("TEXT_NO")))
    ns.Notify(L("DEBUG_SUPPRESS") .. ": " .. (state.suppress and L("TEXT_YES") or L("TEXT_NO"))
        .. " (" .. BuildReasonText(state) .. ")")

    ns.Notify(L("DEBUG_CVARS") .. ":")
    local db = ns.GetDB()
    local list = ns.GetManagedCVars()
    local baseline = (db and db.baseline) or {}
    if list then
        for i = 1, #list do
            local cvar = list[i]
            local current = Detect.GetCVar(cvar)
            local base = baseline[cvar]
            ns.Notify("  " .. L("DEBUG_CVAR_LINE", cvar, current or "--", base or "--"))
        end
    end

    ns.Notify(L("DEBUG_APPLIED") .. ": " .. (state.applied and "true" or "false"))
    ns.Notify(L("DEBUG_PENDING") .. ": "
        .. L("DEBUG_PENDING_HIDE") .. "=" .. (state.pendingHide and L("TEXT_YES") or L("TEXT_NO")) .. ", "
        .. L("DEBUG_PENDING_RESTORE") .. "=" .. (state.pendingRestore and L("TEXT_YES") or L("TEXT_NO")))
    ns.Notify(L("DEBUG_EXPERIMENTAL") .. ": " .. L("DEBUG_EXPERIMENTAL_DETAIL",
        state.experimentalEnabled and L("TEXT_ON") or L("TEXT_OFF"),
        state.experimentalActive and L("TEXT_YES") or L("TEXT_NO"),
        state.suppress and L("TEXT_YES") or L("TEXT_NO"),
        state.inInstance and L("TEXT_YES") or L("TEXT_NO"),
        state.inCombat and L("TEXT_YES") or L("TEXT_NO"),
        state.friendlyNameHidden and L("TEXT_YES") or L("TEXT_NO")))
    ns.Notify(L("DEBUG_TOUCHED") .. ": " .. tostring(state.touchedPlates or 0))
    ns.Notify(L("DEBUG_LOCALE") .. ": " .. tostring(ns.localeName or "enUS"))
end

local function TrimInput(text)
    if type(text) ~= "string" then return "" end
    return string.match(text, "^%s*(.-)%s*$") or ""
end

local function HandleSlash(msg)
    local input = TrimInput(msg)
    if input == "" then
        PrintStatus()
        PrintHelp()
        return
    end

    local cmd, rest = string.match(input, "^(%S+)%s*(.*)$")
    local command = cmd and string.lower(cmd) or ""
    rest = rest or ""

    if command == "help" then
        PrintHelp()
    elseif command == "on" then
        ns.SetEnabled(true)
    elseif command == "off" then
        ns.SetEnabled(false)
    elseif command == "toggle" then
        ns.ToggleEnabled()
    elseif command == "status" then
        PrintStatus()
    elseif command == "debug" then
        PrintDebug()
    elseif command == "city" then
        local sub, subRest = string.match(rest, "^(%S*)%s*(.*)$")
        local subCmd = string.lower(sub or "")
        if subCmd == "add" then
            local label = TrimInput(subRest)
            if label == "" then
                ns.AddExtraCity(nil)
            else
                ns.AddExtraCity(label)
            end
        elseif subCmd == "remove" then
            ns.RemoveExtraCity()
        elseif subCmd == "list" then
            ns.ListExtraCities()
        else
            ns.Notify(L("HELP_CITY"))
        end
    elseif command == "baseline" then
        local sub = string.lower(string.match(rest, "^(%S*)") or "")
        if sub == "show" then
            PrintBaseline()
        elseif sub == "reset" then
            ns.ResetBaseline()
        else
            ns.Notify(L("HELP_BASELINE"))
        end
    elseif command == "experimental" then
        local sub = string.lower(string.match(rest, "^(%S*)") or "")
        if sub == "on" or sub == "enable" or sub == "1" then
            ns.SetExperimental(true)
        elseif sub == "off" or sub == "disable" or sub == "0" then
            ns.SetExperimental(false)
        else
            ns.Notify(L("HELP_EXPERIMENTAL"))
        end
    elseif command == "crowd" then
        local sub, subRest = string.match(rest, "^(%S*)%s*(.*)$")
        local subCmd = string.lower(sub or "")
        local valueText = TrimInput(subRest)
        if subCmd == "enter" or subCmd == "exit" then
            local value = tonumber(valueText)
            if value == nil then
                ns.Notify(L("CMD_INVALID_NUMBER", valueText))
            else
                local ok, err = ns.SetCrowdThreshold(subCmd, value)
                if ok then
                    if subCmd == "enter" then
                        ns.Notify(L("CMD_CROWD_ENTER_SET", value))
                    else
                        ns.Notify(L("CMD_CROWD_EXIT_SET", value))
                    end
                elseif err == "order" then
                    ns.Notify(L("CMD_EXIT_LT_ENTER"))
                else
                    ns.Notify(L("CMD_INVALID_NUMBER", valueText))
                end
            end
        else
            ns.Notify(L("HELP_CROWD"))
        end
    elseif command == "fps" then
        local sub = string.lower(string.match(rest, "^(%S*)") or "")
        if sub == "on" or sub == "enable" or sub == "1" then
            ns.SetFPSRuleEnabled(true)
            ns.Notify(L("CMD_FPS_RULE_ON"))
        elseif sub == "off" or sub == "disable" or sub == "0" then
            ns.SetFPSRuleEnabled(false)
            ns.Notify(L("CMD_FPS_RULE_OFF"))
        else
            ns.Notify(L("HELP_FPS"))
        end
    else
        ns.Notify(L("CMD_UNKNOWN", cmd or input))
        PrintHelp()
    end
end

SLASH_YURENAUTONAME1 = "/autoname"
SlashCmdList["YURENAUTONAME"] = function(msg)
    pcall(HandleSlash, msg)
end
