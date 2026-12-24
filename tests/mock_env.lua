-- Minimal WoW API mock for offline tests of VendettaForever.
-- Runs under Lua 5.1 (same language level as the WoW client).

local M = {}
_G.M = M

M.Clock = 1000
M.Time = 1760000000
M.Zone = "荆棘谷"
M.InInstance = false
M.Recap = nil
M.PrintLog = {}
M.SlashLog = {}
M.Timers = {}
M.Units = { player = { exists = true, player = true, enemy = false, dead = false, first = "我", surname = "自己", guid = "Player-1-00000001" } }
M.NamePlates = {}
M.EventFrames = {}

local realPrint = print
M.realPrint = realPrint

function print(...)
	local parts = {}
	for i = 1, select("#", ...) do parts[i] = tostring(select(i, ...)) end
	M.PrintLog[#M.PrintLog + 1] = table.concat(parts, " ")
end

-- Lua 5.1 has no bit library, so provide the two bit operations we need.
bit = {}
function bit.band(a, b)
	local result, bitValue = 0, 1
	while a > 0 and b > 0 do
		if (a % 2 == 1) and (b % 2 == 1) then result = result + bitValue end
		a = math.floor(a / 2)
		b = math.floor(b / 2)
		bitValue = bitValue * 2
	end
	return result
end

UISpecialFrames = {}
SlashCmdList = {}

function tinsert(t, ...)
	return table.insert(t, ...)
end

RAID_CLASS_COLORS = {
	WARRIOR = { r = 0.78, g = 0.61, b = 0.43 },
	MAGE = { r = 0.25, g = 0.78, b = 0.92 },
	ROGUE = { r = 1.00, g = 0.96, b = 0.41 },
}

Constants = {
	CharacterNameSeparatorConsts = { CHARACTERNAME_SURNAME_SEPARATOR = " " },
}

-- ===========================================================================
-- Widgets
-- ===========================================================================

local Widget = {}
Widget.__index = Widget

local function newWidget(kind, parent, template)
	local w = setmetatable({
		kind = kind,
		template = template,
		shown = true,
		scripts = {},
		points = {},
		children = {},
		width = 0,
		height = 0,
		frameLevel = parent and ((parent.frameLevel or 0) + 1) or 0,
		frameStrata = "MEDIUM",
		verticalScroll = 0,
		text = "",
		isForbidden = false,
	}, Widget)
	w.parent = parent
	if parent and parent.children then
		parent.children[#parent.children + 1] = w
	end
	return w
end

function Widget:SetParent(parent)
	if self.parent and self.parent.children then
		for i = #self.parent.children, 1, -1 do
			if self.parent.children[i] == self then table.remove(self.parent.children, i) end
		end
	end
	self.parent = parent
	if parent and parent.children then parent.children[#parent.children + 1] = self end
end

function Widget:GetParent() return self.parent end
function Widget:SetSize(w, h) self.width, self.height = w or 0, h or 0 end
function Widget:GetSize() return self.width, self.height end
function Widget:SetWidth(w) self.width = w end
function Widget:SetHeight(h) self.height = h end
function Widget:GetWidth() return self.width end
function Widget:GetHeight() return self.height end
function Widget:SetAlpha(a) self.alpha = a end
function Widget:GetCenter()
	if self.centerX and self.centerY then return self.centerX, self.centerY end
	return (self.width or 0) / 2, (self.height or 0) / 2
end
function Widget:GetEffectiveScale() return self.effectiveScale or 1 end
function Widget:SetFrameStrata(s) self.frameStrata = s end
function Widget:GetFrameStrata() return self.frameStrata end
function Widget:SetFrameLevel(level) self.frameLevel = level end
function Widget:GetFrameLevel() return self.frameLevel end
function Widget:SetToplevel(v) self.toplevel = v end
function Widget:SetMovable(v) self.movable = v end
function Widget:SetClampedToScreen(v) self.clamped = v end
function Widget:EnableMouse(v) self.mouseEnabled = v end
function Widget:EnableMouseWheel(v) self.wheelEnabled = v end
function Widget:RegisterForDrag(...) self.dragButtons = { ... } end
function Widget:RegisterForClicks(...) self.clickButtons = { ... } end
function Widget:StartMoving() self.moving = true end
function Widget:StopMovingOrSizing() self.moving = false end
function Widget:Raise() end
function Widget:IsForbidden() return self.isForbidden == true end

function Widget:SetPoint(point, a, b, c, d)
	local relTo, relPoint, x, y
	if type(a) == "number" then
		relTo, relPoint, x, y = UIParent, point, a, b
	elseif a ~= nil and type(a) ~= "string" then
		relTo = a
		if type(b) == "number" then
			relPoint, x, y = point, b, c
		else
			relPoint, x, y = b or point, c or 0, d or 0
		end
	else
		relTo, relPoint, x, y = UIParent, point, 0, 0
	end
	self.points[#self.points + 1] = { point, relTo, relPoint, x or 0, y or 0 }
end

function Widget:ClearAllPoints() self.points = {} end
function Widget:GetPoint(index)
	local p = self.points[index or 1]
	if p then return p[1], p[2], p[3], p[4], p[5] end
	return nil
end
function Widget:SetAllPoints(relativeTo)
	local rel = relativeTo or self.parent
	self:SetPoint("TOPLEFT", rel, "TOPLEFT", 0, 0)
	self:SetPoint("BOTTOMRIGHT", rel, "BOTTOMRIGHT", 0, 0)
end

function Widget:SetScript(name, fn) self.scripts[name] = fn end
function Widget:GetScript(name) return self.scripts[name] end
function Widget:Show()
	if self.shown then return end
	self.shown = true
	if self.scripts.OnShow then self.scripts.OnShow(self) end
end
function Widget:Hide()
	if not self.shown then return end
	self.shown = false
	if self.scripts.OnHide then self.scripts.OnHide(self) end
end
function Widget:IsShown() return self.shown end
function Widget:SetShown(v)
	if v then self:Show() else self:Hide() end
end

function Widget:RegisterEvent(event)
	M.EventFrames[event] = M.EventFrames[event] or {}
	M.EventFrames[event][#M.EventFrames[event] + 1] = self
end
function Widget:UnregisterEvent() end

function Widget:SetText(text) self.text = text end
function Widget:GetText() return self.text end
function Widget:SetAutoFocus(v) self.autoFocus = v end
function Widget:SetMaxLetters(n) self.maxLetters = n end
function Widget:SetFocus() self.focused = true end
function Widget:ClearFocus() self.focused = false end
function Widget:HighlightText() self.highlighted = true end
function Widget:SetTextColor(r, g, b, a) self.textColor = { r, g, b, a } end
function Widget:SetJustifyH(v) self.justifyH = v end
function Widget:SetJustifyV(v) self.justifyV = v end
function Widget:SetSpacing(v) self.spacing = v end
function Widget:SetWordWrap(v) self.wordWrap = v end
function Widget:SetTexture(path) self.texture = path end
function Widget:SetColorTexture(r, g, b, a) self.color = { r, g, b, a } end
function Widget:SetVertexColor(r, g, b, a) self.vertexColor = { r, g, b, a } end
function Widget:SetHighlightTexture(path) self.highlight = path end
function Widget:SetBackdrop(backdrop) self.backdrop = backdrop end
function Widget:SetBackdropColor(r, g, b, a) self.backdropColor = { r, g, b, a } end
function Widget:SetBackdropBorderColor(r, g, b, a) self.backdropBorderColor = { r, g, b, a } end

function Widget:CreateTexture(name, layer)
	local t = newWidget("Texture", self)
	t.name, t.layer = name, layer
	return t
end

function Widget:CreateFontString(name, layer, font)
	local f = newWidget("FontString", self)
	f.name, f.layer, f.font = name, layer, font
	return f
end

function Widget:SetScrollChild(child)
	self.scrollChild = child
	if child then child:SetParent(self) end
end
function Widget:GetVerticalScroll() return self.verticalScroll or 0 end
function Widget:SetVerticalScroll(v)
	if v < 0 then v = 0 end
	self.verticalScroll = v
end
function Widget:GetVerticalScrollRange() return 0 end

function Widget:Click()
	if self.scripts.OnClick then
		self.scripts.OnClick(self, "LeftButton")
	end
end

function Widget:GetValue() return self.text end

local UIParentWidget = newWidget("Frame", nil)
UIParentWidget.shown = true
_G.UIParent = UIParentWidget

function CreateFrame(frameType, name, parent, template)
	local f = newWidget(frameType, parent or UIParent, template)
	f.creationName = name
	if name then _G[name] = f end
	return f
end

-- Minimap used by the minimap button.
_G.Minimap = CreateFrame("Frame", "Minimap", UIParent)
Minimap:SetSize(140, 140)
Minimap.centerX, Minimap.centerY = 500, 500

-- Tooltip
local tooltip = newWidget("GameTooltip", UIParent)
tooltip.lines = {}
function tooltip:SetOwner(owner, anchor) self.owner, self.anchor = owner, anchor end
function tooltip:AddLine(text, r, g, b, wrap) self.lines[#self.lines + 1] = text end
function tooltip:Show() self.lines = {} end
function tooltip:Hide() end
_G.GameTooltip = tooltip

-- ===========================================================================
-- WoW API
-- ===========================================================================

function time() return M.Time end
function GetTime() return M.Clock end

function date(fmt, ts)
	return os.date(fmt, ts or M.Time)
end

function GetRealZoneText() return M.Zone end
function GetZoneText() return M.Zone end
function GetSubZoneText() return "" end
function IsInInstance() return M.InInstance, M.InInstance and "party" or "none" end
function InCombatLockdown() return false end
function GetCursorPosition() return M.CursorX or 500, M.CursorY or 500 end

function C_DeathRecap_GetRecapEvents() return M.Recap end
C_DeathRecap = { GetRecapEvents = C_DeathRecap_GetRecapEvents }

C_NamePlate = {}
function C_NamePlate.GetNamePlateForUnit(unit) return M.NamePlates[unit] end
function C_NamePlate.GetNamePlates()
	local t = {}
	for _, plate in pairs(M.NamePlates) do t[#t + 1] = { namePlateUnitToken = nil, plate = plate } end
	return t
end

C_Timer = {}
function C_Timer.After(delay, fn)
	local timer = { due = M.Clock + (delay or 0), fn = fn }
	M.Timers[#M.Timers + 1] = timer
	return timer
end
function C_Timer.NewTicker(interval, fn)
	local timer = { due = M.Clock + interval, fn = fn, interval = interval, repeating = true, cancelled = false }
	function timer:Cancel() self.cancelled = true end
	M.Timers[#M.Timers + 1] = timer
	return timer
end

function M.advance(seconds)
	local target = M.Clock + seconds
	local guard = 0
	while true do
		guard = guard + 1
		if guard > 200000 then error("timer loop") end
		local best, bestIndex
		for i, timer in ipairs(M.Timers) do
			if not timer.cancelled and timer.due <= target then
				if not best or timer.due < best.due then
					best, bestIndex = timer, i
				end
			end
		end
		if not best then break end
		M.Clock = best.due
		if best.repeating then
			best.due = best.due + best.interval
		else
			table.remove(M.Timers, bestIndex)
		end
		best.fn()
	end
	M.Clock = target
end

function UnitExists(unit) return M.Units[unit] ~= nil and M.Units[unit].exists == true end
function UnitIsPlayer(unit) return M.Units[unit] ~= nil and M.Units[unit].player == true end
function UnitCanAttack(attacker, target)
	if attacker ~= "player" then return false end
	local u = M.Units[target]
	return u ~= nil and u.enemy == true
end
function UnitIsEnemy(attacker, target)
	return UnitCanAttack(attacker, target)
end
function UnitIsDead(unit) return M.Units[unit] ~= nil and M.Units[unit].dead == true end
function UnitIsDeadOrGhost(unit) return UnitIsDead(unit) end
function UnitGUID(unit)
	local u = M.Units[unit]
	return u and u.guid or nil
end
function UnitNameUnmodified(unit)
	local u = M.Units[unit]
	if not u then return nil end
	return u.first, u.surname
end
UnitName = UnitNameUnmodified
function UnitLevel(unit)
	local u = M.Units[unit]
	return u and u.level or 0
end
function UnitClass(unit)
	local u = M.Units[unit]
	if not u then return nil end
	return u.className or "战士", u.className or "战士", u.classFile or "WARRIOR"
end

-- ===========================================================================
-- Test helpers
-- ===========================================================================

function M.setUnit(unit, info)
	M.Units[unit] = info
end

function M.addPlate(unit, forbidden)
	local plate = CreateFrame("Frame", nil, UIParent)
	plate.isForbidden = forbidden == true
	M.NamePlates[unit] = plate
	return plate
end

function M.removePlate(unit, vanish)
	M.NamePlates[unit] = nil
	if vanish and M.Units[unit] then M.Units[unit].exists = false end
end

function M.fire(event, ...)
	local list = M.EventFrames[event]
	if not list then return end
	for i = 1, #list do
		local frame = list[i]
		local fn = frame.scripts and frame.scripts.OnEvent
		if fn then fn(frame, event, ...) end
	end
end

function M.clearPrint()
	for i = #M.PrintLog, 1, -1 do M.PrintLog[i] = nil end
end

function M.outputContains(text)
	for _, line in ipairs(M.PrintLog) do
		if string.find(line, text, 1, true) then return true end
	end
	return false
end
