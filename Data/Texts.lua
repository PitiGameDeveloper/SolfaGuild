-- SolfaGuild - Textos y rangos (EDITAR AQUÍ los mensajes épicos)
-- %enemy%  -> "Alianza" / "Horda" según tu facción
-- %name%   -> nombre de tu main
-- %count%  -> número alcanzado
-- %zone%   -> zona

local _, ns = ...
local SG = ns.SG

SG.Texts = {}
local T = SG.Texts

---------------------------------------------------------------------------
-- RANGOS PVP (asesinatos de jugadores enemigos en mundo abierto). Solo avisa el
-- primero; los demás sirven para los filtros de los eventos.
---------------------------------------------------------------------------
T.pvpRanks = {
    { at = 1,    name = "Primera Sangre",            icon = "Interface\\Icons\\Ability_Rogue_Eviscerate",
      title = "¡Has derramado sangre %enemy%!",
      text  = "Por primera vez, la sangre de la %enemy% mancha tus manos. No será la última.\n\nHoy comienza tu camino, %name%. Las flautas de los Solfamidas ya suenan con tu nombre... y algún día sonarán como una leyenda.",
      button = "Ver PvP", tab = "pvp" },
    { at = 5,    name = "Recluta de la Horda" },
    { at = 10,   name = "Grunt Solfamida" },
    { at = 25,   name = "Sargento" },
    { at = 50,   name = "Cazador de la %enemy%" },
    { at = 100,  name = "Centurión" },
    { at = 250,  name = "Señor de la Guerra" },
    { at = 500,  name = "Azote de la %enemy%" },
    { at = 1000, name = "Leyenda Solfamida" },
}

---------------------------------------------------------------------------
-- ESCALAFÓN PVP de la pestaña PvP: los jugadores se ordenan por asesinatos y
-- van llenando los rangos de arriba abajo. "players" = cuántos caben en ese
-- rango; el último (sin "players") se queda con todos los que sobren. zero = true:
-- también entra quien aún no tiene ninguno.
---------------------------------------------------------------------------
T.pvpLadder = {
    { name = "Señor de la guerra", players = 1 },
    { name = "Machamédulas",       players = 3 },
    { name = "Aplastacanillas",    players = 10 },
    { name = "Peón", zero = true },
}

---------------------------------------------------------------------------
-- ESCALAFÓN PVE de la pestaña PvE: igual que el de PvP, por mazmorras completadas.
---------------------------------------------------------------------------
T.pveLadder = {
    { name = "Matatitanes",  players = 1 },
    { name = "Elementalista", players = 3 },
    { name = "Abresendas",   players = 10 },
    { name = "Peón", zero = true },
}

---------------------------------------------------------------------------
-- ORO: total recolectado en la vida de la cuenta
---------------------------------------------------------------------------
T.goldEarned = {
    { at = 10 * 10000,    name = "Ahorrador",        icon = "Interface\\Icons\\INV_Misc_Coin_01",
      title = "¡Tus primeros 10 de oro!", text = "Has recolectado %count% en total. Un pequeño paso para un orco, un gran paso para tu bolsa." },
    { at = 100 * 10000,   name = "Mercader",         icon = "Interface\\Icons\\INV_Misc_Coin_02",
      title = "100 de oro recolectados", text = "%count% han pasado por tus manos. Los goblins de Trinquete empiezan a respetarte." },
    { at = 1000 * 10000,  name = "Magnate",          icon = "Interface\\Icons\\INV_Misc_Coin_03",
      title = "¡1.000 de oro recolectados!", text = "%count%. Ya puedes mirar por encima del hombro al banquero de Orgrimmar." },
    { at = 5000 * 10000,  name = "Barón del Oro",    icon = "Interface\\Icons\\INV_Misc_Coin_04",
      title = "5.000 de oro recolectados", text = "%count%. Gallywix tiene envidia." },
}

---------------------------------------------------------------------------
-- MAZMORRAS completadas (jefe final). No avisan: sirven para los filtros de los eventos.
---------------------------------------------------------------------------
T.dungeonRanks = {
    { at = 1,   name = "Explorador" },
    { at = 5,   name = "Saqueador" },
    { at = 10,  name = "Veterano" },
    { at = 25,  name = "Rompemazmorras" },
    { at = 50,  name = "Señor de las Criptas" },
    { at = 100, name = "Leyenda de las Profundidades" },
}

-- Aviso al llegar al nivel de la primera mazmorra (%level% = nivel, %dungeon% = cuáles)
T.firstDungeon = {
    name = "Nivel %level%", icon = "Interface\\Icons\\INV_Misc_Map_01",
    title = "¡Ya puedes entrar en tu primera mazmorra!",
    text = "%name%, ya tienes nivel para %dungeon%. Busca Solfamidas y a por ella.",
    button = "Ver PvE", tab = "dungeons",
}

---------------------------------------------------------------------------
-- COSITAS: categorías de la pestaña "Cositas" (sale solo el mejor de cada una;
-- la descripción se ve al pasar el ratón). key = dato que se cuenta (no tocar),
-- time = se muestra como tiempo, money = como oro, avg = media con un decimal. Se pueden reordenar, renombrar o quitar.
---------------------------------------------------------------------------
T.cositas = {
    { key = "fish",      title = "Nat Pagle",          desc = "Peces pescados" },
    { key = "boars",     title = "P.E.T.A.",           desc = "Jabalíes matados" },
    { key = "swim",      title = "Como pez en el agua", desc = "Tiempo nadando", time = true },
    { key = "played",    title = "Sudoroso",           desc = "Tiempo jugado", time = true },
    { key = "enemyLand", title = "Camper",             desc = "Tiempo en territorio de la %enemy%", time = true },
    { key = "buffs",     title = "Buffon",             desc = "Bufos lanzados a otros jugadores" },
    { key = "respec",    title = "Meta chaser",        desc = "Veces que se ha reiniciado los talentos" },
    -- oculta hasta probar en Forever si hay peluquería (se sigue contando si existe el evento)
    -- { key = "barber",    title = "Estiloso",          desc = "Cambios de peinado en la peluquería" },
    { key = "earned",    title = "Góblin avaro",       desc = "Oro acumulado", money = true },
    { key = "ah",        title = "Broker",             desc = "Objetos comprados en la casa de subastas" },
    { key = "deaths",    title = "Críagusanos",        desc = "Veces muerto" },
    { key = "crafted",   title = "Manos callosas",     desc = "Objetos fabricados con profesiones" },
    { key = "group",     title = "FOMO",               desc = "Tiempo en grupo o banda", time = true },
    { key = "falls",     title = "Paracaidista",       desc = "Muertes por caída" },
    { key = "ghost",     title = "Salvapantallas gris", desc = "Tiempo como fantasma, corriendo de vuelta al cadáver", time = true },
    { key = "leeroy",    title = "Leeeeroy Jenkins!",  desc = "Veces que ha sido el primero del grupo en morir" },
    { key = "hugs",      title = "Sobón",              desc = "Abrazos, besos, caricias y demás arrumacos" },
    { key = "inspect",   title = "Stalker",            desc = "Veces que ha inspeccionado a otros jugadores" },
    { key = "rolls",     title = "Ludópata",           desc = "/roll tirados" },
    { key = "need",      title = "Ninja",              desc = "Veces que ha elegido Necesidad al repartir botín" },
    { key = "rollAvg",   title = "Potra",              desc = "La media más alta en las tiradas de /roll (de 1 a 100), Necesidad y Codicia. Hacen falta al menos 20 tiradas", avg = true },
    { key = "rez",       title = "Ángel de la guarda", desc = "Resurrecciones lanzadas a otros jugadores" },
    { key = "heal",      title = "Sorakambulancia",    desc = "Curación hecha" },
    { key = "mail",      title = "Cartero",            desc = "Correos enviados" },
    { key = "herbs",     title = "Fumeta",             desc = "Hierbas recogidas" },
    { key = "jumps",     title = "Bunny Hopper",       desc = "Saltos (desde el suelo)" },
    { key = "session",   title = "Adicto al Monster",  desc = "La sesión de juego seguida más larga (sin desconectarse)", time = true },
    { key = "duels",     title = "Solfamicida",        desc = "Duelos ganados a otros Solfamidas" },
    { key = "orgIdle",   title = "Pasmao",             desc = "Tiempo parado en una ciudad principal (Orgrimmar, Cima del Trueno o Entrañas)", time = true },
    { key = "orgMove",   title = "Pasmao fit",         desc = "Tiempo moviéndote por una ciudad principal (Orgrimmar, Cima del Trueno o Entrañas)", time = true },
    { key = "walked",    title = "No pilló el vuelo",  desc = "Yardas recorridas a pie o en montura" },
    { key = "flown",     title = "Va flying", desc = "Yardas recorridas volando" },
}

T.ui = {
    popupButton = "¡A por ello!",
    zoneTitle = "Solfamidas en %zone%",
    zoneText = "Hay compañeros de la guild en tu zona. Marca a quién quieres avisar por susurro:",
    zoneWhisper = "¡Ey! Estoy por %zone%, ¿hacemos grupillo? [SolfaGuild]",
    -- LFS (%dungeon% = mazmorra, %char% = personaje con color y nivel, %who% = quien busca)
    lfsTitle = "Looking for Solfamidas",
    lfsRoleT = "Tanque",
    lfsRoleH = "Sanador",
    lfsRoleD = "DPS",
    lfsDpsHint = "Clic izquierdo añade, clic derecho quita",
    -- cómo va cada persona avisada, en la ventana de búsqueda
    lfsState = {
        wait = "pensándoselo", yes = "ha aceptado", relog = "cambiando de personaje", invite = "invitando",
        inside = "en el grupo", no = "ha rechazado", late = "no ha contestado", busy = "está ocupado",
        lost = "no le ha llegado", taken = "plaza ya cubierta", failed = "no ha podido entrar",
    },
    onlineTooltip = "Solfamiders conectados",
    lfsOffer = "Los solfamidas se van de expedición a %dungeon%, necesitan apoyo. Tu personaje %char% les iría perfecto, ¿quieres unirte?",
    lfsLeave = "|cffffd200(si aceptas se te echará del grupo en el que estés)|r",
    lfsOtherChar = "|cffffff00(si aceptas tendrás que entrar con %char%|cffffff00; al hacerlo se te echará del grupo en el que estés)|r",
    lfsYes = "Aceptar",
    lfsNo = "Rechazar",
    lfsGoing = "Vas con %who% a %dungeon%. Aceptarás su invitación automáticamente.",
    lfsRelog = "Entra con %char% en menos de %min% min: en cuanto llegues, %who% te invitará.",
    lfsTaken = "Esa plaza ya está cubierta. ¡Gracias de todos modos!",
    lfsCancelled = "La búsqueda del grupo se ha cancelado.",
    eventSoon = "El evento '%title%' empieza en %min% minutos.",
    eventNow = "¡El evento '%title%' empieza AHORA!",
    -- SOS por campeo (%killer% = quien te mata, %who% = jugador, %zone% = zona)
    campAskTitle = "¡Te están campeando!",
    campAskText = "Parece que estás siendo campeado por un sucio %enemy% (%killer%), ¿quieres pedir refuerzos?",
    campAskYes = "Convocar a los solfamidas",
    campAskNo = "Sigo en solitario",
    campCallTitle = "¡Un solfamido pide refuerzos!",
    campCallText = "Un solfamido (%who%) está siendo campeado por un sucio %enemy% y necesita apoyo, en %zone%.",
    campCallLeave = "|cffffd200(si aceptas se te echará del grupo en el que estés)|r",
    campCallYes = "Acudir a la llamada",
    campCallNo = "Ahora no puedo",
    campLeft = "Has salido de tu grupo para montar una banda con los refuerzos.",
    campSent = "Refuerzos pedidos a la guild. Quien acuda recibirá invitación a tu grupo automáticamente.",
    campGoing = "Vas en ayuda de %who%. Aceptarás su invitación automáticamente.",
    campNoJoin = "%who% no ha podido entrar en el grupo tras varios intentos.",
    campComing = "%who% acude a la llamada. Invitándole al grupo...",
    newVersion = "|cffff8800Hay una versión nueva de SolfaGuild (v%new%; tú tienes la v%old%).|r Actualízala con WowUp y haz /reload.",
}

-- Sustituye marcadores
function SG:Fmt(text, vars)
    if not text then return "" end
    vars = vars or {}
    if not vars.enemy then
        vars.enemy = (UnitFactionGroup("player") == "Alliance") and "Horda" or "Alianza"
    end
    if not vars.name then vars.name = SG.db and SG.db.my.main or SG:MyName() end
    return (text:gsub("%%(%w+)%%", function(k)
        local v = vars[k]
        if v == nil then return "%" .. k .. "%" end
        return tostring(v)
    end))
end
