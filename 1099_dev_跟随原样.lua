-- ==================== 加载 UI ====================
local WindUI = loadstring(game:HttpGet("https://raw.githubusercontent.com/ggsq1741-debug/cQ/refs/heads/main/main.lua"))()
local Window = WindUI:CreateWindow({ Title = "通缉伪装：港猫", Author = "Kova", Folder = "ProfileSpoof", Theme = "Dark" })
local Tab = Window:Tab({ Title = "伪装", Icon = "user" })

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")
local LocalPlayer = Players.LocalPlayer

-- ==================== 全局变量 ====================
-- ==================== 全局变量 ====================
local targetUserId, targetUsername, targetDisplay = "", "", ""
local victimName = "除我之外全部"
local nameInput = ""
local isSpoofing = false

local originals = {}
local conns = {}
local queue, head, qlen, queued = {}, 1, 0, {}
local victimDropdown
local statusLabel
local inputComponent

-- ==================== 伪装内核（跟随原样版） ====================
-- 设计原则（和头像 auto 同一套思路）：
--   1. 不硬编码一种形态：先看原文/原图是什么，再产出保持同一形态的替换结果
--   2. 尽量保留原始结构：@ 前缀、括号、URL 的参数（尺寸/格式）都原样带过
--   3. 全流程可逆：原始值一律记录，停止时逐字段还原
--   4. 任何一步失败都不静默：写了 reason，界面上能看到

-- 名字替换策略：
--   "faithful" = 跟随原样：原来是真名(Name)就给目标的真名，原来是昵称(DisplayName)就给目标的昵称
--   "display"  = 一律用目标昵称（旧行为）
local NAME_MODE = "faithful"

-- 头像接口模式：
--   "auto"     = 跟随原图（推荐）
--   "headshot" = 一律大头
--   "avatar"   = 一律全身
local THUMB_MODE = "auto"

-- ---------- 目标档案 ----------
local SPOOF = {
    userId = "", userName = "", displayName = "",
}

local function setSpoofTarget(userId, userName, displayName)
    SPOOF.userId = tostring(userId or "")
    SPOOF.userName = tostring(userName or "")
    SPOOF.displayName = tostring(displayName or SPOOF.userName)
end

local function spoofReady()
    return SPOOF.userId ~= "" and SPOOF.userName ~= ""
end

-- ---------- 头像：跟随原图重新拼地址 ----------
-- 保留原 URL 的家族和参数，只把 id 换掉。这样：
--   · Roblox 自带用户列表（avatar-thumbnail）→ 还是全身
--   · 游戏 UI（headshot-thumbnail）          → 还是大头
--   · thumbnails.roblox.com 带 size/format   → 尺寸和格式照抄
--   · rbxthumb://                            → 原样走 rbxthumb 协议
local function thumbKindOf(url)
    local u = string.lower(tostring(url or ""))
    if string.find(u, "headshot", 1, true) or string.find(u, "headshot", 1, true) then return "headshot" end
    if string.find(u, "avatar", 1, true) or string.find(u, "fullbody", 1, true) then return "avatar" end
    return "headshot"
end

local function rebuildThumbUrl(originalUrl, userId)
    local raw = tostring(originalUrl or "")
    local uid = tostring(userId or "")
    local lower = string.lower(raw)

    -- 强制模式
    if THUMB_MODE == "headshot" or THUMB_MODE == "avatar" then
        return "https://www.roblox.com/" .. THUMB_MODE .. "-thumbnail/image?userId="
            .. uid .. "&width=420&height=420&format=png"
    end

    -- rbxthumb:// 协议：保留 type / w / h
    local t = string.match(lower, "rbxthumb://type=([%w]+)")
    if t then
        local w = string.match(raw, "[&?]w=(%d+)") or "420"
        local h = string.match(raw, "[&?]h=(%d+)") or "420"
        local kind = t
        if string.find(lower, "headshot", 1, true) then
            kind = "AvatarHeadShot"
        elseif t == "avatar" then
            kind = "Avatar"
        end
        return "rbxthumb://type=" .. kind .. "&id=" .. uid .. "&w=" .. w .. "&h=" .. h
    end

    -- thumbnails.roblox.com：保留 size/format/isCircular
    if string.find(lower, "thumbnails.roblox.com", 1, true) then
        local endpoint = "avatar-headshot"
        if string.find(lower, "/avatar%-") == nil and string.find(lower, "avatar?", 1, true) then
            endpoint = "avatar"
        end
        if string.find(lower, "headshot", 1, true) then endpoint = "avatar-headshot" end
        local size = string.match(raw, "size=(%d+x%d+)") or "420x420"
        local fmt = string.match(raw, "format=(%w+)") or "Png"
        local circ = string.match(raw, "isCircular=(%w+)")
        local out = "https://thumbnails.roblox.com/v1/users/" .. endpoint
            .. "?userIds=" .. uid .. "&size=" .. size .. "&format=" .. fmt
        if circ then out = out .. "&isCircular=" .. circ end
        return out
    end

    -- www.roblox.com 的两种老接口：谁就是谁，尺寸也照抄原图
    local w0 = string.match(raw, "[&?]width=(%d+)") or "420"
    local h0 = string.match(raw, "[&?]height=(%d+)") or "420"
    local f0 = string.match(raw, "[&?]format=(%w+)") or "png"
    if string.find(lower, "headshot%-thumbnail") then
        return "https://www.roblox.com/headshot-thumbnail/image?userId=" .. uid
            .. "&width=" .. w0 .. "&height=" .. h0 .. "&format=" .. f0
    end
    if string.find(lower, "avatar%-thumbnail") then
        return "https://www.roblox.com/avatar-thumbnail/image?userId=" .. uid
            .. "&width=" .. w0 .. "&height=" .. h0 .. "&format=" .. f0
    end

    -- 兜底：按原图类型选，尺寸照抄
    return "https://www.roblox.com/" .. thumbKindOf(raw) .. "-thumbnail/image?userId="
        .. uid .. "&width=" .. w0 .. "&height=" .. h0 .. "&format=" .. f0
end

-- 这张图是不是「某个被伪装玩家」的
local function imageOwnerId(url)
    local s = tostring(url or "")
    if s == "" then return nil end
    local id = string.match(s, "userId=(%d+)")
        or string.match(s, "userIds=(%d+)")
        or string.match(s, "[&?]id=(%d+)")
    return id
end

-- ---------- 文字：跟随原样的替换 ----------
-- 把「被伪装玩家」的名字/昵称/@名字，按原 token 的形态替换成目标对应字段
-- 返回新字符串、是否改动
local function rewriteText(text, patterns)
    local src = tostring(text or "")
    if src == "" or #src < 1 then return src, false end
    if #patterns == 0 then return src, false end

    local lower = string.lower(src)
    local out, i, changed = {}, 1, false
    local n = #src

    while i <= n do
        local matched = nil
        for k = 1, #patterns do
            local p = patterns[k]
            if p.text ~= "" and string.sub(lower, i, i + p.len - 1) == p.text then
                matched = p
                break
            end
        end
        if matched then
            out[#out + 1] = matched.replacement
            i = i + matched.len
            changed = true
        else
            out[#out + 1] = string.sub(src, i, i)
            i = i + 1
        end
    end

    if not changed then return src, false end
    return table.concat(out), true
end

-- 构造替换模式表（长的优先，避免 name 把 displayName 的一截先吃掉）
local function buildPatterns(victims)
    local list = {}
    local seen = {}

    local function push(text, replacement)
        if text == nil then return end
        text = tostring(text)
        if text == "" then return end
        local key = string.lower(text) .. "\0" .. replacement
        if seen[key] then return end
        seen[key] = true
        list[#list + 1] = {
            text = string.lower(text),
            len = #text,
            replacement = replacement,
            raw = text,
        }
    end

    for _, v in ipairs(victims) do
        -- @真名  -> @目标真名
        push("@" .. v.name, "@" .. SPOOF.userName)
        -- 昵称 -> 目标昵称（或跟随策略）
        if v.display and v.display ~= "" then
            if NAME_MODE == "faithful" then
                push(v.display, SPOOF.displayName)
            else
                push(v.display, SPOOF.displayName)
            end
        end
        -- 真名 -> 目标真名（faithful）或目标昵称（display）
        if NAME_MODE == "faithful" then
            push(v.name, SPOOF.userName)
        else
            push(v.name, SPOOF.displayName)
        end
    end

    table.sort(list, function(a, b) return a.len > b.len end)
    return list
end


-- ==================== HTTP 工具 ====================
local function UrlEncode(s)
    return (s:gsub("([^%w%-_%.~])", function(c) return string.format("%%%02X", string.byte(c)) end))
end

local function ResolveUser(keyword)
    keyword = tostring(keyword or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if keyword == "" then return false, "名字为空" end

    local okHttp, raw = pcall(game.HttpGet, game, "https://users.roblox.com/v1/users/search?keyword=" .. UrlEncode(keyword) .. "&limit=1")
    if okHttp and raw then
        local okDecode, d = pcall(function() return HttpService:JSONDecode(raw) end)
        if okDecode and d and d.data and #d.data > 0 then
            local u = d.data[1]
            targetUserId = tostring(u.id)
            targetUsername = u.name
            targetDisplay = u.displayName or u.name
            return true
        end
    end

    local okId, id = pcall(function() return Players:GetUserIdFromNameAsync(keyword) end)
    if okId and id then
        targetUserId = tostring(id)
        local ok, raw2 = pcall(game.HttpGet, game, "https://users.roblox.com/v1/users/" .. id)
        if ok and raw2 then
            local ok2, d2 = pcall(function() return HttpService:JSONDecode(raw2) end)
            if ok2 and d2 then
                targetUsername = d2.name or keyword
                targetDisplay = d2.displayName or d2.name or keyword
                return true
            end
        end
        targetUsername = keyword
        targetDisplay = keyword
        return true
    end

    return false, "查不到该玩家(可能拼写错误或执行器拦截了网络)"
end

-- ==================== 玩家列表 ====================
local function getVictimList()
    local list = { "除我之外全部" }
    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= LocalPlayer then table.insert(list, p.Name) end
    end
    return list
end

-- ==================== 击杀提示节点识别 ====================
local function isKillfeedNode(node)
    local parent = node
    for i = 1, 6 do
        if not parent then break end
        local name = parent.Name:lower()
        if string.find(name, "kill") or string.find(name, "feed") or 
           string.find(name, "death") or string.find(name, "log") or 
           string.find(name, "combat") or string.find(name, "notification") or
           string.find(name, "elim") or string.find(name, "defeat") then
            return true
        end
        parent = parent.Parent
    end
    return false
end

-- ==================== 替换核心 ====================
local targetList = {}
local myName, myDisplay, myId
local tULow, tDLow, tULen, tDLen = "", "", 0, 0

local applySpoofProfile

local function refreshTargets()
    targetList = {}
    if victimName == "除我之外全部" then
        for _, p in ipairs(Players:GetPlayers()) do
            if p ~= LocalPlayer then
                local lName = p.Name:lower()
                table.insert(targetList, {
                    name = p.Name, display = p.DisplayName,
                    lName = lName, lDisplay = p.DisplayName:lower(),
                    atName = "@" .. lName,
                    dLen = #p.DisplayName, nLen = #p.Name,
                    id = tostring(p.UserId),
                })
            end
        end
    else
        local p = Players:FindFirstChild(victimName)
        if p then
            local lName = p.Name:lower()
            table.insert(targetList, {
                name = p.Name, display = p.DisplayName,
                lName = lName, lDisplay = p.DisplayName:lower(),
                atName = "@" .. lName,
                dLen = #p.DisplayName, nLen = #p.Name,
                id = tostring(p.UserId),
            })
        end
    end
    myName = LocalPlayer.Name:lower()
    myDisplay = LocalPlayer.DisplayName:lower()
    myId = tostring(LocalPlayer.UserId)
    tULow = targetUsername:lower()
    tDLow = targetDisplay:lower()
    tULen = #targetUsername
    tDLen = #targetDisplay

    -- 把最新目标/受害者同步进内核（模式表 + 头像 id 集合）
    if applySpoofProfile then applySpoofProfile() end
end

-- ==================== 文字伪装（跟随原样） ====================
local spoofPatterns = {}
local victimIdSet = {}

-- 由 refreshTargets 在最后调用：把当前目标/受害者同步进内核
applySpoofProfile = function()
    setSpoofTarget(targetUserId, targetUsername, targetDisplay)

    spoofPatterns = buildPatterns(targetList or {})

    victimIdSet = {}
    for i = 1, #(targetList or {}) do
        local v = targetList[i]
        if v and v.id and v.id ~= "" then
            victimIdSet[tostring(v.id)] = true
        end
    end
end

-- 击杀播报括号补全：保持原逻辑，但只在真的改过的时候动
local function killfeedFix(text, changed, isKill)
    if not isKill or not changed then return text end
    local out = text
    if string.find(out, "%(@[^%)]+%)") then
        out = out:gsub("%(@[^%)]+%)", "(@" .. SPOOF.userName .. ")")
    elseif SPOOF.displayName ~= SPOOF.userName then
        local pos = string.find(out, SPOOF.displayName, 1, true)
        if pos and (pos == 1 or out:sub(pos - 1, pos - 1) ~= "@") then
            local endPos = pos + #SPOOF.displayName - 1
            if out:sub(endPos + 1, endPos + 3) ~= " (@" then
                out = out:sub(1, endPos) .. " (@" .. SPOOF.userName .. ")" .. out:sub(endPos + 1)
            end
        end
    end
    return out
end

local function spoofText(text, node)
    local src = tostring(text or "")
    if src == "" then return text end
    if not spoofReady() then return text end
    -- 自己 / 目标本人的名字不动
    local lower = string.lower(src)
    if lower == myName or lower == myDisplay or lower == ("@" .. myName) then return text end
    if lower == tULow or lower == tDLow then return text end

    local out, changed = rewriteText(src, spoofPatterns)
    if not changed then return text end
    local isKill = node and isKillfeedNode(node)
    return killfeedFix(out, changed, isKill)
end

-- ==================== 头像伪装（跟随原图） ====================
local function isVictimImage(url)
    local id = imageOwnerId(url)
    if not id then return false end
    if id == tostring(SPOOF.userId) then return false end
    if id == tostring(myId) then return false end
    return victimIdSet[id] == true
end

-- ==================== 队列处理 ====================
local function enqueue(v)
    if queued[v] then return end
    if not (v:IsA("TextLabel") or v:IsA("TextButton") or v:IsA("ImageLabel") or v:IsA("ImageButton")) then return end
    queued[v] = true
    qlen = qlen + 1
    queue[qlen] = v
end

local function processNode(v)
    if not v.Parent then return end
    if v:IsA("TextLabel") or v:IsA("TextButton") then
        local t = v.Text
        if t and t ~= "" then
            local nt = spoofText(t, v)
            if nt ~= t then
                originals[v] = originals[v] or { Text = t }
                v.Text = nt
            end
        end
        if not conns[v] then
            conns[v] = v:GetPropertyChangedSignal("Text"):Connect(function()
                local cur = v.Text
                if cur == "" then return end
                local nn = spoofText(cur, v)
                if nn ~= cur then v.Text = nn end
            end)
        end
    elseif v:IsA("ImageLabel") or v:IsA("ImageButton") then
        local img = tostring(v.Image)
        if isVictimImage(img) then
            originals[v] = originals[v] or { Image = img, ImageColor3 = v.ImageColor3 }
            v.Image = rebuildThumbUrl(img, SPOOF.userId)
            v.ImageColor3 = Color3.new(1, 1, 1)
        end
        if not conns[v] then
            conns[v] = v:GetPropertyChangedSignal("Image"):Connect(function()
                local cur = tostring(v.Image)
                if isVictimImage(cur) then
                    v.Image = rebuildThumbUrl(cur, SPOOF.userId)
                    v.ImageColor3 = Color3.new(1, 1, 1)
                end
            end)
        end
    end
end

-- ==================== 启停控制 ====================
local stopSpoof

local function startSpoof()
    refreshTargets()
    
    if tDLow == "" then
        if statusLabel then statusLabel:Set("未选目标，请先输入名字并解析") end
        return
    end
    
    stopSpoof()
    isSpoofing = true
    queue, head, qlen, queued = {}, 1, 0, {}

    local containers = { game:GetService("CoreGui"), LocalPlayer:FindFirstChild("PlayerGui") }
    if gethui then
        local ok, h = pcall(gethui)
        if ok and h then table.insert(containers, h) end
    end
    for _, c in ipairs(containers) do
        if c then
            for _, d in ipairs(c:GetDescendants()) do enqueue(d) end
            c.DescendantAdded:Connect(function(d)
                if not isSpoofing then return end
                -- 先落进队列（兜底），再立刻同步处理，不等 render step
                pcall(enqueue, d)
                pcall(processNode, d)
                local subs = d:GetDescendants()
                for i = 1, #subs do
                    pcall(processNode, subs[i])
                end
            end)
        end
    end

    RunService:BindToRenderStep("SpoofTick", Enum.RenderPriority.Last.Value, function()
        if not isSpoofing then return end
        local remain = qlen - head + 1
        local budget = remain > 1000 and 150 or (remain > 300 and 300 or 500)
        while head <= qlen and budget > 0 do
            local v = queue[head]; queue[head] = nil; head = head + 1
            queued[v] = nil; budget = budget - 1
            pcall(processNode, v)
        end
        if head > 5000 then
            local nq, ni = {}, 0
            for i = head, qlen do ni = ni + 1; nq[ni] = queue[i] end
            queue, head, qlen = nq, 1, ni
        end
    end)

    if statusLabel then statusLabel:Set(targetDisplay .. " (@" .. targetUsername .. ") 运行中") end
end

stopSpoof = function()
    isSpoofing = false
    pcall(function() RunService:UnbindFromRenderStep("SpoofTick") end)
    for _, c in pairs(conns) do pcall(function() c:Disconnect() end) end
    table.clear(conns)
    for inst, d in pairs(originals) do
        pcall(function()
            if d.Text ~= nil then inst.Text = d.Text end
            if d.Image ~= nil then inst.Image = d.Image end
            if d.ImageColor3 ~= nil then inst.ImageColor3 = d.ImageColor3 end
        end)
    end
    table.clear(originals)
    queue, head, qlen, queued = {}, 1, 0, {}
    if statusLabel then statusLabel:Set("已关闭") end
end

-- ==================== 玩家变动监听 ====================
local function onPlayersChanged()
    if victimDropdown and victimDropdown.Refresh then
        pcall(function() victimDropdown:Refresh(getVictimList()) end)
    end
    if isSpoofing then
        refreshTargets()
        for v in pairs(originals) do enqueue(v) end
    end
end
Players.PlayerAdded:Connect(function() task.defer(onPlayersChanged) end)
Players.PlayerRemoving:Connect(function() task.defer(onPlayersChanged) end)

-- ==================== UI 搭建 ====================
Tab:Section({ Title = "1. 要伪装谁的卡片" })

victimDropdown = Tab:Dropdown({
    Title = "选择被伪装对象",
    Values = getVictimList(),
    Default = "除我之外全部",
    Callback = function(v)
        victimName = v
        if isSpoofing then
            refreshTargets()
            stopSpoof(); startSpoof()
        end
    end,
})

Tab:Section({ Title = "2. 伪装成谁" })

inputComponent = Tab:Input({
    Title = "输入名字",
    Default = "",
    Callback = function(t) 
        nameInput = t 
    end,
})

Tab:Button({
    Title = "开始伪装",
    Callback = function()
        local ok, val = pcall(function()
            if type(inputComponent) == "table" or type(inputComponent) == "userdata" then
                if inputComponent.Value then return inputComponent.Value end
                if inputComponent.Text then return inputComponent.Text end
                if inputComponent.GetText then return inputComponent:GetText() end
                if inputComponent.Instance and inputComponent.Instance.Text then return inputComponent.Instance.Text end
            end
            return nil
        end)
        
        if ok and val and type(val) == "string" and val ~= "" then
            nameInput = val
        end

        if not nameInput or nameInput == "" then
            if statusLabel then statusLabel:Set("读取不到名字，请按回车确认") end
            return
        end
        
        local success, errMsg = ResolveUser(nameInput)
        if not success then
            if statusLabel then statusLabel:Set("解析失败: " .. tostring(errMsg)) end
            return
        end
        
        startSpoof()
    end,
})

Tab:Button({ Title = "关闭伪装", Callback = stopSpoof })

pcall(function()
    statusLabel = Tab:Label({ Title = "状态：已关闭" })
end)
-- ==================== 3. 设备伪装（只改本机看到的别人） ====================
-- setInputType 是各客户端自己发的，服务端只认调用方。
-- 所以客户端只能改「你眼里的别人」，改不了别人的真实设备，也改不了服务端记录。
local DEVICE_VAL = { pc = "KeyboardAndMouse", mobile = "Touch", gamepad = "Gamepad" }
local devState = "off"
local devOriginals = {}

local isCaller = type(checkcaller) == "function" and checkcaller
	or function() return false end

local function isVictimPlayer(pl)
	if not pl or pl == LocalPlayer then return false end
	if victimName == "除我之外全部" then return true end
	return pl.Name == victimName
end

local function applyDeviceAttrs()
	for _, pl in ipairs(Players:GetPlayers()) do
		if isVictimPlayer(pl) then
			local cur = pl:GetAttribute("inputType")
			if cur ~= nil and devOriginals[pl] == nil then
				devOriginals[pl] = cur
			end
			local want = (devState == "off") and devOriginals[pl] or DEVICE_VAL[devState]
			pcall(function() pl:SetAttribute("inputType", want) end)
		end
	end
end

if type(hookmetamethod) == "function" and not _G.__DevOthersHooked then
	_G.__DevOthersHooked = true
	local oldNamecall
	oldNamecall = hookmetamethod(game, "__namecall", function(self, ...)
		local m = getnamecallmethod()
		if devState ~= "off" and not isCaller() and m == "GetAttribute" then
			local a = ...
			if a == "inputType" and typeof(self) == "Instance"
				and self.ClassName == "Player" and isVictimPlayer(self) then
				return DEVICE_VAL[devState]
			end
		end
		return oldNamecall(self, ...)
	end)
end

task.spawn(function()
	while true do
		task.wait(1)
		if devState ~= "off" then pcall(applyDeviceAttrs) end
	end
end)

Tab:Section({ Title = "3. 设备伪装（只在本机生效）" })

local function setDevice(mode)
	devState = mode
	if mode == "off" then
		for pl, v in pairs(devOriginals) do
			pcall(function() pl:SetAttribute("inputType", v) end)
		end
		devOriginals = {}
	else
		pcall(applyDeviceAttrs)
	end
end

Tab:Button({ Title = "电脑端", Desc = "", Callback = function() setDevice("pc") end })
Tab:Button({ Title = "手机端", Desc = "", Callback = function() setDevice("mobile") end })
Tab:Button({ Title = "手柄", Desc = "", Callback = function() setDevice("gamepad") end })
Tab:Button({ Title = "关闭设备伪装", Callback = function() setDevice("off") end })

-- ==================== 4. 常驻替换：杜绝「先真名后缩水」 ====================
-- 1) 拦 __newindex：游戏写 Text 的那一刻就改成伪装值，第一次渲染出去就是假的
-- 2) 每帧轮询已改过的节点，被游戏写回真名的一两帧内就被压回去
local writingNow = false

if type(hookmetamethod) == "function" and not _G.__SpoofNewIndex then
	_G.__SpoofNewIndex = true
	local oldNewIndex
	oldNewIndex = hookmetamethod(game, "__newindex", function(self, k, v)
		if isSpoofing and not writingNow and not isCaller() and k == "Text"
			and type(v) == "string" and v ~= "" then
			local cn = self.ClassName
			if cn == "TextLabel" or cn == "TextButton" then
				local n = spoofText(v, self)
				if n ~= v then
					originals[self] = originals[self] or { Text = v }
					return oldNewIndex(self, k, n)
				end
			end
		end
		return oldNewIndex(self, k, v)
	end)
end

local sweepKeys, sweepCursor = {}, 0

task.spawn(function()
	while true do
		RunService.Heartbeat:Wait()
		if isSpoofing then
			if sweepCursor <= 0 then
				sweepKeys = {}
				for inst in pairs(originals) do
					sweepKeys[#sweepKeys + 1] = inst
				end
				sweepCursor = 1
			end

			local total = #sweepKeys
			if total > 0 then
				local budget = 300
				while budget > 0 and sweepCursor > 0 do
					local inst = sweepKeys[sweepCursor]
					sweepCursor = sweepCursor + 1
					if sweepCursor > total then sweepCursor = 0 end
					budget = budget - 1
					if inst and inst.Parent then
						local cur = inst.Text
						if type(cur) == "string" and cur ~= "" then
							local nn = spoofText(cur, inst)
							if nn ~= cur then
								writingNow = true
								inst.Text = nn
								writingNow = false
							end
						end
					end
				end
			else
				sweepCursor = 0
			end
		end
	end
end)
