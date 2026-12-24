-- ==========================================
-- DEFEAT RAGDOLLS FOR POWERS! - V7 [VOID // ROOT EDITION]
-- ==========================================
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local CoreGui = game:GetService("CoreGui")
local VirtualUser = game:GetService("VirtualUser")

local LocalPlayer = Players.LocalPlayer
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local RequestRemote = Remotes:WaitForChild("Request")
local ProgressRemote = Remotes:WaitForChild("Progress")

-- Ambil modul asli milik game
local ClientFolder = LocalPlayer:WaitForChild("PlayerScripts"):WaitForChild("Client")
local FistsModule = require(ClientFolder:WaitForChild("Fists"))
local Ui = require(ClientFolder:WaitForChild("Ui"))
local PlayerState = require(ClientFolder:WaitForChild("PlayerState"))

-- State Toggle & Konfigurasi Siklus Waktu
local env = (type(getgenv) == "function" and getgenv()) or _G
if env.AutoFarm == nil then env.AutoFarm = false end
if env.AutoSkill == nil then env.AutoSkill = false end
if env.AutoSwap == nil then env.AutoSwap = false end
if env.AutoCollect == nil then env.AutoCollect = false end
if env.AntiAFK == nil then env.AntiAFK = true end
if env.FarmDuration == nil then env.FarmDuration = 30 end
if env.LootMaxDuration == nil then env.LootMaxDuration = 15 end

local FARM_DURATION = env.FarmDuration
local LOOT_MAX_DURATION = env.LootMaxDuration

-- State Machine ("FARM" | "LOOT")
local currentPhase = "FARM"
local currentTarget = nil
local pendingCoins = {}
local pendingGems = {}
local swapIndex = 1

local function hasPendingLoot()
    return (#pendingCoins > 0) or (#pendingGems > 0)
end

-- ==========================================
-- 1. SCAN OWNED POWERS (HANYA POWER YANG DIMILIKI)
-- ==========================================
local function getOwnedPowers()
    local owned = {}
    local seen = {}

    if type(PlayerState.state) == "table" and type(PlayerState.state.powers) == "table" then
        for _, pName in ipairs(PlayerState.state.powers) do
            if type(pName) == "string" and pName ~= "" and not seen[pName] then
                local isOwned = true
                if type(PlayerState.Owns) == "function" then
                    local ok, res = pcall(PlayerState.Owns, pName)
                    if ok then isOwned = (res == true) end
                end
                if isOwned then
                    seen[pName] = true
                    table.insert(owned, pName)
                end
            end
        end
    end

    if type(PlayerState.state) == "table" and type(PlayerState.state.power) == "string" then
        local cur = PlayerState.state.power
        if cur ~= "" and not seen[cur] then
            seen[cur] = true
            table.insert(owned, cur)
        end
    end

    return owned
end

local function equipPower(powerName)
    if type(powerName) ~= "string" or powerName == "" then return end
    local activeSlot = 1
    if type(Ui.ActiveSlot) == "function" then
        local ok, slot = pcall(Ui.ActiveSlot)
        if ok and tonumber(slot) then
            activeSlot = tonumber(slot)
        end
    end

    RequestRemote:FireServer("SetLoadout", activeSlot, powerName)
    if type(Ui.Equip) == "function" then
        pcall(Ui.Equip, powerName)
    end
end

-- ==========================================
-- 2. CARI RAGDOLL TERDEKAT (TANPA BRING/SUMMON)
-- ==========================================
local function getNearestRagdoll()
    local ragdolls = workspace:FindFirstChild("Ragdolls")
    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if not (ragdolls and root) then return nil end

    local nearest = nil
    local shortestDist = math.huge

    for _, npc in ipairs(ragdolls:GetChildren()) do
        if npc:IsA("Model") and not npc:GetAttribute("KO") and not npc:GetAttribute("Dormant") and not npc:GetAttribute("Loose") then
            local hum = npc:FindFirstChildOfClass("Humanoid")
            local targetPart = npc:FindFirstChild("HumanoidRootPart") or npc:FindFirstChild("UpperTorso") or npc:FindFirstChild("Torso")
            if hum and hum.Health > 0 and targetPart then
                local dist = (targetPart.Position - root.Position).Magnitude
                if dist < shortestDist then
                    shortestDist = dist
                    nearest = npc
                end
            end
        end
    end
    return nearest
end

-- ==========================================
-- 3. STATE MACHINE CONTROLLER (FARM / LOOT)
-- ==========================================
task.spawn(function()
    while task.wait(0.2) do
        if not env.AutoCollect then
            currentPhase = "FARM"
            continue
        end
        if not env.AutoFarm then
            currentPhase = "LOOT"
            continue
        end

        currentPhase = "FARM"
        local farmStart = os.clock()
        while (os.clock() - farmStart) < FARM_DURATION do
            if not (env.AutoFarm and env.AutoCollect) then break end
            task.wait(0.25)
        end

        if not (env.AutoFarm and env.AutoCollect) then continue end

        if hasPendingLoot() then
            currentPhase = "LOOT"
            currentTarget = nil
            local lootStart = os.clock()

            while (os.clock() - lootStart) < LOOT_MAX_DURATION do
                if not (env.AutoFarm and env.AutoCollect) then break end
                if not hasPendingLoot() then
                    break
                end
                task.wait(0.1)
            end

            currentPhase = "FARM"
        end
    end
end)

-- ==========================================
-- 4. AUTO FARM: MOVEMENT + FISTS.PRESS()
-- ==========================================
RunService.Heartbeat:Connect(function()
    if not env.AutoFarm or currentPhase ~= "FARM" then
        currentTarget = nil
        return
    end

    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not (root and hum and hum.Health > 0) then return end

    if not currentTarget or not currentTarget.Parent or currentTarget:GetAttribute("KO") then
        currentTarget = getNearestRagdoll()
    else
        local tHum = currentTarget:FindFirstChildOfClass("Humanoid")
        if not tHum or tHum.Health <= 0 then
            currentTarget = getNearestRagdoll()
        end
    end

    if currentTarget then
        local tPart = currentTarget:FindFirstChild("HumanoidRootPart") or currentTarget:FindFirstChild("UpperTorso") or currentTarget:FindFirstChild("Torso")
        if tPart then
            local targetPos = tPart.Position
            local offsetPos = targetPos - (tPart.CFrame.LookVector * 3.5)
            root.CFrame = CFrame.lookAt(Vector3.new(offsetPos.X, targetPos.Y, offsetPos.Z), targetPos)
            root.AssemblyLinearVelocity = Vector3.zero
        end
    end
end)

task.spawn(function()
    while task.wait(0.15) do
        if not env.AutoFarm or currentPhase ~= "FARM" then continue end
        local char = LocalPlayer.Character
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        if not (hum and hum.Health > 0) then continue end

        if currentTarget then
            pcall(FistsModule.Press)
            task.wait(0.05)
            pcall(FistsModule.Release)
        end
    end
end)

-- ==========================================
-- 5. AUTO SKILL + AUTO SWAP POWER (ANTI TUMPANG TINDIH)
-- ==========================================
task.spawn(function()
    while task.wait(0.25) do
        if not env.AutoSkill or currentPhase ~= "FARM" then continue end
        local char = LocalPlayer.Character
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        if not (hum and hum.Health > 0) then continue end

        if currentTarget or getNearestRagdoll() then
            for slot = 1, 3 do
                if currentPhase ~= "FARM" or not env.AutoSkill then break end
                pcall(function()
                    Ui.PressSlot(slot, true)
                end)
                task.wait(0.16)
                pcall(function()
                    Ui.PressSlot(slot, false)
                end)
                task.wait(0.12)
            end

            if env.AutoSwap and currentPhase == "FARM" and env.AutoSkill then
                local ownedPowers = getOwnedPowers()
                if #ownedPowers > 1 then
                    task.wait(0.2)
                    swapIndex = (swapIndex % #ownedPowers) + 1
                    local nextPower = ownedPowers[swapIndex]

                    if type(PlayerState.state) == "table" and PlayerState.state.power == nextPower then
                        swapIndex = (swapIndex % #ownedPowers) + 1
                        nextPower = ownedPowers[swapIndex]
                    end

                    equipPower(nextPower)
                    task.wait(0.45)
                end
            end
        end
    end
end)

-- ==========================================
-- 6. AUTO COLLECT QUEUE & WORKER (AKTIF SAAT FASE LOOT)
-- ==========================================
if not env._RagdollCollectV7 then
    env._RagdollCollectV7 = true
    ProgressRemote.OnClientEvent:Connect(function(eventType, data)
        if not env.AutoCollect or type(data) ~= "table" then return end
        local now = workspace:GetServerTimeNow()

        if eventType == "Drop" and type(data.coins) == "table" then
            for _, coin in ipairs(data.coins) do
                if type(coin.id) == "number" then
                    table.insert(pendingCoins, {
                        id = coin.id,
                        at = (typeof(coin.at) == "Vector3") and coin.at or nil,
                        landAt = (type(coin.landAt) == "number") and coin.landAt or (now + 0.15)
                    })
                end
            end
        elseif eventType == "GemDrop" and type(data.id) == "number" then
            local gemPos = (typeof(data.at) == "Vector3" and data.at) or (typeof(data.pos) == "Vector3" and data.pos) or nil
            table.insert(pendingGems, {
                id = data.id,
                at = gemPos,
                landAt = (type(data.landAt) == "number") and data.landAt or (now + 0.25)
            })
        end
    end)
end

local function moveAndClaim(targetPos, claimFn)
    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if not root then return end

    if typeof(targetPos) == "Vector3" and (root.Position - targetPos).Magnitude > 10 then
        root.CFrame = CFrame.new(targetPos + Vector3.new(0, 2, 0))
        root.AssemblyLinearVelocity = Vector3.zero
        task.wait(0.08)
    end
    pcall(claimFn)
    task.wait(0.04)
end

task.spawn(function()
    while task.wait(0.1) do
        if not env.AutoCollect or currentPhase ~= "LOOT" then continue end
        if not hasPendingLoot() then continue end

        local now = workspace:GetServerTimeNow()

        if #pendingCoins > 0 then
            local first = table.remove(pendingCoins, 1)
            if first.landAt > now then
                task.wait(math.clamp(first.landAt - now + 0.05, 0.05, 1.5))
            end

            local batchIds = { first.id }
            local anchorPos = first.at

            if anchorPos then
                for i = #pendingCoins, 1, -1 do
                    local item = pendingCoins[i]
                    if item.at and (item.at - anchorPos).Magnitude <= 14 then
                        table.remove(pendingCoins, i)
                        table.insert(batchIds, item.id)
                    end
                end
            end

            moveAndClaim(anchorPos, function()
                RequestRemote:FireServer("Claim", batchIds)
            end)

        elseif #pendingGems > 0 then
            local gem = table.remove(pendingGems, 1)
            if gem.landAt > now then
                task.wait(math.clamp(gem.landAt - now + 0.05, 0.05, 1.5))
            end

            moveAndClaim(gem.at, function()
                RequestRemote:FireServer("ClaimGem", gem.id)
            end)
        end
    end
end)

-- ==========================================
-- 7. ANTI-AFK (PREVENT 20-MINUTE IDLE KICK)
-- ==========================================
if not env._RagdollAntiAFKV7 then
    env._RagdollAntiAFKV7 = true
    LocalPlayer.Idled:Connect(function()
        if not env.AntiAFK then return end
        pcall(function()
            VirtualUser:CaptureController()
            VirtualUser:ClickButton2(Vector2.new())
        end)
    end)
end

-- ==========================================
-- 8. UPGRADED MONOCHROME UI + VOID // ROOT EMBLEM
-- ==========================================
local Theme = {
    Bg = Color3.fromRGB(14, 14, 16),
    HeaderBg = Color3.fromRGB(22, 22, 25),
    RowBg = Color3.fromRGB(22, 22, 25),
    Border = Color3.fromRGB(52, 52, 58),
    ActiveBorder = Color3.fromRGB(180, 180, 185),
    Text = Color3.fromRGB(242, 242, 244),
    Muted = Color3.fromRGB(154, 154, 163),
    Accent = Color3.fromRGB(235, 235, 239),
    AccentContrast = Color3.fromRGB(15, 15, 18),
    TrackOff = Color3.fromRGB(40, 40, 45),
    KnobOff = Color3.fromRGB(140, 140, 145),
    ButtonBg = Color3.fromRGB(32, 32, 36),
    FarmPhase = Color3.fromRGB(235, 235, 239),
    LootPhase = Color3.fromRGB(161, 161, 170),
}

local function setFlag(key, value)
    env[key] = value
    if key == "AutoCollect" and not value then
        table.clear(pendingCoins)
        table.clear(pendingGems)
    end
end

local function getFlag(key)
    return env[key] == true
end

local function setDuration(which, value)
    if which == "farm" then
        local clamped = math.clamp(value, 5, 120)
        env.FarmDuration = clamped
        FARM_DURATION = clamped
        return clamped
    else
        local clamped = math.clamp(value, 5, 60)
        env.LootMaxDuration = clamped
        LOOT_MAX_DURATION = clamped
        return clamped
    end
end

local function getDuration(which)
    if which == "farm" then
        return tonumber(FARM_DURATION) or env.FarmDuration or 30
    end
    return tonumber(LOOT_MAX_DURATION) or env.LootMaxDuration or 15
end

local function readPhase()
    return (currentPhase == "LOOT") and "LOOT" or "FARM"
end

local function readLootCounts()
    return #pendingCoins, #pendingGems
end

local function readCurrentPower()
    if type(PlayerState) == "table" and type(PlayerState.state) == "table" and type(PlayerState.state.power) == "string" then
        return PlayerState.state.power
    end
    return "-"
end

local function resetAllFlags()
    env.AutoFarm = false
    env.AutoSkill = false
    env.AutoSwap = false
    env.AutoCollect = false
    env.AntiAFK = false
    table.clear(pendingCoins)
    table.clear(pendingGems)
end

local function addCorner(parent, radius)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, radius)
    c.Parent = parent
    return c
end

local function addStroke(parent, color, thickness)
    local s = Instance.new("UIStroke")
    s.Color = color
    s.Thickness = thickness or 1
    s.Parent = parent
    return s
end

-- Bersihkan instance lama
local targetParent = (gethui and gethui()) or CoreGui
for _, oldName in ipairs({"RagdollMonochromeUI", "RagdollVoidUI"}) do
    local old = targetParent:FindFirstChild(oldName)
    if old then old:Destroy() end
end

local ScreenGui = Instance.new("ScreenGui")
ScreenGui.Name = "RagdollMonochromeUI"
ScreenGui.ResetOnSpawn = false
ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
ScreenGui.Parent = targetParent

local EXPANDED_SIZE = UDim2.fromOffset(276, 566)

local MainFrame = Instance.new("Frame")
MainFrame.Name = "MainFrame"
MainFrame.Size = EXPANDED_SIZE
MainFrame.Position = UDim2.new(0.5, -138, 0.12, 0)
MainFrame.BackgroundColor3 = Theme.Bg
MainFrame.BackgroundTransparency = 0.04
MainFrame.BorderSizePixel = 0
MainFrame.ClipsDescendants = true
MainFrame.Parent = ScreenGui
addCorner(MainFrame, 10)
addStroke(MainFrame, Theme.Border, 1.2)

-- Header
local Header = Instance.new("Frame")
Header.Name = "Header"
Header.Size = UDim2.new(1, 0, 0, 46)
Header.BackgroundColor3 = Theme.HeaderBg
Header.BorderSizePixel = 0
Header.Parent = MainFrame
addCorner(Header, 10)

local HeaderCover = Instance.new("Frame")
HeaderCover.Size = UDim2.new(1, 0, 0, 10)
HeaderCover.Position = UDim2.new(0, 0, 1, -10)
HeaderCover.BackgroundColor3 = Theme.HeaderBg
HeaderCover.BorderSizePixel = 0
HeaderCover.Parent = Header

local HeaderGlyph = Instance.new("TextLabel")
HeaderGlyph.Size = UDim2.fromOffset(22, 22)
HeaderGlyph.Position = UDim2.fromOffset(10, 12)
HeaderGlyph.BackgroundTransparency = 1
HeaderGlyph.Font = Enum.Font.Code
HeaderGlyph.Text = "⋈"
HeaderGlyph.TextColor3 = Theme.Text
HeaderGlyph.TextSize = 18
HeaderGlyph.Parent = Header

local TitleLabel = Instance.new("TextLabel")
TitleLabel.Size = UDim2.new(1, -96, 0, 18)
TitleLabel.Position = UDim2.fromOffset(36, 7)
TitleLabel.BackgroundTransparency = 1
TitleLabel.Font = Enum.Font.GothamBold
TitleLabel.Text = "Ragdoll Farm V7"
TitleLabel.TextColor3 = Theme.Text
TitleLabel.TextSize = 13
TitleLabel.TextXAlignment = Enum.TextXAlignment.Left
TitleLabel.TextTruncate = Enum.TextTruncate.AtEnd
TitleLabel.Parent = Header

local SubtitleLabel = Instance.new("TextLabel")
SubtitleLabel.Size = UDim2.new(1, -96, 0, 14)
SubtitleLabel.Position = UDim2.fromOffset(36, 25)
SubtitleLabel.BackgroundTransparency = 1
SubtitleLabel.Font = Enum.Font.Code
SubtitleLabel.Text = "VOID // ROOT • Active: -"
SubtitleLabel.TextColor3 = Theme.Muted
SubtitleLabel.TextSize = 10
SubtitleLabel.TextXAlignment = Enum.TextXAlignment.Left
SubtitleLabel.TextTruncate = Enum.TextTruncate.AtEnd
SubtitleLabel.Parent = Header

local MinBtn = Instance.new("TextButton")
MinBtn.Size = UDim2.fromOffset(24, 24)
MinBtn.Position = UDim2.new(1, -56, 0.5, -12)
MinBtn.BackgroundColor3 = Theme.ButtonBg
MinBtn.Font = Enum.Font.Code
MinBtn.Text = "-"
MinBtn.TextColor3 = Theme.Text
MinBtn.TextSize = 14
MinBtn.AutoButtonColor = false
MinBtn.Parent = Header
addCorner(MinBtn, 6)

local CloseBtn = Instance.new("TextButton")
CloseBtn.Size = UDim2.fromOffset(24, 24)
CloseBtn.Position = UDim2.new(1, -28, 0.5, -12)
CloseBtn.BackgroundColor3 = Theme.ButtonBg
CloseBtn.Font = Enum.Font.Code
CloseBtn.Text = "X"
CloseBtn.TextColor3 = Theme.Text
CloseBtn.TextSize = 11
CloseBtn.AutoButtonColor = false
CloseBtn.Parent = Header
addCorner(CloseBtn, 6)

local Content = Instance.new("Frame")
Content.Name = "Content"
Content.Size = UDim2.new(1, -20, 1, -58)
Content.Position = UDim2.fromOffset(10, 52)
Content.BackgroundTransparency = 1
Content.Parent = MainFrame

local ListLayout = Instance.new("UIListLayout")
ListLayout.Padding = UDim.new(0, 6)
ListLayout.SortOrder = Enum.SortOrder.LayoutOrder
ListLayout.Parent = Content

-- Emblem Card: Death's-Head Hawkmoth ASCII (VOID // ROOT)
local EmblemCard = Instance.new("Frame")
EmblemCard.Name = "EmblemCard"
EmblemCard.Size = UDim2.new(1, 0, 0, 108)
EmblemCard.BackgroundColor3 = Color3.fromRGB(18, 18, 21)
EmblemCard.BorderSizePixel = 0
EmblemCard.LayoutOrder = 0
EmblemCard.Parent = Content
addCorner(EmblemCard, 7)
addStroke(EmblemCard, Theme.Border, 1)

local AsciiLogo = Instance.new("TextLabel")
AsciiLogo.Size = UDim2.new(1, -8, 0, 88)
AsciiLogo.Position = UDim2.fromOffset(4, 3)
AsciiLogo.BackgroundTransparency = 1
AsciiLogo.Font = Enum.Font.Code
AsciiLogo.TextSize = 5
AsciiLogo.LineHeight = 0.94
AsciiLogo.TextColor3 = Theme.Text
AsciiLogo.Text = table.concat({
    "\\               /",
    ";;;;      \\           /      ;;;;",
    "`VOID888bo.   :       :   .od8880x01'",
    "888NULL88b.  :       :  .d88ROOT888",
    "88888' `Y8b. `       ' .d8Y' `88888",
    "j8888! .db. Yb. '   ' .dY .db. !8888k",
    "`888  Y88Y  `b  ( )  d'  Y88Y  888'",
    "888b  \"\"     ','     \"\"  d888",
    "j8SHELL888\"'     ':'     '\"888SHELL8k",
    "'Y'   .8'     d' 'b     '8.   'Y'",
    "!   .8' db   d'; ;`b   db '8.   !",
    "d88  ``  8 ; ; 8  ``  88b",
    "d888b .d8  ','  8b. d888b",
    ":888VOID888Y' 'Y888NULL888:",
    "'! ROOT888'     `8880x01 !'",
    "'8Y `Y         Y' Y8'"
}, "\n")
AsciiLogo.Parent = EmblemCard

local BrandTitle = Instance.new("TextLabel")
BrandTitle.Size = UDim2.new(1, 0, 0, 14)
BrandTitle.Position = UDim2.new(0, 0, 1, -16)
BrandTitle.BackgroundTransparency = 1
BrandTitle.Font = Enum.Font.Code
BrandTitle.Text = "V O I D  / /  R O O T"
BrandTitle.TextColor3 = Theme.Muted
BrandTitle.TextSize = 9
BrandTitle.Parent = EmblemCard

-- Bar Fase Siklus (FARM / LOOT)
local PhaseCard = Instance.new("Frame")
PhaseCard.Name = "PhaseCard"
PhaseCard.Size = UDim2.new(1, 0, 0, 40)
PhaseCard.BackgroundColor3 = Theme.RowBg
PhaseCard.BorderSizePixel = 0
PhaseCard.LayoutOrder = 1
PhaseCard.Parent = Content
addCorner(PhaseCard, 7)
addStroke(PhaseCard, Theme.Border, 1)

local PhaseLabel = Instance.new("TextLabel")
PhaseLabel.Size = UDim2.new(0.65, -10, 0, 18)
PhaseLabel.Position = UDim2.fromOffset(10, 5)
PhaseLabel.BackgroundTransparency = 1
PhaseLabel.Font = Enum.Font.Code
PhaseLabel.Text = "FASE: FARM"
PhaseLabel.TextColor3 = Theme.Text
PhaseLabel.TextSize = 11
PhaseLabel.TextXAlignment = Enum.TextXAlignment.Left
PhaseLabel.Parent = PhaseCard

local PhaseTimer = Instance.new("TextLabel")
PhaseTimer.Size = UDim2.new(0.35, -10, 0, 18)
PhaseTimer.Position = UDim2.new(0.65, 0, 0, 5)
PhaseTimer.BackgroundTransparency = 1
PhaseTimer.Font = Enum.Font.Code
PhaseTimer.Text = "30s"
PhaseTimer.TextColor3 = Theme.Muted
PhaseTimer.TextSize = 11
PhaseTimer.TextXAlignment = Enum.TextXAlignment.Right
PhaseTimer.Parent = PhaseCard

local PhaseBarBg = Instance.new("Frame")
PhaseBarBg.Size = UDim2.new(1, -20, 0, 4)
PhaseBarBg.Position = UDim2.fromOffset(10, 28)
PhaseBarBg.BackgroundColor3 = Theme.TrackOff
PhaseBarBg.BorderSizePixel = 0
PhaseBarBg.Parent = PhaseCard
addCorner(PhaseBarBg, 999)

local PhaseBarFill = Instance.new("Frame")
PhaseBarFill.Size = UDim2.new(0.5, 0, 1, 0)
PhaseBarFill.BackgroundColor3 = Theme.FarmPhase
PhaseBarFill.BorderSizePixel = 0
PhaseBarFill.Parent = PhaseBarBg
addCorner(PhaseBarFill, 999)

-- Penghitung Antrean Loot (Coins & Gems)
local LootRow = Instance.new("Frame")
LootRow.Name = "LootRow"
LootRow.Size = UDim2.new(1, 0, 0, 30)
LootRow.BackgroundColor3 = Theme.RowBg
LootRow.BorderSizePixel = 0
LootRow.LayoutOrder = 2
LootRow.Parent = Content
addCorner(LootRow, 7)
addStroke(LootRow, Theme.Border, 1)

local CoinsText = Instance.new("TextLabel")
CoinsText.Size = UDim2.new(0.5, -10, 1, 0)
CoinsText.Position = UDim2.fromOffset(10, 0)
CoinsText.BackgroundTransparency = 1
CoinsText.Font = Enum.Font.Code
CoinsText.Text = "Coins: 0"
CoinsText.TextColor3 = Theme.Text
CoinsText.TextSize = 11
CoinsText.TextXAlignment = Enum.TextXAlignment.Left
CoinsText.Parent = LootRow

local GemsText = Instance.new("TextLabel")
GemsText.Size = UDim2.new(0.5, -10, 1, 0)
GemsText.Position = UDim2.new(0.5, 0, 0, 0)
GemsText.BackgroundTransparency = 1
GemsText.Font = Enum.Font.Code
GemsText.Text = "Gems: 0"
GemsText.TextColor3 = Theme.Muted
GemsText.TextSize = 11
GemsText.TextXAlignment = Enum.TextXAlignment.Right
GemsText.Parent = LootRow

-- Builder Toggle Switch
local function createToggle(labelText, subText, envKey, order)
    local Row = Instance.new("TextButton")
    Row.Name = envKey .. "Row"
    Row.Size = UDim2.new(1, 0, 0, 42)
    Row.BackgroundColor3 = Theme.RowBg
    Row.AutoButtonColor = false
    Row.Text = ""
    Row.LayoutOrder = order
    Row.Parent = Content
    addCorner(Row, 7)
    local RowStroke = addStroke(Row, Theme.Border, 1)

    local hasSub = (type(subText) == "string" and #subText > 0)
    local Label = Instance.new("TextLabel")
    Label.Size = UDim2.new(1, -64, 0, hasSub and 16 or 42)
    Label.Position = UDim2.fromOffset(11, hasSub and 6 or 0)
    Label.BackgroundTransparency = 1
    Label.Font = Enum.Font.GothamSemibold
    Label.Text = labelText
    Label.TextColor3 = Theme.Text
    Label.TextSize = 12
    Label.TextXAlignment = Enum.TextXAlignment.Left
    Label.TextTruncate = Enum.TextTruncate.AtEnd
    Label.Parent = Row

    if hasSub then
        local Sub = Instance.new("TextLabel")
        Sub.Size = UDim2.new(1, -64, 0, 13)
        Sub.Position = UDim2.fromOffset(11, 22)
        Sub.BackgroundTransparency = 1
        Sub.Font = Enum.Font.Code
        Sub.Text = subText
        Sub.TextColor3 = Theme.Muted
        Sub.TextSize = 9
        Sub.TextXAlignment = Enum.TextXAlignment.Left
        Sub.TextTruncate = Enum.TextTruncate.AtEnd
        Sub.Parent = Row
    end

    local Track = Instance.new("Frame")
    Track.Size = UDim2.fromOffset(38, 20)
    Track.Position = UDim2.new(1, -48, 0.5, -10)
    Track.BackgroundColor3 = Theme.TrackOff
    Track.BorderSizePixel = 0
    Track.Parent = Row
    addCorner(Track, 999)

    local Knob = Instance.new("Frame")
    Knob.Size = UDim2.fromOffset(14, 14)
    Knob.Position = UDim2.fromOffset(3, 3)
    Knob.BackgroundColor3 = Theme.KnobOff
    Knob.BorderSizePixel = 0
    Knob.Parent = Track
    addCorner(Knob, 999)

    local function updateVisual(state)
        local ti = TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
        TweenService:Create(Track, ti, {
            BackgroundColor3 = state and Theme.Accent or Theme.TrackOff
        }):Play()
        TweenService:Create(Knob, ti, {
            Position = state and UDim2.fromOffset(21, 3) or UDim2.fromOffset(3, 3),
            BackgroundColor3 = state and Theme.AccentContrast or Theme.KnobOff
        }):Play()
        TweenService:Create(RowStroke, ti, {
            Color = state and Theme.ActiveBorder or Theme.Border
        }):Play()
    end

    updateVisual(getFlag(envKey))

    Row.MouseButton1Click:Connect(function()
        local nextVal = not getFlag(envKey)
        setFlag(envKey, nextVal)
        updateVisual(nextVal)
    end)
end

createToggle("Auto Farm", "TP + M1 otomatis", "AutoFarm", 10)
createToggle("Auto Skill", "Tekan Move 1-3", "AutoSkill", 11)
createToggle("Auto Swap Powers", "Rotasi SetLoadout", "AutoSwap", 12)
createToggle("Auto Collect", "Klaim koin & gem", "AutoCollect", 13)
createToggle("Anti AFK", "Cegah kick 20 menit", "AntiAFK", 14)

-- Kontrol Durasi Siklus (Farm & Loot)
local DurationCard = Instance.new("Frame")
DurationCard.Name = "DurationCard"
DurationCard.Size = UDim2.new(1, 0, 0, 62)
DurationCard.BackgroundColor3 = Theme.RowBg
DurationCard.BorderSizePixel = 0
DurationCard.LayoutOrder = 90
DurationCard.Parent = Content
addCorner(DurationCard, 7)
addStroke(DurationCard, Theme.Border, 1)

local function createStepper(yOffset, labelStr, whichKey, step)
    local Label = Instance.new("TextLabel")
    Label.Size = UDim2.new(0.54, -10, 0, 22)
    Label.Position = UDim2.fromOffset(10, yOffset)
    Label.BackgroundTransparency = 1
    Label.Font = Enum.Font.GothamMedium
    Label.Text = labelStr
    Label.TextColor3 = Theme.Muted
    Label.TextSize = 11
    Label.TextXAlignment = Enum.TextXAlignment.Left
    Label.Parent = DurationCard

    local Minus = Instance.new("TextButton")
    Minus.Size = UDim2.fromOffset(22, 20)
    Minus.Position = UDim2.new(1, -86, 0, yOffset + 1)
    Minus.BackgroundColor3 = Theme.ButtonBg
    Minus.Font = Enum.Font.Code
    Minus.Text = "-"
    Minus.TextColor3 = Theme.Text
    Minus.TextSize = 12
    Minus.AutoButtonColor = false
    Minus.Parent = DurationCard
    addCorner(Minus, 5)

    local Val = Instance.new("TextLabel")
    Val.Size = UDim2.fromOffset(36, 20)
    Val.Position = UDim2.new(1, -62, 0, yOffset + 1)
    Val.BackgroundTransparency = 1
    Val.Font = Enum.Font.Code
    Val.Text = tostring(getDuration(whichKey)) .. "s"
    Val.TextColor3 = Theme.Text
    Val.TextSize = 11
    Val.Parent = DurationCard

    local Plus = Instance.new("TextButton")
    Plus.Size = UDim2.fromOffset(22, 20)
    Plus.Position = UDim2.new(1, -26, 0, yOffset + 1)
    Plus.BackgroundColor3 = Theme.ButtonBg
    Plus.Font = Enum.Font.Code
    Plus.Text = "+"
    Plus.TextColor3 = Theme.Text
    Plus.TextSize = 12
    Plus.AutoButtonColor = false
    Plus.Parent = DurationCard
    addCorner(Plus, 5)

    Minus.MouseButton1Click:Connect(function()
        local nextVal = setDuration(whichKey, getDuration(whichKey) - step)
        Val.Text = tostring(nextVal) .. "s"
    end)

    Plus.MouseButton1Click:Connect(function()
        local nextVal = setDuration(whichKey, getDuration(whichKey) + step)
        Val.Text = tostring(nextVal) .. "s"
    end)
end

createStepper(6, "Durasi Farm", "farm", 5)
createStepper(34, "Batas Loot", "loot", 5)

-- Drag halus untuk Mouse & Touch
local function makeDraggable(dragHandle, targetFrame)
    local dragging = false
    local dragInput = nil
    local dragStart = Vector2.zero
    local startPos = targetFrame.Position

    local function clampPosition(pos)
        local camera = workspace.CurrentCamera
        if not camera then return pos end
        local vp = camera.ViewportSize
        local sz = targetFrame.AbsoluteSize
        local maxX = math.max(8, vp.X - sz.X - 8)
        local maxY = math.max(8, vp.Y - sz.Y - 8)
        return UDim2.fromOffset(
            math.clamp(pos.X.Offset, 8, maxX),
            math.clamp(pos.Y.Offset, 8, maxY)
        )
    end

    dragHandle.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = input.Position
            startPos = UDim2.fromOffset(targetFrame.AbsolutePosition.X, targetFrame.AbsolutePosition.Y)
            input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then
                    dragging = false
                end
            end)
        end
    end)

    dragHandle.InputChanged:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
            dragInput = input
        end
    end)

    UserInputService.InputChanged:Connect(function(input)
        if dragging and input == dragInput then
            local delta = input.Position - dragStart
            local nextPos = UDim2.fromOffset(startPos.X.Offset + delta.X, startPos.Y.Offset + delta.Y)
            targetFrame.Position = clampPosition(nextPos)
        end
    end)
end

makeDraggable(Header, MainFrame)

-- Floating Chip saat diminimize
local FloatingChip = Instance.new("TextButton")
FloatingChip.Name = "FloatingChip"
FloatingChip.Size = UDim2.fromOffset(44, 44)
FloatingChip.Position = UDim2.new(0, 16, 0.35, 0)
FloatingChip.BackgroundColor3 = Theme.HeaderBg
FloatingChip.Font = Enum.Font.Code
FloatingChip.Text = "⋈"
FloatingChip.TextColor3 = Theme.Accent
FloatingChip.TextSize = 18
FloatingChip.Visible = false
FloatingChip.AutoButtonColor = false
FloatingChip.Parent = ScreenGui
addCorner(FloatingChip, 10)
addStroke(FloatingChip, Theme.ActiveBorder, 1.2)
makeDraggable(FloatingChip, FloatingChip)

FloatingChip.MouseButton1Click:Connect(function()
    FloatingChip.Visible = false
    MainFrame.Visible = true
end)

MinBtn.MouseButton1Click:Connect(function()
    MainFrame.Visible = false
    FloatingChip.Visible = true
end)

-- Sinkronisasi tampilan fase, antrean loot & power aktif
local uiAlive = true
task.spawn(function()
    while uiAlive and ScreenGui.Parent do
        local phase = readPhase()
        local isLoot = (phase == "LOOT")
        PhaseLabel.Text = "FASE: " .. phase
        PhaseTimer.Text = tostring(isLoot and getDuration("loot") or getDuration("farm")) .. "s"
        PhaseBarFill.BackgroundColor3 = isLoot and Theme.LootPhase or Theme.FarmPhase
        PhaseBarFill.Size = UDim2.new(isLoot and 1 or 0.5, 0, 1, 0)

        local cCount, gCount = readLootCounts()
        CoinsText.Text = "Coins: " .. tostring(cCount)
        GemsText.Text = "Gems: " .. tostring(gCount)
        SubtitleLabel.Text = "VOID // ROOT • " .. readCurrentPower()

        task.wait(0.25)
    end
end)

CloseBtn.MouseButton1Click:Connect(function()
    uiAlive = false
    resetAllFlags()
    ScreenGui:Destroy()
end)
