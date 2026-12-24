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
	ns.Print("  /vf              打开仇人名单")
	ns.Print("  /vf add 名 姓    手动添加仇人")
	ns.Print("  /vf help         显示本帮助")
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
	local text = trim(msg)
	local command, rest = string.match(text, "^(%S+)%s*(.-)$")
	command = string.lower(command or "")
	if command == "" then
		ns.UI:OpenList()
	elseif command == "help" or command == "?" then
		printHelp()
	elseif command == "add" then
		if rest == "" then
			ns.Print("用法：/vf add 名 姓")
		else
			ns.UI:AddManualByName(rest)
		end
	else
		ns.Print("未知命令。输入 /vf help 查看帮助。")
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
