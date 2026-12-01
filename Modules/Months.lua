-- SolfaGuild - Meses: las estadísticas (asesinatos, mazmorras, Cositas, oro...) por mes.
--
-- Los contadores de siempre siguen siendo los de toda la vida ("Forever"). Para saber lo de
-- cada mes no se cuenta nada dos veces: al empezar un mes se guarda una foto de los
-- contadores del personaje (c.mb = { k = mes, v = foto }) y lo de ese mes es lo de ahora
-- menos la foto. Al cambiar de mes lo del mes que acaba queda cerrado en c.mh[mes].
-- Lo que había antes de esta versión cuenta para el primer mes (FIRST, noviembre de 2026).
-- La sesión más larga no se puede restar: se guarda aparte la del mes (c.ms).
--
-- Lo que viaja: el perfil lleva el mes de quien lo envía (mk), la sesión más larga de ese
-- mes (ms) y una suma de control de cada mes cerrado (hk). Los meses cerrados de la cuenta
-- (sumados en uno, por cuenta) van aparte en HIST: los envía su dueño una vez al cerrarse y,
-- a quien le falte alguno, se lo da quien le pasó el perfil (HREQ). El mes en curso de los
-- demás es lo de toda la vida menos sus meses cerrados.

local _, ns = ...
local SG = ns.SG
local Comm = SG.Comm

local M = SG:RegisterModule("Months", {})
SG.Months = M

M.FIRST = "2026-11"

local NUM = { "kills", "played", "earned" }
local TAB = { "zones", "teams", "dungeons", "dgTeams", "cositas" }
local TOP = { teams = 15, dgTeams = 40 }   -- como en el perfil

local NAMES = { "Enero", "Febrero", "Marzo", "Abril", "Mayo", "Junio", "Julio", "Agosto",
    "Septiembre", "Octubre", "Noviembre", "Diciembre" }

function SG:MonthKey(t)
    return date("%Y-%m", t or self:Now())
end

-- Solo el mes, sin el año (decisión del GM: ya se verá al cumplirse el año)
function SG:MonthName(mk)
    if mk == "all" then return "Forever" end
    local y, m = tostring(mk):match("^(%d+)%-(%d+)$")
    if not y then return tostring(mk) end
    return NAMES[tonumber(m)] or m
end

-- Primer mes que existe (si el reloj va por detrás de FIRST, el actual)
function M:First()
    local cur = SG:MonthKey()
    return cur < self.FIRST and cur or self.FIRST
end

-- Meses desde el primero hasta el actual, de más antiguo a más nuevo
function SG:MonthList()
    local cur = self:MonthKey()
    local y, m = M:First():match("^(%d+)%-(%d+)$")
    y, m = tonumber(y), tonumber(m)
    local out = {}
    for _ = 1, 600 do
        local k = string.format("%04d-%02d", y, m)
        out[#out + 1] = k
        if k >= cur then break end
        m = m + 1
        if m > 12 then m, y = 1, y + 1 end
    end
    return out
end

---------------------------------------------------------------------------
-- Cubos: { kills, played, earned, zones = {}, teams = {}, dungeons = {}, dgTeams = {}, cositas = {} }
---------------------------------------------------------------------------
local function nums(t)
    local o = {}
    for k, v in pairs(type(t) == "table" and t or {}) do
        if type(v) == "number" then o[k] = v end
    end
    return o
end

-- Foto de los contadores de un personaje
local function snap(c)
    local s = { kills = tonumber(c.kills) or 0, played = tonumber(c.played) or 0, earned = tonumber(c.earned) or 0 }
    for _, f in ipairs(TAB) do s[f] = nums(c[f]) end
    s.cositas.session = nil
    return s
end
M.Snap = snap

-- a - b, solo lo que sube (la sesión más larga no se resta)
local function diff(a, b)
    b = b or {}
    local o = {}
    for _, f in ipairs(NUM) do
        local v = (tonumber(a[f]) or 0) - (tonumber(b[f]) or 0)
        if v > 0 then o[f] = v end
    end
    for _, f in ipairs(TAB) do
        local bt = type(b[f]) == "table" and b[f] or {}
        local t
        for k, v in pairs(type(a[f]) == "table" and a[f] or {}) do
            if type(v) == "number" and k ~= "session" then
                local d = v - (tonumber(bt[k]) or 0)
                if d > 0 then t = t or {}; t[k] = d end
            end
        end
        o[f] = t
    end
    return o
end
M.Diff = diff

-- Suma src en dst (la sesión, la mayor)
local function addInto(dst, src)
    if type(src) ~= "table" then return dst end
    for _, f in ipairs(NUM) do
        if type(src[f]) == "number" then dst[f] = (dst[f] or 0) + src[f] end
    end
    for _, f in ipairs(TAB) do
        if type(src[f]) == "table" then
            local t = dst[f] or {}
            dst[f] = t
            for k, v in pairs(src[f]) do
                if type(v) == "number" then
                    if k == "session" then t[k] = math.max(t[k] or 0, v) else t[k] = (t[k] or 0) + v end
                end
            end
        end
    end
    return dst
end
M.Add = addInto

local function setSession(b, v)
    v = tonumber(v)
    if not v or v <= 0 then return end
    b.cositas = b.cositas or {}
    b.cositas.session = math.max(b.cositas.session or 0, v)
end

local function isEmpty(b)
    if type(b) ~= "table" then return true end
    for _, f in ipairs(NUM) do if (b[f] or 0) > 0 then return false end end
    for _, f in ipairs(TAB) do if type(b[f]) == "table" and next(b[f]) then return false end end
    return true
end

local function topN(t, n)
    local arr = {}
    for k, v in pairs(t) do arr[#arr + 1] = { k, v } end
    if #arr <= n then return t end
    table.sort(arr, function(a, b) if a[2] ~= b[2] then return a[2] > b[2] end return a[1] < b[1] end)
    local out = {}
    for i = 1, n do out[arr[i][1]] = arr[i][2] end
    return out
end

-- Lo que viaja de un mes cerrado: los equipos, recortados como en el perfil
local function public(b)
    local o = addInto({}, b)
    for f, n in pairs(TOP) do
        if o[f] then o[f] = topN(o[f], n) end
    end
    return o
end

-- Suma de control (texto, para que no le afecte el redondeo al viajar)
local function checksum(b)
    local s, n = 0, 0
    local function walk(t)
        for _, v in pairs(t) do
            if type(v) == "number" then s = s + v; n = n + 1
            elseif type(v) == "table" then walk(v) end
        end
    end
    walk(b)
    return string.format("%.0f.%d", s, n)
end
M.Checksum = checksum

---------------------------------------------------------------------------
-- Mis personajes
---------------------------------------------------------------------------
-- Cambio de mes del personaje conectado: lo del mes que acaba queda cerrado
function SG:CheckMonth(c)
    local cur = self:MonthKey()
    -- personaje nuevo: todo lo que tenga es de este mes
    if not c.mb then c.mb = { k = cur, v = {} } return false end
    if c.mb.k == cur then return false end
    if c.mb.k > cur then c.mb.k = cur return false end   -- el reloj ha ido hacia atrás
    if self.Playtime and c == self.db.my.chars[self:MyName()] then self.Playtime:Update() end
    local now = snap(c)
    local b = diff(now, c.mb.v)
    if c.ms and c.ms.k == c.mb.k then setSession(b, c.ms.v) end
    c.mh = c.mh or {}
    c.mh[c.mb.k] = addInto(c.mh[c.mb.k] or {}, b)
    c.mb = { k = cur, v = now }
    c.ms = nil
    M:Invalidate()
    self:MarkDirty()
    return true
end

-- Sesión más larga del mes (la llama Cositas en cada muestra)
function SG:MonthSession(c, len)
    local cur = self:MonthKey()
    if not c.ms or c.ms.k ~= cur then c.ms = { k = cur, v = 0 } end
    if len > c.ms.v then c.ms.v = len end
end

-- Lo de mi cuenta por mes: { [mes] = cubo }, también el mes en curso. Se calcula una vez
-- por fotograma (SG:Accounts() se llama a menudo): no hay que tocar lo que devuelve.
local mine = {}
function M:Invalidate() mine.t = nil end

function SG:MyBuckets()
    local t = GetTime()
    if mine.t == t then return mine.v end
    local out = {}
    local cur = self:MonthKey()
    for _, c in pairs(self:MyGuildChars()) do
        for mk, b in pairs(type(c.mh) == "table" and c.mh or {}) do
            out[mk] = addInto(out[mk] or {}, b)
        end
        local k = c.mb and c.mb.k or cur
        local b = diff(snap(c), c.mb and c.mb.v)
        if c.ms and c.ms.k == k then setSession(b, c.ms.v) end
        out[k] = addInto(out[k] or {}, b)
    end
    for mk, b in pairs(self.db.my.xhist or {}) do
        out[mk] = addInto(out[mk] or {}, b)
    end
    mine.t, mine.v = t, out
    return out
end

-- Lo que el perfil lleva de los meses. Los equipos del mes en curso viajan tal cual (mt):
-- en el perfil y en los meses cerrados solo van los mejores (TOP), así que restarlos dejaría
-- en este mes equipos de meses anteriores que no entraron en uno de los dos recortes.
function M:ProfileFields(buckets)
    local cur = SG:MonthKey()
    local hk = {}
    for mk, b in pairs(buckets) do
        if mk < cur then
            local pb = public(b)
            if not isEmpty(pb) then hk[mk] = checksum(pb) end
        end
    end
    local now = buckets[cur]
    local mt = {}
    for f, n in pairs(TOP) do
        if now and type(now[f]) == "table" and next(now[f]) then mt[f] = topN(now[f], n) end
    end
    return cur, hk, now and now.cositas and now.cositas.session or nil, mt
end

-- Primera vez con esta versión: lo que ya llevaban todos los personajes es del primer mes
function M:OnInit()
    local my = SG.db.my
    if my.monthsInit then return end
    my.monthsInit = true
    for _, c in pairs(my.chars) do
        if type(c) == "table" and not c.mb then c.mb = { k = self:First(), v = {} } end
    end
end

-- Recuperación de la cuenta desde la guild: lo que llega no es de este mes. Se apunta a sus
-- meses (los que se sepan) y lo que quede, al primero.
function M:Restored(old, gdbAcc, added)
    local my = SG.db.my
    my.histSent = nil
    my.xhist = my.xhist or {}
    self:Invalidate()
    local known = {}
    for mk, e in pairs(gdbAcc and gdbAcc.hist or {}) do
        if type(e) == "table" and type(e.b) == "table" then
            my.xhist[mk] = addInto(my.xhist[mk] or {}, e.b)
            addInto(known, e.b)
        end
    end
    local rest = diff(added, known)
    if old.mk and not isEmpty(rest) then
        if type(old.ms) == "number" then setSession(rest, old.ms) end
        my.xhist[old.mk] = addInto(my.xhist[old.mk] or {}, rest)
    elseif not isEmpty(rest) then
        my.xhist[self:First()] = addInto(my.xhist[self:First()] or {}, rest)
    end
end

---------------------------------------------------------------------------
-- Cuentas de los demás
---------------------------------------------------------------------------
-- Lo de toda la vida de una cuenta, como un cubo
local function lifetime(acc)
    local b = {}
    for _, c in pairs(acc.chars or {}) do
        if type(c) == "table" then
            addInto(b, diff(c))
            if type(c.cositas) == "table" then setSession(b, c.cositas.session) end
        end
    end
    if type(acc.earned) == "number" then b.earned = acc.earned end
    return b
end
M.Lifetime = lifetime

-- ¿Tiene todos sus meses cerrados? Si falta alguno, sus meses aún no se pueden calcular
local function complete(acc)
    for mk, h in pairs(acc.hk or {}) do
        local e = acc.hist and acc.hist[mk]
        if not (e and e.h == h) then return false end
    end
    return true
end

function M:Missing(acc)
    local out = {}
    for mk, h in pairs(acc.hk or {}) do
        local e = acc.hist and acc.hist[mk]
        if not (e and e.h == h) then out[#out + 1] = mk end
    end
    table.sort(out)
    return out
end

-- Cubo de una cuenta en un mes (nil = nada o aún no se sabe)
function M:Bucket(acc, mk)
    if acc.mine then return acc.buckets and acc.buckets[mk] end
    if not acc.mk then   -- versión anterior del addon: todo es del primer mes
        return mk == self:First() and lifetime(acc) or nil
    end
    if not complete(acc) then return nil end
    if mk < acc.mk then return acc.hk and acc.hk[mk] and acc.hist[mk].b or nil end
    if mk > acc.mk then return nil end
    local closed = {}
    for m in pairs(acc.hk or {}) do addInto(closed, acc.hist[m].b) end
    local b = diff(lifetime(acc), closed)
    setSession(b, acc.ms)
    for f, n in pairs(TOP) do
        if type(acc.mt) == "table" then
            -- los equipos del mes vienen hechos
            b[f] = type(acc.mt[f]) == "table" and nums(acc.mt[f]) or nil
            if b[f] and not next(b[f]) then b[f] = nil end
        elseif b[f] then
            -- perfil sin ellos (0.4.30): si algún mes cerrado llegó recortado, un equipo que no
            -- está en él puede ser de ese mes; mejor que falte a que salga uno que no es del mes
            local cut = false
            for m in pairs(acc.hk or {}) do
                local t = acc.hist[m].b[f]
                local cnt = 0
                for _ in pairs(type(t) == "table" and t or {}) do cnt = cnt + 1 end
                if cnt >= n then cut = true end
            end
            if cut then
                for k in pairs(b[f]) do
                    if not (closed[f] and closed[f][k]) then b[f][k] = nil end
                end
                if not next(b[f]) then b[f] = nil end
            end
        end
    end
    return b
end

-- Cuentas como SG:Accounts(), pero con lo de un mes en pchars (period = "all" o nil: Forever)
local cache = {}
function SG:PeriodAccounts(period)
    if type(period) ~= "string" or period == "all" then return self:Accounts() end
    local t = GetTime()
    if cache.t == t and cache.p == period then return cache.v end
    local out = {}
    for id, acc in pairs(self:Accounts()) do
        out[id] = {
            id = id, main = acc.main, mine = acc.mine, updated = acc.updated, chars = acc.chars,
            milestones = acc.milestones, pchars = { ["#"] = M:Bucket(acc, period) or {} },
        }
    end
    cache.t, cache.p, cache.v = t, period, out
    return out
end
SG:Listen("DATA_UPDATED", function() cache.t = nil end)

-- Personajes con los que se cuenta: los del mes o, en Forever, los de verdad
function SG:StatChars(acc)
    return acc.pchars or acc.chars or {}
end

---------------------------------------------------------------------------
-- Envío de los meses cerrados
---------------------------------------------------------------------------
-- Los míos que han cambiado desde la última vez, a toda la guild
function M:SendClosed()
    if SG.restoring or not IsInGuild() then return end
    local cur = SG:MonthKey()
    local sent = SG.db.my.histSent or {}
    SG.db.my.histSent = sent
    for mk, b in pairs(SG:MyBuckets()) do
        if mk < cur then
            local pb = public(b)
            local h = checksum(pb)
            if not isEmpty(pb) and sent[mk] ~= h then
                sent[mk] = h
                Comm:Send({ t = "HIST", id = SG.db.accountId, m = mk, b = pb, h = h }, "GUILD")
            end
        end
    end
end

-- A alguien le falta un mes de una cuenta: se lo pide a quien le ha pasado su perfil
local asked = {}   -- ["cuenta|mes"] = GetTime()
local early = {}   -- [cuenta] = { [mes] = { b, h } } llegados antes que su perfil

-- Al guardar el perfil de una cuenta, los meses que llegaron antes que él
function M:Adopt(id, acc)
    local e = early[id]
    if not e then return end
    early[id] = nil
    acc.hist = acc.hist or {}
    for mk, v in pairs(e) do
        if not (acc.hk and acc.hk[mk] and acc.hk[mk] ~= v.h) then acc.hist[mk] = v end
    end
end
function M:Want(id, from)
    if not from then return end
    C_Timer.After(10, function()
        local gdb = SG:GuildDB()
        local acc = gdb and gdb.accounts[id]
        if not acc then return end
        local list = {}
        for _, mk in ipairs(self:Missing(acc)) do
            local k = id .. "|" .. mk
            if not asked[k] or GetTime() - asked[k] > 300 then
                asked[k] = GetTime()
                list[#list + 1] = mk
            end
        end
        if #list > 0 then Comm:Send({ t = "HREQ", id = id, m = list }, "WHISPER", from) end
    end)
end

Comm:Register("HREQ", function(msg, sender)
    if type(msg.id) ~= "string" or type(msg.m) ~= "table" or not SG:IsGuildMember(sender) then return end
    local mine = msg.id == SG.db.accountId
    if mine and SG.restoring then return end
    local buckets = mine and SG:MyBuckets()
    local gdb = SG:GuildDB()
    local acc = not mine and gdb and gdb.accounts[msg.id]
    for i, mk in ipairs(msg.m) do
        if i > 24 then break end
        if type(mk) == "string" then
            local b, h
            if mine then
                if buckets[mk] and mk < SG:MonthKey() then b = public(buckets[mk]); h = checksum(b) end
            elseif acc and acc.hist and acc.hist[mk] then
                b, h = acc.hist[mk].b, acc.hist[mk].h
            end
            if b then Comm:Send({ t = "HIST", id = msg.id, m = mk, b = b, h = h }, "WHISPER", sender) end
        end
    end
end)

Comm:Register("HIST", function(msg, sender)
    if type(msg.id) ~= "string" or type(msg.m) ~= "string" or type(msg.b) ~= "table" or type(msg.h) ~= "string" then return end
    if msg.id == SG.db.accountId or not SG:IsGuildMember(sender) then return end
    local gdb = SG:GuildDB()
    if not gdb then return end
    local acc = gdb.accounts[msg.id]
    if not acc then   -- aún no tenemos su perfil: se guarda para cuando llegue
        early[msg.id] = early[msg.id] or {}
        early[msg.id][msg.m] = { b = msg.b, h = msg.h }
        return
    end
    asked[msg.id .. "|" .. msg.m] = nil
    -- si el perfil ya dice qué suma debe dar ese mes, tiene que coincidir
    if acc.hk and acc.hk[msg.m] and acc.hk[msg.m] ~= msg.h then return end
    acc.hist = acc.hist or {}
    acc.hist[msg.m] = { b = msg.b, h = msg.h }
    SG:Fire("DATA_UPDATED")
end)
