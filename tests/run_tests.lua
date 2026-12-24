-- Offline behavior tests for VendettaForever, using tests/mock_env.lua.

dofile("tests/mock_env.lua")

local M = _G.M
local ns = {}
local Chunk = assert(loadfile("VendettaForever/Core.lua"))
Chunk("VendettaForever", ns)
Chunk = assert(loadfile("VendettaForever/UI.lua"))
Chunk("VendettaForever", ns)
Chunk = assert(loadfile("VendettaForever/Main.lua"))
Chunk("VendettaForever", ns)

local passed = 0
local function ok(condition, message)
	passed = passed + 1
	if not condition then error("FAILED: " .. message, 2) end
end

local function findChildByText(root, text, kind, depth)
	depth = depth or 0
	if depth > 30 then return nil end
	for _, child in ipairs(root.children or {}) do
		if (not kind or child.kind == kind) and child.text
			and string.find(tostring(child.text), text, 1, true) then
			return child
		end
		local found = findChildByText(child, text, kind, depth + 1)
		if found then return found end
	end
	return nil
end

local function findButton(root, text)
	return findChildByText(root, text, "Button")
end

local function findChildByKind(root, kind, depth)
	depth = depth or 0
	if depth > 30 then return nil end
	for _, child in ipairs(root.children or {}) do
		if child.kind == kind then return child end
		local found = findChildByKind(child, kind, depth + 1)
		if found then return found end
	end
	return nil
end

local function findMarker(plate)
	for _, child in ipairs(plate.children or {}) do
		if child.kind == "Frame" then
			for _, grandchild in ipairs(child.children or {}) do
				if grandchild.kind == "Texture" and grandchild.texture == ns.SKULL_PATH then
					return child
				end
			end
		end
	end
	return nil
end

local function makeEnemy(first, surname, guid, className, classFile)
	return {
		exists = true, player = true, enemy = true, dead = false,
		first = first, surname = surname, guid = guid,
		level = 80, className = className, classFile = classFile,
	}
end

local function deathRecap(source, timestamp)
	return {
		{
			timestamp = timestamp or (M.Time + 0.1),
			hideCaster = false,
			sourceGUID = source.guid,
			sourceName = source.sourceName or (source.first .. " " .. source.surname),
			sourceFlags = source.flags or 0x00000440,
			destGUID = "Player-1-00000001",
			destName = "我 自己",
			spellId = 133,
			spellName = "火球术",
			amount = 1500,
			overkill = 200,
		},
	}
end

local function addLog(text)
	M.PrintLog[#M.PrintLog + 1] = text
end

-- ===========================================================================
-- Load
-- ===========================================================================

M.fire("ADDON_LOADED", "VendettaForever")
M.advance(0.5)
ok(M.outputContains("已加载。当前仇人 0 名"), "load message")
ok(ns.List:Count() == 0, "empty list at load")

SlashCmdList["VENDETTAFOREVER"]("")
ok(VendettaForeverFrame:IsShown(), "slash opens list")
VendettaForeverFrame:Hide()

-- ===========================================================================
-- Death in the open world to an enemy player
-- ===========================================================================

local enemy = makeEnemy("坏蛋", "杀手", "Player-1-00000002", "法师", "MAGE")
M.setUnit("target", enemy) -- resolves class/level during recap processing
M.Recap = deathRecap(enemy)

M.Units.player.dead = true
M.fire("PLAYER_DEAD")
M.fire("PLAYER_DEAD") -- Forever beta can fire this twice
M.advance(1.2)

ok(ns.List:Count() == 1, "one enemy recorded")
local entry = ns.List:Sorted()[1]
ok(entry.name == "坏蛋" and entry.surname == "杀手", "killer name recorded")
ok(entry.kills == 1, "kill count is 1")
ok(entry.guid == "Player-1-00000002", "killer GUID recorded")
ok(entry.className == "法师" and entry.level == 80, "class and level recorded from target")
ok(entry.lastKillAt and entry.lastKillAt > 0, "kill time recorded")
ok(entry.zone == "荆棘谷", "zone recorded")
ok(M.outputContains("记入仇人名单"), "record message")
local key = entry.key

M.Units.target = nil
ns.Deaths.ProcessNow()
ok(ns.List:Count() == 1 and entry.kills == 1, "same death recap is not counted twice")

-- ===========================================================================
-- Respawn; the foe appears again
-- ===========================================================================

M.Units.player.dead = false
M.setUnit("nameplate1", makeEnemy("坏蛋", "杀手", "Player-1-00000002", "法师", "MAGE"))
local plate = M.addPlate("nameplate1")
M.advance(0.5)

ok(VendettaForeverPrompt:IsShown(), "prompt shown when a foe is nearby")
ok(findChildByText(VendettaForeverPrompt, "当前有仇人在附近，是否标记？", "FontString"),
	"prompt asks the required question")
local listText = findChildByText(VendettaForeverPrompt, "坏蛋 杀手", "FontString")
ok(listText ~= nil, "prompt lists the foe")
ok(string.find(listText.text, "第 1 次击杀你", 1, true) ~= nil, "prompt shows the kill count")
ok(findButton(VendettaForeverPrompt, "是，标记骷髅") ~= nil, "yes button exists")
ok(findButton(VendettaForeverPrompt, "否") ~= nil, "no button exists")

M.clearPrint()
findButton(VendettaForeverPrompt, "是，标记骷髅"):Click()
ok(not VendettaForeverPrompt:IsShown(), "prompt closes after yes")
ok(ns.Radar:IsMarked(key), "foe is marked after yes")
ok(M.outputContains("已标记骷髅"), "mark message")
local marker = findMarker(plate)
ok(marker ~= nil, "skull frame parented to the nameplate")
ok(marker and marker:IsShown(), "skull shown")
ok(marker and marker.parent == plate, "skull parented to the actual plate")

M.advance(1.2)
ok(not VendettaForeverPrompt:IsShown(), "no repeated prompt while the foe stays nearby")

-- ===========================================================================
-- Foe leaves for a short time, returns with the skull kept
-- ===========================================================================

M.removePlate("nameplate1", true)
M.advance(3.2)
ok(not marker:IsShown(), "skull hidden when the foe is gone")
ok(ns.Radar:GetNearbyCount() == 0, "foe no longer nearby")

M.setUnit("nameplate1", makeEnemy("坏蛋", "杀手", "Player-1-00000002", "法师", "MAGE"))
plate = M.addPlate("nameplate1")
M.advance(0.5)
ok(not VendettaForeverPrompt:IsShown(), "no prompt for a quick return")
ok(marker:IsShown(), "skull is restored on a quick return")
ok(marker.parent == plate, "skull reattached to a new plate")

-- ===========================================================================
-- Foe is gone over 30 seconds; next encounter prompts again
-- ===========================================================================

M.removePlate("nameplate1", true)
M.advance(31)
ok(not ns.Radar:IsMarked(key), "mark state cleared after 30 seconds away")

M.setUnit("nameplate1", makeEnemy("坏蛋", "杀手", "Player-1-00000002", "法师", "MAGE"))
plate = M.addPlate("nameplate1")
M.advance(0.5)
ok(VendettaForeverPrompt:IsShown(), "prompt appears again after a long absence")

findButton(VendettaForeverPrompt, "否"):Click()
ok(not VendettaForeverPrompt:IsShown(), "prompt closes after no")
M.advance(1.5)
ok(not VendettaForeverPrompt:IsShown(), "no prompt spam while still nearby")
ok(not ns.Radar:IsMarked(key), "declining does not mark")

-- Leave and return within 30 seconds: still no prompt until the 30s window passes.
M.removePlate("nameplate1", true)
M.advance(3.1)
M.setUnit("nameplate1", makeEnemy("坏蛋", "杀手", "Player-1-00000002", "法师", "MAGE"))
M.addPlate("nameplate1")
M.advance(0.5)
ok(not VendettaForeverPrompt:IsShown(), "declined foe does not prompt again within 30 seconds")

-- ===========================================================================
-- Non-player killer is not recorded
-- ===========================================================================

M.Units.player.dead = true
M.Recap = {
	{
		timestamp = M.Time + 5,
		hideCaster = false,
		sourceGUID = "Creature-0-1234-0-0-12345-0000000001",
		sourceName = "荆棘谷猛虎",
		sourceFlags = 0x00000800,
		spellId = 6603,
		spellName = "攻击",
		amount = 900,
	},
}
M.fire("PLAYER_DEAD")
M.advance(1.2)
ok(ns.List:Count() == 1, "mob kill is not recorded")
ok(entry.kills == 1, "mob kill does not change the count")
M.Units.player.dead = false
M.advance(0.4)

-- Pet last hit with an enemy player earlier in the recap is also not recorded.
M.Units.player.dead = true
M.Recap = {
	{
		timestamp = M.Time + 8,
		hideCaster = false,
		sourceGUID = "Pet-0-1234-0-0-999-0000000001",
		sourceName = "黑狼",
		sourceFlags = 0x00001000,
		spellId = 6603,
		spellName = "攻击",
		amount = 500,
	},
	{
		timestamp = M.Time + 7.5,
		hideCaster = false,
		sourceGUID = "Player-1-00000003",
		sourceName = "另一个人 玩家",
		sourceFlags = 0x00000440,
		spellId = 133,
		spellName = "火球术",
		amount = 300,
	},
}
M.fire("PLAYER_DEAD")
M.advance(1.2)
ok(ns.List:Count() == 1, "pet last hit is not misattributed to a player")
M.Units.player.dead = false
M.advance(0.4)

-- ===========================================================================
-- Death and alerts inside an instance are ignored
-- ===========================================================================

M.InInstance = true
local instanceEnemy = makeEnemy("副本", "杀手", "Player-1-00000004", "潜行者", "ROGUE")
M.Recap = deathRecap(instanceEnemy)
M.Units.player.dead = true
M.fire("PLAYER_DEAD")
M.advance(1.2)
ok(ns.List:Count() == 1, "instance death is not recorded")
M.Units.player.dead = false

-- Put the old foe back while inside an instance: no prompt.
M.setUnit("nameplate1", makeEnemy("坏蛋", "杀手", "Player-1-00000002", "法师", "MAGE"))
M.addPlate("nameplate1")
M.advance(0.5)
ok(not VendettaForeverPrompt:IsShown(), "no prompt inside an instance")
M.InInstance = false
M.advance(0.5)

-- ===========================================================================
-- List UI and removal
-- ===========================================================================

M.removePlate("nameplate1", true)
M.advance(0.5)
SlashCmdList["VENDETTAFOREVER"]("")
ok(VendettaForeverFrame:IsShown(), "list opens")
ok(findChildByText(VendettaForeverFrame, "坏蛋 杀手", "FontString") ~= nil, "list shows the foe")
ok(findChildByText(VendettaForeverFrame, "共 1 名仇人", "FontString") ~= nil, "list shows count")

M.clearPrint()
local removeButton = findButton(VendettaForeverFrame, "移除")
ok(removeButton ~= nil, "remove button exists")
removeButton:Click()
ok(ns.List:Count() == 0, "removing the row deletes the foe")
ok(findChildByText(VendettaForeverFrame, "名单还是空的", "FontString") ~= nil, "empty-state text shown")
ok(findChildByText(VendettaForeverFrame, "共 0 名仇人", "FontString") ~= nil, "count updates")
VendettaForeverFrame:Hide()

-- ===========================================================================
-- Manual entry
-- ===========================================================================

SlashCmdList["VENDETTAFOREVER"]("")
ok(VendettaForeverFrame:IsShown(), "list opens for manual entry")
local manualButton = findButton(VendettaForeverFrame, "手动添加")
ok(manualButton ~= nil, "manual add button exists")
manualButton:Click()
ok(VendettaForeverManualDialog:IsShown(), "manual add dialog opens")
local editBox = findChildByKind(VendettaForeverManualDialog, "EditBox")
ok(editBox ~= nil, "manual add edit box exists")
local targetPlayer = makeEnemy("目标", "玩家", "Player-1-00000005", "法师", "MAGE")
M.setUnit("target", targetPlayer)
findButton(VendettaForeverManualDialog, "从当前目标填入"):Click()
ok(editBox:GetText() == "目标 玩家", "manual dialog fills the current target name")
M.Units.target = nil
editBox:SetText("手动 玩家")
findButton(VendettaForeverManualDialog, "添加"):Click()
ok(not VendettaForeverManualDialog:IsShown(), "manual add dialog closes after adding")
ok(ns.List:Count() == 1, "manual entry added")
local manualEntry = ns.List:Sorted()[1]
ok(manualEntry.name == "手动" and manualEntry.surname == "玩家", "manual entry keeps the typed name")
ok((manualEntry.kills or 0) == 0 and manualEntry.lastKillAt == nil and manualEntry.manual == true,
	"manual entry does not fake a kill")
ok(findChildByText(VendettaForeverFrame, "手动 玩家", "FontString") ~= nil, "manual entry appears in the list")
ok(findChildByText(VendettaForeverFrame, "手动添加", "FontString") ~= nil, "manual entry shows its source")

manualButton:Click()
editBox = findChildByKind(VendettaForeverManualDialog, "EditBox")
ok(editBox:GetText() == "", "manual dialog starts empty on reopen")
ok(editBox.scripts.OnEnterPressed ~= nil, "manual dialog handles Enter")
ok(editBox.scripts.OnEscapePressed ~= nil, "manual dialog handles Escape")
editBox:SetText("手动 玩家")
findButton(VendettaForeverManualDialog, "添加"):Click()
ok(ns.List:Count() == 1, "manual entry is not duplicated")

M.clearPrint()
SlashCmdList["VENDETTAFOREVER"]("add 命令 添加")
ok(ns.List:Count() == 2, "/vf add adds another entry")
ok(M.outputContains("已手动添加"), "/vf add reports success")
ok(VendettaForeverFrame:IsShown(), "/vf add opens the list")
ok(findChildByText(VendettaForeverFrame, "命令 添加", "FontString") ~= nil, "slash-added entry appears in the list")
VendettaForeverFrame:Hide()

-- ===========================================================================
-- Removed /vf test command and unknown subcommands
-- ===========================================================================

M.clearPrint()
SlashCmdList["VENDETTAFOREVER"]("test")
ok(not VendettaForeverPrompt:IsShown(), "/vf test no longer opens a test prompt")
ok(not VendettaForeverFrame:IsShown(), "/vf test no longer opens the list instead")
ok(M.outputContains("未知命令"), "/vf test reports an unknown command")
SlashCmdList["VENDETTAFOREVER"]("help")
ok(M.outputContains("/vf help"), "/vf help still works")

-- ===========================================================================
-- Minimap button
-- ===========================================================================

local minimapButton = VendettaForeverMinimapButton
ok(minimapButton ~= nil, "minimap button exists")
ok(minimapButton and minimapButton:IsShown(), "minimap button is shown")
ok(minimapButton and minimapButton.parent == Minimap, "minimap button is parented to Minimap")
ok(minimapButton and minimapButton.icon and minimapButton.icon.texture == ns.SKULL_PATH,
	"minimap button uses the skull icon")

local mPoint, mRelTo, mRelPoint, mX, mY = minimapButton:GetPoint(1)
ok(mPoint == "CENTER" and mRelTo == Minimap and mRelPoint == "CENTER",
	"minimap button is anchored around the minimap center")
ok(mX > 0 and mY > 0, "default minimap button is at the upper-right")
local mDistance = math.sqrt(mX * mX + mY * mY)
ok(math.abs(mDistance - 80) < 0.01, "minimap button sits just outside the minimap rim")

minimapButton:Click()
ok(VendettaForeverFrame:IsShown(), "left click on minimap button opens the list")
minimapButton:Click()
ok(not VendettaForeverFrame:IsShown(), "second left click closes the list")

-- The icon sits on the minimap rim; pressing it without moving does not jump.
M.CursorX, M.CursorY = Minimap.centerX + mX, Minimap.centerY + mY
minimapButton.scripts.OnDragStart(minimapButton, "LeftButton")
local onUpdate = minimapButton:GetScript("OnUpdate")
if onUpdate then onUpdate(minimapButton) end
local _, _, _, jX, jY = minimapButton:GetPoint(1)
ok(math.abs(jX - mX) < 0.01 and math.abs(jY - mY) < 0.01,
	"drag start keeps the current button position on the rim")

-- Moving the cursor around the minimap moves the icon around the rim, staying on the edge.
M.CursorX, M.CursorY = 500, 580 -- directly above the minimap center
if onUpdate then onUpdate(minimapButton) end
local _, _, _, dX, dY = minimapButton:GetPoint(1)
ok(math.abs(dX) < 0.01 and math.abs(dY - 80) < 0.01, "left-drag moves the icon to the top of the rim")
ok(math.abs(math.sqrt(dX * dX + dY * dY) - 80) < 0.01, "icon stays on the minimap rim while dragging")
minimapButton.scripts.OnDragStop(minimapButton, "LeftButton")
ok(math.abs(ns.db.minimapAngle - 90) < 0.01, "drag saves the new angle on the minimap rim")
ok(ns.db.minimapX == nil and ns.db.minimapY == nil, "position is stored as an angle, not a free coordinate")
local _, _, _, sX, sY = minimapButton:GetPoint(1)
ok(math.abs(sX - dX) < 0.01 and math.abs(sY - dY) < 0.01, "button stays where it was dropped on the rim")
minimapButton:Click() -- client may fire OnClick when a drag ends
ok(not VendettaForeverFrame:IsShown(), "left-drag does not accidentally open the list")
minimapButton:Click()
ok(VendettaForeverFrame:IsShown(), "a real left click still opens the list after dragging")
minimapButton:Click()
ok(not VendettaForeverFrame:IsShown(), "the next left click closes the list")
ok(minimapButton:GetScript("OnUpdate") == nil, "drag update handler is removed on stop")

-- Left-drag from the top around to the bottom still stays on the rim.
M.CursorX, M.CursorY = 500, 580
minimapButton.scripts.OnDragStart(minimapButton, "LeftButton")
onUpdate = minimapButton:GetScript("OnUpdate")
M.CursorX, M.CursorY = 500, 420 -- directly below the minimap center
if onUpdate then onUpdate(minimapButton) end
minimapButton.scripts.OnDragStop(minimapButton, "LeftButton")
local _, _, _, rX, rY = minimapButton:GetPoint(1)
ok(math.abs(rX) < 0.01 and math.abs(rY + 80) < 0.01, "left-drag to the bottom keeps the 80-unit radius")
ok(math.abs(ns.db.minimapAngle + 90) < 0.01, "angle -90 is saved for the bottom of the rim")
M.advance(0.1)

-- Right-drag uses the minimap's effective scale when converting cursor coordinates.
Minimap.effectiveScale = 0.5
M.CursorX, M.CursorY = 500, 420
minimapButton.scripts.OnDragStart(minimapButton, "RightButton")
onUpdate = minimapButton:GetScript("OnUpdate")
M.CursorX, M.CursorY = 530, 250 -- /0.5 = (1060, 500), i.e. due right of the minimap center
if onUpdate then onUpdate(minimapButton) end
minimapButton.scripts.OnDragStop(minimapButton, "RightButton")
local _, _, _, qX, qY = minimapButton:GetPoint(1)
ok(math.abs(qX - 80) < 0.01 and math.abs(qY) < 0.01,
	"right-drag respects the minimap scale and stays on the rim")
ok(math.abs(ns.db.minimapAngle) < 0.01, "right-drag saves angle 0")
Minimap.effectiveScale = 1
ok(minimapButton:GetScript("OnUpdate") == nil, "right-drag update handler is removed on stop")
M.advance(0.1)

-- The saved angle is reapplied when the display/layout changes.
M.fire("DISPLAY_SIZE_CHANGED")
local _, _, _, uX, uY = minimapButton:GetPoint(1)
ok(math.abs(uX - 80) < 0.01 and math.abs(uY) < 0.01,
	"saved rim position is restored after a display change")

-- If the client does not send OnClick after a drag, the anti-misclick flag clears itself.
M.CursorX, M.CursorY = 580, 500
minimapButton.scripts.OnDragStart(minimapButton, "LeftButton")
onUpdate = minimapButton:GetScript("OnUpdate")
M.CursorX, M.CursorY = 500, 420
if onUpdate then onUpdate(minimapButton) end
minimapButton.scripts.OnDragStop(minimapButton, "LeftButton")
ok(minimapButton.wasDragged == true, "drag flag is set after a drag")
M.advance(0.1)
ok(minimapButton.wasDragged == nil, "drag flag clears shortly after the drag stops")
minimapButton:Click()
ok(VendettaForeverFrame:IsShown(), "click after the drag flag clears opens the list")
minimapButton:Click()
ok(not VendettaForeverFrame:IsShown(), "list closes again")
M.CursorX, M.CursorY = 500, 500

-- ===========================================================================
-- Summary
-- ===========================================================================

M.realPrint("ALL TESTS PASSED (" .. tostring(passed) .. " checks)")
