--[[
  MM2 HUB  |  Role ESP, Auto-Pickup, Aimbot Xerife  (Murder Mystery 2)
  ---------------------------------------------------------------
  INDICE
    1. Servicos e utilitarios
    2. Config rapida (nomes dos tools por papel)
    3. Estado (S) e configuracao salva
    4. Deteccao de papel (Assassino / Xerife / Inocente)
    5. ESP
    6. Auto-Pickup de arma ao morrer
    7. Aimbot Xerife (snap de camera no clique)
    8. Interface: janela allblack, menu lateral, componentes
    9. Paginas: ESP, AUTO, AIMBOT, CONFIG
   10. Loop principal
--]]

local function showFatal(msg)
    warn("[MM2 Hub] ERRO: " .. tostring(msg))
end

local function MM2HubMain()

-- 1. SERVICOS E UTILITARIOS ---------------------------------------------------
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")

if not game:IsLoaded() then
    game.Loaded:Wait()
end

local env = (getgenv and getgenv()) or _G
local lp = Players.LocalPlayer
local camera = workspace.CurrentCamera

if env.MM2HubUnload then pcall(env.MM2HubUnload) end
env.MM2HubUnload = nil

local conns = {}
local function connect(signal, fn)
    local c = signal:Connect(fn)
    conns[#conns + 1] = c
    return c
end

local reported = {}
local function runSafe(name, fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok and not reported[name] then
        reported[name] = true
        warn("[MM2 Hub] erro em " .. tostring(name) .. ": " .. tostring(err))
    end
    return ok
end

local function mk(className, props, parent)
    local o = Instance.new(className)
    if props then
        for k, v in pairs(props) do
            o[k] = v
        end
    end
    if parent then o.Parent = parent end
    return o
end

local function corner(obj, r)
    return mk("UICorner", { CornerRadius = UDim.new(0, r) }, obj)
end

local function stroke(obj, color, thickness)
    return mk("UIStroke", {
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Color = color, Thickness = thickness,
    }, obj)
end

local function getParts()
    local char = lp.Character
    if not char then return end
    local hum = char:FindFirstChildOfClass("Humanoid")
    local root = char:FindFirstChild("HumanoidRootPart")
    if hum and root and hum:GetState() ~= Enum.HumanoidStateType.Dead then
        return hum, root
    end
end

-- 2. CONFIG RAPIDA -------------------------------------------------------------
-- nomes dos Tools que o MM2 da pra cada papel. Se o server usar nomes
-- diferentes (reskin), troca aqui -- o resto do script nao muda.
local ROLE_TOOLS = {
    Assassino = "Knife",
    Xerife = "Gun",
}

-- 3. ESTADO E CONFIGURACAO SALVA ------------------------------------------------
local C = {
    bg = Color3.fromRGB(8, 8, 10),       -- janela
    card = Color3.fromRGB(16, 16, 18),   -- cards
    border = Color3.fromRGB(60, 60, 64), -- contornos
    accent = Color3.fromRGB(210, 210, 215), -- destaque (toggle ligado, aba ativa)
    text = Color3.fromRGB(235, 235, 238),
    mute = Color3.fromRGB(150, 150, 155),
    boxBg = Color3.fromRGB(4, 4, 5),
    assassino = Color3.fromRGB(235, 60, 60),
    xerife = Color3.fromRGB(70, 150, 255),
    inocente = Color3.fromRGB(110, 230, 140),
}

local S = {
    espAssassino = true, espXerife = true, espInocente = false,
    espBox = true, espName = true,
    autoPickup = false,
    sheriffAimbot = false,
}

local DEFAULTS = {}
for k, v in pairs(S) do DEFAULTS[k] = v end

local CONFIG_FILE = "mm2_hub_config.json"
local SAVE_KEYS = { "espAssassino", "espXerife", "espInocente", "espBox", "espName" }

local function loadConfig()
    if not (isfile and readfile and isfile(CONFIG_FILE)) then return end
    local ok, data = pcall(function() return HttpService:JSONDecode(readfile(CONFIG_FILE)) end)
    if not ok or type(data) ~= "table" then return end
    for _, key in ipairs(SAVE_KEYS) do
        local saved = data[key]
        if saved ~= nil and type(saved) == type(DEFAULTS[key]) then S[key] = saved end
    end
end

local function saveConfig()
    if not writefile then return false end
    local data = {}
    for _, key in ipairs(SAVE_KEYS) do data[key] = S[key] end
    return pcall(function() writefile(CONFIG_FILE, HttpService:JSONEncode(data)) end)
end

loadConfig()

local Reg = {}
local toast -- definido junto com a interface

-- 4. DETECCAO DE PAPEL -----------------------------------------------------
-- So funciona depois que o papel equipa a ferramenta: o Backpack de outros
-- jogadores nao replica pro seu cliente, entao enquanto a faca/arma estiver
-- guardada (nao equipada) o alvo aparece como Inocente ate equipar.
local function getRole(plr)
    local char = plr.Character
    if not char then return "Inocente" end
    if char:FindFirstChild(ROLE_TOOLS.Assassino) then return "Assassino" end
    if char:FindFirstChild(ROLE_TOOLS.Xerife) then return "Xerife" end
    return "Inocente"
end

local function getMurdererRoot()
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= lp then
            local char = plr.Character
            local tool = char and char:FindFirstChild(ROLE_TOOLS.Assassino)
            if tool then
                local hum = char:FindFirstChildOfClass("Humanoid")
                local root = char:FindFirstChild("HumanoidRootPart")
                if hum and root and hum.Health > 0 then return root end
            end
        end
    end
    return nil
end

-- 5. ESP -----------------------------------------------------------------------
local X = {}
do
    local espObjects = {}
    local gui = mk("ScreenGui", {
        Name = "MM2HubESP", ResetOnSpawn = false, IgnoreGuiInset = true,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
    })
    if not pcall(function() gui.Parent = (gethui and gethui()) or game:GetService("CoreGui") end) or not gui.Parent then
        gui.Parent = lp:WaitForChild("PlayerGui")
    end
    local espLayer = mk("Frame", { Size = UDim2.new(1, 0, 1, 0), BackgroundTransparency = 1, Active = false }, gui)

    local function roleColor(role)
        if role == "Assassino" then return C.assassino end
        if role == "Xerife" then return C.xerife end
        return C.inocente
    end

    local function roleAllowed(role)
        if role == "Assassino" then return S.espAssassino end
        if role == "Xerife" then return S.espXerife end
        return S.espInocente
    end

    local function createESP()
        local o = {}
        o.box = mk("Frame", { BackgroundTransparency = 1, BorderSizePixel = 0, Visible = false }, espLayer)
        o.boxStroke = stroke(o.box, C.inocente, 1.5)
        o.name = mk("TextLabel", {
            BackgroundTransparency = 1, Size = UDim2.fromOffset(140, 16), AnchorPoint = Vector2.new(0.5, 1),
            Font = Enum.Font.GothamBold, TextSize = 13, TextStrokeTransparency = 0.3,
            TextColor3 = Color3.new(1, 1, 1), Visible = false,
        }, espLayer)
        return o
    end

    local function hideESP(o)
        o.box.Visible, o.name.Visible = false, false
    end

    local function destroyESP(plr)
        local o = espObjects[plr]
        if not o then return end
        o.box:Destroy()
        o.name:Destroy()
        espObjects[plr] = nil
    end
    connect(Players.PlayerRemoving, destroyESP)

    local function updateESP(plr, o)
        local char = plr.Character
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        local root = char and char:FindFirstChild("HumanoidRootPart")
        local head = char and char:FindFirstChild("Head")
        if not (hum and root and head and hum.Health > 0) then return hideESP(o) end

        local role = getRole(plr)
        if not roleAllowed(role) then return hideESP(o) end
        local color = roleColor(role)

        local rootPos, onScreen = camera:WorldToViewportPoint(root.Position)
        if not onScreen then return hideESP(o) end

        local top = camera:WorldToViewportPoint(head.Position + Vector3.new(0, head.Size.Y / 2 + 0.3, 0))
        local bottom = camera:WorldToViewportPoint(root.Position - Vector3.new(0, 3, 0))
        local h = math.abs(bottom.Y - top.Y)
        local w = h * 0.55
        local cx, topY = rootPos.X, top.Y

        o.box.Visible = S.espBox
        if S.espBox then
            o.box.Position = UDim2.fromOffset(cx - w / 2, topY)
            o.box.Size = UDim2.fromOffset(w, h)
            o.boxStroke.Color = color
        end

        o.name.Visible = S.espName
        if S.espName then
            o.name.Position = UDim2.fromOffset(cx, topY - 2)
            o.name.Text = plr.DisplayName .. " [" .. role .. "]"
            o.name.TextColor3 = color
        end
    end

    X.update = function()
        for _, plr in ipairs(Players:GetPlayers()) do
            if plr ~= lp then
                local o = espObjects[plr]
                if not o then
                    o = createESP()
                    espObjects[plr] = o
                end
                runSafe("esp", updateESP, plr, o)
            end
        end
    end

    X.clear = function()
        for plr in pairs(espObjects) do destroyESP(plr) end
    end
end

-- 6. AUTO-PICKUP DE ARMA AO MORRER ----------------------------------------------
-- Quando um Tool (Knife/Gun) e largado no mapa (deixa de ser filho de um
-- Character e vira filho solto no workspace), teleporta ate o Handle pra
-- disparar o toque de equipar que o proprio jogo ja usa.
do
    local WEAPON_NAMES = { [ROLE_TOOLS.Assassino] = true, [ROLE_TOOLS.Xerife] = true }
    local grabbed = setmetatable({}, { __mode = "k" })

    local function isFreeDrop(tool)
        local parent = tool.Parent
        if not parent then return false end
        if parent:IsA("Model") and parent:FindFirstChildOfClass("Humanoid") then return false end -- ainda equipado
        if parent == lp.Backpack then return false end
        local pchar = lp.Character
        if pchar and (parent == pchar or parent:IsDescendantOf(pchar)) then return false end
        return true
    end

    local function grab(tool)
        if grabbed[tool] then return end
        local handle = tool:FindFirstChild("Handle")
        if not handle or not handle:IsA("BasePart") then return end
        local hum, root = getParts()
        if not hum then return end
        grabbed[tool] = true
        root.CFrame = CFrame.new(handle.Position)
        root.AssemblyLinearVelocity = Vector3.zero
        if toast then toast("Indo pegar " .. tool.Name) end
    end

    connect(workspace.DescendantAdded, function(inst)
        if not (inst:IsA("Tool") and WEAPON_NAMES[inst.Name]) then return end
        task.defer(function()
            runSafe("auto-pickup", function()
                if S.autoPickup and isFreeDrop(inst) then grab(inst) end
            end)
        end)
    end)
end

-- 7. AIMBOT XERIFE ---------------------------------------------------------------
-- No clique (Tool.Activated da Gun), prende a camera no assassino por uma
-- janela curta de frames -- mesma tecnica de BindToRenderStep com prioridade
-- acima da camera que qualquer aimbot de camera usa, so que disparado pelo
-- clique em vez de rodar o tempo todo.
-- Incerteza: assume que o script de tiro do jogo le a direcao da camera no
-- mesmo frame do clique; se o MM2 capturar a mira um frame depois, aumenta
-- SNAP_FRAMES abaixo.
do
    local SNAP_WINDOW = 0.12 -- segundos que a mira fica presa apos o clique
    local snapUntil = 0
    local gunConn

    local function onGunActivated()
        if not S.sheriffAimbot then return end
        local root = getMurdererRoot()
        if not root then
            if toast then toast("Nenhum assassino identificado ainda") end
            return
        end
        snapUntil = os.clock() + SNAP_WINDOW
    end

    local function bindGun(tool)
        if gunConn then gunConn:Disconnect() end
        gunConn = tool.Activated:Connect(function()
            runSafe("sheriff-aimbot-click", onGunActivated)
        end)
    end

    local function scanForGun(container)
        local tool = container and container:FindFirstChild(ROLE_TOOLS.Xerife)
        if tool and tool:IsA("Tool") then bindGun(tool) end
    end

    local function hookCharacter(char)
        scanForGun(char)
        connect(char.ChildAdded, function(child)
            if child.Name == ROLE_TOOLS.Xerife and child:IsA("Tool") then bindGun(child) end
        end)
    end

    connect(lp.CharacterAdded, hookCharacter)
    if lp.Character then hookCharacter(lp.Character) end
    if lp:FindFirstChildOfClass("Backpack") then scanForGun(lp.Backpack) end
    connect(lp.ChildAdded, function(child)
        if child:IsA("Backpack") then scanForGun(child) end
    end)

    pcall(function() RunService:UnbindFromRenderStep("MM2HubAim") end)
    RunService:BindToRenderStep("MM2HubAim", Enum.RenderPriority.Camera.Value + 1, function()
        if os.clock() >= snapUntil then return end
        local root = getMurdererRoot()
        if not root then return end
        local cam = workspace.CurrentCamera
        cam.CFrame = CFrame.new(cam.CFrame.Position, root.Position)
    end)
    conns[#conns + 1] = { Disconnect = function() RunService:UnbindFromRenderStep("MM2HubAim") end }
end

-- 8. INTERFACE: JANELA ALLBLACK, MENU LATERAL, COMPONENTES ----------------------
local DW, DH = 460, 300
local vp0 = camera.ViewportSize
local WIN_W = math.floor(math.clamp(math.min(vp0.X * 0.85, vp0.Y * 0.85 * (DW / DH), 560), 320, 560))
local WIN_H = math.floor(WIN_W * DH / DW)
local U = WIN_W / DW

local function px(n) return math.floor(n * U + 0.5) end
local function ts(n) return math.max(9, px(n)) end

local function setFont(obj, bold)
    local ok = pcall(function()
        obj.FontFace = Font.new("rbxasset://fonts/families/SourceSansPro.json",
            bold and Enum.FontWeight.Bold or Enum.FontWeight.Regular)
    end)
    if not ok then obj.Font = bold and Enum.Font.SourceSansBold or Enum.Font.SourceSans end
end

local function newText(parent, text, size, color, bold, align)
    local l = mk("TextLabel", {
        BackgroundTransparency = 1, Text = text, TextSize = ts(size), TextColor3 = color,
        TextXAlignment = align or Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
    }, parent)
    setFont(l, bold)
    return l
end

local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)

local gui = mk("ScreenGui", {
    Name = "MM2Hub", ResetOnSpawn = false, IgnoreGuiInset = true,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
})
if not pcall(function() gui.Parent = (gethui and gethui()) or game:GetService("CoreGui") end) or not gui.Parent then
    gui.Parent = lp:WaitForChild("PlayerGui")
end

local main = mk("Frame", {
    Name = "Main", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0.5, 0),
    Size = UDim2.fromOffset(WIN_W, WIN_H), BackgroundColor3 = C.bg, BorderSizePixel = 0,
}, gui)
corner(main, px(12))
stroke(main, C.border, math.max(1, px(2)))

local dragZone = mk("Frame", { Size = UDim2.fromOffset(WIN_W, px(40)), BackgroundTransparency = 1, Active = true }, main)

local titleBar = newText(main, "MM2 HUB", 22, WHITE, true, Enum.TextXAlignment.Left)
titleBar.Position = UDim2.fromOffset(px(16), px(8))
titleBar.Size = UDim2.fromOffset(px(200), px(26))

local fab, minimize, closeHub
do
    local function winBtn(x, fn, label)
        local b = mk("TextButton", {
            Position = UDim2.fromOffset(x, px(8)), Size = UDim2.fromOffset(px(26), px(24)),
            BackgroundColor3 = C.card, BorderSizePixel = 0, Text = label, TextColor3 = C.text,
            TextSize = ts(16), AutoButtonColor = true,
        }, main)
        setFont(b, true)
        corner(b, px(6))
        stroke(b, C.border, 1)
        b.MouseButton1Click:Connect(function() runSafe("botao", fn) end)
    end
    winBtn(WIN_W - px(68), function() minimize() end, "_")
    winBtn(WIN_W - px(36), function() closeHub() end, "x")
end

local CONTENT_H = px(300) - px(48)

local side = mk("ScrollingFrame", {
    Position = UDim2.fromOffset(px(10), px(44)), Size = UDim2.fromOffset(px(120), CONTENT_H),
    BackgroundColor3 = C.card, BackgroundTransparency = 0.2, BorderSizePixel = 0,
    ScrollBarThickness = math.max(2, px(3)), ScrollBarImageColor3 = C.border,
    CanvasSize = UDim2.new(), ScrollingDirection = Enum.ScrollingDirection.Y, ClipsDescendants = true,
}, main)
corner(side, px(8))
stroke(side, C.border, math.max(1, px(2)))

local navList = mk("Frame", {
    Position = UDim2.fromOffset(px(4), px(4)), Size = UDim2.new(1, -px(8), 0, 0),
    AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1,
}, side)
local navLayout = mk("UIListLayout", { Padding = UDim.new(0, px(4)), SortOrder = Enum.SortOrder.LayoutOrder }, navList)
navLayout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
    side.CanvasSize = UDim2.fromOffset(0, navLayout.AbsoluteContentSize.Y + px(8))
end)

local pageHolder = mk("Frame", {
    Position = UDim2.fromOffset(px(138), px(44)), Size = UDim2.fromOffset(WIN_W - px(148), CONTENT_H),
    BackgroundTransparency = 1, ClipsDescendants = true,
}, main)

local toastLabel = newText(gui, "", 13, C.mute, false, Enum.TextXAlignment.Center)
toastLabel.AnchorPoint = Vector2.new(0.5, 0)
toastLabel.Position = UDim2.new(0.5, 0, 0, px(8))
toastLabel.Size = UDim2.fromOffset(px(360), px(18))
toastLabel.TextStrokeTransparency = 0.5

local toastToken = 0
toast = function(text)
    toastLabel.Text = text
    toastToken = toastToken + 1
    local mine = toastToken
    task.delay(3, function()
        if toastToken == mine and toastLabel.Parent then toastLabel.Text = "" end
    end)
end

local orderCounter = 0
local function nextOrder()
    orderCounter = orderCounter + 1
    return orderCounter
end

local function newPage()
    local scroll = mk("ScrollingFrame", {
        Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, BorderSizePixel = 0,
        ScrollBarThickness = math.max(2, px(3)), ScrollBarImageColor3 = C.border,
        CanvasSize = UDim2.new(), Visible = false, ScrollingDirection = Enum.ScrollingDirection.Y,
    }, pageHolder)
    local list = mk("Frame", {
        Size = UDim2.new(1, -px(8), 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1,
    }, scroll)
    local layout = mk("UIListLayout", { Padding = UDim.new(0, px(8)), SortOrder = Enum.SortOrder.LayoutOrder }, list)
    layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
        scroll.CanvasSize = UDim2.fromOffset(0, layout.AbsoluteContentSize.Y + px(8))
    end)
    return { scroll = scroll, frame = list }
end

local function addCard(page)
    local holder = mk("Frame", {
        Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundColor3 = C.card, BorderSizePixel = 0, LayoutOrder = nextOrder(),
    }, page.frame)
    corner(holder, px(8))
    stroke(holder, C.border, math.max(1, px(2)))
    local inner = mk("Frame", {
        Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1,
    }, holder)
    mk("UIPadding", { PaddingTop = UDim.new(0, px(8)), PaddingBottom = UDim.new(0, px(8)) }, inner)
    mk("UIListLayout", { Padding = UDim.new(0, px(3)), SortOrder = Enum.SortOrder.LayoutOrder }, inner)
    return { frame = inner, scroll = page.scroll }
end

local function newRow(card, height)
    return mk("Frame", { Size = UDim2.new(1, 0, 0, px(height)), BackgroundTransparency = 1, LayoutOrder = nextOrder() }, card.frame)
end

local function rowLabel(row, text, o)
    o = o or {}
    local l = newText(row, text, o.size or 16, o.color or C.text, o.bold)
    l.Position = UDim2.fromOffset(px(14), 0)
    l.Size = UDim2.new(1, -px(14 + (o.reserve or 60)), 1, 0)
    return l
end

local function rowTitle(card, text)
    local row = newRow(card, 26)
    mk("Frame", {
        Position = UDim2.fromOffset(px(8), px(5)), Size = UDim2.fromOffset(math.max(2, px(3)), px(14)),
        BackgroundColor3 = C.accent, BorderSizePixel = 0,
    }, row)
    rowLabel(row, text, { bold = true, size = 18 })
    return row
end

local function rowDesc(card, text)
    local box = mk("Frame", {
        Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1, LayoutOrder = nextOrder(),
    }, card.frame)
    mk("UIPadding", { PaddingLeft = UDim.new(0, px(14)), PaddingRight = UDim.new(0, px(10)) }, box)
    local l = newText(box, text, 13, C.mute, false)
    l.Size = UDim2.new(1, 0, 0, 0)
    l.AutomaticSize = Enum.AutomaticSize.Y
    l.TextWrapped = true
    l.TextTruncate = Enum.TextTruncate.None
    l.TextYAlignment = Enum.TextYAlignment.Top
end

local function addToggleControl(row, key, opts)
    opts = opts or {}
    local TW, TH, KS = px(32), px(17), px(12)
    local track = mk("TextButton", {
        AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -px(10), 0.5, 0),
        Size = UDim2.fromOffset(TW, TH), Text = "", AutoButtonColor = false, BorderSizePixel = 0,
    }, row)
    corner(track, TH // 2)
    local trackStroke = stroke(track, C.border, 1)
    local knob = mk("Frame", { AnchorPoint = Vector2.new(0, 0.5), Size = UDim2.fromOffset(KS, KS), BorderSizePixel = 0 }, track)
    corner(knob, KS // 2)

    local function paint()
        local on = S[key]
        knob.Position = on and UDim2.new(1, -(KS + px(2)), 0.5, 0) or UDim2.new(0, px(2), 0.5, 0)
        track.BackgroundColor3 = on and C.accent or C.boxBg
        trackStroke.Color = on and WHITE or C.border
        knob.BackgroundColor3 = on and BLACK or C.mute
    end

    local api = {}
    function api.set(value)
        S[key] = value
        paint()
        if opts.onChange then runSafe(key, opts.onChange, value) end
    end
    track.MouseButton1Click:Connect(function() api.set(not S[key]) end)
    paint()
    Reg[key] = api
end

local function rowToggle(card, text, key, opts)
    local row = newRow(card, 26)
    rowLabel(row, text, { reserve = 50 })
    addToggleControl(row, key, opts)
end

local function boxButton(row, w, h, text)
    local b = mk("TextButton", {
        AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -px(10), 0.5, 0),
        Size = UDim2.fromOffset(px(w), px(h)), BackgroundColor3 = C.boxBg, BorderSizePixel = 0,
        Text = text or "", TextColor3 = C.text, TextSize = ts(13), AutoButtonColor = true,
    }, row)
    setFont(b, true)
    corner(b, px(5))
    stroke(b, C.border, 1)
    return b
end

local function rowAction(card, text, buttonText, fn)
    local row = newRow(card, 26)
    rowLabel(row, text, { reserve = 70 })
    local b = boxButton(row, 60, 20, buttonText)
    b.MouseButton1Click:Connect(function() runSafe(text, fn) end)
    return row
end

-- menu lateral ------------------------------------------------------------
local navItems, pagesByKey = {}, {}
local ON_FILL, OFF_FILL = Color3.fromRGB(40, 40, 44), BLACK
local ON_STROKE, OFF_STROKE = WHITE, C.border

local function selectNav(key)
    for k, item in pairs(navItems) do
        local on = k == key
        item.bg.BackgroundColor3 = on and ON_FILL or OFF_FILL
        item.bg.BackgroundTransparency = on and 0 or 1
        item.bgStroke.Color = on and ON_STROKE or OFF_STROKE
        item.bgStroke.Transparency = on and 0 or 0.6
        pagesByKey[k].scroll.Visible = on
    end
end

local function addNav(key, label, page, index)
    pagesByKey[key] = page
    local item = mk("Frame", { Size = UDim2.new(1, 0, 0, px(32)), BackgroundTransparency = 1, LayoutOrder = index }, navList)
    local bg = mk("Frame", { Position = UDim2.fromOffset(px(3), 0), Size = UDim2.fromOffset(px(108), px(32)), BorderSizePixel = 0 }, item)
    corner(bg, px(6))
    local bgStroke = stroke(bg, OFF_STROKE, 1)
    local text = newText(item, label, 14, WHITE, true, Enum.TextXAlignment.Center)
    text.Position = UDim2.fromOffset(px(3), 0)
    text.Size = UDim2.fromOffset(px(108), px(32))
    local btn = mk("TextButton", { Position = UDim2.fromOffset(px(3), 0), Size = UDim2.fromOffset(px(108), px(32)), BackgroundTransparency = 1, Text = "" }, item)
    btn.MouseButton1Click:Connect(function() runSafe("menu", selectNav, key) end)
    navItems[key] = { bg = bg, bgStroke = bgStroke }
end

-- 9. PAGINAS ---------------------------------------------------------------------
local pageEsp = newPage()
do
    local roles = addCard(pageEsp)
    rowTitle(roles, "ESP de papel")
    rowToggle(roles, "Mostrar Assassino", "espAssassino")
    rowToggle(roles, "Mostrar Xerife", "espXerife")
    rowToggle(roles, "Mostrar Inocente", "espInocente")
    rowDesc(roles, "So identifica o papel depois que a faca/arma e equipada. Enquanto guardada, aparece como Inocente.")

    local extras = addCard(pageEsp)
    rowTitle(extras, "Visual")
    rowToggle(extras, "Caixa", "espBox")
    rowToggle(extras, "Nome", "espName")
end

local pageAuto = newPage()
do
    local auto = addCard(pageAuto)
    rowTitleToggle = rowTitleToggle -- placeholder evitado: usa rowToggle normal abaixo
    rowTitle(auto, "Auto-Pickup")
    rowToggle(auto, "Pegar arma ao morrer", "autoPickup")
    rowDesc(auto, "Quando a Knife ou a Gun sao largadas no mapa, teleporta ate o Handle pra disparar o toque de equipar do proprio jogo.")
end

local pageAim = newPage()
do
    local aim = addCard(pageAim)
    rowTitle(aim, "Aimbot Xerife")
    rowToggle(aim, "Ativar", "sheriffAimbot")
    rowDesc(aim, "So funciona com a Gun equipada e um Assassino ja identificado (faca equipada). Ao clicar pra atirar, a mira prende no assassino por uma janela curta.")
end

local pageCfg = newPage()
do
    local cfg = addCard(pageCfg)
    rowTitle(cfg, "Configuracao")
    rowAction(cfg, "Salvar ajustes", "Salvar", function()
        if saveConfig() then toast("Configuracao salva") else toast("Sem writefile no executor") end
    end)
    rowAction(cfg, "Redefinir tudo", "Reset", function()
        for key, api in pairs(Reg) do
            if S[key] ~= DEFAULTS[key] then api.set(DEFAULTS[key]) end
        end
        toast("Configuracoes redefinidas")
    end)
end

addNav("ESP", "ESP", pageEsp, 1)
addNav("AUTO", "AUTO", pageAuto, 2)
addNav("AIMBOT", "AIMBOT", pageAim, 3)
addNav("CONFIG", "CONFIG", pageCfg, 4)
selectNav("ESP")

-- botao flutuante + arrastar + fechar --------------------------------------
fab = mk("TextButton", {
    Size = UDim2.fromOffset(px(44), px(44)), Position = UDim2.new(0, px(12), 0.4, 0),
    BackgroundColor3 = C.card, Text = "MM2", TextColor3 = WHITE, TextSize = ts(13),
    AutoButtonColor = false, BorderSizePixel = 0, Active = true, Visible = false,
}, gui)
setFont(fab, true)
corner(fab, px(10))
stroke(fab, C.border, 1)

local function isPress(input)
    return input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
end

local function clampOnScreen(target)
    local vp = workspace.CurrentCamera.ViewportSize
    local pos, size = target.AbsolutePosition, target.AbsoluteSize
    local m = px(50)
    local dx, dy = 0, 0
    if pos.X > vp.X - m then dx = (vp.X - m) - pos.X
    elseif pos.X + size.X < m then dx = m - (pos.X + size.X) end
    if pos.Y < 0 then dy = -pos.Y
    elseif pos.Y > vp.Y - m then dy = (vp.Y - m) - pos.Y end
    if dx ~= 0 or dy ~= 0 then
        local p = target.Position
        target.Position = UDim2.new(p.X.Scale, p.X.Offset + dx, p.Y.Scale, p.Y.Offset + dy)
    end
end

local function makeDraggable(handle, target, onTap)
    local activeInput, dragStart, startPos, moved
    handle.InputBegan:Connect(function(input)
        if isPress(input) then
            activeInput, dragStart, startPos, moved = input, input.Position, target.Position, false
        end
    end)
    connect(UserInputService.InputChanged, function(input)
        if not activeInput then return end
        if input == activeInput or input.UserInputType == Enum.UserInputType.MouseMovement then
            local d = input.Position - dragStart
            if not moved and Vector2.new(d.X, d.Y).Magnitude > 6 then moved = true end
            if moved then
                target.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
            end
        end
    end)
    connect(UserInputService.InputEnded, function(input)
        if activeInput and (input == activeInput or (input.UserInputType == Enum.UserInputType.MouseButton1 and activeInput.UserInputType == Enum.UserInputType.MouseButton1)) then
            local wasMoved = moved
            activeInput = nil
            if wasMoved then clampOnScreen(target) elseif onTap then runSafe("toque", onTap) end
        end
    end)
end

local function toggleMenu()
    local show = not main.Visible
    main.Visible = show
    fab.Visible = not show
end
minimize = function() toggleMenu() end

local function unload()
    for k, v in pairs(S) do
        if type(v) == "boolean" then S[k] = false end
    end
    pcall(X.clear)
    for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
    pcall(function() gui:Destroy() end)
    env.MM2HubUnload = nil
end
closeHub = function() unload() end

makeDraggable(dragZone, main)
makeDraggable(fab, fab, toggleMenu)
env.MM2HubUnload = unload

connect(UserInputService.InputBegan, function(input, processed)
    if not processed and input.KeyCode == Enum.KeyCode.RightShift then toggleMenu() end
end)

toast("MM2 Hub carregado")

-- 10. LOOP PRINCIPAL -------------------------------------------------------------
connect(RunService.RenderStepped, function()
    camera = workspace.CurrentCamera
    if not camera then return end
    X.update()
end)

end -- fim MM2HubMain

local ok, err = xpcall(MM2HubMain, function(e)
    return tostring(e) .. "\n" .. debug.traceback()
end)
if not ok then
    showFatal(err)
end
-- MM2HUB_END
