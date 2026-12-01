-- SolfaGuild - Oro: solo cuenta el oro acumulado (vida de la cuenta).
-- La primera vez que entras con un personaje se suma el oro que ya tenía; a
-- partir de ahí suma todo lo que gana. No cuenta el oro que llega de tus alters ni de
-- otros Solfamidas, por correo o comerciando: lo de tus alters ya se contó al ganarlo y
-- lo de la guild suele ser un préstamo que se devuelve (prestar no resta, devolverlo no suma).

local _, ns = ...
local SG = ns.SG

local Gold = SG:RegisterModule("Gold", {})
SG.Gold = Gold

local last
local ignore = { amount = 0, until_ = 0 }   -- correo
local trade = { amount = 0, until_ = 0 }    -- comercio

-- ¿Es uno de mis personajes o un Solfamida? El nombre puede venir sin apellido.
local function friendly(name)
    name = SG:Open(name)
    if type(name) ~= "string" or name == "" then return false end
    local short = SG:Short(name)
    if SG.db.my.chars[short] or SG.roster[short] then return true end
    if short:find(" ", 1, true) then return false end
    local prefix = short .. " "
    for full in pairs(SG.db.my.chars) do
        if full:sub(1, #prefix) == prefix then return true end
    end
    for full in pairs(SG.roster) do
        if full:sub(1, #prefix) == prefix then return true end
    end
    return false
end
Gold.Friendly = friendly

-- Lo que hay que descontar de una subida de dinero
local function consume(t, delta)
    if t.amount <= 0 then return delta end
    if GetTime() > t.until_ then t.amount = 0 return delta end
    local skip = math.min(delta, t.amount)
    t.amount = t.amount - skip
    return delta - skip
end

local function fmt(v) return SG:FormatMoney(v) end

local function checkMilestones()
    if not SG:Feature("gold") then return end
    local t = SG.Milestones:MyTotals()
    SG.Milestones:Check("goldE", SG.Texts.goldEarned, t.earned, "HITO DE ORO", nil, fmt)
end

-- Primera vez con este personaje: su oro actual entra en el acumulado
local function seed(c, money)
    c.earned = (c.earned or 0) + money
    c.goldSeeded = true
    c.seededWith = money   -- para no contarlo dos veces si luego se recupera la cuenta
    SG:MarkDirty()
    checkMilestones()
end

-- al acabar la recuperación de datos se miran los hitos que se saltaron
SG:Listen("RESTORE_DONE", function() checkMilestones() end)

function Gold:OnLogin()
    last = GetMoney()
    local c = SG:MyChar()
    -- si el WoW aún devuelve 0, esperamos al primer cambio de dinero
    if not c.goldSeeded and last > 0 then seed(c, last) end
    -- correo de un alter propio o de un Solfamida (o devuelto) => no es oro "ganado"
    local function onTake(index)
        if type(index) ~= "number" then return end
        local _, _, sender, _, money, _, _, _, _, wasReturned = GetInboxHeaderInfo(index)
        if money and money > 0 and (wasReturned or friendly(sender)) then
            ignore.amount = ignore.amount + money
            ignore.until_ = GetTime() + 5
        end
    end
    if TakeInboxMoney then hooksecurefunc("TakeInboxMoney", onTake) end
    if AutoLootMailItem then hooksecurefunc("AutoLootMailItem", onTake) end
end

-- Comercio con un Solfamida: lo que te da no es oro ganado. Se apunta cada vez que cambia
-- la oferta o alguien acepta; el comercio se cierra justo después de aceptar los dos.
local function onTrade()
    local money = GetTargetTradeMoney and SG:Open(GetTargetTradeMoney())
    local who = SG:UnitFull("NPC")
    if type(money) == "number" and money > 0 and friendly(who) then
        trade.amount, trade.until_ = money, GetTime() + 10
    else
        trade.amount = 0
    end
end
SG:On("TRADE_MONEY_CHANGED", onTrade)
SG:On("TRADE_ACCEPT_UPDATE", onTrade)

SG:On("PLAYER_MONEY", function()
    local now = GetMoney()
    local c = SG:MyChar()
    if not c.goldSeeded then
        last = now
        seed(c, now)
        return
    end
    if not last then last = now; return end
    local delta = now - last
    last = now
    if delta <= 0 then return end
    delta = consume(trade, consume(ignore, delta))
    if delta <= 0 then return end
    c.earned = (c.earned or 0) + delta
    SG:MarkDirty()
    checkMilestones()
end)
