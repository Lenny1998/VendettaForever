--[[--------------------------------------------------------------------------
    VendettaForever - Core

    运行环境：魔兽世界：无限（WoW Forever，Interface 16001）
    - 战斗日志 API 对插件关闭，击杀者改为从游戏自带的“死亡回顾”读取。
    - 无限服中 SetRaidTarget 已受保护，插件无法调用；这里的骷髅是绘制在
      对方姓名板上方的图标，只对自己可见。
--------------------------------------------------------------------------]]

local ADDON, ns = ...

ns.ADDON = ADDON
ns.VERSION = "1.6.0"
ns.PREFIX = "|cffff5555仇人名单|r "
ns.SKULL_PATH = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8"
ns.SKULL = "|T" .. ns.SKULL_PATH .. ":0|t"

local MAX_NAME_PLATES = 40
local LOSE_AFTER = 2.5      -- 离开视野多久算“不在附近”
local REALERT_AFTER = 30    -- 离开多久之后再次遇见会重新提示
local SWEEP_INTERVAL = 0.3

-- ===========================================================================
-- 安全取值：无限服可能返回 secret value，任何比较/运算前都必须先判断
-- ===========================================================================

local rawIsSecret = _G.issecretvalue

function ns.isSecret(v)
	if not rawIsSecret then return false end
	local ok, res = pcall(rawIsSecret, v)
	return ok and res == true
end

function ns.usable(v)
	if ns.isSecret(v) then return false end
	return v ~= nil
end

function ns.S(v)
	if ns.isSecret(v) then return "<secret>" end
	if v == nil then return "nil" end
	local ok, s = pcall(tostring, v)
	return ok and s or "<unreadable>"
end

function ns.str(v)
	if v == nil or ns.isSecret(v) then return nil end
	local ok, s = pcall(tostring, v)
	if not ok or type(s) ~= "string" or s == "" then return nil end
	return s
end

function ns.num(v)
	if ns.isSecret(v) then return nil end
	if type(v) ~= "number" then return nil end
	return v
end

function ns.try(fn, ...)
	if type(fn) ~= "function" then return false end
	local ok, a, b, c, d = pcall(fn, ...)
	if not ok then return false end
	return true, a, b, c, d
end

local function readBool(fn, ...)
	local ok, v = ns.try(fn, ...)
	if not ok or ns.isSecret(v) or v == nil then return nil end
	return v and true or false
end

function ns.Print(msg)
	print(ns.PREFIX .. tostring(msg))
end

function ns.CleanText(s, maxLen)
	s = ns.str(s)
	if not s then return nil end
	s = string.gsub(s, "|", "/")
	s = string.gsub(s, "[%z\1-\9\11-\31\127]", "")
	s = string.gsub(s, "^%s+", "")
	s = string.gsub(s, "%s+$", "")
	if maxLen and #s > maxLen then s = string.sub(s, 1, maxLen) end
	if s == "" then return nil end
	return s
end

-- ===========================================================================
-- 内部消息总线
-- ===========================================================================

local listeners = {}

function ns.On(event, fn)
	listeners[event] = listeners[event] or {}
	listeners[event][#listeners[event] + 1] = fn
end

function ns.Fire(event, ...)
	local fns = listeners[event]
	if not fns then return end
	for i = 1, #fns do
		local ok, err = pcall(fns[i], ...)
		if not ok then
			ns.Print("|cffff0000内部错误（" .. event .. "）：|r" .. tostring(err))
		end
	end
end

-- ===========================================================================
-- 名字与区域
-- 无限服的角色名由“名 + 姓”组成，UnitName 会把姓放在第二个返回值里。
-- ===========================================================================

local function nameSeparator()
	local consts = Constants and Constants.CharacterNameSeparatorConsts
	local sep = consts and consts.CHARACTERNAME_SURNAME_SEPARATOR
	if type(sep) == "string" and sep ~= "" then return sep end
	return " "
end

function ns.SplitName(name, surname)
	local first = ns.str(name)
	local last = ns.str(surname)
	if not first then return nil, nil end
	if not last then
		local sep = nameSeparator()
		local pos = string.find(first, sep, 1, true)
		if pos and pos > 1 then
			local rest = string.sub(first, pos + #sep)
			first = string.sub(first, 1, pos - 1)
			if rest ~= "" then last = rest end
		end
	end
	return first, last
end

function ns.FullName(first, surname)
	if type(first) == "table" then
		if not first.name then return "未知玩家" end
		return ns.FullName(first.name, first.surname)
	end
	local f, l = ns.SplitName(first, surname)
	if not f then return "未知玩家" end
	if l and l ~= "" then return f .. nameSeparator() .. l end
	return f
end

local function lower(s)
	if not s then return nil end
	return string.lower(s)
end

function ns.ColorName(entryOrName, surname)
	local first, last
	if type(entryOrName) == "table" then
		first, last = entryOrName.name, entryOrName.surname
	else
		first, last = entryOrName, surname
	end
	local name = ns.FullName(first, last)
	local classFile = type(entryOrName) == "table" and entryOrName.classFile
	local color = classFile and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
	if color and color.r and color.g and color.b then
		return string.format("|cff%02x%02x%02x%s|r",
			math.floor(color.r * 255 + 0.5),
			math.floor(color.g * 255 + 0.5),
			math.floor(color.b * 255 + 0.5),
			name)
	end
	return name
end

function ns.Zone()
	local ok, zone = ns.try(GetRealZoneText)
	zone = ok and ns.str(zone) or nil
	if not zone then
		ok, zone = ns.try(GetZoneText)
		zone = ok and ns.str(zone) or nil
	end
	return zone
end

-- 野外：不在任何副本、战场或竞技场中。
function ns.InOpenWorld()
	local ok, inInstance = ns.try(IsInInstance)
	if not ok then return true end
	if ns.isSecret(inInstance) then return true end
	return not (inInstance == true or inInstance == 1)
end

-- ===========================================================================
-- 数据库
-- ===========================================================================

local DB_VERSION = 4

function ns.InitDB()
	if type(VendettaForeverDB) ~= "table" then VendettaForeverDB = {} end
	local db = VendettaForeverDB
	if type(db.list) ~= "table" then db.list = {} end
	if type(db.lastRecapAt) ~= "number" then db.lastRecapAt = nil end
	if type(db.lastRecapSig) ~= "string" then db.lastRecapSig = nil end
	if ns.num(db.minimapAngle) == nil then
		-- 1.4.0 曾保存过自由拖动坐标；有坐标时换算成角度，让图标回到小地图边缘。
		local oldX, oldY = ns.num(db.minimapX), ns.num(db.minimapY)
		if oldX and oldY and (oldX ~= 0 or oldY ~= 0) then
			db.minimapAngle = math.deg(math.atan2(oldY, oldX))
		else
			db.minimapAngle = 45
		end
	end
	db.minimapX = nil
	db.minimapY = nil
	db.version = DB_VERSION
	ns.db = db
	ns.List:Reindex()
end

-- ===========================================================================
-- 仇人名单
-- ===========================================================================

local List = {}
ns.List = List

local byFull, byFirst = {}, {}

local function addIndex(map, name, key)
	local set = map[name]
	if not set then
		set = {}
		map[name] = set
	end
	set[key] = true
end

local function removeIndex(map, name, key)
	local set = map[name]
	if not set then return end
	set[key] = nil
	if not next(set) then map[name] = nil end
end

function List:_Index(key, entry)
	local f = lower(entry.name)
	if not f then return end
	addIndex(byFirst, f, key)
	if entry.surname then
		addIndex(byFull, lower(ns.FullName(entry)), key)
	end
end

function List:_Unindex(key, entry)
	local f = lower(entry.name)
	if not f then return end
	removeIndex(byFirst, f, key)
	if entry.surname then
		removeIndex(byFull, lower(ns.FullName(entry)), key)
	end
end

function List:Reindex()
	byFull, byFirst = {}, {}
	local data = ns.db.list
	for key, entry in pairs(data) do
		if type(entry) ~= "table" then
			data[key] = nil
		else
			entry.key = key
			self:_Index(key, entry)
		end
	end
end

-- 先按 GUID，再按全名，最后在只有唯一同名角色时按名字匹配。
-- 姓名与 GUID 冲突时，绝不把两个玩家当成同一个人。
function List:Find(guid, first, last)
	local data = ns.db.list
	local g = ns.str(guid)
	if g and g ~= "" and data[g] then return g, data[g] end

	local f, l = ns.SplitName(first, last)
	if not f then return nil end
	local lf, ll = lower(f), lower(l)

	local function compatible(e)
		if g and e.guid and e.guid ~= g then return false end
		if ll and e.surname and lower(e.surname) ~= ll then return false end
		return true
	end

	if ll then
		local set = byFull[lower(ns.FullName(f, l))]
		if set then
			for key in pairs(set) do
				local e = data[key]
				if e and compatible(e) then return key, e end
			end
		end
	end

	local set = byFirst[lf]
	if set then
		local found, count
		for key in pairs(set) do
			local e = data[key]
			if e and compatible(e) then
				if found then
					count = 2
					break
				end
				found, count = key, 1
			end
		end
		if count == 1 then return found, data[found] end
	end

	return nil
end

function List:Upsert(info)
	local data = ns.db.list
	local g = ns.str(info.guid)
	if g and not string.find(g, "^Player%-") then g = nil end

	local first, last = ns.SplitName(info.name, info.surname)
	if not g and not first then return nil end

	local key, entry = self:Find(g, first, last)
	if key and entry then self:_Unindex(key, entry) end

	local isNew = false
	if key and entry and g and not entry.guid then
		-- 之前只按名字记录，现在得到 GUID：升级为 GUID 键，避免同名误认。
		data[key] = nil
		key = g
		entry.guid = g
		entry.key = g
		data[g] = entry
	elseif not key then
		key = g or ("name:" .. lower(ns.FullName(first, last)))
		if data[key] then return nil end
		entry = { key = key, firstSeen = time(), kills = 0 }
		data[key] = entry
		isNew = true
	end

	entry.guid = g or entry.guid
	entry.name = first or entry.name
	entry.surname = last or entry.surname

	local level = ns.num(info.level)
	if info.levelSkull == true then
		entry.levelSkull = true
		entry.level = nil
	elseif level and level > 0 then
		entry.level = level
		entry.levelSkull = nil
	end

	entry.classFile = ns.str(info.classFile) or entry.classFile
	entry.className = ns.str(info.className) or entry.className

	local zone = ns.CleanText(info.zone, 80)
	if zone then entry.zone = zone end

	self:_Index(key, entry)
	return key, entry, isNew
end

function List:RecordKill(info)
	local key, entry, isNew = self:Upsert(info)
	if not entry then return nil end

	entry.kills = (entry.kills or 0) + 1
	entry.lastKillAt = ns.num(info.killedAt) or time()
	entry.firstSeen = entry.firstSeen or entry.lastKillAt

	ns.Fire("LIST_CHANGED")
	return key, entry, isNew
end

-- 手动录入：只按名字添加，不伪造击杀时间或击杀次数。
function List:AddManual(name, info)
	local first, surname = ns.SplitName(name)
	if not first then return nil, nil, false end

	local target = nil
	if type(info) == "table" then
		target = {
			guid = ns.str(info.guid),
			level = ns.num(info.level),
			levelSkull = info.levelSkull and true or nil,
			className = ns.str(info.className),
			classFile = ns.str(info.classFile),
		}
	end

	local existingKey, existing = self:Find(target and target.guid, first, surname)
	if existing then return existingKey, existing, false end

	local key, entry = self:Upsert({
		name = first,
		surname = surname,
		guid = target and target.guid,
		level = target and target.level,
		levelSkull = target and target.levelSkull,
		className = target and target.className,
		classFile = target and target.classFile,
	})
	if not entry then return nil, nil, false end

	entry.manual = true
	entry.firstSeen = entry.firstSeen or time()
	ns.Fire("LIST_CHANGED")
	return key, entry, true
end

function List:Remove(key)
	local entry = key and ns.db.list[key]
	if not entry then return nil end
	self:_Unindex(key, entry)
	ns.db.list[key] = nil
	ns.Fire("LIST_CHANGED")
	return entry
end

function List:Clear()
	local data = ns.db.list
	for key in pairs(data) do data[key] = nil end
	byFull, byFirst = {}, {}
	ns.Fire("LIST_CHANGED")
end

function List:Count()
	local n = 0
	for _ in pairs(ns.db.list) do n = n + 1 end
	return n
end

function List:Sorted()
	local t = {}
	for key, entry in pairs(ns.db.list) do
		entry.key = key
		t[#t + 1] = entry
	end
	table.sort(t, function(a, b)
		local ak = a.lastKillAt or a.firstSeen or 0
		local bk = b.lastKillAt or b.firstSeen or 0
		if ak ~= bk then return ak > bk end
		local ac, bc = a.kills or 0, b.kills or 0
		if ac ~= bc then return ac > bc end
		return ns.FullName(a) < ns.FullName(b)
	end)
	return t
end

-- ===========================================================================
-- 姓名板雷达与骷髅标记
-- ===========================================================================

local Radar = {}
ns.Radar = Radar

local nearby = {}       -- key -> { entry, unit, lastTick }
local goneAt = {}       -- key -> GetTime() 时最后一次看不见
local alerted = {}      -- key -> 本次相遇已经提示过 / 已经处理
local marked = {}       -- key -> 本次相遇选择了“是”
local markers = {}      -- key -> 骷髅框体
local suspended = false -- 在副本或死亡时暂停
local ticker

local function playerIsDead()
	return readBool(UnitIsDeadOrGhost, "player") or readBool(UnitIsDead, "player") or false
end

local function unitGUID(unit)
	local ok, guid = ns.try(UnitGUID, unit)
	return ok and ns.str(guid) or nil
end

local function unitNames(unit)
	local fn = UnitNameUnmodified or UnitName
	if type(fn) ~= "function" then return nil, nil end
	local ok, first, surname = ns.try(fn, unit)
	if not ok then return nil, nil end
	return ns.SplitName(first, surname)
end

local function isDeadUnit(unit)
	return readBool(UnitIsDeadOrGhost, unit) or readBool(UnitIsDead, unit) or false
end

-- 活着的敌对玩家
function Radar:IsEnemyPlayer(unit)
	if not readBool(UnitExists, unit) then return false end
	if not readBool(UnitIsPlayer, unit) then return false end
	if readBool(UnitCanAttack, "player", unit) then return true end
	if readBool(UnitIsEnemy, "player", unit) then return true end
	return false
end

function Radar:ReadUnitInfo(unit)
	local info = {}
	local first, surname = unitNames(unit)
	info.name, info.surname = first, surname
	info.guid = unitGUID(unit)

	local ok, level = ns.try(UnitLevel, unit)
	level = ok and ns.num(level) or nil
	if level == -1 then
		info.levelSkull = true
	elseif level and level > 0 then
		info.level = level
	end

	local okC, className, classFile = ns.try(UnitClass, unit)
	if okC then
		info.className = ns.str(className)
		info.classFile = ns.str(classFile)
	end
	return info
end

function Radar:FindUnitByGUID(guid)
	guid = ns.str(guid)
	if not guid then return nil end
	local function check(unit)
		return unitGUID(unit) == guid
	end
	if check("target") then return "target" end
	if check("mouseover") then return "mouseover" end
	for i = 1, MAX_NAME_PLATES do
		local unit = "nameplate" .. i
		if check(unit) then return unit end
	end
	return nil
end

local function identify(unit)
	if not Radar:IsEnemyPlayer(unit) then return nil end
	local guid = unitGUID(unit)
	local first, surname = unitNames(unit)
	if not guid and not first then return nil end
	local key, entry = ns.List:Find(guid, first, surname)
	if not entry then return nil end
	return key, entry, guid, first, surname
end

local function plateFor(unit)
	local get = C_NamePlate and C_NamePlate.GetNamePlateForUnit
	if type(get) ~= "function" then return nil end
	local ok, plate = pcall(get, unit)
	if not ok or not plate then return nil end
	-- 有些姓名板是受限框体，不能作为父框体。
	if plate.IsForbidden then
		local okF, forbidden = pcall(plate.IsForbidden, plate)
		if not okF or forbidden then return nil end
	end
	return plate
end

local function releaseMarker(key)
	local marker = markers[key]
	if not marker then return end
	marker:Hide()
	marker:ClearAllPoints()
	pcall(function() marker:SetParent(UIParent) end)
	marker.plate = nil
end

local function attachMarker(entry, unit)
	local key = entry.key
	if not key then return false end
	local plate = plateFor(unit)
	if not plate then return false end

	local marker = markers[key]
	if not marker then
		marker = CreateFrame("Frame", nil, UIParent)
		marker:SetSize(28, 28)
		marker:SetFrameStrata("HIGH")
		marker.skull = marker:CreateTexture(nil, "ARTWORK")
		marker.skull:SetAllPoints()
		marker.skull:SetTexture(ns.SKULL_PATH)
		marker:Hide()
		markers[key] = marker
	end

	local ok = pcall(function()
		if marker.plate ~= plate then
			marker:SetParent(plate)
			marker:ClearAllPoints()
			marker:SetPoint("BOTTOM", plate, "TOP", 0, 4)
			marker.plate = plate
		end
		marker:Show()
	end)
	if not ok then
		releaseMarker(key)
		return false
	end
	return true
end

function Radar:IsMarked(key)
	return marked[key] and true or false
end

function Radar:GetNearbyCount()
	local n = 0
	for _ in pairs(nearby) do n = n + 1 end
	return n
end

function Radar:ClearRuntime()
	for key in pairs(nearby) do nearby[key] = nil end
	for key in pairs(goneAt) do goneAt[key] = nil end
	for key in pairs(alerted) do alerted[key] = nil end
	for key in pairs(marked) do marked[key] = nil end
	for key in pairs(markers) do
		local marker = markers[key]
		marker:Hide()
		marker:ClearAllPoints()
		pcall(function() marker:SetParent(UIParent) end)
		marker.plate = nil
		markers[key] = nil
	end
	if ns.UI and ns.UI.ResetPrompt then ns.UI:ResetPrompt() end
end

function Radar:Reset()
	self:ClearRuntime()
	suspended = false
end

-- 名单里删除某人，或在野外被某人击杀并刚刚加入名单时调用。
function Radar:Forget(key)
	if not key then return end
	nearby[key] = nil
	goneAt[key] = nil
	alerted[key] = nil
	marked[key] = nil
	releaseMarker(key)
	if ns.UI and ns.UI.PrunePrompt then ns.UI:PrunePrompt() end
end

function Radar:OnFoeRecorded(key)
	self:Forget(key)
end

-- 用户在提示框里点了“是”。
function Radar:AcceptKeys(keys)
	if not keys or not ns.db then return end
	local names = {}
	for i = 1, #keys do
		local key = keys[i]
		local entry = ns.db.list[key]
		if entry then
			marked[key] = true
			alerted[key] = true
			local record = nearby[key]
			if record then attachMarker(entry, record.unit) end
			names[#names + 1] = ns.ColorName(entry)
		end
	end
	if #names > 0 then
		ns.Print("已标记骷髅：" .. table.concat(names, "、"))
	end
end

function Radar:AcceptPrompt()
	-- 由界面调用，传入当前提示框里的所有 key。
	if not ns.UI or not ns.UI.GetPromptKeys then return end
	self:AcceptKeys(ns.UI:GetPromptKeys())
end

local function sweep()
	if not ns.db then return end

	if not ns.InOpenWorld() or playerIsDead() then
		if not suspended then
			suspended = true
			Radar:ClearRuntime()
		end
		return
	end
	suspended = false

	local tick = GetTime()
	local seen = {}
	local arrivals = {}

	local function consider(unit)
		if isDeadUnit(unit) then return end
		local key, entry = identify(unit)
		if not key then return end
		if seen[key] then return end
		seen[key] = true

		local record = nearby[key]
		if not record then
			local gone = goneAt[key]
			local cooling = gone and (tick - gone) < REALERT_AFTER
			local keepState = cooling and (alerted[key] or marked[key])
			if not keepState then
				alerted[key] = nil
				marked[key] = nil
				goneAt[key] = nil
				alerted[key] = true
				arrivals[#arrivals + 1] = entry
			else
				-- 30 秒内再次出现：不重复弹窗；上次标记过的话骷髅会重新挂上。
				goneAt[key] = nil
			end
			record = { entry = entry, unit = unit, lastTick = tick }
			nearby[key] = record
		else
			record.entry = entry
			record.unit = unit
			record.lastTick = tick
		end
	end

	for i = 1, MAX_NAME_PLATES do
		consider("nameplate" .. i)
	end
	consider("target")
	consider("mouseover")

	-- 看不见的仇人
	for key, record in pairs(nearby) do
		if (tick - (record.lastTick or tick)) > LOSE_AFTER then
			nearby[key] = nil
			goneAt[key] = record.lastTick or tick
			releaseMarker(key)
		end
	end

	-- 离开超过 30 秒：清掉本次相遇的状态，下次遇见重新提示
	for key, gone in pairs(goneAt) do
		if (tick - gone) >= REALERT_AFTER then
			alerted[key] = nil
			marked[key] = nil
			goneAt[key] = nil
			if not nearby[key] then releaseMarker(key) end
		end
	end

	-- 姓名板 token 可能已经被另一个单位复用；标记前确认它还是原来的仇人。
	local function stillSameUnit(record)
		if not readBool(UnitExists, record.unit) then return false end
		local entry = record.entry
		local guid = unitGUID(record.unit)
		if entry.guid and guid then return entry.guid == guid end
		local first, surname = unitNames(record.unit)
		if first and entry.name then
			if lower(first) ~= lower(entry.name) then return false end
			if surname and entry.surname and lower(surname) ~= lower(entry.surname) then return false end
			return true
		end
		return true
	end

	for key, record in pairs(nearby) do
		if marked[key] and not stillSameUnit(record) then
			nearby[key] = nil
			goneAt[key] = tick
			releaseMarker(key)
			if ns.UI and ns.UI.RemovePromptKey then ns.UI:RemovePromptKey(key) end
		end
	end

	-- 给本次相遇选择了“是”的仇人挂上骷髅
	for key in pairs(marked) do
		local record = nearby[key]
		if record then
			attachMarker(record.entry, record.unit)
		else
			releaseMarker(key)
		end
	end

	if #arrivals > 0 and ns.UI and ns.UI.Prompt then
		ns.UI:Prompt(arrivals)
	end
end

Radar.Sweep = sweep

function Radar:Start()
	if ticker then return end
	ticker = C_Timer.NewTicker(SWEEP_INTERVAL, sweep)
	C_Timer.After(0.2, sweep)
end

-- ===========================================================================
-- 死亡记录：从死亡回顾中找出击杀你的敌对玩家
-- ===========================================================================

local PLAYER_TYPE = 0x00000400       -- COMBATLOG_OBJECT_TYPE_PLAYER

local Deaths = {}
ns.Deaths = Deaths

local pollSerial = 0
local lastDeathAt
local pendingDeath

local function getRecapEvents()
	local fn = C_DeathRecap and C_DeathRecap.GetRecapEvents
	if type(fn) ~= "function" then return nil end
	local ok, events = pcall(fn)
	if not ok or type(events) ~= "table" or ns.isSecret(events) then return nil end
	if #events == 0 then return nil end
	return events
end

local function signatureOf(events)
	local e = events[1]
	if type(e) ~= "table" then return nil end
	return table.concat({
		ns.S(e.sourceGUID),
		ns.S(e.spellId),
		ns.S(e.amount),
		ns.S(e.timestamp),
	}, "|")
end

local function looksStale(events)
	local e = events[1]
	if type(e) ~= "table" then return false end
	local ts = ns.num(e.timestamp)
	if ts and ts > 1000000000 then
		-- 上一次死亡留下的回顾可能还没被这次死亡刷新掉。
		if pendingDeath and pendingDeath.time and (pendingDeath.time - ts) > 5 then return true end
		if (time() - ts) > 120 then return true end
	end
	return false
end

-- 击杀事件必须来自玩家本人：有 sourceFlags 时判断玩家类型，否则只接受 Player- GUID。
-- 野外能把人打死的玩家就是敌对玩家；这样也能兼容自定义的强制 PvP 规则。
local function isEnemyPlayerEvent(e)
	local flags = ns.num(e.sourceFlags)
	local guid = ns.str(e.sourceGUID)
	local name = ns.str(e.sourceName)
	if not name and not guid then return false end

	if flags and bit and bit.band and bit.band(flags, PLAYER_TYPE) ~= 0 then
		return true
	end

	if guid then
		return string.find(guid, "^Player%-") ~= nil
	end

	return false
end

-- 只取死亡回顾里的第一击，也就是致命一击。宠物或环境造成的最后一击
-- 不会把前面打过你的玩家误记成击杀者。
local function extractKiller(events)
	local e = events[1]
	if type(e) ~= "table" then return nil end
	if not ns.isSecret(e.hideCaster) and e.hideCaster == true then return nil end
	if not isEnemyPlayerEvent(e) then return nil end

	local first, surname = ns.SplitName(e.sourceName)
	local guid = ns.str(e.sourceGUID)
	if not first and not guid then return nil end

	local killer = {
		guid = guid,
		name = first,
		surname = surname,
	}

	-- 击杀者通常还站在尸体旁，借姓名板/目标读出完整姓名、职业和等级。
	local unit = Radar:FindUnitByGUID(guid)
	if unit then
		local info = Radar:ReadUnitInfo(unit)
		killer.name = info.name or killer.name
		killer.surname = info.surname or killer.surname
		killer.level = info.level
		killer.levelSkull = info.levelSkull
		killer.className = info.className
		killer.classFile = info.classFile
	end

	if not killer.name then return nil end
	return killer
end

local function processRecap()
	if not ns.db then return false end
	local events = getRecapEvents()
	if not events then return false end
	if looksStale(events) then return false end

	local now = time()
	local sig = signatureOf(events)
	if sig and ns.db.lastRecapSig == sig and ns.db.lastRecapAt
		and (now - ns.db.lastRecapAt) < 120 then
		return true
	end

	ns.db.lastRecapSig = sig
	ns.db.lastRecapAt = now

	local killer = extractKiller(events)
	if not killer then return true end

	local context = pendingDeath or {}
	killer.killedAt = context.time or now
	killer.zone = context.zone or ns.Zone()

	local key, entry, isNew = ns.List:RecordKill(killer)
	if entry then
		if isNew then
			ns.Print("已将 " .. ns.ColorName(entry) .. " 记入仇人名单（野外被击杀）。")
		else
			ns.Print(ns.ColorName(entry) .. " 又在野外击杀了你，累计 "
				.. tostring(entry.kills or 1) .. " 次。")
		end
		if Radar.OnFoeRecorded then Radar:OnFoeRecorded(key) end
		ns.Fire("KILL_RECORDED", entry)
	end
	return true
end

local function poll(serial, tries)
	if serial ~= pollSerial then return end
	if processRecap() then return end
	if tries <= 0 then return end
	C_Timer.After(1.0, function() poll(serial, tries - 1) end)
end

function Deaths:OnPlayerDead()
	if not ns.db then return end
	if not ns.InOpenWorld() then return end

	local now = GetTime()
	if lastDeathAt and (now - lastDeathAt) < 1.5 then return end
	lastDeathAt = now

	pendingDeath = { time = time(), zone = ns.Zone() }
	pollSerial = pollSerial + 1
	local serial = pollSerial
	C_Timer.After(0.2, function() poll(serial, 6) end)
end

-- 供测试/调试：立即处理当前死亡回顾。
function Deaths:ProcessNow()
	return processRecap()
end
