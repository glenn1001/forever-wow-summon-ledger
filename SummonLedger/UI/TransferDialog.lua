-- Settings export/import window (#7): /sl export-settings, /sl import-settings, or the buttons at
-- the top of the settings page.
local _, ns = ...

local Transfer = ns.Transfer

local Dialog = {}
ns.TransferDialog = Dialog

local frame = CreateFrame("Frame", "SummonLedgerTransfer", UIParent, "BackdropTemplate")
frame:SetSize(520, 170)
frame:SetPoint("CENTER")
frame:SetBackdrop({
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true, tileSize = 32, edgeSize = 32,
    insets = { left = 8, right = 8, top = 8, bottom = 8 },
})
frame:SetFrameStrata("DIALOG")
frame:SetMovable(true)
frame:EnableMouse(true)
frame:RegisterForDrag("LeftButton")
frame:SetScript("OnDragStart", frame.StartMoving)
frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
frame:Hide()
tinsert(UISpecialFrames, "SummonLedgerTransfer") -- Esc closes it

local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
title:SetPoint("TOP", 0, -16)

local hint = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
hint:SetPoint("TOPLEFT", 24, -44)
hint:SetPoint("TOPRIGHT", -24, -44)
hint:SetJustifyH("LEFT")

local box = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
box:SetSize(460, 22)
box:SetPoint("TOP", 0, -84)
box:SetAutoFocus(false)
box:SetMaxLetters(0)
box:SetScript("OnEscapePressed", function()
    frame:Hide()
end)
Dialog.box = box

local importButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
importButton:SetSize(100, 22)
importButton:SetPoint("BOTTOMRIGHT", frame, "BOTTOM", -4, 20)
importButton:SetText("Import")
Dialog.importButton = importButton

local closeButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
closeButton:SetSize(100, 22)
closeButton:SetPoint("BOTTOMLEFT", frame, "BOTTOM", 4, 20)
closeButton:SetText(CLOSE or "Close")
closeButton:SetScript("OnClick", function()
    frame:Hide()
end)

local pending = nil -- parsed settings waiting for the confirmation

function Dialog.apply()
    if not pending then
        return
    end
    local changed = Transfer.countChanges(ns.settings, pending)
    Transfer.replace(ns.settings, pending)
    pending = nil
    frame:Hide()
    ns.print(("Settings imported: %d setting(s) changed."):format(changed))
    ns.fire("SL_ROLE_CHANGED") -- refreshes and re-lays out the settings page
    ns.fire("SL_SETTINGS_CHANGED")
end

StaticPopupDialogs["SUMMONLEDGER_IMPORT_SETTINGS"] = {
    text = "Replace your SummonLedger settings on this WoW account? %d setting(s) will change. Role and Stop stay as they are.",
    button1 = YES,
    button2 = NO,
    OnAccept = function()
        Dialog.apply()
    end,
    OnCancel = function()
        pending = nil
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
}

importButton:SetScript("OnClick", function()
    local settings, err = Transfer.parse(box:GetText(), ns.ACCOUNT_DEFAULTS, ns.REPLACED_DEFAULT_TEXTS)
    if not settings then
        hint:SetText("|cffff4040Can't import: " .. err .. ".|r")
        ns.print("Can't import settings: " .. err .. ". Nothing was changed.")
        return
    end
    local changed = Transfer.countChanges(ns.settings, settings)
    if changed == 0 then
        ns.print("These settings are the same as yours: nothing to import.")
        frame:Hide()
        return
    end
    pending = settings
    StaticPopup_Show("SUMMONLEDGER_IMPORT_SETTINGS", changed)
end)

function Dialog.showExport()
    title:SetText("Export settings")
    hint:SetText("Copy this text (Ctrl+C), log in on the other WoW account and paste it in Import settings. Role and Stop aren't included.")
    importButton:Hide()
    box:SetText(Transfer.export(ns.settings))
    frame:Show()
    box:SetFocus()
    box:HighlightText()
end

function Dialog.showImport()
    title:SetText("Import settings")
    hint:SetText("Paste a settings text (Ctrl+V) from Export settings, then press Import. It replaces this account's settings; role and Stop stay.")
    importButton:Show()
    pending = nil
    box:SetText("")
    frame:Show()
    box:SetFocus()
end
