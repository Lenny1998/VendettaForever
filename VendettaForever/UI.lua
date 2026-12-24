--[[--------------------------------------------------------------------------
    VendettaForever - UI
    单独的仇人名单窗口 + 野外遇见仇人时的“是否标记”提示框。
--------------------------------------------------------------------------]]

local ADDON, ns = ...

local UI = {}
ns.UI = UI

local MAIN_WIDTH, MAIN_HEIGHT = 680, 520
local ROW_STEP = 38
local ROW_WIDTH = 624

local COL = {
	name = 10,
	level = 174,
	time = 214,
	kills = 358,
	zone = 406,
	remove = 574,
}

local mainFrame, scroll, scrollChild, countLabel, emptyLabel, clearButton, manualButton
local promptFrame, promptList, promptQuestion
local manualDialog, manualEditBox, manualTargetInfo
local rows = {}
local promptQueue = {}
local promptSet = {}
local promptEntries = {}
local clearArmed = false
local clearToken = 0
local initialized = false

local function classColored(entry)
	return ns.ColorName(entry)
end

local function levelText(entry)
	if entry.levelSkull then return "??" end
	if entry.level and entry.level > 0 then return tostring(entry.level) end
	return ""
end

local function formatTime(ts)
	ts = ns.num(ts)
	if not ts or ts <= 0 then return "—" end
	return date("%Y-%m-%d %H:%M", ts)
end

local function timeOrDash(ts)
	ts = ns.num(ts)
	if not ts or ts <= 0 then return "—" end
	return date("%Y-%m-%d %H:%M:%S", ts)
end

local function resetClearButton()
	clearArmed = false
	clearToken = clearToken + 1
	if clearButton then clearButton:SetText("清空名单") end
end

-- ===========================================================================
-- 仇人名单窗口
-- ===========================================================================

local function styleBackdrop(frame)
	frame:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Buttons\\WHITE8X8",
		edgeSize = 1,
	})
	frame:SetBackdropColor(0.035, 0.04, 0.05, 0.97)
	frame:SetBackdropBorderColor(0.42, 0.32, 0.18, 1)
end

local function createCloseButton(parent, onClick)
	local btn = CreateFrame("Button", nil, parent)
	btn:SetSize(28, 28)
	local label = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	label:SetPoint("CENTER", 0, 0)
	label:SetText("×")
	label:SetTextColor(0.72, 0.72, 0.72)
	btn:SetScript("OnEnter", function()
		label:SetTextColor(1, 0.82, 0.3)
	end)
	btn:SetScript("OnLeave", function()
		label:SetTextColor(0.72, 0.72, 0.72)
	end)
	btn:SetScript("OnClick", onClick)
	return btn
end

local function saveMainPosition()
	if not mainFrame or not ns.db then return end
	local point, _, relPoint, x, y = mainFrame:GetPoint(1)
	if point and relPoint and ns.num(x) and ns.num(y) then
		ns.db.windowPos = { point = point, relPoint = relPoint, x = x, y = y }
	end
end

local function applyMainPosition()
	if not mainFrame or not ns.db then return end
	local pos = ns.db.windowPos
	if type(pos) == "table" and type(pos.point) == "string" and type(pos.relPoint) == "string"
		and ns.num(pos.x) and ns.num(pos.y) then
		mainFrame:ClearAllPoints()
		mainFrame:SetPoint(pos.point, UIParent, pos.relPoint, pos.x, pos.y)
	else
		mainFrame:ClearAllPoints()
		mainFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
	end
end

local function hideTooltip()
	if GameTooltip then GameTooltip:Hide() end
end

local function showRowTooltip(row)
	local entry = row.entry
	if not entry or not GameTooltip then return end
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	GameTooltip:AddLine(classColored(entry))
	GameTooltip:AddLine("被击杀次数：" .. tostring(entry.kills or 0) .. " 次", 1, 1, 1)
	GameTooltip:AddLine("首次记录：" .. timeOrDash(entry.firstSeen), 0.8, 0.8, 0.8)
	GameTooltip:AddLine("最近被击杀：" .. (entry.lastKillAt and timeOrDash(entry.lastKillAt) or "—"), 0.8, 0.8, 0.8)
	GameTooltip:AddLine("地点：" .. (entry.zone or "未知"), 0.8, 0.8, 0.8)
	if entry.manual and (entry.kills or 0) == 0 then
		GameTooltip:AddLine("来源：手动添加", 0.8, 0.8, 0.8)
	end

	local parts = {}
	if entry.className then parts[#parts + 1] = entry.className end
	if entry.levelSkull then
		parts[#parts + 1] = "等级 ??"
	elseif entry.level then
		parts[#parts + 1] = "等级 " .. tostring(entry.level)
	end
	if #parts > 0 then
		GameTooltip:AddLine(table.concat(parts, " · "), 0.8, 0.8, 0.8)
	end
	GameTooltip:Show()
end

local function createRow()
	local row = CreateFrame("Frame", nil, scrollChild)
	row:SetSize(ROW_WIDTH, ROW_STEP - 2)
	row:EnableMouse(true)

	row.bg = row:CreateTexture(nil, "BACKGROUND")
	row.bg:SetAllPoints()
	row.bg:SetColorTexture(0.09, 0.09, 0.11, 0.72)

	row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.name:SetPoint("LEFT", COL.name, 0)
	row.name:SetSize(160, 18)
	row.name:SetJustifyH("LEFT")
	row.name:SetWordWrap(false)

	row.level = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	row.level:SetPoint("LEFT", COL.level, 0)
	row.level:SetSize(36, 18)
	row.level:SetJustifyH("LEFT")

	row.time = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	row.time:SetPoint("LEFT", COL.time, 0)
	row.time:SetSize(138, 18)
	row.time:SetJustifyH("LEFT")

	row.kills = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	row.kills:SetPoint("LEFT", COL.kills, 0)
	row.kills:SetSize(44, 18)
	row.kills:SetJustifyH("LEFT")

	row.zone = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	row.zone:SetPoint("LEFT", COL.zone, 0)
	row.zone:SetSize(160, 18)
	row.zone:SetJustifyH("LEFT")
	row.zone:SetWordWrap(false)

	row.remove = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
	row.remove:SetSize(46, 22)
	row.remove:SetPoint("LEFT", COL.remove, 0)
	row.remove:SetText("移除")
	row.remove:SetScript("OnClick", function()
		local entry = row.entry
		if not entry then return end
		ns.List:Remove(entry.key)
		ns.Radar:Forget(entry.key)
		UI:Refresh()
	end)

	row:SetScript("OnEnter", function(self)
		self.bg:SetColorTexture(0.17, 0.14, 0.10, 0.9)
		showRowTooltip(self)
	end)
	row:SetScript("OnLeave", function(self)
		self.bg:SetColorTexture(0.09, 0.09, 0.11, 0.72)
		hideTooltip()
	end)

	row:Hide()
	return row
end

local function updateRow(row, entry)
	row.entry = entry
	row.name:SetText(classColored(entry))
	row.level:SetText(levelText(entry))
	row.time:SetText(entry.lastKillAt and formatTime(entry.lastKillAt) or "手动添加")
	row.kills:SetText((entry.kills or 0) > 0 and (tostring(entry.kills) .. " 次") or "—")
	row.zone:SetText(entry.zone or "未知")
end

local function ensureRow(index)
	local row = rows[index]
	if not row then
		row = createRow()
		row:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 0, -((index - 1) * ROW_STEP))
		rows[index] = row
	end
	return row
end

local function createMainFrame()
	mainFrame = CreateFrame("Frame", "VendettaForeverFrame", UIParent, "BackdropTemplate")
	mainFrame:SetSize(MAIN_WIDTH, MAIN_HEIGHT)
	mainFrame:SetFrameStrata("HIGH")
	mainFrame:SetMovable(true)
	mainFrame:SetClampedToScreen(true)
	mainFrame:Hide()
	styleBackdrop(mainFrame)

	local header = CreateFrame("Frame", nil, mainFrame)
	header:SetPoint("TOPLEFT", 0, 0)
	header:SetPoint("TOPRIGHT", 0, 0)
	header:SetHeight(56)
	header:EnableMouse(true)
	header:RegisterForDrag("LeftButton")
	header:SetScript("OnDragStart", function()
		mainFrame:StartMoving()
	end)
	header:SetScript("OnDragStop", function()
		mainFrame:StopMovingOrSizing()
		saveMainPosition()
	end)

	local skull = header:CreateTexture(nil, "ARTWORK")
	skull:SetSize(32, 32)
	skull:SetPoint("LEFT", 16, 0)
	skull:SetTexture(ns.SKULL_PATH)

	local title = header:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 56, -8)
	title:SetText("|cffffd100仇人名单|r")

	countLabel = header:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	countLabel:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 1, -2)
	countLabel:SetText("共 0 名仇人 · 自动记录与手动添加")
	countLabel:SetTextColor(0.68, 0.68, 0.68)

	local accent = header:CreateTexture(nil, "BORDER")
	accent:SetPoint("BOTTOMLEFT", 0, 0)
	accent:SetPoint("BOTTOMRIGHT", 0, 0)
	accent:SetHeight(1)
	accent:SetColorTexture(0.55, 0.18, 0.18, 0.8)

	local close = createCloseButton(mainFrame, function() mainFrame:Hide() end)
	close:SetPoint("TOPRIGHT", -10, -10)
	close:SetFrameLevel(header:GetFrameLevel() + 5)

	clearButton = CreateFrame("Button", nil, mainFrame, "UIPanelButtonTemplate")
	clearButton:SetSize(102, 22)
	clearButton:SetPoint("TOPRIGHT", -44, -20)
	clearButton:SetFrameLevel(header:GetFrameLevel() + 5)
	clearButton:SetText("清空名单")
	clearButton:SetScript("OnClick", function()
		if ns.List:Count() == 0 then
			resetClearButton()
			return
		end
		if not clearArmed then
			clearArmed = true
			clearToken = clearToken + 1
			local token = clearToken
			clearButton:SetText("再点一次确认")
			C_Timer.After(3, function()
				if token == clearToken then resetClearButton() end
			end)
			return
		end
		resetClearButton()
		ns.List:Clear()
		ns.Radar:Reset()
		UI:Refresh()
	end)
	clearButton:SetScript("OnEnter", function(self)
		if not GameTooltip then return end
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:AddLine("清空全部仇人记录")
		GameTooltip:AddLine("需要在 3 秒内点击两次确认。", 0.8, 0.8, 0.8)
		GameTooltip:Show()
	end)
	clearButton:SetScript("OnLeave", hideTooltip)

	manualButton = CreateFrame("Button", nil, mainFrame, "UIPanelButtonTemplate")
	manualButton:SetSize(102, 22)
	manualButton:SetPoint("TOPRIGHT", -154, -20)
	manualButton:SetFrameLevel(header:GetFrameLevel() + 5)
	manualButton:SetText("手动添加")
	manualButton:SetScript("OnClick", function()
		UI:ShowManualDialog()
	end)
	manualButton:SetScript("OnEnter", function(self)
		if not GameTooltip then return end
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:AddLine("手动添加仇人")
		GameTooltip:AddLine("输入玩家名字，或从当前目标填入。", 0.8, 0.8, 0.8)
		GameTooltip:Show()
	end)
	manualButton:SetScript("OnLeave", hideTooltip)

	local columns = {
		{ x = COL.name, text = "仇人" },
		{ x = COL.time, text = "最近被击杀" },
		{ x = COL.kills, text = "次数" },
		{ x = COL.zone, text = "地点" },
		{ x = COL.remove, text = "操作" },
	}
	for _, col in ipairs(columns) do
		local label = mainFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		label:SetPoint("TOPLEFT", 14 + col.x, -82)
		label:SetText(col.text)
		label:SetTextColor(0.82, 0.68, 0.40)
	end

	scroll = CreateFrame("ScrollFrame", nil, mainFrame, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 14, -104)
	scroll:SetPoint("BOTTOMRIGHT", -16, 48)
	scroll:EnableMouseWheel(true)
	scroll:SetScript("OnMouseWheel", function(self, delta)
		local current = self:GetVerticalScroll()
		local range = 0
		if self.GetVerticalScrollRange then
			range = self:GetVerticalScrollRange() or 0
		elseif scrollChild then
			range = math.max(0, scrollChild:GetHeight() - self:GetHeight())
		end
		current = current - delta * ROW_STEP * 3
		if current < 0 then current = 0 elseif current > range then current = range end
		self:SetVerticalScroll(current)
	end)

	scrollChild = CreateFrame("Frame", nil, scroll)
	scrollChild:SetSize(628, 10)
	scroll:SetScrollChild(scrollChild)

	emptyLabel = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	emptyLabel:SetPoint("TOP", scrollChild, "TOP", 0, -26)
	emptyLabel:SetWidth(600)
	emptyLabel:SetJustifyH("CENTER")
	emptyLabel:SetText("名单还是空的。\n在野外被敌对阵营玩家击杀后，会自动记录在这里。")
	emptyLabel:SetTextColor(0.62, 0.62, 0.62)
	emptyLabel:Hide()

	local footer = mainFrame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	footer:SetPoint("BOTTOMLEFT", 16, 18)
	footer:SetPoint("BOTTOMRIGHT", -16, 18)
	footer:SetJustifyH("LEFT")
	footer:SetText("提示：需开启敌方姓名板；骷髅仅自己可见。命令：/vf 打开，/vf add 手动添加。")
	footer:SetTextColor(0.55, 0.55, 0.55)

	if UISpecialFrames then
		tinsert(UISpecialFrames, "VendettaForeverFrame")
	end
end

function UI:OpenList()
	self:Init()
	applyMainPosition()
	self:Refresh()
	mainFrame:Show()
	mainFrame:Raise()
end

function UI:CloseList()
	if mainFrame then mainFrame:Hide() end
end

function UI:IsListShown()
	return mainFrame and mainFrame:IsShown() or false
end

function UI:Refresh()
	if not mainFrame then return end
	local entries = ns.List:Sorted()
	local count = #entries

	countLabel:SetText("共 " .. tostring(count) .. " 名仇人 · 自动记录与手动添加")

	if count == 0 then
		emptyLabel:Show()
		resetClearButton()
	else
		emptyLabel:Hide()
	end

	for i = 1, count do
		local row = ensureRow(i)
		updateRow(row, entries[i])
		row:Show()
	end
	for i = count + 1, #rows do
		rows[i]:Hide()
		rows[i].entry = nil
	end

	local contentHeight = math.max(scroll:GetHeight(), count * ROW_STEP)
	scrollChild:SetHeight(contentHeight)

	local current = scroll:GetVerticalScroll()
	local maximum = math.max(0, contentHeight - scroll:GetHeight())
	if current > maximum then scroll:SetVerticalScroll(maximum) end
end

-- ===========================================================================
-- 野外遇见提示
-- ===========================================================================

function UI:GetPromptKeys()
	return promptQueue
end

function UI:ClearPromptQueue()
	for i = 1, #promptQueue do
		local key = promptQueue[i]
		promptSet[key] = nil
		promptEntries[key] = nil
	end
	for i = #promptQueue, 1, -1 do promptQueue[i] = nil end
end

function UI:ResetPrompt()
	self:ClearPromptQueue()
	if promptFrame then promptFrame:Hide() end
end

function UI:HidePrompt()
	if promptFrame then promptFrame:Hide() end
end

local function promptAnswerYes()
	local keys = {}
	for i = 1, #promptQueue do keys[i] = promptQueue[i] end
	UI:ClearPromptQueue()
	if promptFrame then promptFrame:Hide() end
	ns.Radar:AcceptKeys(keys)
end

local function promptAnswerNo()
	if promptFrame then promptFrame:Hide() end
	UI:ClearPromptQueue()
end

local function updatePrompt()
	if not promptFrame then return end
	if #promptQueue == 0 then
		promptFrame:Hide()
		return
	end

	local lines = {}
	local maxLines = 5
	local shown = math.min(#promptQueue, maxLines)
	if #promptQueue > maxLines then shown = maxLines - 1 end

	for i = 1, shown do
		local key = promptQueue[i]
		local entry = ns.db.list[key] or promptEntries[key]
		if entry then
			local kills = entry.kills or 1
			lines[#lines + 1] = "|cffffd100•|r " .. classColored(entry)
				.. "  |cff8a8a8a(第 " .. tostring(kills) .. " 次击杀你)|r"
		end
	end
	if #promptQueue > maxLines then
		lines[#lines + 1] = string.format("|cff999999… 以及另外 %d 名仇人|r",
			#promptQueue - (maxLines - 1))
	end

	local count = math.max(1, #lines)
	local listHeight = count * 20
	promptList:SetHeight(listHeight)
	promptList:SetText(table.concat(lines, "\n"))
	promptFrame:SetHeight(74 + listHeight + 56)
end

function UI:Prompt(entries)
	if not entries or #entries == 0 then return end
	self:Init()
	if not promptFrame then return end

	local added = false
	for i = 1, #entries do
		local entry = entries[i]
		local key = entry and entry.key
		if key and not promptSet[key] then
			promptSet[key] = true
			promptEntries[key] = entry
			promptQueue[#promptQueue + 1] = key
			added = true
		end
	end
	if not added and #promptQueue == 0 then return end

	updatePrompt()
	promptFrame:Show()
	promptFrame:Raise()
end

function UI:RemovePromptKey(key)
	if not key or not promptSet[key] then return end
	for i = #promptQueue, 1, -1 do
		if promptQueue[i] == key then table.remove(promptQueue, i) end
	end
	promptSet[key] = nil
	promptEntries[key] = nil
	if #promptQueue == 0 then
		if promptFrame then promptFrame:Hide() end
	else
		updatePrompt()
	end
end

-- 名单中删除某人时，提示框里也把此人去掉。
function UI:PrunePrompt()
	if #promptQueue == 0 then return end
	local changed = false
	for i = #promptQueue, 1, -1 do
		local key = promptQueue[i]
		if not ns.db.list[key] then
			table.remove(promptQueue, i)
			promptSet[key] = nil
			promptEntries[key] = nil
			changed = true
		end
	end
	if changed then
		if #promptQueue == 0 then
			if promptFrame then promptFrame:Hide() end
		else
			updatePrompt()
		end
	end
end

local function createPromptFrame()
	promptFrame = CreateFrame("Frame", "VendettaForeverPrompt", UIParent, "BackdropTemplate")
	promptFrame:SetSize(430, 160)
	promptFrame:SetPoint("TOP", UIParent, "TOP", 0, -150)
	promptFrame:SetFrameStrata("DIALOG")
	promptFrame:SetFrameLevel(100)
	promptFrame:SetToplevel(true)
	promptFrame:Hide()
	styleBackdrop(promptFrame)

	local skull = promptFrame:CreateTexture(nil, "ARTWORK")
	skull:SetSize(28, 28)
	skull:SetPoint("TOPLEFT", 16, -12)
	skull:SetTexture(ns.SKULL_PATH)

	local title = promptFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("LEFT", skull, "RIGHT", 8, 0)
	title:SetText("|cffff5555野外遭遇仇人|r")

	local close = createCloseButton(promptFrame, promptAnswerNo)
	close:SetPoint("TOPRIGHT", -8, -8)

	promptQuestion = promptFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	promptQuestion:SetPoint("TOPLEFT", 20, -50)
	promptQuestion:SetPoint("TOPRIGHT", -20, -50)
	promptQuestion:SetJustifyH("LEFT")
	promptQuestion:SetText("当前有仇人在附近，是否标记？")
	promptQuestion:SetTextColor(1, 1, 1)

	promptList = promptFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	promptList:SetPoint("TOPLEFT", 24, -76)
	promptList:SetSize(382, 20)
	promptList:SetJustifyH("LEFT")
	promptList:SetJustifyV("TOP")
	promptList:SetSpacing(3)

	local yes = CreateFrame("Button", nil, promptFrame, "UIPanelButtonTemplate")
	yes:SetSize(180, 26)
	yes:SetPoint("BOTTOMLEFT", 22, 16)
	yes:SetText("是，标记骷髅")
	yes:SetScript("OnClick", promptAnswerYes)
	yes:SetScript("OnEnter", function(self)
		if not GameTooltip then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine("标记骷髅")
		GameTooltip:AddLine("在对方姓名板上方显示一个骷髅图标，仅你自己可见。", 0.85, 0.85, 0.85, true)
		GameTooltip:AddLine("无限服不允许插件设置游戏自带的团队标记。", 0.85, 0.85, 0.85, true)
		GameTooltip:Show()
	end)
	yes:SetScript("OnLeave", hideTooltip)

	local no = CreateFrame("Button", nil, promptFrame, "UIPanelButtonTemplate")
	no:SetSize(110, 26)
	no:SetPoint("BOTTOMRIGHT", -22, 16)
	no:SetText("否")
	no:SetScript("OnClick", promptAnswerNo)

	promptFrame:SetScript("OnHide", function()
		UI:ClearPromptQueue()
	end)

	if UISpecialFrames then
		tinsert(UISpecialFrames, "VendettaForeverPrompt")
	end
end

-- ===========================================================================
-- 手动录入
-- ===========================================================================

local function createManualDialog()
	if manualDialog then return end

	manualDialog = CreateFrame("Frame", "VendettaForeverManualDialog", UIParent, "BackdropTemplate")
	manualDialog:SetSize(460, 220)
	manualDialog:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
	manualDialog:SetFrameStrata("DIALOG")
	manualDialog:SetFrameLevel(110)
	manualDialog:SetToplevel(true)
	manualDialog:Hide()
	styleBackdrop(manualDialog)

	local skull = manualDialog:CreateTexture(nil, "ARTWORK")
	skull:SetSize(26, 26)
	skull:SetPoint("TOPLEFT", 16, -12)
	skull:SetTexture(ns.SKULL_PATH)

	local title = manualDialog:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("LEFT", skull, "RIGHT", 8, 0)
	title:SetText("|cffffd100手动添加仇人|r")

	local close = createCloseButton(manualDialog, function() manualDialog:Hide() end)
	close:SetPoint("TOPRIGHT", -8, -8)

	local label = manualDialog:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	label:SetPoint("TOPLEFT", 22, -54)
	label:SetText("玩家名字（名 姓）：")

	manualEditBox = CreateFrame("EditBox", nil, manualDialog, "InputBoxTemplate")
	manualEditBox:SetSize(412, 30)
	manualEditBox:SetPoint("TOPLEFT", 24, -76)
	manualEditBox:SetAutoFocus(false)
	manualEditBox:SetMaxLetters(48)
	manualEditBox:SetScript("OnEnterPressed", function()
		UI:SubmitManualDialog()
	end)
	manualEditBox:SetScript("OnEscapePressed", function()
		manualDialog:Hide()
	end)

	local hint = manualDialog:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	hint:SetPoint("TOPLEFT", 24, -112)
	hint:SetText("例如：名 姓。也可以点下面的“从当前目标填入”。")
	hint:SetTextColor(0.65, 0.65, 0.65)

	local fromTarget = CreateFrame("Button", nil, manualDialog, "UIPanelButtonTemplate")
	fromTarget:SetSize(150, 26)
	fromTarget:SetPoint("BOTTOMLEFT", 24, 16)
	fromTarget:SetText("从当前目标填入")
	fromTarget:SetScript("OnClick", function()
		UI:FillManualFromTarget()
	end)

	local add = CreateFrame("Button", nil, manualDialog, "UIPanelButtonTemplate")
	add:SetSize(80, 26)
	add:SetPoint("BOTTOMRIGHT", -112, 16)
	add:SetText("添加")
	add:SetScript("OnClick", function()
		UI:SubmitManualDialog()
	end)

	local cancel = CreateFrame("Button", nil, manualDialog, "UIPanelButtonTemplate")
	cancel:SetSize(80, 26)
	cancel:SetPoint("BOTTOMRIGHT", -24, 16)
	cancel:SetText("取消")
	cancel:SetScript("OnClick", function()
		manualDialog:Hide()
	end)

	manualDialog:SetScript("OnShow", function()
		manualEditBox:SetText("")
		manualTargetInfo = nil
		manualEditBox:SetFocus()
		manualEditBox:HighlightText()
	end)
	manualDialog:SetScript("OnHide", function()
		manualEditBox:ClearFocus()
		manualEditBox:SetText("")
		manualTargetInfo = nil
	end)

	if UISpecialFrames then
		tinsert(UISpecialFrames, "VendettaForeverManualDialog")
	end
end

function UI:ShowManualDialog()
	self:Init()
	if not manualDialog then return end
	if manualEditBox then manualEditBox:SetText("") end
	manualTargetInfo = nil
	manualDialog:Show()
	manualDialog:Raise()
end

function UI:FillManualFromTarget()
	if not manualEditBox or not manualDialog or not manualDialog:IsShown() then return end
	local ok, isPlayer = ns.try(UnitIsPlayer, "target")
	if not ok or ns.isSecret(isPlayer) or not isPlayer then
		ns.Print("当前目标不是玩家。")
		return
	end
	local info = ns.Radar:ReadUnitInfo("target")
	if not info.name then
		ns.Print("无法读取当前目标的名字。")
		return
	end
	manualTargetInfo = info
	manualEditBox:SetText(ns.FullName(info.name, info.surname))
	manualEditBox:SetFocus()
	manualEditBox:HighlightText()
end

function UI:AddManualName(text, targetInfo, openList)
	local first, surname = ns.SplitName(text)
	if not first then
		ns.Print("请输入玩家名字，例如：名 姓。")
		return nil
	end
	local fullName = ns.FullName(first, surname)
	local info = nil
	if type(targetInfo) == "table" and targetInfo.name
		and string.lower(ns.FullName(targetInfo.name, targetInfo.surname)) == string.lower(fullName) then
		info = targetInfo
	end

	local key, entry, added = ns.List:AddManual(fullName, info)
	if not entry then
		ns.Print("无法添加这个玩家。")
		return nil
	end
	if added then
		ns.Print("已手动添加 " .. ns.ColorName(entry) .. " 到仇人名单。")
	else
		ns.Print(ns.ColorName(entry) .. " 已经在仇人名单里了。")
	end
	if openList then self:OpenList() end
	return entry, added
end

function UI:AddManualByName(name)
	local targetInfo = nil
	local ok, isPlayer = ns.try(UnitIsPlayer, "target")
	if ok and not ns.isSecret(isPlayer) and isPlayer and ns.Radar then
		targetInfo = ns.Radar:ReadUnitInfo("target")
	end
	return self:AddManualName(name, targetInfo, true)
end

function UI:SubmitManualDialog()
	if not manualEditBox or not manualDialog then return end
	local text = ns.CleanText(manualEditBox:GetText(), 48)
	if not text then
		ns.Print("请输入玩家名字，例如：名 姓。")
		manualEditBox:SetFocus()
		return
	end
	local entry = self:AddManualName(text, manualTargetInfo, false)
	if entry then manualDialog:Hide() end
end

-- ===========================================================================
-- 小地图按钮
-- 吸附在小地图外圈；左键打开/关闭仇人名单，左右键拖动都沿小地图边缘跟随鼠标。
-- ===========================================================================

local MINIMAP_BUTTON_SIZE = 31
local MINIMAP_BUTTON_PADDING = 10
local DEFAULT_MINIMAP_ANGLE = 45
local minimapButton

local function normalizeAngle(angle)
	angle = angle % 360
	if angle > 180 then angle = angle - 360 end
	return angle
end

local function savedMinimapAngle()
	local angle = ns.num(ns.db and ns.db.minimapAngle) or DEFAULT_MINIMAP_ANGLE
	return normalizeAngle(angle)
end

function UI:MinimapButtonAngle()
	if minimapButton then return minimapButton.angle or savedMinimapAngle() end
	return savedMinimapAngle()
end

local function minimapRadius()
	local width = ns.num(Minimap and Minimap:GetWidth()) or 140
	local height = ns.num(Minimap and Minimap:GetHeight()) or 140
	return math.max(width, height) / 2 + MINIMAP_BUTTON_PADDING
end

-- 把图标放到小地图边缘的指定角度：0 度在右侧，90 度在上方，180 度在左侧。
function UI:SetMinimapAngle(angle)
	if not minimapButton or not Minimap then return end
	angle = normalizeAngle(ns.num(angle) or savedMinimapAngle())
	local radius = minimapRadius()
	local radians = math.rad(angle)

	minimapButton:ClearAllPoints()
	minimapButton:SetPoint("CENTER", Minimap, "CENTER",
		math.cos(radians) * radius, math.sin(radians) * radius)
	minimapButton.angle = angle
end

function UI:UpdateMinimapButtonPosition()
	if not minimapButton or not Minimap then return end
	self:SetMinimapAngle(savedMinimapAngle())
end

-- 小地图按钮沿用的经典做法：鼠标相对小地图中心的方向就是图标在边缘的角度。
-- 用 Minimap 的有效缩放换算鼠标坐标，保证拖动速度和方向与鼠标一致。
local function cursorAngleFromMinimap()
	if not Minimap then return nil end
	local cursorX, cursorY = GetCursorPosition()
	local centerX, centerY = Minimap:GetCenter()
	if not cursorX or not cursorY or not centerX or not centerY then return nil end
	local scale = Minimap:GetEffectiveScale()
	if not scale or scale <= 0 then return nil end
	cursorX, cursorY = cursorX / scale, cursorY / scale
	return math.deg(math.atan2(cursorY - centerY, cursorX - centerX))
end

local function createMinimapButton()
	if not Minimap then return end

	minimapButton = CreateFrame("Button", "VendettaForeverMinimapButton", Minimap)
	minimapButton:SetSize(MINIMAP_BUTTON_SIZE, MINIMAP_BUTTON_SIZE)
	minimapButton:SetFrameStrata("MEDIUM")
	minimapButton:SetFrameLevel(Minimap:GetFrameLevel() + 8)
	minimapButton:RegisterForClicks("LeftButtonUp")
	minimapButton:RegisterForDrag("LeftButton", "RightButton")

	local background = minimapButton:CreateTexture(nil, "BACKGROUND")
	background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	background:SetSize(20, 20)
	background:SetPoint("TOPLEFT", minimapButton, "TOPLEFT", 7, -5)

	local border = minimapButton:CreateTexture(nil, "OVERLAY")
	border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	border:SetSize(53, 53)
	border:SetPoint("TOPLEFT", minimapButton, "TOPLEFT", 0, 0)

	local icon = minimapButton:CreateTexture(nil, "ARTWORK")
	icon:SetTexture(ns.SKULL_PATH)
	icon:SetSize(20, 20)
	icon:SetPoint("TOPLEFT", minimapButton, "TOPLEFT", 7, -5)
	minimapButton.icon = icon

	minimapButton:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

	minimapButton:SetScript("OnEnter", function(self)
		if not GameTooltip then return end
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:AddLine("仇人名单", 1, 0.82, 0.3)
		GameTooltip:AddLine("左键：打开 / 关闭仇人界面", 1, 1, 1)
		GameTooltip:AddLine("左键或右键拖动：沿小地图边缘移动图标", 0.85, 0.85, 0.85)
		GameTooltip:AddLine("当前仇人：" .. tostring(ns.List:Count()) .. " 名", 0.85, 0.85, 0.85)
		GameTooltip:Show()
	end)
	minimapButton:SetScript("OnLeave", hideTooltip)

	minimapButton:SetScript("OnClick", function(self, mouseButton)
		if mouseButton ~= "LeftButton" then return end
		-- 左键拖动结束时，有些客户端还会补一个 OnClick，这里把它忽略掉。
		if self.wasDragged then
			self.wasDragged = nil
			return
		end
		if UI:IsListShown() then
			UI:CloseList()
		else
			UI:OpenList()
		end
	end)

	minimapButton:SetScript("OnDragStart", function(self)
		self.wasDragged = true
		self.dragging = true
		hideTooltip()

		local function followCursor()
			if not self.dragging then return end
			local angle = cursorAngleFromMinimap()
			if not angle then return end
			UI:SetMinimapAngle(angle)
			if ns.db then ns.db.minimapAngle = angle end
		end
		self:SetScript("OnUpdate", followCursor)
	end)

	minimapButton:SetScript("OnDragStop", function(self)
		self.dragging = false
		self:SetScript("OnUpdate", nil)

		local angle = cursorAngleFromMinimap()
		if angle then
			UI:SetMinimapAngle(angle)
			if ns.db then ns.db.minimapAngle = angle end
		elseif ns.db then
			ns.db.minimapAngle = self.angle or savedMinimapAngle()
		end

		-- 客户端在拖动后若没有触发 OnClick，也要及时清掉防误触标记。
		local button = self
		C_Timer.After(0.05, function()
			button.wasDragged = nil
		end)
	end)

	UI:UpdateMinimapButtonPosition()

	-- 小地图尺寸变化（例如切换编辑模式布局）时重新计算半径。
	local watcher = CreateFrame("Frame")
	watcher:RegisterEvent("PLAYER_ENTERING_WORLD")
	watcher:RegisterEvent("DISPLAY_SIZE_CHANGED")
	watcher:SetScript("OnEvent", function()
		UI:UpdateMinimapButtonPosition()
	end)
end

function UI:Init()
	if initialized then return end
	initialized = true
	createMainFrame()
	createPromptFrame()
	createMinimapButton()
	createManualDialog()
end

-- ===========================================================================
-- 列表刷新
-- ===========================================================================

ns.On("LIST_CHANGED", function()
	if mainFrame and mainFrame:IsShown() then UI:Refresh() end
	if promptFrame then UI:PrunePrompt() end
end)
