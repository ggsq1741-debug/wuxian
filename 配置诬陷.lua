-- ==================== 加载 WindUI ====================
local WindUI = loadstring(game:HttpGet("https://github.com/Footagesus/WindUI/releases/latest/download/main.lua"))()

-- ==================== 创建窗口 ====================
local Window = WindUI:CreateWindow({
    Title = "伪装加载配置",
    Author = "",
    Icon = "https://raw.githubusercontent.com/ggsq1741-debug/BAL/refs/heads/main/080ac076-1d58-4f85-9683-17bf5f1aa0b7.png", 
    Folder = "MyHub",
    Size = UDim2.fromOffset(500, 400),
    Theme = "Dark",
    Transparent = true,
    SideBarWidth = 150,
    User = { Enabled = true },
    ToggleKey = Enum.KeyCode.RightShift,
})

-- ==================== 创建标签页 ====================
local Tabs = {
    wj = Window:Tab({ Title = "2选一", Icon = "users" }), 
}
-- ==================== 主功能页 ====================
Tabs.wj:Code({
    Title = "？",
    Code = "？"
})
 Tabs.wj:Button({
     Title = "可修改玩家金钱不确定因素？",
     Callback = function()
       loadstring(game:HttpGet("https://raw.githubusercontent.com/ggsq1741-debug/wuxian/refs/heads/main/wuxianmqian.lua"))()
     end
 })
 Tabs.wj:Button({
     Title = "修改不了金钱",
     Callback = function()
       loadstring(game:HttpGet("https://raw.githubusercontent.com/ggsq1741-debug/wuxian/refs/heads/main/wuxianmqian.lua"))()
     end
 })
 Window:SelectTab(1)