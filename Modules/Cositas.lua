-- SolfaGuild - Cositas: estadísticas tontas por personaje (peces, saltos, muertes...).
-- Las categorías (títulos y descripciones) están en Texts.cositas.
--
-- Rendimiento: casi todo sale de eventos raros o de enganches a funciones
-- (saltar, /roll, emotes...). Lo único que corre a menudo es el registro de
-- combate (curación, bufos, resurrecciones, jabalíes y caídas): tiene su propio
-- marco y lo primero que hace es comparar el GUID de origen/destino con el
-- tuyo, así que lo que no sea tuyo se descarta sin más trabajo.
-- Los contadores no fuerzan envíos: viajan con el perfil, que sale cada minuto si ha cambiado.
--
-- En Forever no hay registro de combate (ver la sección "Forever"):
-- Paracaidista, por el resumen de muerte. Buffon y Ángel de la guarda, por los
-- hechizos que lanzas. P.E.T.A., por la línea de experiencia. Sorakambulancia, por el
-- medidor de daño del propio juego (C_DamageMeter, lo mismo que usa Details).
-- Las distancias (No pilló el vuelo, Va flying) usan las coordenadas del mapa (C_Map).

local _, ns = ...
local SG = ns.SG

local Cos = SG:RegisterModule("Cositas", {})
SG.Cositas = Cos

local band = bit.band
local TYPE_PLAYER = COMBATLOG_OBJECT_TYPE_PLAYER or 0x400
local LOOT_NEED = 1
-- segundos entre muestras de los contadores de tiempo; impar a propósito para
-- que los tiempos no salgan siempre múltiplos de 5 y haya menos empates
local TICK = 3
local SESSION_GAP = 180        -- si pasa menos que esto entre muestras (un /reload) la sesión sigue

-- emotes que cuentan para "Sobón"
local CUDDLY = { HUG = true, KISS = true, PET = true, CUDDLE = true, TICKLE = true, LOVE = true, FLIRT = true }
-- nombres de jabalí (cliente en español o en inglés)
local BOAR_NAMES = { "jaba", "boar" }
local HERB_SPELL = 2366        -- Recoger hierbas (todos los rangos se llaman igual)
local JUMP_AIR = 1.5           -- s: más de lo que dura un salto normal en el aire

local stats       -- SG:MyChar().cositas (nil hasta entrar al juego)
local enabled = true
local myGUID
local lastFall, lastFish = 0, 0

local function add(key, n)
    if not stats or not enabled then return end
    stats[key] = (stats[key] or 0) + (n or 1)
end

-- Lo que se puede hacer con una macro sin coste: segundos entre uno que cuente y el siguiente.
-- Se guarda por cuenta y sin viajar en el perfil, para que ni un /reload ni un alter lo reinicien.
local LIMITS = { hugs = 120, inspect = 120, duels = 120, rolls = 60, mail = 30 }

local function addLimited(key)
    if not stats or not enabled then return end
    local all = SG.db.my.cositasLimits or {}
    SG.db.my.cositasLimits = all
    local seen = all[key] or {}
    all[key] = seen
    local now = SG:Now()
    if seen.last and now - seen.last < LIMITS[key] then return end
    seen.last = now
    seen.who = nil      -- de versiones anteriores
    add(key)
end

local function spellName(id)
    if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end
    return GetSpellInfo and (GetSpellInfo(id)) or nil
end

-- Convierte un texto del juego ("Creas: %s.") en patrón de búsqueda. Así
-- funciona en cualquier idioma: el propio juego da el texto en el del cliente.
local function toPattern(fmt)
    if type(fmt) ~= "string" then return nil end
    fmt = fmt:gsub("%%%d%$([sd])", "%%%1")                      -- "%1$s" -> "%s"
    fmt = fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
    fmt = fmt:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
    return "^" .. fmt .. "$"
end

local CREATED_MULTI = toPattern(LOOT_ITEM_CREATED_SELF_MULTIPLE)
local CREATED       = toPattern(LOOT_ITEM_CREATED_SELF)

-- Línea de fin de duelo. El juego da "%1$s" al ganador y "%2$s" al perdedor, en el orden de
-- cada idioma. Devuelve el patrón y en qué captura sale el ganador.
local function duelLine(fmt, loserFirst)
    local pattern = toPattern(fmt)
    if not pattern then return nil end
    local first = fmt:match("%%(%d)%$s")
    if first then return { pattern = pattern, winner = tonumber(first) } end
    return { pattern = pattern, winner = loserFirst and 2 or 1 }
end

local DUEL_LINES = {
    duelLine(DUEL_WINNER_KNOCKOUT),
    duelLine(DUEL_WINNER_RETREAT, true),
}

-- Línea con argumentos que el idioma puede reordenar ("%2$d"): devuelve el patrón y, para
-- cada captura, a qué argumento del texto original corresponde.
local function argLine(fmt)
    local pattern = toPattern(fmt)
    if not pattern then return nil end
    local order, n = {}, 0
    for pos in fmt:gmatch("%%(%d*)%$?[sd]") do
        n = n + 1
        order[n] = tonumber(pos) or n
    end
    return { pattern = pattern, order = order }
end

local function argsOf(line, msg)
    if not line then return nil end
    local caps = { msg:match(line.pattern) }
    if not caps[1] then return nil end
    local args = {}
    for i, v in ipairs(caps) do args[line.order[i]] = v end
    return args
end

-- Tiradas para "Potra": /roll (nombre, tirada, mínimo, máximo) y el reparto de botín
-- (tirada, objeto, nombre). Solo cuentan las de 1 a 100, que son las que se pueden comparar.
local ROLL_LINE = argLine(RANDOM_ROLL_RESULT)
local LOOT_ROLL_LINES = {}
-- por nombre: si una cadena no existe en este cliente, se salta sin cortar la lista
for _, name in ipairs({ "LOOT_ROLL_ROLLED_NEED_ROLE_BONUS", "LOOT_ROLL_ROLLED_NEED", "LOOT_ROLL_ROLLED_GREED" }) do
    LOOT_ROLL_LINES[#LOOT_ROLL_LINES + 1] = argLine(_G[name])
end
Cos.MIN_ROLLS = 20     -- tiradas que hacen falta para salir en la clasificación

local function addRoll(n)
    n = tonumber(n)
    if not n or n < 1 or n > 100 then return end
    add("rollSum", n)
    add("rollCount")
end

---------------------------------------------------------------------------
-- Registro de combate (solo lo tuyo)
---------------------------------------------------------------------------
local function isBoar(name)
    if not name then return false end
    name = name:lower()
    for _, b in ipairs(BOAR_NAMES) do
        if name:find(b, 1, true) then return true end
    end
    return false
end

local function fromMe(sub, destName, destFlags, a15, a16)
    local toPlayer = band(destFlags or 0, TYPE_PLAYER) > 0
    if sub == "SPELL_HEAL" or sub == "SPELL_PERIODIC_HEAL" then
        local effective = (a15 or 0) - (a16 or 0)     -- curado - sobrecuración
        if toPlayer and effective > 0 then add("heal", effective) end
    elseif sub == "SPELL_AURA_APPLIED" or sub == "SPELL_AURA_REFRESH" then
        if toPlayer and a15 == "BUFF" then add("buffs") end
    elseif sub == "SPELL_RESURRECT" then
        if toPlayer then add("rez") end
    elseif sub == "PARTY_KILL" then
        if isBoar(destName) then add("boars") end
    end
end

local cl = CreateFrame("Frame")
cl:SetScript("OnEvent", function()
    if not stats or not enabled then return end
    local _, sub, _, src, _, _, _, dest, destName, destFlags, _, a12, _, _, a15, a16 = CombatLogGetCurrentEventInfo()
    if src == myGUID then
        if dest ~= myGUID then fromMe(sub, destName, destFlags, a15, a16) end
    elseif dest == myGUID then
        if sub == "ENVIRONMENTAL_DAMAGE" and type(a12) == "string" and a12:upper() == "FALLING" then
            lastFall = GetTime()
        end
    elseif sub == "PARTY_KILL" and src and src == UnitGUID("pet") then
        if isBoar(destName) then add("boars") end
    end
end)

---------------------------------------------------------------------------
-- Muertes
---------------------------------------------------------------------------
-- ¿Hay alguien más del grupo ya muerto?
local function groupMateDead()
    local n = GetNumGroupMembers and GetNumGroupMembers() or 0
    local prefix = (IsInRaid and IsInRaid()) and "raid" or "party"
    for i = 1, n do
        local u = prefix .. i
        if SG:Open(UnitExists(u)) and not SG:Open(UnitIsUnit(u, "player")) and SG:Open(UnitIsDeadOrGhost(u)) then return true end
    end
    return false
end

local function inGroup()
    if IsInGroup then return IsInGroup() end
    return (GetNumGroupMembers and GetNumGroupMembers() or 0) > 0
end

-- Solo la caída: ahogarse, la fatiga o la lava no cuentan
local function fellToDeath()
    local best = SG:LastRecap()
    local env = best and SG:Open(best.environmentalType)
    return env ~= nil and tostring(env):lower() == "falling"
end

local lastDeath = -math.huge
SG:On("PLAYER_DEAD", function()
    -- en Forever el juego repite el evento al liberar el espíritu
    local now = GetTime()
    if now - lastDeath < 30 then return end
    lastDeath = now
    add("deaths")
    if inGroup() and not groupMateDead() then add("leeroy") end
    if SG.HasCombatLog then
        if now - lastFall < 2 then add("falls") end
    else
        C_Timer.After(1, function()
            if fellToDeath() then add("falls") end
        end)
    end
end)

---------------------------------------------------------------------------
-- Eventos sueltos
---------------------------------------------------------------------------
SG:On("LOOT_OPENED", function()
    if IsFishingLoot and IsFishingLoot() and GetTime() - lastFish > 1 then
        lastFish = GetTime()
        add("fish")
    end
end)

SG:On("MAIL_SEND_SUCCESS", function() addLimited("mail") end)

-- Broker: un objeto comprado en la casa de subastas (pujando o con compra inmediata) llega
-- por correo con factura de comprador. Cuenta al sacarlo del correo, una vez por carta.
local boughtSeen = {}   -- [carta] = GetTime()
local function onTakeMail(index)
    if type(index) ~= "number" or not GetInboxInvoiceInfo then return end
    local kind, item = GetInboxInvoiceInfo(index)
    if kind ~= "buyer" then return end
    local _, _, sender, subject = GetInboxHeaderInfo(index)
    local key = tostring(sender) .. "|" .. tostring(subject) .. "|" .. tostring(item)
    local now = GetTime()
    if boughtSeen[key] and now - boughtSeen[key] < 5 then return end
    boughtSeen[key] = now
    add("ah")
end

SG:On("CHAT_MSG_LOOT", function(msg)
    if not msg then return end
    local _, n = nil, nil
    if CREATED_MULTI then _, n = msg:match(CREATED_MULTI) end
    if n then add("crafted", tonumber(n) or 1)
    elseif CREATED and msg:match(CREATED) then add("crafted") end
end)

-- El nombre de la línea puede venir con o sin apellido, como enlace de jugador
-- ("|Hplayer:Ana|h[Ana]|h") o, en algunas líneas, como "tú" (YOU)
local function isMe(name)
    if type(name) ~= "string" then return false end
    name = name:match("|h%[?([^%]|]+)%]?|h") or name
    name = strtrim(name)
    if YOU and name:lower() == YOU:lower() then return true end
    return SG:Short(name) == SG:MyName() or name == SG:Open((UnitName("player")))
end

local function solfamida(name)
    local short = SG:Short(name)
    if SG.roster[short] then return short end
    for member in pairs(SG.roster) do
        if strsplit(" ", member) == name then return member end
    end
end

-- Solfamicida: solo se mira la línea si es un duelo; las de duelos ajenos no cuentan
local function onDuelLine(msg)
    for _, line in pairs(DUEL_LINES) do
        local first, second = msg:match(line.pattern)
        if first then
            local winner, loser = first, second
            if line.winner == 2 then winner, loser = second, first end
            if isMe(winner) and not isMe(loser) and solfamida(loser) then addLimited("duels") end
            return
        end
    end
end

SG:On("CHAT_MSG_SYSTEM", function(msg)
    msg = SG:Open(msg)
    if type(msg) ~= "string" then return end
    onDuelLine(msg)
    local roll = argsOf(ROLL_LINE, msg)
    if roll and isMe(roll[1]) and tonumber(roll[3]) == 1 and tonumber(roll[4]) == 100 then addRoll(roll[2]) end
end)

-- Potra: las tiradas de Necesidad y Codicia del reparto de botín, solo las mías
SG:On("CHAT_MSG_LOOT", function(msg)
    msg = SG:Open(msg)
    if type(msg) ~= "string" then return end
    for _, line in ipairs(LOOT_ROLL_LINES) do
        local args = argsOf(line, msg)
        if args then
            if args[3] and isMe(args[3]) then addRoll(args[1]) end
            return
        end
    end
end)

---------------------------------------------------------------------------
-- Forever: Buffon y Ángel de la guarda, por los hechizos que lanzas a otros
---------------------------------------------------------------------------
-- Primer rango de cada hechizo: los demás rangos se llaman igual y se compara por nombre
local BUFF_SPELLS = {
    1243, 14752, 976, 17, 6346, 10060, 1706,                -- sacerdote
    21562, 27681, 27683,                                    -- sacerdote, de grupo
    1459, 1008, 604, 23028,                                 -- mago
    1126, 467, 29166, 21849,                                -- druida
    19740, 19742, 20217, 1038, 19977, 20911, 1044, 1022, 6940,   -- paladín
    25782, 25894, 25898, 25895, 25890, 25899,               -- paladín, superiores
    5697, 132, 11743,                                       -- brujo
    131, 546,                                               -- chamán
}
local REZ_SPELLS = { 2006, 7328, 2008, 20484 }
local BUFF_REPEAT = 300     -- s sin volver a contar el mismo bufo al mismo jugador
local REZ_FORGET = 600      -- s sin volver a contar a quien sigue muerto y no se puede ver

local spellKind             -- [nombre del hechizo] = "buff" o "rez"
local casts = {}            -- [identificador del lanzamiento] = { kind, spell, target, t }
local buffed, rezzed = {}, {}   -- [hechizo|jugador] y [jugador] = GetTime()

local function buildSpellKinds()
    spellKind = {}
    for _, id in ipairs(BUFF_SPELLS) do
        local n = spellName(id)
        if n then spellKind[n] = "buff" end
    end
    for _, id in ipairs(REZ_SPELLS) do
        local n = spellName(id)
        if n then spellKind[n] = "rez" end
    end
end

local function onCastSent(target, castGUID, spellID)
    target, spellID = SG:Open(target), SG:Open(spellID)
    if not spellKind or not spellID or not castGUID or type(target) ~= "string" or target == "" then return end
    local spell = spellName(spellID)
    local kind = spell and spellKind[spell]
    if not kind then return end
    target = SG:Short(target)
    if target == SG:MyName() or target == (UnitName("player")) then return end
    -- a mascotas y criaturas no; solo se puede saber si lo tienes de objetivo
    if SG:UnitFull("target") == target and not SG:Open(UnitIsPlayer("target")) then return end
    casts[castGUID] = { kind = kind, spell = spell, target = target, t = GetTime() }
end

local function onCastDone(castGUID)
    local c = castGUID and casts[castGUID]
    if not c then return end
    casts[castGUID] = nil
    local now = GetTime()
    if c.kind == "buff" then
        local k = c.spell .. "|" .. c.target
        -- repetirlo renueva la espera: quien lo spamea no suma nunca
        if not buffed[k] or now - buffed[k] >= BUFF_REPEAT then add("buffs") end
        buffed[k] = now
    elseif not rezzed[c.target] then
        add("rez")
        rezzed[c.target] = now
    end
end

-- Quien ya estaba resucitado y sigue muerto (aceptando o ausente) no vuelve a contar
-- hasta que se le vea vivo. Si no va en tu grupo ni es tu objetivo, se olvida con el tiempo.
local function forgetRezzed(now)
    for name, t in pairs(rezzed) do
        local unit = SG:GroupUnit(name) or (SG:UnitFull("target") == name and "target") or nil
        if now - t > REZ_FORGET or (unit and SG:Open(UnitIsDeadOrGhost(unit)) == false) then
            rezzed[name] = nil
        end
    end
    for k, t in pairs(buffed) do
        if now - t > BUFF_REPEAT then buffed[k] = nil end
    end
    for k, c in pairs(casts) do
        if now - c.t > 60 then casts[k] = nil end
    end
end

---------------------------------------------------------------------------
-- Forever: P.E.T.A., por la línea de experiencia ("Jabalí muere, ganas 12...")
---------------------------------------------------------------------------
local function xpPattern(fmt)
    if type(fmt) ~= "string" then return nil end
    fmt = fmt:gsub("%%%d%$([sd])", "%%%1")
    local middle = fmt:match("^%%s(.-)%%d")
    if not middle then return nil end
    return "^(.-)" .. middle:gsub("([%(%)%.%+%-%*%?%[%]%^%$%%])", "%%%1")
end

local XP_LINE = xpPattern(COMBATLOG_XPGAIN_FIRSTPERSON)

if not SG.HasCombatLog then
    SG:On("CHAT_MSG_COMBAT_XP_GAIN", function(msg)
        msg = SG:Open(msg)
        if not XP_LINE or type(msg) ~= "string" then return end
        if isBoar(msg:match(XP_LINE)) then add("boars") end
    end)
end

---------------------------------------------------------------------------
-- Forever: Sorakambulancia, por el medidor del propio juego. Los valores están ocultos
-- en combate, así que se lee al salir, y de cada sesión solo se suma lo nuevo.
---------------------------------------------------------------------------
local healSeen             -- [sesión] = curación ya sumada (nil hasta la primera lectura)

local function readHealing(baseline)
    local DM = C_DamageMeter
    if not (DM and DM.GetAvailableCombatSessions and DM.GetCombatSessionFromID) or SG:InCombat() then return end
    local healType = (Enum and Enum.DamageMeterType and Enum.DamageMeterType.HealingDone) or 2
    for _, s in ipairs(DM.GetAvailableCombatSessions() or {}) do
        local id = SG:Open(s.sessionID)
        local session = id and DM.GetCombatSessionFromID(id, healType)
        local sources = session and SG:Open(session.combatSources)
        for _, src in ipairs(type(sources) == "table" and sources or {}) do
            if SG:Open(src.isLocalPlayer) then
                local total = SG:Open(src.totalAmount)
                if type(total) == "number" then
                    if not baseline and total > (healSeen[id] or 0) then add("heal", total - (healSeen[id] or 0)) end
                    healSeen[id] = total
                end
                break
            end
        end
    end
end

if not SG.HasCombatLog and C_DamageMeter then
    SG:On("PLAYER_REGEN_ENABLED", function()
        C_Timer.After(3, function() if healSeen then SG:Try(readHealing) end end)
    end)
    SG:On("DAMAGE_METER_COMBAT_SESSION_UPDATED", function()
        if healSeen and not SG:InCombat() then SG:Try(readHealing) end
    end)
    SG:On("DAMAGE_METER_RESET", function()
        if healSeen then wipe(healSeen) end
    end)
end

local herbName
local spells = CreateFrame("Frame")
spells:SetScript("OnEvent", function(_, event, unit, a, b, c)
    if unit ~= "player" then return end
    if event == "UNIT_SPELLCAST_SENT" then
        onCastSent(a, b, c)       -- objetivo, identificador del lanzamiento, hechizo
        return
    end
    onCastDone(a)                 -- identificador del lanzamiento, hechizo
    if herbName and b and spellName(b) == herbName then add("herbs") end
end)

-- La peluquería no existe en Classic Era: si el evento no existe, no se registra
local barber = CreateFrame("Frame")
pcall(barber.RegisterEvent, barber, "BARBER_SHOP_APPEARANCE_APPLIED")
barber:SetScript("OnEvent", function() add("barber") end)

---------------------------------------------------------------------------
-- Contadores de tiempo y sesión
---------------------------------------------------------------------------
-- Ciudades principales (identificador del mapa: vale en cualquier idioma)
local CAPITALS = {
    [1454] = true,   -- Orgrimmar
    [1456] = true,   -- Cima del Trueno
    [1458] = true,   -- Entrañas
}
Cos.CAPITALS = CAPITALS

-- ¿Estoy en una ciudad principal? El mapa o el que lo contiene (un barrio, una cueva...)
local function inCapital()
    local Mp = C_Map
    if not (Mp and Mp.GetBestMapForUnit) then return false end
    local id = SG:Open(Mp.GetBestMapForUnit("player"))
    for _ = 1, 3 do
        if not id then return false end
        if CAPITALS[id] then return true end
        local info = Mp.GetMapInfo and Mp.GetMapInfo(id)
        id = info and info.parentMapID
    end
    return false
end

-- Pasmao y Pasmao fit, por la velocidad: en montura también. Pasmao cuenta aunque estés ausente.
local function tickCapital()
    if not inCapital() then return end
    local speed = GetUnitSpeed and SG:Open((GetUnitSpeed("player")))
    if type(speed) == "number" then add(speed > 0 and "orgMove" or "orgIdle", TICK) end
end

-- Distancias recorridas, en yardas, en dos categorías que nunca cuentan a la vez:
--   walked: a pie, en montura o por el suelo (no volando, ni en taxi, ni cayendo, ni nadando).
--   flown:  volando (IsFlying) o en taxi.
-- Se mide en horizontal (las coordenadas del mundo son un plano), así que caer de un
-- acantilado o subir y bajar no suma. Un movimiento de menos de TRACK_STEP yardas desde el
-- último punto contado no suma: el spam de teclas en el sitio (saltar, ir de lado y volver)
-- se queda en nada. Un salto mayor de TRACK_MAX es un teletransporte o un portal: no cuenta.
local TRACK_STEP = 10
local TRACK_MAX = 400
local tracks = {
    walked = { anchor = nil, left = 0 },   -- { cont, x, y } desde el que se mide y fracción pendiente
    flown  = { anchor = nil, left = 0 },
}

-- Posición en el mundo (yardas) y continente, o nil si el mapa no la da
local function worldPoint()
    local C = C_Map
    if not (C and C.GetBestMapForUnit and C.GetPlayerMapPosition and C.GetWorldPosFromMapPos) then return nil end
    local map = SG:Open(C.GetBestMapForUnit("player"))
    local pos = map and SG:Open(C.GetPlayerMapPosition(map, "player"))
    if not pos then return nil end
    local cont, world = C.GetWorldPosFromMapPos(map, pos)
    if not (cont and world) then return nil end
    local x, y = world:GetXY()
    if type(x) ~= "number" or type(y) ~= "number" then return nil end
    return cont, x, y
end

-- Mide un tramo de una categoría: active = si ahora cuenta para ella
local function trackStep(key, active, cont, x, y)
    local t = tracks[key]
    if not active or not cont then t.anchor = nil return end
    local a = t.anchor
    if not a or a.cont ~= cont then
        t.anchor = { cont = cont, x = x, y = y }
        return
    end
    local dx, dy = x - a.x, y - a.y
    local d = math.sqrt(dx * dx + dy * dy)
    if d < TRACK_STEP then return end
    a.x, a.y = x, y
    if d > TRACK_MAX then return end
    t.left = t.left + d
    local whole = math.floor(t.left)
    if whole > 0 then
        add(key, whole)
        t.left = t.left - whole
    end
end

local function moveTick(afk)
    local flying = SG:Open(IsFlying and IsFlying()) and true or false
    local taxi = SG:Open(UnitOnTaxi and UnitOnTaxi("player")) and true or false
    local falling = SG:Open(IsFalling and IsFalling()) and true or false
    local swimming = SG:Open(IsSwimming and IsSwimming()) and true or false
    local flyingNow = not afk and (flying or taxi)
    local onFoot = not afk and not flying and not taxi and not falling and not swimming
    if not flyingNow and not onFoot then
        trackStep("flown", false)
        trackStep("walked", false)
        return
    end
    local cont, x, y = worldPoint()
    trackStep("flown", flyingNow, cont, x, y)
    trackStep("walked", onFoot, cont, x, y)
end

-- Territorio de cada facción, por mapa (uiMapID). Hace falta porque en Forever el juego no
-- decía "hostile" en Loch Modan (11-nov). Las zonas en disputa (Los Humedales...) no cuentan.
local FACTION_LAND = {
    [1426] = "Alliance", [1429] = "Alliance", [1432] = "Alliance", [1436] = "Alliance",   -- Dun Morogh, Elwynn, Loch Modan, Páramos de Poniente
    [1438] = "Alliance", [1439] = "Alliance",                                             -- Teldrassil, Costa Oscura
    [1453] = "Alliance", [1455] = "Alliance", [1457] = "Alliance",                        -- Ventormenta, Forjaz, Darnassus
    [1411] = "Horde", [1412] = "Horde", [1413] = "Horde", [1420] = "Horde", [1421] = "Horde", -- Durotar, Mulgore, Los Baldíos, Tirisfal, Bosque de Argénteos
    [1454] = "Horde", [1456] = "Horde", [1458] = "Horde",                                 -- Orgrimmar, Cima del Trueno, Entrañas
    -- Zonas nuevas de Forever (mapas de Polestar, 11-nov): ninguna es de una sola facción, así que no van aquí.
    -- 2482 Monte Hyjal y 2548 Riverglades: en disputa (las dos facciones tienen base).
    -- 2521 Isla de Zephras: inicio de los Cielonatos, que pueden ser de las dos facciones.
}
Cos.FACTION_LAND = FACTION_LAND

-- Dueño de la zona donde estoy: el mapa o el que lo contiene (una cueva, un barrio...)
local function landOwner()
    local M = C_Map
    if not (M and M.GetBestMapForUnit) then return nil end
    local id = SG:Open(M.GetBestMapForUnit("player"))
    for _ = 1, 4 do
        if not id then return nil end
        if FACTION_LAND[id] then return FACTION_LAND[id] end
        local info = M.GetMapInfo and M.GetMapInfo(id)
        id = info and info.parentMapID
    end
end

local function inEnemyLand()
    if IsInInstance() then return false end
    local zoneInfo = (C_PvP and C_PvP.GetZonePVPInfo) or GetZonePVPInfo
    if zoneInfo and SG:Open(zoneInfo()) == "hostile" then return true end
    local owner, mine = landOwner(), UnitFactionGroup("player")
    return owner ~= nil and mine ~= nil and owner ~= mine
end

local function tick()
    if not stats then return end
    local c = SG:MyChar()
    local now = time()
    -- sesión: un /reload no la corta (la muestra anterior es de hace poco)
    if not c.sessionStart or now - (c.sessionSeen or 0) > SESSION_GAP then c.sessionStart = now end
    c.sessionSeen = now
    if not enabled then return end
    local len = now - c.sessionStart
    if len > (stats.session or 0) then stats.session = len end
    SG:CheckMonth(c)
    SG:MonthSession(c, len)

    -- En Forever estos valores pueden venir ocultos: SG:Open los deja en nil
    local afk = SG:Open(UnitIsAFK("player")) and true or false
    if not SG.HasCombatLog then forgetRezzed(GetTime()) end
    moveTick(afk)
    if not afk and SG:Open(IsSwimming()) then add("swim", TICK) end
    if not afk and inEnemyLand() then add("enemyLand", TICK) end
    tickCapital()
    if SG:Open(UnitIsGhost("player")) then add("ghost", TICK) end
    if inGroup() then add("group", TICK) end
end

---------------------------------------------------------------------------
-- Enganches a funciones del juego (solo si existen en este cliente)
---------------------------------------------------------------------------
local function hook(name, fn)
    if type(_G[name]) == "function" then hooksecurefunc(name, fn) end
end

-- Nombre de esa unidad si es otro jugador
local function playerAt(unit)
    if not unit or not UnitExists(unit) or not SG:Open(UnitIsPlayer(unit)) then return nil end
    if SG:Open(UnitIsUnit(unit, "player")) then return nil end
    return SG:UnitFull(unit)
end

-- A quién va un emote: el nombre escrito ("/hug Fulano") si se le puede ver, o si no el objetivo
local function emoteTarget(arg)
    arg = SG:Open(arg)
    arg = type(arg) == "string" and strtrim(arg) or ""
    if arg == "" then return playerAt("target") end
    local name = SG:Short(arg)
    if playerAt("target") == name then return name end
    return playerAt(SG:GroupUnit(name))
end

local function refreshEnabled() enabled = SG:Feature("cositas") end
SG:Listen("SETTINGS_CHANGED", refreshEnabled)

function Cos:OnLogin()
    local c = SG:MyChar()
    c.cositas = c.cositas or {}
    stats = c.cositas
    myGUID = UnitGUID("player")
    herbName = spellName(HERB_SPELL)
    refreshEnabled()

    if SG.HasCombatLog then cl:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED") end
    if spells.RegisterUnitEvent then
        spells:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
    else
        spells:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
    end
    if not SG.HasCombatLog then
        buildSpellKinds()
        spells:RegisterEvent("UNIT_SPELLCAST_SENT")
        -- lo que el medidor ya tenía al entrar (tras un /reload) no se vuelve a sumar
        C_Timer.After(2, function()
            healSeen = {}
            SG:Try(readHealing, true)
        end)
    end

    -- Pulsar espacio en el aire también llama a la función: solo cuenta si estás en el suelo.
    -- Si el juego ya diera "cayendo" justo al empezar el salto, al menos cuenta uno cada JUMP_AIR s.
    local lastJump = -math.huge
    hook("JumpOrAscendStart", function()
        if SG:Open(IsSwimming()) or SG:Open(IsFlying and IsFlying()) then return end
        local now = GetTime()
        if SG:Open(IsFalling and IsFalling()) and now - lastJump < JUMP_AIR then return end
        lastJump = now
        add("jumps")
    end)
    hook("RandomRoll", function() addLimited("rolls") end)
    hook("TakeInboxItem", onTakeMail)
    hook("AutoLootMailItem", onTakeMail)
    hook("RollOnLoot", function(_, rollType) if rollType == LOOT_NEED then add("need") end end)
    hook("ConfirmTalentWipe", function() add("respec") end)
    hook("InspectUnit", function(unit)
        if playerAt(unit) then addLimited("inspect") end
    end)
    -- el chat usa C_ChatInfo.PerformEmote y DoEmote solo la llama a ella: engancharse a las dos contaría doble
    local function onEmote(token, arg)
        if type(token) ~= "string" or not CUDDLY[token:upper()] then return end
        if emoteTarget(arg) then addLimited("hugs") end
    end
    if C_ChatInfo and C_ChatInfo.PerformEmote then
        hooksecurefunc(C_ChatInfo, "PerformEmote", onEmote)
    else
        hook("DoEmote", onEmote)
    end

    tick()
    C_Timer.NewTicker(TICK, function() SG:Try(tick) end)
end

---------------------------------------------------------------------------
-- Consultas para la ventana
---------------------------------------------------------------------------
-- Valor de una categoría para una cuenta (suma de sus personajes; la sesión
-- más larga es la mayor de todos ellos)
function Cos:Value(acc, key)
    if key == "played" or key == "earned" then return SG:AccountSum(acc, key) end
    if key == "rollAvg" then
        local count = self:Value(acc, "rollCount")
        return count > 0 and self:Value(acc, "rollSum") / count or 0, count
    end
    local total = 0
    for _, c in pairs(SG:StatChars(acc)) do
        local v = type(c.cositas) == "table" and tonumber(c.cositas[key]) or 0
        if key == "session" then
            if v > total then total = v end
        else
            total = total + v
        end
    end
    return total
end

-- ¿Vale este valor para la clasificación? (una media con pocas tiradas, no)
function Cos:Counts(cat, v, count)
    return v > 0 and (not cat.avg or (count or 0) >= self.MIN_ROLLS)
end

-- Lista de categorías con el mejor de cada una y tu valor (period: mes o "all")
function Cos:Board(period)
    local accounts = SG:PeriodAccounts(period)
    local out = {}
    for _, cat in ipairs(SG.Texts.cositas) do
        local best, mine = nil, 0
        for _, acc in pairs(accounts) do
            local v, count = self:Value(acc, cat.key)
            if acc.mine then mine = v end
            -- una media con pocas tiradas no vale: con una sola de 100 se ganaría
            if self:Counts(cat, v, count) and (not best or v > best.value) then best = { acc = acc, value = v } end
        end
        out[#out + 1] = { cat = cat, best = best, mine = mine }
    end
    return out
end
