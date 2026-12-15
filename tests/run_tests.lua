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
-- Test prompt
-- ===========================================================================

SlashCmdList["VENDETTAFOREVER"]("test")
ok(VendettaForeverPrompt:IsShown(), "test prompt shown")
ok(findChildByText(VendettaForeverPrompt, "测试 玩家", "FontString") ~= nil, "test prompt lists the test name")
M.clearPrint()
findButton(VendettaForeverPrompt, "是，标记骷髅"):Click()
ok(not VendettaForeverPrompt:IsShown(), "test prompt closed")
ok(M.outputContains("测试完成"), "test prompt result message")
ok(ns.List:Count() == 0, "test prompt does not add entries")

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
ok(math.abs(mDistance - 78) < 0.01, "minimap button sits just outside the minimap rim")

minimapButton:Click()
ok(VendettaForeverFrame:IsShown(), "left click on minimap button opens the list")
minimapButton:Click()
ok(not VendettaForeverFrame:IsShown(), "second left click closes the list")

-- Dragging starts from the icon's current position: it must not snap to the cursor.
M.CursorX, M.CursorY = 520, 580 -- near, but not on, the icon's current 45-degree radial line
minimapButton.scripts.OnDragStart(minimapButton, "LeftButton")
local onUpdate = minimapButton:GetScript("OnUpdate")
if onUpdate then onUpdate(minimapButton) end
local _, _, _, jX, jY = minimapButton:GetPoint(1)
ok(math.abs(jX - mX) < 0.01 and math.abs(jY - mY) < 0.01, "drag start keeps the current button position")

-- Left-drag follows the cursor at the same speed and in the same direction.
M.CursorX, M.CursorY = 560, 560 -- cursor moved by (+40, -20)
if onUpdate then onUpdate(minimapButton) end
local _, _, _, dX, dY = minimapButton:GetPoint(1)
ok(math.abs((dX - mX) - 40) < 0.01 and math.abs((dY - mY) + 20) < 0.01,
	"left-drag follows the cursor 1:1 in speed and direction")
minimapButton.scripts.OnDragStop(minimapButton, "LeftButton")
ok(math.abs(ns.db.minimapX - dX) < 0.01 and math.abs(ns.db.minimapY - dY) < 0.01,
	"drag position is saved as coordinates")
local _, _, _, sX, sY = minimapButton:GetPoint(1)
ok(math.abs(sX - dX) < 0.01 and math.abs(sY - dY) < 0.01, "button stays where it was dropped")
minimapButton:Click() -- client may fire OnClick when a drag ends
ok(not VendettaForeverFrame:IsShown(), "left-drag does not accidentally open the list")
minimapButton:Click()
ok(VendettaForeverFrame:IsShown(), "a real left click still opens the list after dragging")
minimapButton:Click()
ok(not VendettaForeverFrame:IsShown(), "the next left click closes the list")
ok(minimapButton:GetScript("OnUpdate") == nil, "drag update handler is removed on stop")

-- Right-drag also follows the cursor 1:1, respecting the minimap scale.
Minimap.effectiveScale = 0.5
M.CursorX, M.CursorY = 560, 560
minimapButton.scripts.OnDragStart(minimapButton, "RightButton")
onUpdate = minimapButton:GetScript("OnUpdate")
M.CursorX, M.CursorY = 540, 570 -- cursor moved by (-20, +10) pixels
if onUpdate then onUpdate(minimapButton) end
minimapButton.scripts.OnDragStop(minimapButton, "RightButton")
local _, _, _, rX, rY = minimapButton:GetPoint(1)
ok(math.abs((rX - sX) + 40) < 0.01 and math.abs((rY - sY) - 20) < 0.01,
	"right-drag follows the cursor at the correct scale")
Minimap.effectiveScale = 1
ok(minimapButton:GetScript("OnUpdate") == nil, "right-drag update handler is removed on stop")
M.advance(0.1)

-- Saved coordinates are reapplied when the display/layout changes.
local savedX, savedY = ns.db.minimapX, ns.db.minimapY
M.fire("DISPLAY_SIZE_CHANGED")
local _, _, _, uX, uY = minimapButton:GetPoint(1)
ok(math.abs(uX - savedX) < 0.01 and math.abs(uY - savedY) < 0.01,
	"saved drag position is restored after a display change")

-- If the client does not send OnClick after a drag, the anti-misclick flag clears itself.
M.CursorX, M.CursorY = 540, 570
minimapButton.scripts.OnDragStart(minimapButton, "LeftButton")
onUpdate = minimapButton:GetScript("OnUpdate")
M.CursorX, M.CursorY = 560, 570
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
