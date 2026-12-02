-- Stub-harness tests for Sephya's GayFurriesLeaderboard.lua: loads the real file against fake WoW globals and drives
-- it through its event handlers, comm messages and slash command. Not loaded by WoW (not in the .toc).
--   lune run addon/GayFurriesLeaderboard/tests/run_lune.luau addon/GayFurriesLeaderboard/tests/test_leaderboard.lua
-- (or a stock Lua 5.1:  lua addon/GayFurriesLeaderboard/tests/test_leaderboard.lua)
-- Tests named "KNOWN:" pin down current behaviour that is a listed, not-fixed problem (see the audit doc).
local here = (arg and arg[0] and string.match(arg[0], "^(.*)[/\\][^/\\]*$")) or "."
local ADDON = here .. "/../GayFurriesLeaderboard.lua"
local base = getfenv(1)

local passed, failed = 0, 0
local function eq(name, got, want)
  if got == want then
    passed = passed + 1
  else
    failed = failed + 1
    print("FAIL " .. name .. ": got " .. tostring(got) .. ", want " .. tostring(want))
  end
end
local function ok(name, cond) eq(name, cond and true or false, true) end

-- Weekly reset used by the addon, Logic.lua and the bot: Tuesday 15:00 UTC.
local RESET_OFFSET = 5 * 86400 + 15 * 3600
local function weekOf(t) return math.floor((t - RESET_OFFSET) / 604800) end
local TUE_1459 = 1793717999 -- 2026-11-03 14:59:59 UTC, a Tuesday
local TUE_1500 = 1793718000 -- 2026-11-03 15:00:00 UTC
local WED_0700 = 1793775600 -- 2026-11-04 07:00:00 UTC (EU reset time)

---------------------------------------------------------------------------------------------------
-- Fake WoW
---------------------------------------------------------------------------------------------------
local function noop() end

local function newWorld(opts)
  opts = opts or {}
  local W = {
    clock = 1000, serverBase = (opts.server or (TUE_1500 + 86400)) - 1000, skew = 0,
    me = opts.me or "Sephya Moon", first = opts.first or "Sephya", class = opts.class or "HUNTER",
    hk = opts.hk or 100, money = opts.money or 123456, inGuild = true,
    roster = opts.roster or { "Sephya Moon-Forever", "Bob Smith-Forever", "Carl Stone-Forever", "Dan Ivy-Forever" },
    sent = {}, printed = {}, timers = {}, tickers = 0, frames = {}, rosterRequests = 0,
    npc = nil, tradeGive = 0, tradeGet = 0, guildSyncLoaded = opts.guildSyncLoaded or false,
  }
  if opts.noApi then W.hk = nil end

  local M = {}
  local function obj(kind, name, parent)
    local o = { kind = kind, name = name, parent = parent, shown = true, scripts = {}, events = {} }
    W.frames[#W.frames + 1] = o
    return setmetatable(o, { __index = function(_, k) return M[k] or noop end })
  end
  function M.GetFrameLevel() return 1 end
  function M.GetWidth() return 480 end
  function M.GetHeight() return 480 end
  function M.GetStringWidth() return 10 end
  function M.GetFont() return "Fonts\\FRIZQT__.TTF", 10 end
  function M.GetEffectiveScale() return 1 end
  function M.GetCenter() return 0, 0 end
  function M.IsShown(o) return o.shown end
  function M.SetScript(o, k, f) o.scripts[k] = f end
  function M.GetScript(o, k) return o.scripts[k] end
  function M.HookScript(o, k, f) o.scripts[k .. "#hook"] = f end
  function M.Show(o)
    local was = o.shown
    o.shown = true
    if not was and o.scripts.OnShow then o.scripts.OnShow(o) end
  end
  function M.Hide(o) o.shown = false end
  function M.RegisterEvent(o, e) o.events[e] = true end
  function M.SetText(o, t) o.text = t end
  function M.GetText(o) return o.text end
  function M.CreateTexture(o) return obj("Texture", nil, o) end
  function M.CreateFontString(o) return obj("FontString", nil, o) end
  function M.GetNormalTexture(o) return obj("Texture", nil, o) end

  local G = {}
  G.print = function(...)
    local out = {}
    for i = 1, select("#", ...) do out[i] = tostring((select(i, ...))) end
    W.printed[#W.printed + 1] = table.concat(out, " ")
  end
  G.CreateFrame = function(kind, name, parent) local o = obj(kind, name, parent); if name then G[name] = o end; return o end
  G.UIParent, G.Minimap, G.GameTooltip = obj("Frame"), obj("Frame"), obj("GameTooltip")
  G.UISpecialFrames = {}
  G.tinsert = table.insert
  G.GameFontNormal, G.GameFontNormalLarge = {}, {}
  G.RAID_CLASS_COLORS = { HUNTER = { r = 0.67, g = 0.83, b = 0.45 }, WARRIOR = { r = 0.78, g = 0.61, b = 0.43 } }
  G.CLASS_ICON_TCOORDS = { HUNTER = { 0, 0.25, 0.25, 0.5 }, WARRIOR = { 0, 0.25, 0, 0.25 } }
  G.GetCursorPosition = function() return 0, 0 end
  G.SlashCmdList = {}
  G.GetTime = function() return W.clock end
  G.GetServerTime = function() return W.serverBase + W.clock end
  G.time = function() return W.serverBase + W.clock + W.skew end
  G.date = os and os.date or noop
  G.IsInGuild = function() return W.inGuild end
  G.UnitName = function(u)
    if u == "player" then return W.first, (W.me:match("^%S+ (.+)$")) end
    if u == "NPC" and W.npc then return (W.npc:match("^(%S+)")), (W.npc:match("^%S+ (.+)$")) end
  end
  G.GetUnitName = function(u) if u == "player" then return W.me elseif u == "NPC" then return W.npc end end
  G.UnitClass = function(u) if u == "player" then return "Hunter", W.class end end
  G.GetMoney = function() return W.money end
  -- units other than the player: W.units[unit] = { level, dead, enemy, guid } (World PvP level rule)
  W.units = {}
  G.UnitLevel = function(u)
    if u == "player" then return W.level or 60 end
    return W.units[u] and W.units[u].level
  end
  G.UnitExists = function(u) return W.units[u] ~= nil end
  G.UnitIsPlayer = function(u) return W.units[u] ~= nil end
  G.UnitIsEnemy = function(_, u) return W.units[u] ~= nil and W.units[u].enemy ~= false end
  G.UnitIsDeadOrGhost = function(u) return W.units[u] ~= nil and W.units[u].dead == true end
  G.UnitGUID = function(u) return W.units[u] and W.units[u].guid end
  if not opts.noApi then G.GetPVPLifetimeStats = function() return W.hk, 0, 0 end end
  G.IsInInstance = function() return W.instance ~= nil, W.instance or "none" end -- W.instance = "pvp" in a BG
  G.GetNumGuildMembers = function() return #W.roster end
  G.GetGuildRosterInfo = function(i) return W.roster[i] end
  G.Ambiguate = function(n, how) return (n:gsub("%-[^%-]*$", "")) end
  G.C_GuildInfo = { GuildRoster = function() W.rosterRequests = W.rosterRequests + 1 end }
  G.C_AddOns = { IsAddOnLoaded = function(n) return n == "GFoAGuildSync" and W.guildSyncLoaded end }
  G.C_ChatInfo = {
    SendAddonMessage = function(p, text, ch) W.sent[#W.sent + 1] = { prefix = p, text = text, channel = ch } end,
    RegisterAddonMessagePrefix = function(p) W.prefix = p end,
  }
  G.C_Timer = {
    After = function(d, f) W.timers[#W.timers + 1] = { at = W.clock + d, f = f } end,
    NewTicker = function(d, f) W.tickers = W.tickers + 1; W.timers[#W.timers + 1] = { at = W.clock + d, f = f, every = d } end,
  }
  G.GetPlayerTradeMoney = function() return W.tradeGive end
  G.GetTargetTradeMoney = function() return W.tradeGet end
  -- enUS global strings (classic era)
  G.DUEL_WINNER_KNOCKOUT = "%1$s has defeated %2$s in a duel"
  G.DUEL_WINNER_RETREAT = "%2$s has fled from %1$s in a duel"
  G.RANDOM_ROLL_RESULT = "%s rolls %d (%d-%d)"
  G.COMBATLOG_HONORGAIN = "%s dies, honorable kill Rank: %s (Estimated Honor Points: %d)"
  G.COMBATLOG_DISHONORGAIN = "%s dies, dishonorable kill."
  G.ERR_TRADE_COMPLETE = "Trade complete."
  G.ERR_TRADE_CANCELLED = "Trade cancelled."
  G.GayFurriesLeaderboardDB = opts.db
  G._G = G -- /gpvp debug prints through _G.print
  setmetatable(G, { __index = base })
  W.G = G

  local chunk = assert(loadfile(ADDON))
  setfenv(chunk, G)
  chunk("GayFurriesLeaderboard", {})
  for _, f in ipairs(W.frames) do
    if f.events.ADDON_LOADED then W.ev = f end
  end
  W.frame = G.GayFurriesLeaderboardFrame

  function W.fire(event, ...) return W.ev.scripts.OnEvent(W.ev, event, ...) end
  function W.advance(sec)
    local target = W.clock + sec
    while true do
      local best
      for i, t in ipairs(W.timers) do
        if t.at <= target and (not best or t.at < W.timers[best].at) then best = i end
      end
      if not best then break end
      local t = W.timers[best]
      W.clock = t.at
      if t.every then t.at = t.at + t.every else table.remove(W.timers, best) end
      t.f()
    end
    W.clock = target
  end
  function W.setServer(t) W.serverBase = t - W.clock end
  function W.server() return W.serverBase + W.clock end
  function W.login()
    W.fire("ADDON_LOADED", "GayFurriesLeaderboard")
    W.fire("PLAYER_ENTERING_WORLD", true, false)
    W.advance(9)
    W.sent = {}
  end
  function W.db() return G.GayFurriesLeaderboardDB end
  function W.mine() return W.db().members[W.me] end
  function W.char() return (W.db().chars or {})[W.me] end -- GFoA: per-character counters
  function W.stats() -- stats messages sent (the kills:weekly:week:... line; not REQ / O: / W: / D: / R:)
    local out = {}
    for _, s in ipairs(W.sent) do
      if s.text:find("^%d") then out[#out + 1] = s.text end
    end
    return out
  end
  -- an enemy player at `level` dies as our target (seen by the addon), then the API count gains a kill
  function W.killEnemy(level, guid)
    W.units.target = { level = level, dead = false, guid = guid or ("Player-" .. tostring(W.clock)) }
    W.fire("PLAYER_TARGET_CHANGED")
    W.units.target.dead = true
    W.fire("UNIT_HEALTH", "target")
    W.hk = W.hk + 1
    W.fire("PLAYER_PVP_KILLS_CHANGED")
  end
  -- a finished trade: our money moves by what we got minus what we gave
  function W.trade(partner, give, get, opts)
    opts = opts or {}
    W.npc = partner; W.tradeGive, W.tradeGet = give or 0, get or 0
    W.fire("TRADE_SHOW")
    W.fire("TRADE_MONEY_CHANGED")
    if opts.accept then W.fire("TRADE_ACCEPT_UPDATE", 1, 1) end
    if not opts.cancel then W.money = W.money + (get or 0) - (give or 0) end
    W.tradeGive, W.tradeGet = 0, 0 -- the window's numbers read 0 once it closes
    if opts.cancel then W.sys("Trade cancelled.") elseif not opts.noCompleteLine then W.sys("Trade complete.") end
    W.fire("TRADE_CLOSED")
    W.advance(4)
  end
  function W.sentWith(prefix)
    local out = {}
    for _, s in ipairs(W.sent) do if s.text:sub(1, #prefix) == prefix then out[#out + 1] = s.text end end
    return out
  end
  function W.sys(msg) W.fire("CHAT_MSG_SYSTEM", msg, "", "", "", "", "", 0) end
  function W.roll(name, result, max) W.sys(string.format("%s rolls %d (%d-%d)", name, result, 1, max)) end
  function W.addon(text, sender, channel) W.fire("CHAT_MSG_ADDON", "GPVPLB", text, channel or "GUILD", sender) end
  function W.slash(msg) W.G.SlashCmdList.GUILDPVPBOARD(msg) end
  return W
end

---------------------------------------------------------------------------------------------------
-- Load, migrations, errors before ADDON_LOADED, ticker stacking
---------------------------------------------------------------------------------------------------
do
  local W = newWorld()
  eq("prefix not registered before ADDON_LOADED", W.prefix, nil)
  ok("PLAYER_DEAD before ADDON_LOADED does not error", pcall(W.fire, "PLAYER_DEAD"))
  ok("CHAT_MSG_SYSTEM before ADDON_LOADED does not error", pcall(W.sys, "Sephya Moon has defeated Bob Smith in a duel"))
  ok("honor gain before ADDON_LOADED does not error", pcall(W.fire, "CHAT_MSG_COMBAT_HONOR_GAIN", "x dies, honorable kill Rank: y (Estimated Honor Points: 1)"))
  ok("slash before ADDON_LOADED errors (db nil; cannot happen in game)", not pcall(W.slash, "debug"))
  ok("KNOWN: stats message before ADDON_LOADED errors (db nil; game delivers ADDON_LOADED first)",
    not pcall(W.addon, "1:0:1:WARRIOR", "Bob Smith"))
  W.fire("ADDON_LOADED", "SomeOtherAddon")
  eq("other ADDON_LOADED ignored", W.db(), nil)
  W.fire("ADDON_LOADED", "GayFurriesLeaderboard")
  eq("prefix registered", W.prefix, "GPVPLB")
  eq("db created", type(W.db()), "table")
  eq("source defaults to api", W.db().source, "api")
  eq("theme defaults to gay", W.db().theme, "gay")
  eq("death before load not counted", W.db().chars, nil)
  -- PLAYER_ENTERING_WORLD three times inside the 5 s wait (login + loading screens), then again later
  W.fire("PLAYER_ENTERING_WORLD", true, false)
  W.advance(1); W.fire("PLAYER_ENTERING_WORLD", false, false)
  W.advance(1); W.fire("PLAYER_ENTERING_WORLD", false, true)
  W.advance(10)
  eq("tickers created once (no stacking)", W.tickers, 3)
  eq("one broadcast at ready", #W.stats(), 1)
  eq("one REQ at ready", #W.sentWith("REQ"), 1)
  W.fire("PLAYER_ENTERING_WORLD", false, false)
  W.advance(10)
  eq("later PLAYER_ENTERING_WORLD adds no tickers", W.tickers, 3)
  eq("roster asked when Guild Sync is not loaded", W.rosterRequests, 1)
  W.sent = {}
  W.advance(300)
  eq("300 s ticker broadcasts once", #W.stats(), 1)
  eq("300 s ticker asks roster", W.rosterRequests, 2)
end

do
  local W = newWorld({ guildSyncLoaded = true })
  W.login()
  W.advance(600)
  eq("roster never asked while Guild Sync runs", W.rosterRequests, 0)
end

do
  local W = newWorld({ db = { theme = "kyy", members = {} } })
  W.fire("ADDON_LOADED", "GayFurriesLeaderboard")
  eq("kyy theme migrates to gay", W.db().theme, "gay")
  W = newWorld({ db = { straight = true } })
  W.fire("ADDON_LOADED", "GayFurriesLeaderboard")
  eq("old straight toggle migrates", W.db().theme, "straight")
  W = newWorld({ db = { cat = true } })
  W.fire("ADDON_LOADED", "GayFurriesLeaderboard")
  eq("old cat toggle migrates", W.db().theme, "cat")
  W = newWorld({ db = { theme = "nonsense" } })
  W.fire("ADDON_LOADED", "GayFurriesLeaderboard")
  eq("unknown theme falls back", W.db().theme, "gay")
end

do -- first-name-only own entry is replaced by the full name
  local W = newWorld({ db = { members = { Sephya = { total = 5, week = 1 }, Bob = { total = 9, week = 1 } } } })
  W.login()
  eq("old first-name own entry removed", W.db().members.Sephya, nil)
  ok("full-name own entry written", W.mine() ~= nil)
  ok("KNOWN: other members' first-name entries stay forever", W.db().members.Bob ~= nil)
end

---------------------------------------------------------------------------------------------------
-- Weekly reset: Tuesday 15:00 UTC
---------------------------------------------------------------------------------------------------
do
  local W = newWorld({ server = TUE_1459 - 60 })
  W.login()
  local before = W.mine().week
  eq("week id before Tue 15:00 UTC", before, weekOf(W.server()))
  W.setServer(TUE_1500)
  W.fire("PLAYER_MONEY"); W.advance(11)
  eq("week id ticks at Tue 15:00:00 UTC", W.mine().week, before + 1)
  eq("week id formula boundary", weekOf(TUE_1500) - weekOf(TUE_1459), 1)
  eq("EU reset time (Wed 07:00 UTC) is not a boundary", weekOf(WED_0700) - weekOf(WED_0700 - 1), 0)
  eq("Tue 15:00 is exactly a week boundary", (TUE_1500 - RESET_OFFSET) % 604800, 0)
end

do -- week id uses GetServerTime; `updated` uses time() (local clock)
  local W = newWorld()
  W.skew = 3600
  W.login()
  eq("week from server clock", W.mine().week, weekOf(W.server()))
  local lag = W.mine().updated - W.server()
  ok("KNOWN: updated stamp follows the local clock (time()), here 1 h ahead", lag > 3590 and lag <= 3600)
end

---------------------------------------------------------------------------------------------------
-- PvP kills (0.4.0): total / weekly = All Kills (the API lifetime count, BGs included); ow / owWeekly = World PvP
-- (open world only, started at 0 in 0.4.0), sent on the W: line
---------------------------------------------------------------------------------------------------
do
  local W = newWorld({ hk = 100 })
  W.login()
  local wk = weekOf(W.server())
  eq("All Kills total: the API lifetime count", W.mine().total, 100)
  eq("All Kills weekly starts at 0", W.mine().weekly, 0)
  eq("World PvP starts at 0", W.mine().ow, 0)
  eq("World PvP weekly starts at 0", W.mine().owWeekly, 0)
  W.hk = 105
  W.fire("PLAYER_PVP_KILLS_CHANGED"); W.advance(11)
  eq("All Kills weekly counts new kills", W.mine().weekly, 5)
  eq("World PvP counts world kills", W.mine().ow, 5)
  local s = W.stats()
  eq("one throttled broadcast", #s, 1)
  eq("broadcast format (All Kills in the old fields)", s[1], string.format("105:5:%d:HUNTER:0:0:123456", wk))
  eq("World PvP line", W.sentWith("W:")[1], string.format("W:5:5:%d", wk))
  -- the API count drops (bad read / another character on the account) and comes back
  W.hk = 0
  W.fire("PLAYER_PVP_KILLS_CHANGED"); W.advance(11)
  eq("a lower API read is ignored", W.mine().weekly, 5)
  eq("a lower API read is ignored (World PvP)", W.mine().ow, 5)
  W.hk = 106
  W.fire("PLAYER_PVP_KILLS_CHANGED"); W.advance(11)
  eq("weekly not inflated after the count comes back", W.mine().weekly, 6)
  eq("World PvP not inflated after the count comes back", W.mine().ow, 6)
  -- new week re-baselines
  W.setServer(W.server() + 7 * 86400)
  W.fire("PLAYER_MONEY"); W.advance(11)
  eq("new week: weekly back to 0", W.mine().weekly, 0)
  eq("new week: World PvP weekly back to 0", W.mine().owWeekly, 0)
  eq("new week: total kept", W.mine().total, 106)
  eq("new week: World PvP total kept", W.mine().ow, 6)
end

do -- World PvP level rule: kills on players 10+ levels below don't count; All Kills counts them
  local W = newWorld({ hk = 100 })
  W.level = 60
  W.login()
  W.killEnemy(60); W.advance(11)
  eq("same-level kill counts", W.mine().ow, 1)
  W.killEnemy(51); W.advance(11)
  eq("9 levels below counts", W.mine().ow, 2)
  W.killEnemy(50); W.advance(11)
  eq("10 levels below does not count", W.mine().ow, 2)
  eq("... but All Kills has it", W.mine().total, 103)
  W.killEnemy(-1); W.advance(11)
  eq("skull level (far above) counts", W.mine().ow, 3)
  W.hk = W.hk + 1; W.fire("PLAYER_PVP_KILLS_CHANGED"); W.advance(11)
  eq("a kill with no death seen counts", W.mine().ow, 4)
  -- a low-level death seen long before a kill is not matched to it
  W.units.target = { level = 20, dead = true, guid = "Player-old" }
  W.fire("UNIT_HEALTH", "target")
  W.advance(40)
  W.hk = W.hk + 1; W.fire("PLAYER_PVP_KILLS_CHANGED"); W.advance(11)
  eq("a death seen over 30 s before the kill is not used", W.mine().ow, 5)
  -- the same death seen twice (target, then nameplate) is one death
  W.units.target = { level = 20, dead = true, guid = "Player-low" }
  W.units.nameplate1 = W.units.target
  W.fire("UNIT_HEALTH", "target"); W.fire("UNIT_HEALTH", "nameplate1")
  W.hk = W.hk + 2; W.fire("PLAYER_PVP_KILLS_CHANGED"); W.advance(11)
  eq("one low death skips one of two kills", W.mine().ow, 6)
  -- friendly players dying don't count as victims
  W.units.nameplate1 = nil
  W.units.target = { level = 20, dead = true, enemy = false, guid = "Player-friend" }
  W.fire("UNIT_HEALTH", "target")
  W.hk = W.hk + 1; W.fire("PLAYER_PVP_KILLS_CHANGED"); W.advance(11)
  eq("a friendly death is not a victim", W.mine().ow, 7)
end

do -- a low-level death that wasn't ours doesn't make our real kill skip (highest-level death is used)
  local W = newWorld({ hk = 100 })
  W.level = 60
  W.login()
  W.units.nameplate1 = { level = 30, dead = true, guid = "Player-guarded" } -- dies to a guard
  W.fire("UNIT_HEALTH", "nameplate1")
  W.advance(3)
  W.killEnemy(60); W.advance(11)
  eq("our level-60 kill counts despite a guard's lowbie kill", W.mine().ow, 1)
  W.units.nameplate1 = nil
  W.units.target = nil
  W.killEnemy(30); W.advance(11)
  eq("our own low-level kill still skips", W.mine().ow, 1)
end

do -- honor stats read 0 at login: All Kills weekly must not become the whole lifetime count
  local W = newWorld({ hk = 0 })
  W.login()
  eq("no reading yet: total 0", W.mine().total, 0)
  eq("no reading yet: weekly 0", W.mine().weekly, 0)
  W.hk = 500
  W.fire("PLAYER_PVP_KILLS_CHANGED"); W.advance(11)
  eq("first real read: total = lifetime", W.mine().total, 500)
  eq("first real read: weekly not inflated", W.mine().weekly, 0)
  W.hk = 503
  W.fire("PLAYER_PVP_KILLS_CHANGED"); W.advance(11)
  eq("later kills count for the week", W.mine().weekly, 3)
end

do -- no reading yet, but an entry from this week: keep showing it, don't drop to 0
  local wk = weekOf(TUE_1500 + 86400)
  local db = { migratedChars = true, members = { ["Sephya Moon"] = { total = 77, weekly = 4, week = wk } }, chars = {} }
  local W = newWorld({ hk = 0, db = db })
  W.login()
  eq("old total kept until a reading", W.mine().total, 77)
  eq("old weekly kept until a reading", W.mine().weekly, 4)
end

do -- upgrade from 0.3.5: World PvP restarts at 0, All Kills is the lifetime count
  local db = { migratedChars = true, members = {}, chars = { ["Sephya Moon"] = {
    killsV = 3, worldKills = 51, apiSeen = 51, weekId = weekOf(TUE_1500 + 86400), weekBase = 25, deaths = 3,
    dWeekBase = 1 } } }
  local W = newWorld({ db = db, hk = 51 })
  W.login()
  eq("upgrade: World PvP starts at 0", W.mine().ow, 0)
  eq("upgrade: World PvP weekly starts at 0", W.mine().owWeekly, 0)
  eq("upgrade: All Kills = lifetime", W.mine().total, 51)
  eq("upgrade: old world counter left in place", W.char().worldKills, 51)
  eq("upgrade: deaths untouched", W.mine().dTotal, 3)
  W.hk = 53; W.fire("PLAYER_PVP_KILLS_CHANGED"); W.advance(11)
  eq("upgrade: World PvP counts from here", W.mine().ow, 2)
  local W2 = newWorld({ db = db, hk = 53 })
  W2.login()
  eq("upgrade happens once (relog keeps World PvP)", W2.mine().ow, 2)
end

do -- no API: the honor-kill chat line never reaches addons on Forever, so the boards stay at 0
  local W = newWorld({ noApi = true })
  W.login()
  eq("no API: All Kills 0", W.mine().total, 0)
  eq("no API: World PvP 0", W.mine().ow, 0)
  W.fire("CHAT_MSG_COMBAT_HONOR_GAIN", "Grunt Zog dies, honorable kill Rank: Scout (Estimated Honor Points: 12)")
  W.fire("CHAT_MSG_COMBAT_HONOR_GAIN", "Grunt Zog dies, honorable kill Rank: Scout (Estimated Honor Points: 0)")
  W.advance(11)
  eq("honor kill lines counted", W.char().logKills, 2)
  W.fire("CHAT_MSG_COMBAT_HONOR_GAIN", "Peasant Tom dies, dishonorable kill.")
  W.advance(11)
  eq("dishonorable kill not counted", W.char().logKills, 2)
  W.fire("CHAT_MSG_COMBAT_HONOR_GAIN", "You have been awarded 198 honor points.")
  W.advance(11)
  eq("bonus honor line not counted", W.char().logKills, 2)
end

do -- /gpvp source is gone: the boards always use the API count
  local W = newWorld({ hk = 400 })
  W.login()
  W.fire("CHAT_MSG_COMBAT_HONOR_GAIN", "Grunt Zog dies, honorable kill Rank: Scout (Estimated Honor Points: 12)")
  W.hk = 401
  W.advance(11)
  eq("api count used for total", W.mine().total, 401)
  eq("log counted in background", W.char().logKills, 1)
  W.slash("source log")
  eq("source log: ignored, stays api", W.db().source, "api")
  eq("source log: World PvP unchanged", W.mine().ow, 1)
end

---------------------------------------------------------------------------------------------------
-- Deaths
---------------------------------------------------------------------------------------------------
do
  local W = newWorld()
  W.login()
  W.fire("PLAYER_DEAD"); W.fire("PLAYER_DEAD"); W.fire("PLAYER_DEAD")
  W.advance(11)
  eq("deaths total", W.mine().dTotal, 3)
  eq("deaths weekly", W.mine().dWeekly, 3)
  eq("three deaths, one broadcast", #W.stats(), 1)
  W.setServer(W.server() + 7 * 86400)
  W.fire("PLAYER_MONEY"); W.advance(11)
  eq("deaths weekly resets", W.mine().dWeekly, 0)
  eq("deaths total kept", W.mine().dTotal, 3)
end

do -- the week only rolls over on the next snapshot: a death right after the reset lands in the old week
  local W = newWorld({ server = TUE_1500 - 120 })
  W.login()
  W.advance(200) -- now past Tue 15:00, no snapshot since
  W.fire("PLAYER_DEAD"); W.advance(11)
  eq("KNOWN: first death after the reset (before any snapshot) not in the new week", W.mine().dWeekly, 0)
  eq("KNOWN: ... but it is in the total", W.mine().dTotal, 1)
end

---------------------------------------------------------------------------------------------------
-- GFoA: per-character counters. SavedVariables are account-wide; deaths / kill + death week bases / log kills now
-- live in db.chars["First Surname"], so a main and its alts each keep their own numbers.
---------------------------------------------------------------------------------------------------
local NOW = TUE_1500 + 86400 -- newWorld's default server time
local WK = weekOf(NOW)
local ALT = { me = "Alty Moon", first = "Alty" }
local function as(opts, extra) -- newWorld options for one character on a shared account
  local o = {}
  for k, v in pairs(opts) do o[k] = v end
  for k, v in pairs(extra or {}) do o[k] = v end
  return o
end
local ROW_KEYS = "class,dTotal,dWeekly,gold,total,updated,week,weekly"
local OWN_ROW_KEYS = "class,dTotal,dWeekly,gold,ow,owWeek,owWeekly,total,updated,week,weekly" -- + World PvP (0.4.0)
local function rowKeys(m)
  local ks = {}
  for k in pairs(m) do ks[#ks + 1] = k end
  table.sort(ks)
  return table.concat(ks, ",")
end
local function oldDb() -- a pre-update file: counters at the top level, written by the main
  return {
    source = "api", theme = "cat", shareGold = true,
    deaths = 7, logKills = 3, weekId = WK, weekBase = 90, dWeekBase = 5,
    members = { ["Sephya Moon"] = { total = 100, weekly = 10, dTotal = 7, dWeekly = 2, gold = 1, week = WK,
      class = "HUNTER", updated = 1 }, ["Bob Smith"] = { total = 50, weekly = 7, dTotal = 12, dWeekly = 3, gold = 9,
      week = WK, class = "WARRIOR", updated = 1 } },
  }
end

do -- main and alt on one account: deaths and weekly kills stay separate, switching back and forth
  local shared = {}
  local A = newWorld({ db = shared, hk = 500 })
  A.login()
  A.hk = 505; A.fire("PLAYER_PVP_KILLS_CHANGED"); A.advance(11)
  eq("main weekly 5", A.mine().weekly, 5)
  local B = newWorld(as(ALT, { db = shared, hk = 10 }))
  B.login()
  eq("alt starts at 0 weekly kills", B.mine().weekly, 0)
  eq("alt total is its own lifetime count", B.mine().total, 10)
  eq("alt World PvP starts at 0", B.mine().ow, 0)
  B.fire("PLAYER_DEAD"); B.fire("PLAYER_DEAD")
  B.hk = 13; B.fire("PLAYER_PVP_KILLS_CHANGED"); B.advance(11)
  eq("alt deaths on the alt", B.mine().dTotal, 2)
  eq("alt weekly deaths", B.mine().dWeekly, 2)
  eq("alt weekly kills", B.mine().weekly, 3)
  eq("alt World PvP kills", B.mine().ow, 3)
  local A2 = newWorld({ db = shared, hk = 505 })
  A2.login()
  eq("main weekly kills unchanged by the alt", A2.mine().weekly, 5)
  eq("alt deaths not on the main's total", A2.mine().dTotal, 0)
  A2.fire("PLAYER_DEAD"); A2.hk = 507; A2.fire("PLAYER_PVP_KILLS_CHANGED"); A2.advance(11)
  eq("main death counted on the main", A2.mine().dTotal, 1)
  eq("main weekly kills go on", A2.mine().weekly, 7)
  local B2 = newWorld(as(ALT, { db = shared, hk = 13 }))
  B2.login()
  eq("back on the alt: deaths", B2.mine().dTotal, 2)
  eq("back on the alt: weekly kills", B2.mine().weekly, 3)
  eq("main row still on the board", shared.members["Sephya Moon"].dTotal, 1)
  eq("alt row on the board", shared.members["Alty Moon"].dTotal, 2)
  local C = newWorld({ db = shared, me = "Bigalt Moon", first = "Bigalt", hk = 900 })
  C.login()
  eq("alt with more kills than the main: weekly 0 (was 900 - main's base)", C.mine().weekly, 0)
  eq("three characters in db.chars", (function() local n = 0; for _ in pairs(shared.chars) do n = n + 1 end; return n end)(), 3)
end

do -- migration: the first character after the update takes the old account-wide counters
  local shared = oldDb()
  local A = newWorld({ db = shared, hk = 100 })
  A.login()
  eq("migrated: deaths", A.char().deaths, 7)
  eq("migrated: log kills", A.char().logKills, 3)
  eq("migrated: kill week base re-based for world kills", A.char().weekBase, 0)
  eq("migrated: death week base", A.char().dWeekBase, 5)
  eq("migrated: week id", A.char().weekId, WK)
  eq("migrated: weekly kills restart at 0 (world kills only)", A.mine().weekly, 0)
  eq("migrated: death total", A.mine().dTotal, 7)
  eq("migrated: weekly deaths", A.mine().dWeekly, 2)
  eq("migratedChars flag set", shared.migratedChars, true)
  eq("old top-level deaths kept in place", shared.deaths, 7)
  eq("old top-level week base kept in place", shared.weekBase, 90)
  eq("theme untouched", shared.theme, "cat")
  ok("other members untouched", shared.members["Bob Smith"] and shared.members["Bob Smith"].dTotal == 12)
  local B = newWorld(as(ALT, { db = shared, hk = 40 }))
  B.login()
  eq("second character starts fresh: deaths", B.mine().dTotal, 0)
  eq("second character starts fresh: weekly kills", B.mine().weekly, 0)
  eq("second character: own API baseline", B.char().owSeen, 40)
  eq("second character: no log kills inherited", B.char().logKills, nil)
  B.fire("PLAYER_DEAD"); B.advance(11)
  eq("old top-level deaths no longer counted into", shared.deaths, 7)
  eq("main keeps its migrated deaths", shared.chars["Sephya Moon"].deaths, 7)
end

do -- migration rule: whoever logs in first owns the old totals, even an alt
  local shared = oldDb()
  local B = newWorld(as(ALT, { db = shared, hk = 40 }))
  B.login()
  eq("alt first: takes the old deaths", B.mine().dTotal, 7)
  local A = newWorld({ db = shared, hk = 100 })
  A.login()
  eq("main after: starts at 0 deaths", A.mine().dTotal, 0)
  eq("main after: weekly kills from its own base", A.mine().weekly, 0)
end

do -- fresh install, and a character first saved under its first name only
  local W = newWorld()
  W.login()
  eq("fresh: flag set", W.db().migratedChars, true)
  eq("fresh: no top-level deaths written", W.db().deaths, nil)
  ok("fresh: own counters made", W.char() ~= nil)
  W = newWorld({ db = { migratedChars = true, members = {}, chars = { Sephya = { deaths = 4, weekId = WK, dWeekBase = 1 } } } })
  W.login()
  eq("first-name counters moved to the full name", W.char().deaths, 4)
  eq("first-name counters entry removed", W.db().chars.Sephya, nil)
  eq("moved counters used", W.mine().dWeekly, 3)
end

do -- week rollover per character
  local shared = {}
  local A = newWorld({ db = shared, hk = 100 })
  A.login(); A.fire("PLAYER_DEAD"); A.advance(11)
  local B = newWorld(as(ALT, { db = shared, hk = 10 }))
  B.login(); B.fire("PLAYER_DEAD"); B.advance(11)
  local A3 = newWorld({ db = shared, hk = 104, server = NOW + 7 * 86400 })
  A3.login()
  eq("main in the new week", A3.char().weekId, WK + 1)
  eq("main weekly kills re-based", A3.mine().weekly, 0)
  eq("main weekly deaths re-based", A3.mine().dWeekly, 0)
  eq("main death total kept", A3.mine().dTotal, 1)
  eq("alt still on the old week until it logs in", shared.chars["Alty Moon"].weekId, WK)
  local B3 = newWorld(as(ALT, { db = shared, hk = 12, server = NOW + 7 * 86400 }))
  B3.login()
  eq("alt rolls over on its own login", B3.char().weekId, WK + 1)
  eq("alt weekly deaths re-based", B3.mine().dWeekly, 0)
  eq("alt death total kept", B3.mine().dTotal, 1)
  B3.hk = 15; B3.fire("PLAYER_PVP_KILLS_CHANGED"); B3.advance(11)
  eq("alt weekly kills from its own new base", B3.mine().weekly, 3)
end

do -- /gpvp reset only re-bases the character that typed it
  local shared = {}
  local A = newWorld({ db = shared })
  A.login(); A.fire("PLAYER_DEAD"); A.fire("PLAYER_DEAD"); A.advance(11)
  local B = newWorld(as(ALT, { db = shared }))
  B.login(); B.fire("PLAYER_DEAD"); B.advance(11)
  eq("alt weekly deaths before reset", B.mine().dWeekly, 1)
  B.slash("reset")
  eq("reset: alt weekly deaths 0", B.mine().dWeekly, 0)
  eq("reset: alt death total kept", B.mine().dTotal, 1)
  eq("reset: shared board cleared as before", shared.members["Sephya Moon"], nil)
  eq("reset: main's death base untouched", shared.chars["Sephya Moon"].dWeekBase, 0)
  local A2 = newWorld({ db = shared })
  A2.login()
  eq("main's weekly deaths survive the alt's reset", A2.mine().dWeekly, 2)
end

do -- the shared board keeps its shape for Guild Sync, the uploader and the bot
  local shared = oldDb()
  local A = newWorld({ db = shared, hk = 100 })
  A.login()
  local B = newWorld(as(ALT, { db = shared, hk = 40 }))
  B.login()
  B.addon(string.format("50:7:%d:WARRIOR:12:3:990000", WK), "Bob Smith")
  eq("main row keys: old ones kept, World PvP added", rowKeys(shared.members["Sephya Moon"]), OWN_ROW_KEYS)
  eq("alt row keys: old ones kept, World PvP added", rowKeys(shared.members["Alty Moon"]), OWN_ROW_KEYS)
  eq("guildmate row keys unchanged", rowKeys(shared.members["Bob Smith"]), ROW_KEYS)
  eq("no stray rows (members = main, alt, Bob)", (function() local n = 0; for _ in pairs(shared.members) do n = n + 1 end; return n end)(), 3)
  B.fire("PLAYER_DEAD"); B.advance(11)
  eq("alt broadcast carries the alt's own counts", B.stats()[1], string.format("40:0:%d:HUNTER:1:1:123456", WK))
end

---------------------------------------------------------------------------------------------------
-- Gold
---------------------------------------------------------------------------------------------------
do
  local W = newWorld({ money = 5000000 })
  W.login()
  eq("gold shared by default", W.mine().gold, 5000000)
  for _ = 1, 6 do W.money = W.money + 1; W.fire("PLAYER_MONEY") end
  W.advance(2)
  eq("money spam: nothing sent before 3 s", #W.stats(), 0)
  W.advance(10)
  eq("money spam: one broadcast", #W.stats(), 1)
  W.sent = {}
  W.slash("gold off")
  local s = W.stats()
  eq("gold off broadcasts at once", #s, 1)
  ok("gold off sends -1", s[1]:find(":%-1$") ~= nil)
  eq("hidden gold not kept in own saved entry (uploader would leak it)", W.mine().gold, -1)
  W.slash("gold on")
  eq("gold on shares again", W.mine().gold, 5000006)
  W.sent = {}
  W.money = 1; W.fire("PLAYER_MONEY")
  W.advance(1); W.money = 2; W.fire("PLAYER_MONEY")
  W.advance(20)
  eq("second money change inside the wait does not schedule twice", #W.stats(), 1)
end

---------------------------------------------------------------------------------------------------
-- Comm
---------------------------------------------------------------------------------------------------
do
  local W = newWorld()
  W.login()
  local wk = weekOf(W.server())
  W.addon(string.format("50:7:%d:WARRIOR:12:3:990000", wk), "Bob Smith-Forever")
  local b = W.db().members["Bob Smith"]
  ok("sender with surname + realm stored under 'First Surname'", b ~= nil)
  eq("kills", b.total, 50); eq("weekly", b.weekly, 7); eq("week", b.week, wk); eq("class", b.class, "WARRIOR")
  eq("deaths", b.dTotal, 12); eq("dWeekly", b.dWeekly, 3); eq("gold", b.gold, 990000)
  W.addon(string.format("9:1:%d:MAGE", wk), "Carl Stone")
  local c = W.db().members["Carl Stone"]
  eq("old client: deaths default 0", c.dTotal, 0)
  eq("old client: gold default hidden", c.gold, -1)
  W.addon(string.format("9:1:%d:MAGE:1:1:-1", wk), "Dan Ivy")
  eq("hidden gold -1 stored", W.db().members["Dan Ivy"].gold, -1)
  W.addon("1:1:1:MAGE", "Sephya Moon")
  eq("own echo ignored", W.mine().class, "HUNTER")
  -- World PvP line from a 0.4.0 guildmate, kept when their stats line comes in after it
  W.addon(string.format("W:3:2:%d", wk), "Bob Smith")
  eq("W: line stored", W.db().members["Bob Smith"].ow, 3)
  eq("W: weekly stored", W.db().members["Bob Smith"].owWeekly, 2)
  W.addon(string.format("51:7:%d:WARRIOR:12:3:990000", wk), "Bob Smith")
  eq("stats line keeps World PvP", W.db().members["Bob Smith"].ow, 3)
  eq("stats line updates the total", W.db().members["Bob Smith"].total, 51)
  W.addon(string.format("W:4:1:%d", wk), "New Person")
  eq("W: line before any stats line makes a row", W.db().members["New Person"].ow, 4)
  W.addon("W:x:1:1", "Bob Smith")
  eq("bad W: line ignored", W.db().members["Bob Smith"].ow, 3)
  W.addon("garbage", "Bob Smith")
  W.addon(string.format("1:1:%d:MAGE", wk), "Evil Eve", "WHISPER")
  eq("non-GUILD channel ignored", W.db().members["Evil Eve"], nil)
  W.fire("CHAT_MSG_ADDON", "OTHER", string.format("1:1:%d:MAGE", wk), "GUILD", "Evil Eve")
  eq("other prefix ignored", W.db().members["Evil Eve"], nil)
  W.addon(string.format("-5:1:%d:MAGE", wk), "Neg Ned")
  eq("negative numbers rejected", W.db().members["Neg Ned"], nil)
  -- REQ replies: staggered 1-9 s, each REQ answered separately
  W.sent = {}
  W.addon("REQ", "Bob Smith")
  W.advance(0.99)
  eq("REQ reply not before 1 s", #W.stats(), 0)
  W.advance(8.02)
  eq("REQ answered within 9 s", #W.stats(), 1)
  W.sent = {}
  W.addon("REQ", "Bob Smith"); W.addon("REQ", "Carl Stone"); W.addon("REQ", "Dan Ivy")
  W.advance(10)
  eq("KNOWN: three REQs, three replies (not coalesced)", #W.stats(), 3)
  -- opening the window asks the guild
  W.sent = {}
  W.frame:Show()
  eq("opening the window sends REQ", #W.sentWith("REQ"), 1)
  W.frame:Hide(); W.frame:Show(); W.frame:Hide(); W.frame:Show()
  eq("KNOWN: every open sends another REQ (no throttle)", #W.sentWith("REQ"), 3)
end

---------------------------------------------------------------------------------------------------
-- Duels
---------------------------------------------------------------------------------------------------
do
  local W = newWorld()
  W.login()
  local wk = weekOf(W.server())
  W.addon(string.format("1:0:%d:WARRIOR:0:0:1", wk), "Bob Smith")
  W.sys("Sephya Moon has defeated Bob Smith in a duel")
  local d = W.db().duels and W.db().duels[1]
  ok("win recorded", d ~= nil)
  eq("winner", d and d.w, "Sephya Moon"); eq("loser", d and d.l, "Bob Smith")
  eq("winner class", d and d.wc, "HUNTER"); eq("loser class from board", d and d.lc, "WARRIOR")
  local D = W.sentWith("D:")
  eq("winner announces", D[1], string.format("D:Sephya Moon:HUNTER:Bob Smith:WARRIOR:%d", W.server()))
  -- the loser's own copy of the same duel comes back over comm: no duplicate
  W.addon(string.format("D:Sephya Moon:HUNTER:Bob Smith:WARRIOR:%d", W.server() + 2), "Bob Smith")
  eq("duel dedupe within 15 s", #W.db().duels, 1)
  W.advance(30)
  -- a retreat, worded loser-first
  W.sent = {}
  W.sys("Bob Smith has fled from Sephya Moon in a duel")
  eq("retreat: I win", W.db().duels[1].w, "Sephya Moon")
  eq("retreat: Bob loses", W.db().duels[1].l, "Bob Smith")
  W.advance(30)
  W.sent = {}
  W.sys("Carl Stone has defeated Sephya Moon in a duel")
  eq("loss recorded", W.db().duels[1].w, "Carl Stone")
  eq("loser does not announce", #W.sentWith("D:"), 0)
  W.advance(30)
  -- chat lines with first names only
  W.sys("Sephya has defeated Dan in a duel")
  eq("first names resolve to full names", W.db().duels[1].l, "Dan Ivy")
  W.advance(30)
  local n = #W.db().duels
  W.sys("Sephya Moon has defeated Random Stranger in a duel")
  eq("non-guild opponent ignored", #W.db().duels, n)
  W.sys("Bob Smith has defeated Carl Stone in a duel")
  eq("other people's duels ignored locally", #W.db().duels, n)
end

do -- two guildmates share a first name
  local W = newWorld({ roster = { "Sephya Moon", "Bob Smith", "Bob Jones" } })
  W.login()
  W.sys("Sephya has defeated Bob in a duel")
  eq("ambiguous first name not recorded", W.db().duels and #W.db().duels or 0, 0)
  W.sys("Sephya Moon has defeated Bob Jones in a duel")
  eq("full names still work", W.db().duels[1].l, "Bob Jones")
end

do -- duel cap
  local W = newWorld()
  W.login()
  for i = 1, 320 do W.addon(string.format("D:Bob Smith:WARRIOR:Carl Stone:MAGE:%d", 1000000 + i * 20), "Bob Smith") end
  eq("duels capped at 300", #W.db().duels, 300)
  eq("newest kept", W.db().duels[1].t, 1000000 + 320 * 20)
end

---------------------------------------------------------------------------------------------------
-- Deathrolls
---------------------------------------------------------------------------------------------------
local function rolls(W) return W.db().rolls or {} end

do -- the second roller loses
  local W = newWorld()
  W.login()
  W.roll("Sephya Moon", 500, 1000); W.roll("Bob Smith", 200, 500)
  W.roll("Sephya Moon", 50, 200); W.roll("Bob Smith", 1, 50)
  eq("deathroll recorded", #rolls(W), 1)
  eq("winner", rolls(W)[1].w, "Sephya Moon"); eq("loser", rolls(W)[1].l, "Bob Smith")
  eq("bet unknown is nil", rolls(W)[1].bet, nil)
  eq("R sent with -1", W.sentWith("R:")[1], string.format("R:Sephya Moon:HUNTER:Bob Smith::%d:-1", W.server()))
end

do -- the opener loses (third roll is the 1)
  local W = newWorld()
  W.login()
  W.roll("Sephya Moon", 500, 1000); W.roll("Bob Smith", 200, 500); W.roll("Sephya Moon", 1, 200)
  eq("opener's loss recorded", #rolls(W), 1)
  eq("opener loses: winner", rolls(W)[1] and rolls(W)[1].w, "Bob Smith")
  eq("opener loses: loser", rolls(W)[1] and rolls(W)[1].l, "Sephya Moon")
end

do -- the opener loses later in a long chain, guildmates on both sides, me only watching
  local W = newWorld()
  W.login()
  W.roll("Bob Smith", 800, 1000); W.roll("Carl Stone", 400, 800); W.roll("Bob Smith", 300, 400)
  W.roll("Carl Stone", 20, 300); W.roll("Bob Smith", 1, 20)
  eq("bystander records it", #rolls(W), 1)
  eq("long chain: winner", rolls(W)[1] and rolls(W)[1].w, "Carl Stone")
end

do -- butting in, lone 1, non-guild, re-roll
  local W = newWorld()
  W.login()
  W.roll("Sephya Moon", 500, 1000); W.roll("Bob Smith", 200, 500); W.roll("Carl Stone", 1, 200)
  eq("third player's 1 ignored", #rolls(W), 0)
  W.roll("Dan Ivy", 1, 100)
  eq("lone opening 1 ignored", #rolls(W), 0)
  W.roll("Sephya Moon", 50, 100); W.roll("Random Stranger", 1, 50)
  eq("non-guild loser ignored", #rolls(W), 0)
  W.roll("Sephya Moon", 1, 100)
  eq("roll 1-100 without a chain ignored", #rolls(W), 0)
  W.roll("Sephya Moon", 70, 100); W.roll("Sephya Moon", 60, 100); W.roll("Bob Smith", 1, 60)
  eq("re-rolled opener counts", #rolls(W), 1)
  W.advance(181)
  W.roll("Carl Stone", 30, 1000); W.advance(200); W.roll("Dan Ivy", 1, 30)
  eq("chain quiet over 180 s dropped", #rolls(W), 1)
end

do -- rolls before the roster is known are dropped
  local W = newWorld({ roster = {} })
  W.login()
  W.roll("Sephya Moon", 500, 1000); W.roll("Bob Smith", 1, 500)
  eq("no roster: not recorded", #rolls(W), 0)
end

do -- bets from the trade (0.4.0: from our money before / after the trade, not only "both accepted")
  local W = newWorld()
  W.login()
  W.roll("Sephya Moon", 500, 1000); W.roll("Bob Smith", 1, 500)
  W.advance(20)
  W.sent = {}
  -- the bug: the second accept completes the trade with no TRADE_ACCEPT_UPDATE(1, 1)
  W.trade("Bob Smith", 0, 50000)
  eq("bet from gold received (no both-accepted event)", rolls(W)[1].bet, 50000)
  eq("one R update sent", #W.sentWith("R:"), 1)
  ok("R update carries bet", W.sentWith("R:")[1]:find(":50000$") ~= nil)
  eq("chat line printed (existing behaviour)", #W.printed, 1)
  -- I lose to Carl, pay him; no "Trade complete." line: our money change is enough
  W.advance(10)
  W.roll("Carl Stone", 500, 1000); W.roll("Sephya Moon", 1, 500)
  W.trade("Carl Stone", 30000, 0, { noCompleteLine = true })
  eq("bet from gold paid (no complete line)", rolls(W)[1].bet, 30000)
  eq("loser stored right", rolls(W)[1].l, "Sephya Moon")
  -- trade with no matching roll, cancelled trade
  W.trade("Dan Ivy", 100, 0, { accept = true })
  eq("trade with no roll changes nothing", #rolls(W), 2)
  W.roll("Sephya Moon", 500, 1000); W.roll("Dan Ivy", 1, 500)
  W.trade("Dan Ivy", 0, 900, { accept = true, cancel = true })
  eq("cancelled trade sets no bet", rolls(W)[1].bet, nil)
  -- partner is someone outside the guild
  W.trade("Random Stranger", 0, 900, { accept = true })
  eq("non-guild partner ignored", rolls(W)[1].bet, nil)
  -- money not updated yet when the window closes: the trade window's numbers (read while open) are used
  W.npc = "Dan Ivy"; W.tradeGet = 700
  W.fire("TRADE_SHOW"); W.fire("TRADE_MONEY_CHANGED"); W.tradeGet = 0
  W.sys("Trade complete."); W.fire("TRADE_CLOSED"); W.advance(4)
  eq("window numbers used when money lags", rolls(W)[1].bet, 700)
end

do -- two guildmates share a first name: the bet goes on the roll with the right one
  local W = newWorld({ roster = { "Sephya Moon", "Bob Smith", "Bob Jones" } })
  W.login()
  W.roll("Sephya Moon", 500, 1000); W.roll("Bob Smith", 1, 500)
  W.advance(10)
  W.roll("Sephya Moon", 500, 1000); W.roll("Bob Jones", 1, 500)
  W.trade("Bob Smith", 0, 1200)
  eq("Bob Smith's roll gets the bet", rolls(W)[2].bet, 1200)
  eq("Bob Jones's roll does not", rolls(W)[1].bet, nil)
end

do -- /gpvp bet: set a missed bet by hand
  local W = newWorld()
  W.login()
  W.slash("bet 5g")
  eq("no roll: nothing set", rolls(W)[1], nil)
  W.roll("Sephya Moon", 500, 1000); W.roll("Bob Smith", 1, 500)
  W.sent = {}
  W.slash("bet")
  eq("no amount: nothing set", rolls(W)[1].bet, nil)
  W.slash("bet 50g 20s")
  eq("bet set by hand", rolls(W)[1].bet, 502000)
  ok("sent to the guild", W.sentWith("R:")[1] ~= nil and W.sentWith("R:")[1]:find(":502000$") ~= nil)
  W.advance(10)
  W.roll("Carl Stone", 500, 1000); W.roll("Dan Ivy", 1, 500)
  W.slash("bet 70")
  eq("other people's rolls are not touched", rolls(W)[1].bet, nil)
  eq("a known bet is not overwritten", rolls(W)[2].bet, 502000)
  W.advance(10)
  W.roll("Sephya Moon", 500, 1000); W.roll("Carl Stone", 1, 500)
  W.slash("bet 70")
  eq("plain number = gold", rolls(W)[1].bet, 700000)
end

do -- /gpvp bet: cap, fix by name, B: line, joined amounts
  local W = newWorld()
  W.login()
  W.roll("Sephya Moon", 500, 1000); W.roll("Bob Smith", 1, 500)
  W.slash("bet 20000g")
  eq("over the cap: not set", rolls(W)[1].bet, nil)
  W.slash("bet 50g20s")
  eq("joined amount", rolls(W)[1].bet, 502000)
  W.sent = {}
  W.slash("bet 5g bob")
  eq("fix by first name replaces the bet", rolls(W)[1].bet, 50000)
  ok("B: line sent", W.sentWith("B:")[1] ~= nil and W.sentWith("B:")[1]:find(":50000$") ~= nil)
  W.slash("bet 6g carl")
  eq("no roll with that name: nothing changed", rolls(W)[1].bet, 50000)
  W.slash("bet 7g Bob Smith")
  eq("full name works", rolls(W)[1].bet, 70000)
end

do -- B: lines: only the two players may change a bet
  local W = newWorld()
  W.login()
  local t = 2000000000
  W.addon(string.format("R:Carl Stone:MAGE:Dan Ivy:ROGUE:%d:2500", t), "Carl Stone")
  W.addon(string.format("B:Carl Stone:Dan Ivy:%d:9999", t), "Bob Smith")
  eq("outsider B: ignored", rolls(W)[1].bet, 2500)
  W.addon(string.format("B:Carl Stone:Dan Ivy:%d:3000", t + 1), "Dan Ivy")
  eq("player B: replaces the bet", rolls(W)[1].bet, 3000)
  W.addon(string.format("B:Carl Stone:Dan Ivy:%d:%d", t, 10001 * 10000), "Dan Ivy")
  eq("B: over the cap ignored", rolls(W)[1].bet, 3000)
  W.addon(string.format("B:Carl Stone:Dan Ivy:%d:4000", t + 100), "Carl Stone")
  eq("B: for an unseen roll adds it", rolls(W)[1].bet, 4000)
end

do -- 30-minute window, and an older record received later sitting on top
  local W = newWorld()
  W.login()
  W.roll("Sephya Moon", 500, 1000); W.roll("Bob Smith", 1, 500)
  W.advance(1801)
  W.trade("Bob Smith", 0, 777)
  eq("trade after 30 min sets no bet", rolls(W)[1].bet, nil)

  W.roll("Sephya Moon", 500, 1000); W.roll("Bob Smith", 1, 500)
  W.advance(60)
  -- a guildmate's bet update for a deathroll 40 minutes old we never saw: inserted at the top
  W.addon(string.format("R:Carl Stone:MAGE:Dan Ivy::%d:5000", W.server() - 2400), "Carl Stone")
  eq("old received roll sits first", rolls(W)[1].w, "Carl Stone")
  W.trade("Bob Smith", 0, 4242)
  eq("bet still found behind an older record", rolls(W)[2].bet, 4242)
end

do -- R messages: -1, update, dedupe, cap
  local W = newWorld()
  W.login()
  local t = 2000000000
  W.addon(string.format("R:Carl Stone:MAGE:Dan Ivy:ROGUE:%d:-1", t), "Carl Stone")
  eq("R -1 stored as nil", rolls(W)[1].bet, nil)
  W.addon(string.format("R:Carl Stone:MAGE:Dan Ivy:ROGUE:%d:-1", t + 2), "Dan Ivy")
  eq("R dedupe within 5 s", #rolls(W), 1)
  W.addon(string.format("R:Carl Stone:MAGE:Dan Ivy:ROGUE:%d:2500", t + 1), "Carl Stone")
  eq("R bet update fills the bet", rolls(W)[1].bet, 2500)
  W.addon(string.format("R:Carl Stone:MAGE:Dan Ivy:ROGUE:%d:9999", t), "Evil Eve")
  eq("known bet not overwritten", rolls(W)[1].bet, 2500)
  W.addon(string.format("R:Carl Stone:MAGE:Dan Ivy:ROGUE:%d:-1", t + 6), "Carl Stone")
  eq("6 s apart is a new deathroll", #rolls(W), 2)
  for i = 1, 520 do W.addon(string.format("R:Bob Smith:WARRIOR:Dan Ivy::%d:-1", t + 100 + i * 10), "Bob Smith") end
  eq("rolls capped at 500", #rolls(W), 500)
end

---------------------------------------------------------------------------------------------------
-- /gpvp reset, UI smoke test
---------------------------------------------------------------------------------------------------
do
  local W = newWorld({ hk = 10 })
  W.login()
  W.addon(string.format("1:0:%d:WARRIOR", weekOf(W.server())), "Bob Smith")
  W.hk = 15; W.fire("PLAYER_DEAD"); W.advance(11)
  W.roll("Sephya Moon", 500, 1000); W.roll("Bob Smith", 1, 500)
  W.sent = {}
  W.slash("reset")
  eq("reset drops other members", W.db().members["Bob Smith"], nil)
  eq("reset re-adds me", W.mine().total, 15)
  eq("reset zeroes my weekly kills", W.mine().weekly, 0)
  eq("reset zeroes my weekly deaths", W.mine().dWeekly, 0)
  eq("reset keeps my death total", W.mine().dTotal, 1)
  eq("reset keeps deathrolls", #rolls(W), 1)
  eq("KNOWN: reset does not ask the guild (no REQ)", #W.sentWith("REQ"), 0)
end

do
  local W = newWorld()
  W.login()
  local wk = weekOf(W.server())
  W.addon(string.format("50:7:%d:WARRIOR:12:3:990000", wk), "Bob Smith")
  W.addon(string.format("9:1:%d:MAGE:1:1:-1", wk - 1), "Carl Stone")
  W.sys("Sephya Moon has defeated Bob Smith in a duel")
  W.roll("Sephya Moon", 500, 1000); W.roll("Bob Smith", 1, 500)
  local fine = pcall(function() W.frame:Show() end)
  ok("window opens with data", fine)
  local clicked = 0
  for _, f in ipairs(W.frames) do
    local fs = rawget(f, "fs")
    if type(fs) == "table" and rawget(fs, "text") and f.scripts.OnClick and f.parent == W.frame then
      local okc, err = pcall(f.scripts.OnClick, f)
      if not okc then print("click error: " .. tostring(err)) end
      clicked = clicked + (okc and 1 or 0)
    end
  end
  ok("tabs / theme / hide buttons click without errors", clicked >= 7)
  ok("resize handler runs", pcall(W.frame.scripts.OnSizeChanged, W.frame, 700, 600))
end

---------------------------------------------------------------------------------------------------
-- Cross-check: GFoA Guild Sync's L.leaderboardRows reads the addon's saved data the same way
---------------------------------------------------------------------------------------------------
do
  local chunk = loadfile(here .. "/../../GFoAGuildSync/Logic.lua")
  if not chunk then
    print("SKIP cross-check: GFoAGuildSync/Logic.lua not found")
  else
    local ns = {}
    chunk("GFoAGuildSync", ns)
    local L = ns.logic
    local W = newWorld({ hk = 100, money = 4000000 })
    W.login()
    local now = W.server()
    local wk = weekOf(now)
    eq("Logic week id = addon week id", L.lbWeekId(now), wk)
    eq("Logic week id boundary", L.lbWeekId(TUE_1500) - L.lbWeekId(TUE_1459), 1)
    W.hk = 104; W.fire("PLAYER_PVP_KILLS_CHANGED"); W.advance(11)
    W.addon(string.format("50:7:%d:WARRIOR:12:3:990000", wk), "Bob Smith")
    W.addon(string.format("90:9:%d:MAGE:1:1:-1", wk - 1), "Carl Stone") -- last seen last week, gold hidden
    local function find(rows, name) for _, r in ipairs(rows) do if r.name == name then return r end end end
    local pw = L.leaderboardRows(W.db(), "pvpWeek", now)
    eq("pvpWeek: my weekly", find(pw, "Sephya Moon").value, 4)
    eq("pvpWeek: Bob weekly", find(pw, "Bob Smith").value, 7)
    eq("pvpWeek: stale week counts 0", find(pw, "Carl Stone").value, 0)
    eq("pvpTotal: stale week keeps total", find(L.leaderboardRows(W.db(), "pvpTotal", now), "Carl Stone").value, 90)
    eq("deathsWeek field", find(L.leaderboardRows(W.db(), "deathsWeek", now), "Bob Smith").value, 3)
    local g = L.leaderboardRows(W.db(), "gold", now)
    eq("gold: hidden left out", find(g, "Carl Stone"), nil)
    eq("gold: shared value", find(g, "Bob Smith").value, 990000)
    W.slash("gold off")
    eq("gold: my hidden gold left out of Guild Sync's board too", find(L.leaderboardRows(W.db(), "gold", now), "Sephya Moon"), nil)
    W.roll("Sephya Moon", 500, 1000); W.roll("Bob Smith", 1, 500)
    W.trade("Bob Smith", 0, 25000)
    W.addon(string.format("R:Carl Stone:MAGE:Dan Ivy::%d:-1", now - 100), "Carl Stone")
    local r = L.leaderboardRows(W.db(), "rolls", now)
    eq("rolls: net from bet", find(r, "Sephya Moon").net, 25000)
    eq("rolls: loser net", find(r, "Bob Smith").net, -25000)
    eq("rolls: unknown bet (nil) counts 0", find(r, "Carl Stone").net, 0)
    W.sys("Sephya Moon has defeated Bob Smith in a duel")
    local d = L.leaderboardRows(W.db(), "duels", now)
    eq("duels: wins", find(d, "Sephya Moon").wins, 1)
    eq("duels: losses", find(d, "Bob Smith").losses, 1)
  end
end

do -- GFoA: battleground kills never count for World PvP; All Kills has them
  local W = newWorld({ hk = 100 })
  W.login()
  W.hk = 102; W.fire("PLAYER_PVP_KILLS_CHANGED"); W.advance(11)
  eq("world kills counted", W.mine().ow, 2)
  -- a world kill read on the loading screen into a BG belongs to the world
  W.hk = 103; W.instance = "pvp"; W.fire("PLAYER_ENTERING_WORLD", false, false); W.advance(11)
  eq("world kill read on the way into a BG counted", W.mine().ow, 3)
  -- 10 kills in Warsong Gulch
  W.hk = 113; W.fire("PLAYER_PVP_KILLS_CHANGED"); W.advance(11)
  eq("BG kills not in World PvP", W.mine().ow, 3)
  eq("BG kills not in World PvP weekly", W.mine().owWeekly, 3)
  eq("BG kills in All Kills", W.mine().total, 113)
  -- the API catches up only after the loading screen out of the BG: still BG kills
  W.hk = 115; W.instance = nil; W.fire("PLAYER_ENTERING_WORLD", false, false); W.advance(11)
  eq("late BG kills read on the way out not counted", W.mine().ow, 3)
  -- ... or even a minute later
  W.advance(50); W.hk = 116; W.fire("PLAYER_PVP_KILLS_CHANGED"); W.advance(11)
  eq("BG kills reaching the count within 2 minutes not counted", W.mine().ow, 3)
  W.advance(120); W.hk = 117; W.fire("PLAYER_PVP_KILLS_CHANGED"); W.advance(11)
  eq("back in the world after the grace time: counting again", W.mine().ow, 4)
  eq("All Kills has every kill", W.mine().total, 117)
  eq("debug runs", pcall(W.slash, "debug"), true)
end

do -- GFoA: the BG grace time survives a relog (saved per character)
  local shared = {}
  local A = newWorld({ db = shared, hk = 100 })
  A.login()
  A.instance = "pvp"; A.fire("PLAYER_ENTERING_WORLD", false, false); A.advance(11)
  A.hk = 105 -- kills in the BG the addon hasn't read yet
  A.fire("PLAYER_LOGOUT")
  local A2 = newWorld({ db = shared, hk = 108, server = A.server() + 30 }) -- back outside 30 s later
  A2.login()
  A2.advance(11)
  eq("BG kills read after a relog not counted", A2.mine().ow, 0)
  eq("... but in All Kills", A2.mine().total, 108)
end

do -- GFoA: kills in a raid group don't count for World PvP
  local W = newWorld({ hk = 100 })
  W.login()
  W.G.IsInRaid = function() return true end
  W.fire("GROUP_ROSTER_UPDATE")
  W.hk = 103; W.fire("PLAYER_PVP_KILLS_CHANGED"); W.advance(11)
  eq("raid kills not in World PvP", W.mine().ow, 0)
  eq("raid kills in All Kills", W.mine().total, 103)
  W.G.IsInRaid = function() return false end
  W.fire("GROUP_ROSTER_UPDATE")
  W.hk = 104; W.fire("PLAYER_PVP_KILLS_CHANGED"); W.advance(11)
  eq("out of the raid: counting again", W.mine().ow, 1)
end

print(string.format("%d passed, %d failed", passed, failed))
if failed > 0 then os.exit(1) end
