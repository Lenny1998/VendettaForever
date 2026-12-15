--[[--------------------------------------------------------------------------
    VendettaForever - Main
    事件入口、斜杠命令与加载流程。
--------------------------------------------------------------------------]]

local ADDON, ns = ...

local function trim(s)
	s = s or ""
	s = string.gsub(s, "^%s+", "")
	s = string.gsub(s, "%s+$", "")
	return s
end

local function printHelp()
	ns.Print("命令：")
	ns.Print("  /vf        打开仇人名单")
	ns.Print("  /vf test   弹出一个测试提示（不会真的标记）")
	ns.Print("  /vf help   显示本帮助")
end

-- 附近提示依赖敌方姓名板；如果姓名板只在战斗中显示，平时就看不到仇人。
local function nameplatesNotAlwaysOn()
	if type(C_CVar) ~= "table" or type(C_CVar.GetCVar) ~= "function" then return false end
	local ok1, enemies = pcall(C_CVar.GetCVar, "nameplateShowEnemies")
	local ok2, always = pcall(C_CVar.GetCVar, "nameplateShowAll")
	if not ok1 or not ok2 then return false end
	if enemies ~= nil and tostring(enemies) ~= "1" then return true end
	if always ~= nil and tostring(always) ~= "1" then return true end
	return false
end

SLASH_VENDETTAFOREVER1 = "/vf"
SLASH_VENDETTAFOREVER2 = "/vendettaforever"
SlashCmdList["VENDETTAFOREVER"] = function(msg)
	local command = string.lower(trim(msg))
	if command == "test" then
		ns.UI:ShowTestPrompt()
		ns.Print("已弹出测试提示。实际游戏中，仇人靠近时也会这样提示。")
	elseif command == "help" or command == "?" then
		printHelp()
	else
		ns.UI:OpenList()
	end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_DEAD")
frame:SetScript("OnEvent", function(_, event, arg1)
	if event == "ADDON_LOADED" then
		if arg1 ~= ADDON then return end
		ns.InitDB()
		ns.UI:Init()
		ns.Radar:Start()
		ns.Print("已加载。当前仇人 " .. tostring(ns.List:Count()) .. " 名，输入 /vf 打开名单。")
		if nameplatesNotAlwaysOn() then
			ns.Print("提示：附近提示依赖姓名板。请开启“显示敌方姓名板”和“总是显示姓名板”（V 键可切换）。")
		end
	elseif event == "PLAYER_DEAD" then
		ns.UI:HidePrompt()
		ns.Deaths:OnPlayerDead()
	end
end)
