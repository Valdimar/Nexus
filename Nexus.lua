--[[
    Nexus: the manager for Valdimar's nui addons (GearGrid, Attainment, GearLens, PREMAforge,
    LimbusLedger, Ailment, and any later one that carries nexus_client.lua).

    * Draw order. nui draws every addon's windows through one shared hook, and normally in the order
      the addons joined it, so a window can cover the frame title of the one below it. Nexus's DLL is
      a newer revision of that hook which draws the addons by an order Nexus sets, without anyone
      leaving or rejoining (no blinking). Where two windows overlap, the lower one is drawn on top, so
      its title shows; the window under the mouse comes to the top after a moment, so its hover box
      isn't covered; and any addon can be pinned on top or underneath.
    * A manager panel and commands: what's loaded and its version, show / hide / lock each window,
      load / unload / reload, autoload, and passing commands on to an addon.

    Addons find Nexus by themselves (see nexus_client.lua) and tell it their name, version, windows,
    and which of their own commands show, hide and lock them.

    Copyright (c) 2026, Valdimar @ Phoenix. Drawing: nui by jintawk (BSD 3-Clause, plugin/NUI-LICENSE).
]]

_addon.name = 'Nexus'
_addon.author = 'Valdimar @ Phoenix'
_addon.version = '1.8'
_addon.commands = {'nexus', 'nx'}

local config = require('config')

local ADDON = '[Nexus]'
local function chat(msg, colour) windower.add_to_chat(colour or 207, ADDON .. ' ' .. msg) end
local fmt, floor, max, min = string.format, math.floor, math.max, math.min
local function lc(s) return tostring(s or ''):lower() end

-------------------------------------------------------------------------------------------------
-- Settings
-------------------------------------------------------------------------------------------------
local defaults = {
    panel = {visible = true, x = 80, y = 260, locked = false,
             minimized = false, min_x = -1, min_y = -1},   -- (0.2) the minimized bar has its own spot
    scale = 'ui',            -- ui | one | a number (times the game's UI size)
    mouse = 'ui',            -- ui | window: what Windower's mouse event reports (as GearGrid's //gg mouse)
    hover = true,            -- the window under the mouse comes to the top
    hover_delay = 0.35,      -- seconds the mouse rests on a window before it comes up
    pins = '',               -- "folder=top,folder=bottom"
    autoload = '',           -- "folder,folder": loaded when Nexus loads
}
settings = config.load(defaults)

local pins = {}              -- folder (lower case) -> 'top' | 'bottom'
local autoload = {}          -- folder (lower case) -> true
local function read_lists()
    pins, autoload = {}, {}
    for k, v in tostring(settings.pins or ''):gmatch('([%w_%-]+)=(%a+)') do
        if v == 'top' or v == 'bottom' then pins[lc(k)] = v end
    end
    for k in tostring(settings.autoload or ''):gmatch('[%w_%-]+') do autoload[lc(k)] = true end
end
local function save_lists()
    local p, a = {}, {}
    for k, v in pairs(pins) do p[#p + 1] = k .. '=' .. v end
    for k in pairs(autoload) do a[#a + 1] = k end
    table.sort(p); table.sort(a)
    settings.pins, settings.autoload = table.concat(p, ','), table.concat(a, ',')
    config.save(settings)
end
read_lists()

-------------------------------------------------------------------------------------------------
-- Addons: the ones reporting in (apps), the ones seen before (known), and the ones on disk
-------------------------------------------------------------------------------------------------
local apps = {}              -- cmd -> {cmd, name, version, nui, folder, verbs, rects, flags, seen}
local known = {}             -- folder (lower) -> {name, cmd, version, folder}
local on_disk = {}           -- folder (lower) -> folder as on disk, for addons that carry nexus_client.lua
local KNOWN_FILE = windower.addon_path .. 'data/known.lua'
local GONE_AFTER = 35        -- seconds without a word (they say something every 10 s)

local function load_known()
    local f = io.open(KNOWN_FILE, 'r')
    if not f then return end
    local text = f:read('*a')
    f:close()
    local fn = loadstring(text)
    if not fn then return end
    setfenv(fn, {})
    local ok, t = pcall(fn)
    if ok and type(t) == 'table' then
        for k, v in pairs(t) do
            if type(v) == 'table' and v.folder then known[lc(k)] = {name = tostring(v.name or v.folder),
                cmd = tostring(v.cmd or ''), version = tostring(v.version or ''), folder = tostring(v.folder),
                nui = v.nui and tostring(v.nui) or nil} end
        end
    end
end

local function save_known()
    if not windower.dir_exists(windower.addon_path .. 'data') then windower.create_dir(windower.addon_path .. 'data') end
    local keys = {}
    for k in pairs(known) do keys[#keys + 1] = k end
    table.sort(keys)
    local out = {'return {'}
    for _, k in ipairs(keys) do
        local v = known[k]
        out[#out + 1] = fmt('    [%q] = {name = %q, cmd = %q, version = %q, folder = %q, nui = %q},', k, v.name, v.cmd,
            v.version, v.folder, v.nui or lc(v.name):gsub('[^%w_]', ''))
    end
    out[#out + 1] = '}'
    local f = io.open(KNOWN_FILE, 'w')
    if f then f:write(table.concat(out, '\n') .. '\n'); f:close() end
end
load_known()

-- Every addon folder that carries nexus_client.lua (it can be managed, loaded or not)
local function scan()
    on_disk = {}
    local base = windower.addon_path:gsub('[/\\]+$', ''):match('^(.*)[/\\][^/\\]+$')
    if not base or not windower.get_dir then return end
    local ok, list = pcall(windower.get_dir, base .. '/')
    if not ok or type(list) ~= 'table' then return end
    for _, name in ipairs(list) do
        name = tostring(name):gsub('[/\\]+$', '')
        if name ~= '' and lc(name) ~= 'nexus' and windower.file_exists(base .. '/' .. name .. '/nexus_client.lua') then
            on_disk[lc(name)] = name
        end
    end
end

local function app_by_folder(folder)
    folder = lc(folder)
    for _, a in pairs(apps) do if lc(a.folder) == folder then return a end end
end

-- What the user typed -> an app (loaded) and/or a folder. Matches the command, name, folder or nui
-- name, then a unique start of a name.
local function find(word)
    word = lc(word)
    if word == '' then return nil end
    for _, a in pairs(apps) do
        if a.cmd == word or lc(a.name) == word or lc(a.folder) == word or a.nui == word then return a, a.folder end
    end
    for k, v in pairs(known) do
        if k == word or lc(v.name) == word or lc(v.cmd) == word then return app_by_folder(v.folder), v.folder end
    end
    if on_disk[word] then return nil, on_disk[word] end
    local hit, hits = nil, 0
    local function try(name, folder)
        if lc(name):sub(1, #word) == word then hits = hits + 1; hit = folder end
    end
    local seen = {}
    for _, a in pairs(apps) do seen[lc(a.folder)] = true; try(a.name, a.folder) end
    for k, v in pairs(known) do if not seen[k] then seen[k] = true; try(v.name, v.folder) end end
    for k, v in pairs(on_disk) do if not seen[k] then try(v, v) end end
    if hits == 1 then return app_by_folder(hit), hit end
end

-- (0.6) Known addons that are drawing on nui's bus but haven't reported in: loaded, just silent
-- (PREMAforge after a Reload). Nexus asks them to register, by their full name only.
local silent = {}            -- folder (lower) -> true
local hello_at = {}          -- folder (lower) -> os.time() of the last ask
local hello_n = {}           -- (0.7) folder (lower) -> asks so far while it's been silent on the bus
local HELLO_MAX = 2          -- an addon without nexus_client.lua answers each ask with "unknown command"

-- Every row: loaded apps, plus addons known or on disk that aren't reporting
local function rows()
    local list, seen = {}, {}
    for _, a in pairs(apps) do
        seen[lc(a.folder)] = true
        list[#list + 1] = {name = a.name, folder = a.folder, app = a}
    end
    for k, v in pairs(known) do
        if not seen[k] then seen[k] = true; list[#list + 1] = {name = v.name, folder = v.folder, version = v.version, silent = silent[k]} end
    end
    for k, v in pairs(on_disk) do
        if not seen[k] then seen[k] = true; list[#list + 1] = {name = v, folder = v} end
    end
    table.sort(list, function(a, b) return lc(a.name) < lc(b.name) end)
    return list
end

-------------------------------------------------------------------------------------------------
-- nui: the DLL, the panel's coordinates
-------------------------------------------------------------------------------------------------
local nui, L
local nui_state = 'off'      -- off | waiting | live | failed
local nui_msg = ''
local next_try = 0
local f_scale, uiscale = 1, 1
local moji = nil
local wtitle = nil           -- (0.2) the frame title font's advances, to size the minimized bar
local wintype_now = nil

local function compute_scale()
    local ws = windower.get_windower_settings()
    uiscale = (ws.ui_x_res and ws.ui_x_res > 0) and ws.x_res / ws.ui_x_res or 1
    local sc = settings.scale
    if sc == 'one' then f_scale = 1
    elseif tonumber(sc) then f_scale = uiscale * tonumber(sc)
    else f_scale = uiscale end
    f_scale = max(0.25, min(4, f_scale))
    return ws
end

local function apply_screen()
    local ws = compute_scale()
    if nui then nui.screen(ws.x_res, ws.y_res, true, f_scale) end
end

-- Windower's mouse event -> window pixels (what the addons report their windows in)
local function mouse_px(x, y)
    if settings.mouse == 'window' then return x, y end
    return x * uiscale, y * uiscale
end

local function now_s()
    if nui and nui_state == 'live' then return nui.us() / 1e6 end
    return os.clock()
end

-------------------------------------------------------------------------------------------------
-- Draw order
-------------------------------------------------------------------------------------------------
local ORDER_BASE = 100
-- (0.4) Nexus's own panel / minimized bar takes part in the order like any other window (it used to
-- be always on top, and its bar covered the title of a window just under it)
local self_app = {cmd = '~nexus', name = 'Nexus', nui = 'nexus', folder = 'Nexus', rects = {}, flags = {}, me = true}
local seq = {}               -- the apps in draw order now (first = bottom)
local hovered = nil          -- the app raised because the mouse rests on it
local hover_pending = nil    -- {app, since}
local order_dirty = true
local last_applied = {}      -- nui name -> order last set

local function overlap(a, b)
    return a[1] < b[1] + b[3] and b[1] < a[1] + a[3] and a[2] < b[2] + b[4] and b[2] < a[2] + a[4]
end

local function top_y(a)
    local y = math.huge
    for _, r in ipairs(a.rects) do y = min(y, r[2]) end
    return y
end

-- Overlapping windows: the lower one goes later (on top), so its title shows. Then the pins, then
-- the window under the mouse.
local function compute_seq()
    local list = {}
    for _, a in pairs(apps) do if #a.rects > 0 then list[#list + 1] = a end end
    if #self_app.rects > 0 then list[#list + 1] = self_app end
    table.sort(list, function(a, b)
        local ya, yb = top_y(a), top_y(b)
        if ya ~= yb then return ya < yb end
        return a.cmd < b.cmd
    end)
    local before = {}        -- app -> {apps that must be drawn after it}
    local need = {}          -- app -> number of apps that must be drawn before it
    for _, a in ipairs(list) do before[a], need[a] = {}, 0 end
    for i = 1, #list do
        for j = i + 1, #list do
            local a, b = list[i], list[j]
            local ab, ba = false, false
            for _, ra in ipairs(a.rects) do
                for _, rb in ipairs(b.rects) do
                    if overlap(ra, rb) then
                        if ra[2] < rb[2] then ab = true elseif rb[2] < ra[2] then ba = true end
                    end
                end
            end
            if ab and not ba then table.insert(before[a], b); need[b] = need[b] + 1
            elseif ba and not ab then table.insert(before[b], a); need[a] = need[a] + 1 end
        end
    end
    -- topological, highest-up first among the free ones; a cycle is broken at the highest-up window
    local out, done = {}, {}
    while #out < #list do
        local pick = nil
        for _, a in ipairs(list) do if not done[a] and need[a] == 0 then pick = a; break end end
        if not pick then for _, a in ipairs(list) do if not done[a] then pick = a; break end end end
        done[pick] = true
        out[#out + 1] = pick
        for _, b in ipairs(before[pick]) do need[b] = need[b] - 1 end
    end
    -- pins: bottom ones first, top ones last (each group keeps the order above)
    local bottom, middle, top = {}, {}, {}
    for _, a in ipairs(out) do
        local p = pins[lc(a.folder)]
        if p == 'bottom' then bottom[#bottom + 1] = a elseif p == 'top' then top[#top + 1] = a else middle[#middle + 1] = a end
    end
    local s = {}
    for _, g in ipairs({bottom, middle, top}) do for _, a in ipairs(g) do s[#s + 1] = a end end
    if hovered then
        for i, a in ipairs(s) do if a == hovered then table.remove(s, i); s[#s + 1] = a; break end end
    end
    return s
end

local function desired_orders()
    local want = {}
    for _, a in pairs(apps) do want[a.nui] = ORDER_BASE end
    for i, a in ipairs(seq) do if a ~= self_app then want[a.nui] = ORDER_BASE + i end end
    return want
end

-- Put the orders on the bus. nui resets an addon's order to 0 when it leaves, so this also runs
-- every half second and puts back whatever has changed.
local function apply_orders(force)
    if nui_state ~= 'live' or not nui.bus_list then return end
    if order_dirty then
        seq = compute_seq()
        order_dirty = false
    end
    local want = desired_orders()
    local want_self = nil
    for i, a in ipairs(seq) do if a == self_app then want_self = ORDER_BASE + i end end
    local ok, list = pcall(nui.bus_list)
    if not ok or type(list) ~= 'table' then return end
    for _, c in ipairs(list) do
        local o
        if c.me then o = want_self or ORDER_BASE else o = want[c.name] end
        if o and (force or c.order ~= o) then
            nui.bus_order(c.slot, c.name, o)
        end
    end
    last_applied = want
end

-- Back to nui's own order (unloading)
local function clear_orders()
    if nui_state ~= 'live' or not nui.bus_list then return end
    local ok, list = pcall(nui.bus_list)
    if not ok or type(list) ~= 'table' then return end
    for _, c in ipairs(list) do
        if c.order ~= 0 then nui.bus_order(c.slot, c.name, 0) end
    end
end

-------------------------------------------------------------------------------------------------
-- Talking to the addons
-------------------------------------------------------------------------------------------------
-- (0.4) Through the addon's full name as a command (//limbusledger, //geargrid, ...): unlike a short
-- command (LimbusLedger and LightLuggage were both //ll) no other addon has it. Each of these addons
-- has its folder name as a command. (0.3 used //lua invoke, but that calls a Lua function in the
-- addon, not its commands, so nothing arrived.)
local function invoke(folder, words) windower.send_command(lc(folder) .. ' ' .. words) end
local function tell(a, words) invoke(a.folder or a.cmd, words) end

-- Run one of the app's own commands for an action: show / hide / toggle / lock / unlock
local function do_verb(a, action)
    local v = a.verbs
    local c
    if action == 'show' then c = v.show or (not a.flags.shown and v.toggle)
    elseif action == 'hide' then c = v.hide or (a.flags.shown and v.toggle)
    elseif action == 'toggle' then
        c = v.toggle or (a.flags.shown and v.hide) or (not a.flags.shown and v.show)
    elseif action == 'lock' then c = v.lock
    elseif action == 'unlock' then c = v.unlock
    else c = v[action] end
    if not c then return false end
    tell(a, c)
    return true
end

local function mark_panel() end      -- set below, once the panel exists

local function on_reg(args)
    -- reg <cmd> <proto> <name> <version> <nui> <folder> <verbs>
    local cmd = lc(args[1]):gsub('[^%w_]', '')
    if cmd == '' then return end
    local a = apps[cmd] or {cmd = cmd, rects = {}, flags = {}}
    a.proto = tonumber(args[2]) or 1
    a.name = tostring(args[3] or cmd)
    a.version = tostring(args[4] or '?')
    a.nui = lc(args[5] or cmd)
    a.folder = tostring(args[6] or a.name)
    a.verbs = {}
    for k, v in tostring(args[7] or ''):gmatch('([%w_]+)=([^,]+)') do a.verbs[lc(k)] = v:gsub('%+', ' ') end
    a.seen = os.time()
    local is_new = apps[cmd] == nil
    apps[cmd] = a
    local k = lc(a.folder)
    local kn = known[k]
    if not kn or kn.name ~= a.name or kn.cmd ~= a.cmd or kn.version ~= a.version or kn.nui ~= a.nui then
        known[k] = {name = a.name, cmd = a.cmd, version = a.version, folder = a.folder, nui = a.nui}
        save_known()
    end
    tell(a, 'nexus ack')
    order_dirty = true
    mark_panel()
end

local function on_rect(args)
    -- rect <cmd> <flags> [x y w h]...
    local cmd = lc(args[1]):gsub('[^%w_]', '')
    local a = apps[cmd]
    if not a then
        -- it's loaded (it just spoke) but we don't know it: ask it to register, if we know its folder
        if cmd ~= '' then
            for _, v in pairs(known) do
                if v.cmd == cmd then invoke(v.folder, 'nexus hello'); break end
            end
        end
        return
    end
    a.seen = os.time()
    local flags = {}
    for w in tostring(args[2] or ''):gmatch('[%a_]+') do flags[lc(w)] = true end
    local rects = {}
    local i = 3
    while args[i + 3] do
        local x, y, w, h = tonumber(args[i]), tonumber(args[i + 1]), tonumber(args[i + 2]), tonumber(args[i + 3])
        if x and y and w and h and w > 0 and h > 0 then rects[#rects + 1] = {x, y, w, h} end
        i = i + 4
    end
    local changed = (flags.shown ~= a.flags.shown) or (flags.locked ~= a.flags.locked) or #rects ~= #a.rects
    if not changed then
        for j, r in ipairs(rects) do
            local o = a.rects[j]
            if o[1] ~= r[1] or o[2] ~= r[2] or o[3] ~= r[3] or o[4] ~= r[4] then changed = true; break end
        end
    end
    if (flags.shown ~= a.flags.shown) or (flags.locked ~= a.flags.locked) then mark_panel() end
    a.flags, a.rects = flags, rects
    if changed then order_dirty = true end
end

-- (1.1) Window sharing, for addons that dock to each other: an addon that sends
-- "nexus watch <cmd> on" is told where every other shown window is (window pixels, with room for the
-- title, as the addons report them), when one moves or changes, at most every 5 frames, and every
-- 10 s anyway:  //<folder> nexus windows <Name>=<x>,<y>,<w>,<h>[+<x>,<y>,<w>,<h>]... (or "-" for none)
local watchers = {}          -- cmd -> true
local watch_sent = {}        -- cmd -> {text, time}

local function windows_for(skip)
    local parts = {}
    local function add(a)
        if a == skip or not a.flags or (not a.flags.shown and not a.me) or #a.rects == 0 then return end
        local rs = {}
        for _, r in ipairs(a.rects) do rs[#rs + 1] = fmt('%d,%d,%d,%d', r[1], r[2], r[3], r[4]) end
        parts[#parts + 1] = tostring(a.name or a.cmd):gsub('[%s=+]', '_') .. '=' .. table.concat(rs, '+')
    end
    local cmds = {}
    for c in pairs(apps) do cmds[#cmds + 1] = c end
    table.sort(cmds)
    for _, c in ipairs(cmds) do add(apps[c]) end
    add(self_app)
    return #parts > 0 and table.concat(parts, ' ') or '-'
end

local function send_windows(force)
    local t = os.time()
    for c in pairs(watchers) do
        local a = apps[c]
        if not a then
            watchers[c], watch_sent[c] = nil, nil
        else
            local text = windows_for(a)
            local last = watch_sent[c]
            if force or not last or last.text ~= text or t - last.time >= 10 then
                watch_sent[c] = {text = text, time = t}
                tell(a, 'nexus windows ' .. text)
            end
        end
    end
end

local function on_watch(args)
    -- watch <cmd> on|off
    local c = lc(args[1]):gsub('[^%w_]', '')
    if c == '' then return end
    if lc(args[2]) == 'off' then
        watchers[c], watch_sent[c] = nil, nil
    else
        watchers[c], watch_sent[c] = true, nil
    end
end

local function forget(cmd)
    local a = apps[cmd]
    if not a then return end
    apps[cmd] = nil
    if hovered == a then hovered = nil end
    if hover_pending and hover_pending.app == a then hover_pending = nil end
    order_dirty = true
    mark_panel()
end

-------------------------------------------------------------------------------------------------
-- Loading and unloading
-------------------------------------------------------------------------------------------------
-- (0.5) Through Windower's command queue a moment later ('wait'), so an addon is never loaded,
-- unloaded or reloaded from inside Lua code that's running as part of an event every addon gets
-- (a click, a frame). Tearing an addon down while Windower is still handing that event round can
-- leave it running freed memory: the game crashed with heap corruption on the panel's Reload.
local function lua_cmd(verb, folder)
    windower.send_command('wait 0.2; lua ' .. verb .. ' ' .. folder)
end

local function load_folder(folder) lua_cmd('load', folder) end
local function unload_folder(folder)
    local a = app_by_folder(folder)
    lua_cmd('unload', folder)
    if a then forget(a.cmd) end
end
local function reload_folder(folder)
    local a = app_by_folder(folder)
    lua_cmd('reload', folder)
    if a then forget(a.cmd) end
end

-------------------------------------------------------------------------------------------------
-- The panel
-------------------------------------------------------------------------------------------------
local LAYER_PANEL, LAYER_BAR = 1, 2     -- (1.6) the big panel and the small bar are two windows
local PAD, TOP, LINE, BTN_GAP = 12, 18, 18, 10
local COL = {text = 'E8E8E8FF', dim = 'A8B0BCFF', btn = 'C8DCFFFF', on = '8CE08CFF', off = 'FF9C8CFF',
             hot = 'FFFFFF30', rule = 'FFFFFF20', head = 'FFD98AFF'}

local panel = {x = 0, y = 0, w = 0, h = 0, hits = {}, hover = nil, dirty = true, sent = nil}
-- (1.6) the small bar is always there; the big panel opens beside it, and the bar's button swaps - / +
local bar = {x = 0, y = 0, w = 0, h = 0, hits = {}, hover = nil, sent = nil}
local press, drag = nil, nil

mark_panel = function() panel.dirty = true end

-- (0.2) Where the windows are: the panel and the small bar each keep their own spot (as
-- PREMAforge's window). (1.6) The bar is always shown, so a first-time bar takes the panel's spot and the
-- panel moves just below it.
local function spot(win)
    local p = settings.panel
    if win == bar then
        if (tonumber(p.min_x) or -1) < 0 or (tonumber(p.min_y) or -1) < 0 then
            p.min_x, p.min_y = p.x, p.y
            p.y = p.y + 48
        end
        return p.min_x, p.min_y
    end
    return p.x, p.y
end
local function set_spot(win, x, y)
    local p = settings.panel
    if win == bar then p.min_x, p.min_y = x, y else p.x, p.y = x, y end
end

local function title_w(s)
    local w = 0
    for i = 1, #s do
        local c = s:byte(i)
        w = w + (wtitle and wtitle[(c >= 0x20 and c <= 0x7E) and (c - 0x1F) or 1] or 9)
    end
    return w
end

local function text_w(s)
    local w = 0
    for i = 1, #s do
        local b = s:byte(i)
        if b < 0x20 or b > 0x7E then b = 0x3F end
        w = w + (moji and moji[b - 0x1F] or 7)
    end
    return w
end

local function panel_visible()
    if not settings.panel.visible or nui_state ~= 'live' then return false end
    local info = windower.ffxi.get_info()
    if not info.logged_in then return false end
    local me = windower.ffxi.get_player()
    return not (me and me.status == 4)
end

-- One row's buttons: {label, action}
-- (0.8) The row's buttons in fixed columns, so every row lines up (a row without a button leaves
-- its column empty): 1 Show/Hide, 2 Lock/Unlock, 3 Auto/On top/Under, 4 Reload (or Load), 5 Unload.
local BTN_COLS = {{'Show', 'Hide'}, {'Lock', 'Unlock'}, {'Auto', 'On top', 'Under'}, {'Reload', 'Load'}, {'Unload'}}
local function row_buttons(r)
    local b = {}
    local a = r.app
    if a then
        local v = a.verbs
        if v.show or v.hide or v.toggle then
            b[1] = {a.flags.shown and 'Hide' or 'Show', {'verb', a, a.flags.shown and 'hide' or 'show'}}
        end
        if v.lock or v.unlock then
            b[2] = {a.flags.locked and 'Unlock' or 'Lock', {'verb', a, a.flags.locked and 'unlock' or 'lock'}}
        end
        local p = pins[lc(a.folder)]
        b[3] = {p == 'top' and 'On top' or p == 'bottom' and 'Under' or 'Auto', {'pin', r.folder}}
        b[4] = {'Reload', {'reload', r.folder}}
        b[5] = {'Unload', {'unload', r.folder}}
    elseif r.silent then             -- (0.6) loaded: it can be reloaded or unloaded, not loaded again
        b[4] = {'Reload', {'reload', r.folder}}
        b[5] = {'Unload', {'unload', r.folder}}
    else
        b[4] = {'Load', {'load', r.folder}}
    end
    return b
end

-- (0.2) minimized: a small bar with the frame's title and a +
local function build_bar()
    local b = L.new()
    local n = 0
    for _ in pairs(apps) do n = n + 1 end
    local label = n .. ' running'
    -- (1.3) the same size and layout as PREMAforge's minimized bar: as wide as its "PREMA Forge" bar
    -- (the title drawn 47 px in from the right plus 14, and never under 114), 40 px tall, a 9 px margin, one
    -- row 12 px down with a drawn + button (19 px tall, its text 7 px in). The count shares the row.
    -- (1.6) the glyph swaps: - while the panel is showing, + while it's hidden
    local glyph = settings.panel.minimized and '+' or '-'
    local bw = max(text_w('+'), text_w('-')) + 14
    local w = floor(max(114, title_w('PREMA Forge') + 47 + 14, 9 * 2 + text_w(label) + 12 + bw) + 0.5)
    local h = 43
    local x, y = spot(bar)
    bar.x, bar.y, bar.w, bar.h = x, y, w, h
    bar.hits = {}
    b:window(x, y, w, h, 'Nexus')
    local ry = y + 14        -- (1.8) 2 px lower: the title bar was clipping the button's top edge
    local bx = x + w - 9 - bw
    b:text(x + 9, ry + 1, label, COL.dim)
    local hit = {x0 = bx, y0 = ry + 1, x1 = bx + bw, y1 = ry + 18, action = {'min'}}
    bar.hits[1] = hit
    b:rect(hit.x0, hit.y0, hit.x1, hit.y1, '8296BED2')
    b:rect(hit.x0 + 1, hit.y0 + 1, hit.x1 - 1, hit.y1 - 1, bar.hover == 1 and '3C4B64D0' or '2D374BC8')
    b:text(bx + 7, ry + 1, glyph, 'B4BCC8FF')
    return b:out()
end

local function build_panel()
    local list = rows()
    local b = L.new()
    -- measure
    -- (0.9) the version column always has room for every status, so the panel keeps its size while an
    -- addon reloads (its row reads "not running" for a moment)
    local name_w, btn_w = text_w('Nothing to manage yet'), 0
    local ver_w = max(text_w('not running'), text_w('not reporting'), text_w('no Nexus'))
    local built = {}
    for _, r in ipairs(list) do
        local ver = r.app and ('v' .. r.app.version)
            or (r.silent and ((hello_n[lc(r.folder)] or 0) >= HELLO_MAX and 'no Nexus' or 'not reporting'))
            or 'not running'
        name_w = max(name_w, text_w(r.name))
        ver_w = max(ver_w, text_w(ver))
        built[#built + 1] = {r = r, ver = ver, btns = row_buttons(r)}
    end
    -- (0.8) each button column as wide as its widest label
    local col_w, col_x = {}, {}
    for i, labels in ipairs(BTN_COLS) do
        local cw = 0
        for _, l in ipairs(labels) do cw = max(cw, text_w(l)) end
        col_x[i], col_w[i] = btn_w, cw
        btn_w = btn_w + cw + (i < #BTN_COLS and BTN_GAP or 0)
    end
    local footer = {
        {'Hover raise: ' .. (settings.hover and 'on' or 'off'), {'hover'}},
        {'Show all', {'all', 'show'}},
        {'Hide all', {'all', 'hide'}},
        {'Rescan', {'scan'}},
        {'Reload Nexus', {'self_reload'}},      -- (1.5)
    }
    local foot_w = 0
    for i, x in ipairs(footer) do foot_w = foot_w + text_w(x[1]) + (i > 1 and BTN_GAP * 2 or 0) end
    -- (1.0) Nexus's own version sits at the right end of the bottom line
    local self_ver = 'v' .. _addon.version
    local ver_lw = text_w(self_ver)
    local w = max(PAD * 2 + name_w + 14 + ver_w + 18 + btn_w, PAD * 2 + foot_w + BTN_GAP * 2 + ver_lw, 220)
    local h = TOP + LINE + 9 + max(1, #built) * LINE + 8 + LINE + 8
    w, h = floor(w + 0.5), floor(h + 0.5)
    local x, y = spot(panel)
    panel.x, panel.y, panel.w, panel.h = x, y, w, h
    panel.hits = {}

    b:window(x, y, w, h, 'Nexus')
    local cy = y + TOP
    -- (0.2) the header line: how many are running, and the - that minimizes (clicking the line does too)
    local running, idle = 0, 0
    for _, r in ipairs(list) do if r.app or r.silent then running = running + 1 else idle = idle + 1 end end
    b:text(x + PAD, cy, running .. ' running' .. (idle > 0 and (', ' .. idle .. ' not') or ''), COL.dim)
    do
        -- (1.8) the - is a drawn button like the bar's (same box, same colours, 19 px tall)
        local bw = max(text_w('+'), text_w('-')) + 14
        local bx = x + w - PAD - bw
        local hit = {x0 = bx, y0 = cy + 1, x1 = bx + bw, y1 = cy + 20, action = {'min'}}
        panel.hits[#panel.hits + 1] = hit
        b:rect(hit.x0, hit.y0, hit.x1, hit.y1, '8296BED2')
        b:rect(hit.x0 + 1, hit.y0 + 1, hit.x1 - 1, hit.y1 - 1, panel.hover == #panel.hits and '3C4B64D0' or '2D374BC8')
        b:text(bx + 7, cy + 1, '-', 'B4BCC8FF')
        -- (1.7) Lock / Unlock for Nexus's own windows (the bar and this panel), left of the -
        local locked = settings.panel.locked and true or false
        local label = locked and 'Unlock' or 'Lock'
        local lw = text_w(label)
        local lx = bx - 12 - lw
        local lhit = {x0 = lx - 3, y0 = cy - 1, x1 = lx + lw + 3, y1 = cy + LINE - 2, action = {'self_lock'}}
        panel.hits[#panel.hits + 1] = lhit
        if panel.hover == #panel.hits then b:rect(lhit.x0, lhit.y0, lhit.x1, lhit.y1, COL.hot) end
        b:text(lx, cy, label, locked and COL.head or COL.btn)
    end
    panel.header = nil
    cy = cy + LINE + 5
    b:rect(x + PAD, cy, x + w - PAD, cy + 1, COL.rule)
    cy = cy + 4
    if #built == 0 then
        b:text(x + PAD, cy, 'Nothing to manage yet', COL.dim)
        cy = cy + LINE
    end
    for _, e in ipairs(built) do
        local r = e.r
        b:text(x + PAD, cy, r.name, r.app and COL.text or COL.dim)
        b:text(x + PAD + name_w + 14, cy, e.ver, COL.dim)
        -- (0.8) the row's buttons, each in its own column
        local bx0 = x + w - PAD - btn_w
        for i = 1, #BTN_COLS do
          local btn = e.btns[i]
          if btn then
            local bx = bx0 + col_x[i]
            local tw = text_w(btn[1])
            local hit = {x0 = bx - 3, y0 = cy - 1, x1 = bx + tw + 3, y1 = cy + LINE - 2, action = btn[2]}
            panel.hits[#panel.hits + 1] = hit
            if panel.hover == #panel.hits then b:rect(hit.x0, hit.y0, hit.x1, hit.y1, COL.hot) end
            local colour = COL.btn
            if btn[2][1] == 'pin' and btn[1] ~= 'Auto' then colour = COL.head end
            b:text(bx, cy, btn[1], colour)
          end
        end
        cy = cy + LINE
    end
    cy = cy + 4
    b:rect(x + PAD, cy, x + w - PAD, cy + 1, COL.rule)
    cy = cy + 5
    local fx = x + PAD
    for _, btn in ipairs(footer) do
        local tw = text_w(btn[1])
        local hit = {x0 = fx - 3, y0 = cy - 1, x1 = fx + tw + 3, y1 = cy + LINE - 2, action = btn[2]}
        panel.hits[#panel.hits + 1] = hit
        if panel.hover == #panel.hits then b:rect(hit.x0, hit.y0, hit.x1, hit.y1, COL.hot) end
        b:text(fx, cy, btn[1], COL.btn)
        fx = fx + tw + BTN_GAP * 2
    end
    b:text(x + w - PAD - ver_lw, cy, self_ver, COL.dim)
    return b:out()
end

-- (1.6) one window: draw it (or clear its layer) and give back its rect for the draw order
local function render_win(w, layer, build, active)
    if not active then
        if w.sent then nui.layer(layer); w.sent = nil end
        w.w, w.h, w.hover = 0, 0, nil
        return nil
    end
    local text = build()
    -- (0.4) where the window is, in window pixels with room for its title, for the draw order
    local r = {floor((w.x - 4) * f_scale), floor((w.y - 16) * f_scale), floor((w.w + 8) * f_scale), floor((w.h + 20) * f_scale)}
    if text ~= w.sent then
        local ok, err = nui.layer(layer, 0, text)
        if not ok and err then chat('nui refused the window: ' .. tostring(err), 167) end
        w.sent = text
    end
    return r
end

local function render_panel()
    panel.dirty = false
    if nui_state ~= 'live' then return end
    local vis = panel_visible()
    local rb = render_win(bar, LAYER_BAR, build_bar, vis)
    local rp = render_win(panel, LAYER_PANEL, build_panel, vis and not settings.panel.minimized)
    local want = {}
    if rb then want[#want + 1] = rb end
    if rp then want[#want + 1] = rp end
    local old, same = self_app.rects, true
    if #old ~= #want then same = false
    else for i, r in ipairs(want) do
        local o = old[i]
        if o[1] ~= r[1] or o[2] ~= r[2] or o[3] ~= r[3] or o[4] ~= r[4] then same = false end
    end end
    if not same then self_app.rects = want; order_dirty = true end
end

local function clamp_win(w)
    local ws = windower.get_windower_settings()
    local sw, sh = ws.x_res / f_scale, ws.y_res / f_scale
    local x, y = spot(w)
    set_spot(w, floor(max(0, min(x, sw - max(w.w, 60)))), floor(max(16, min(y, sh - max(w.h, 40)))))
end
local function clamp_panel() clamp_win(bar); clamp_win(panel) end

-- (0.2) hide the panel (the bar stays), or open it again; (1.6) the bar's button swaps - / +
local function toggle_min(v)
    if v == nil then v = not settings.panel.minimized end
    settings.panel.minimized = v and true or false
    panel.hover, bar.hover = nil, nil
    config.save(settings)
    mark_panel()
end

-------------------------------------------------------------------------------------------------
-- Actions (panel buttons and commands)
-------------------------------------------------------------------------------------------------
local function cycle_pin(folder)
    local k = lc(folder)
    local p = pins[k]
    pins[k] = (p == nil and 'top') or (p == 'top' and 'bottom') or nil
    save_lists()
    order_dirty = true
    mark_panel()
    return pins[k]
end

local function all_verb(action)
    local n = 0
    for _, a in pairs(apps) do if do_verb(a, action) then n = n + 1 end end
    return n
end

-- (0.4) Buttons run on the next frame, not inside the mouse event: reloading or unloading an addon
-- while Windower is still handing that same click to every addon may be what crashed the game.
local queued = {}
local function run_action_now(act)
    local k = act[1]
    if k == 'verb' then do_verb(act[2], act[3])
    elseif k == 'pin' then cycle_pin(act[2])
    elseif k == 'reload' then reload_folder(act[2])
    elseif k == 'unload' then unload_folder(act[2])
    elseif k == 'load' then load_folder(act[2])
    elseif k == 'all' then all_verb(act[2])
    elseif k == 'hover' then
        settings.hover = not settings.hover
        if not settings.hover then hovered, hover_pending = nil, nil; order_dirty = true end
        config.save(settings)
    elseif k == 'scan' then scan()
    elseif k == 'self_lock' then                                -- (1.7) Nexus's own windows
        settings.panel.locked = not settings.panel.locked
        config.save(settings); mark_panel()
    elseif k == 'self_reload' then lua_cmd('reload', 'nexus')     -- (1.5) later, like every reload (see lua_cmd)
    elseif k == 'min' then toggle_min()
    end
    mark_panel()
end

-------------------------------------------------------------------------------------------------
-- Starting nui
-------------------------------------------------------------------------------------------------
local autoload_at = nil     -- when to load the autoload addons (set once nui draws)

local function nui_try_start()
    local ok, msg, retry = nui.start()
    nui_msg = tostring(msg or '')
    if ok then
        nui_state = 'live'
        local m = nui.metrics()
        moji = m and m.moji
        wtitle = m and m.wtitle
        local t = nui.wtread()
        if type(t) == 'number' and t >= 1 and t <= 8 then nui.wintype(t); wintype_now = t end
        order_dirty = true
        mark_panel()
        if autoload_at then autoload_at = os.time() + 6 end   -- the addons need a moment to report in
    elseif retry then
        nui_state = 'waiting'
        next_try = os.time() + max(retry / 1000, 1)
    else
        nui_state = 'failed'
        chat('nui can\'t draw: ' .. nui_msg, 167)
        chat('Without it, addons can\'t find Nexus and the draw order can\'t change. //nx status says why.', 167)
    end
end

local function start_nui()
    package.cpath = windower.addon_path:gsub('\\', '/') .. 'libs/?.dll;' .. package.cpath
    local ok, mod = pcall(require, '_nexus')
    if not ok or type(mod) ~= 'table' then
        nui_state, nui_msg = 'failed', 'libs/_nexus.dll is missing or won\'t load: ' .. tostring(mod)
        chat('libs/_nexus.dll is missing or won\'t load, so Nexus can only load and unload addons. See the README to build it.', 167)
        return
    end
    nui = mod
    L = require('nui_layer')
    apply_screen()
    nui_state = 'waiting'
    nui_try_start()
end

-------------------------------------------------------------------------------------------------
-- Frame loop
-------------------------------------------------------------------------------------------------
local frames = 0
local next_wt, next_gone = 0, 0

windower.register_event('prerender', function()
    frames = frames + 1
    local t = os.time()
    if nui_state == 'waiting' and t >= next_try then nui_try_start() end
    -- autoload, a few seconds after starting (loaded addons have reported in by then). Only while nui
    -- is drawing: without it the addons can't report, and every one would look not loaded.
    if autoload_at and t >= autoload_at and nui_state ~= 'waiting' then
        autoload_at = nil
        if nui_state == 'live' then
            for k in pairs(autoload) do
                if not app_by_folder(k) then load_folder((known[k] and known[k].folder) or on_disk[k] or k) end
            end
        elseif next(autoload) then
            chat('Autoload skipped: without nui Nexus can\'t tell which addons are already loaded.', 167)
        end
    end
    if nui_state ~= 'live' then return end
    if frames % 5 == 0 and next(watchers) then send_windows(false) end
    if t >= next_wt then
        next_wt = t + 2
        local wt = nui.wtread()
        if type(wt) == 'number' and wt >= 1 and wt <= 8 and wt ~= wintype_now then nui.wintype(wt); wintype_now = wt; mark_panel() end
    end
    -- addons that stopped reporting (unloaded without a word)
    if t >= next_gone then
        next_gone = t + 5
        for cmd, a in pairs(apps) do if t - a.seen > GONE_AFTER then forget(cmd) end end
        -- (0.6) silent but drawing: ask them to register (every 10 s at most)
        local ok, list = pcall(nui.bus_list)
        if ok and type(list) == 'table' then
            local on_bus = {}
            for _, c in ipairs(list) do on_bus[c.name] = true end
            local now_silent = {}
            for k, v in pairs(known) do
                local nm = v.nui or lc(v.name):gsub('[^%w_]', '')
                if on_bus[nm] and not app_by_folder(k) then
                    now_silent[k] = true
                    -- (0.7) twice at most: then it's a version without Nexus, so stop until it leaves the bus
                    if (hello_n[k] or 0) < HELLO_MAX and t - (hello_at[k] or 0) >= 10 then
                        hello_at[k], hello_n[k] = t, (hello_n[k] or 0) + 1
                        invoke(v.folder, 'nexus hello')
                    end
                end
            end
            for k in pairs(hello_n) do if not now_silent[k] then hello_n[k] = nil end end
            for k in pairs(now_silent) do if not silent[k] then mark_panel() end end
            for k in pairs(silent) do if not now_silent[k] then mark_panel() end end
            silent = now_silent
        end
    end
    -- the mouse rested on a window long enough
    if hover_pending and now_s() - hover_pending.since >= (tonumber(settings.hover_delay) or 0.35) then
        if hovered ~= hover_pending.app then hovered = hover_pending.app; order_dirty = true end
        hover_pending = nil
    end
    if #queued > 0 then
        local q = queued
        queued = {}
        for _, act in ipairs(q) do run_action_now(act) end
    end
    if order_dirty or frames % 30 == 0 then apply_orders(false) end
    if panel.dirty or frames % 60 == 0 then render_panel() end
end)

-------------------------------------------------------------------------------------------------
-- Mouse: the panel, and which window the mouse rests on
-------------------------------------------------------------------------------------------------
local function panel_hit(lx, ly)
    for _, w in ipairs({bar, panel}) do
        if w.w > 0 and lx >= w.x and ly >= w.y and lx < w.x + w.w and ly < w.y + w.h then
            for i, h in ipairs(w.hits) do
                if lx >= h.x0 and lx < h.x1 and ly >= h.y0 and ly < h.y1 then return true, w, i end
            end
            return true, w, nil
        end
    end
    return false
end

-- the app drawn on top at this point (window pixels), or nil
local function app_at(px, py)
    for i = #seq, 1, -1 do
        local a = seq[i]
        for _, r in ipairs(a.rects) do
            if px >= r[1] and px < r[1] + r[3] and py >= r[2] and py < r[2] + r[4] then return a end
        end
    end
end

local function track_hover(px, py, over_panel)
    if not settings.hover then return end
    local a = app_at(px, py)      -- (0.4) the panel is one of the windows
    if a == nil then
        hover_pending = nil
        if hovered then hovered = nil; order_dirty = true end
    elseif a ~= hovered then
        if not hover_pending or hover_pending.app ~= a then hover_pending = {app = a, since = now_s()} end
    else
        hover_pending = nil
    end
end

windower.register_event('mouse', function(type, x, y, delta, blocked)
    if nui_state ~= 'live' then return end
    local px, py = mouse_px(x, y)
    local lx, ly = px / f_scale, py / f_scale
    local inside, win, idx = false, nil, nil
    if panel_visible() then inside, win, idx = panel_hit(lx, ly) end
    if type == 0 then
        if drag then
            if not drag.moved and math.abs(lx - drag.sx) + math.abs(ly - drag.sy) > 3 then drag.moved = true end
            if drag.moved and not settings.panel.locked then
                set_spot(drag.win, floor(lx - drag.dx + 0.5), floor(ly - drag.dy + 0.5))
                clamp_win(drag.win)
                mark_panel()
            end
            return true
        end
        for _, w in ipairs({bar, panel}) do
            local hi = (w == win) and idx or nil
            if w.hover ~= hi then w.hover = hi; mark_panel() end
        end
        if not press then track_hover(px, py, inside) end
        return
    end
    -- 1/2 left down/up, 3 left double-click, 4/5 right down/up, 6 right double, 7/8/9 middle, 10 wheel
    if type == 1 then
        if drag then drag = nil; config.save(settings) end
        if not inside then return end
        if idx then press = {win = win, idx = idx}
        else
            -- (1.4) a drag only: the window changes size only with its - / + button (a plain click does nothing)
            drag = {win = win, dx = lx - win.x, dy = ly - win.y, sx = lx, sy = ly, moved = false}
        end
        return true
    elseif type == 2 then
        if drag then
            local d = drag
            drag = nil
            if d.moved then config.save(settings) end
            return true
        end
        if press then
            local p = press
            press = nil
            if win == p.win and p.idx == idx and p.win.hits[p.idx] then queued[#queued + 1] = p.win.hits[p.idx].action end
            return true
        end
        if inside then return true end
    elseif type >= 3 and type <= 9 then
        if inside then return true end
    end
end)

-------------------------------------------------------------------------------------------------
-- Commands
-------------------------------------------------------------------------------------------------
local function help()
    local lines = {
        '(alone) / panel [show|hide|min|lock|unlock|reset] - the manager panel',
        'min - hide the big panel (the small bar stays), or open it again (or click the bar\'s - / +)',
        'list - every managed addon: loaded or not, version, pinned',
        'show|hide|toggle|lock|unlock <addon|all> - uses each addon\'s own command for it',
        'top|bottom|auto <addon> - pin an addon\'s windows on top / underneath / back to automatic',
        'load|unload|reload <addon|all>',
        'autoload <addon> [on|off] - load it whenever Nexus loads; alone: the list',
        'send <addon> <words> - run //<that addon\'s command> <words>',
        'hover [on|off|<seconds>] - the window under the mouse comes to the top (default on, 0.35 s)',
        'order - nui\'s draw order now, bottom first',
        'scale ui|one|<n>, mouse ui|window, pos <x> <y> - the panel',
        'rescan - look for addons in the addons folder again',
        'status - how Nexus is drawing',
    }
    chat('v' .. _addon.version .. ' commands (//nx or //nexus):')
    for _, l in ipairs(lines) do windower.add_to_chat(207, '  ' .. l) end
end

local function each_target(word, fn)
    if lc(word) == 'all' then
        local n = 0
        for _, a in pairs(apps) do fn(a, a.folder); n = n + 1 end
        return n
    end
    local a, folder = find(word)
    if not a and not folder then chat('No addon called "' .. tostring(word) .. '". //nx list shows them.'); return 0 end
    fn(a, folder)
    return 1
end

local function list_cmd()
    local list = rows()
    if #list == 0 then chat('No managed addons yet (an addon needs nexus_client.lua and its nui DLL).'); return end
    chat('Managed addons (draw order bottom first: //nx order):')
    for _, r in ipairs(list) do
        local a = r.app
        local k = lc(r.folder)
        local bits = {}
        if a then
            bits[#bits + 1] = 'v' .. a.version
            bits[#bits + 1] = '//' .. a.cmd
            bits[#bits + 1] = a.flags.shown and 'shown' or 'hidden'
            if a.flags.locked then bits[#bits + 1] = 'locked' end
        else
            bits[#bits + 1] = silent[k] and ((hello_n[k] or 0) >= HELLO_MAX
                and 'loaded, but this version has no Nexus support (no nexus_client.lua hooks)'
                or 'loaded (drawing) but not reporting to Nexus yet') or 'not running'
        end
        if pins[k] then bits[#bits + 1] = 'pinned ' .. (pins[k] == 'top' and 'on top' or 'underneath') end
        if autoload[k] then bits[#bits + 1] = 'autoload' end
        windower.add_to_chat(207, '  ' .. r.name .. ': ' .. table.concat(bits, ', '))
    end
end

local function order_cmd()
    if nui_state ~= 'live' or not nui.bus_list then chat('nui isn\'t running: ' .. nui_msg); return end
    local ok, list = pcall(nui.bus_list)
    if not ok or type(list) ~= 'table' then chat('Couldn\'t read nui\'s bus.'); return end
    table.sort(list, function(a, b) if a.order ~= b.order then return a.order < b.order end return a.slot < b.slot end)
    local t = {}
    for _, c in ipairs(list) do
        t[#t + 1] = fmt('%s%s', c.name, c.drives and '*' or '') .. (c.enabled and '' or ' (off)')
    end
    chat('Drawn bottom to top: ' .. table.concat(t, ', ') .. '   (* draws for everyone)')
end

windower.register_event('addon command', function(...)
    local args = {...}
    local cmd = lc(args[1])
    -- the addons' own messages (nexus_client.lua)
    if cmd == 'reg' then on_reg({select(2, ...)}); return
    elseif cmd == 'rect' then on_rect({select(2, ...)}); return
    elseif cmd == 'bye' then forget(lc(args[2]):gsub('[^%w_]', '')); return
    elseif cmd == 'watch' then on_watch({select(2, ...)}); return end

    local a1 = args[2]
    if cmd == '' or cmd == 'panel' then
        local s = lc(a1)
        if s == 'show' or s == 'on' then settings.panel.visible = true
        elseif s == 'hide' or s == 'off' then settings.panel.visible = false
        elseif s == 'lock' then settings.panel.locked = true; chat('Panel locked.')
        elseif s == 'unlock' then settings.panel.locked = false; chat('Panel unlocked: drag it by any empty spot.')
        elseif s == 'min' or s == 'minimize' then toggle_min(); return
        elseif s == 'reset' then
            settings.panel.x, settings.panel.y, settings.panel.visible = defaults.panel.x, defaults.panel.y, true
            settings.panel.minimized, settings.panel.min_x, settings.panel.min_y = false, -1, -1
        elseif s == '' then settings.panel.visible = not settings.panel.visible
        else chat('Usage: //nx panel [show|hide|min|lock|unlock|reset]  (//nx pos <x> <y> moves it)'); return end
        config.save(settings)
        if nui_state ~= 'live' then chat('The panel needs nui (//nx status).') end
        mark_panel()
    elseif cmd == 'min' or cmd == 'minimize' then
        toggle_min()
        if nui_state ~= 'live' then chat('The panel needs nui (//nx status).') end
    elseif cmd == 'list' or cmd == 'ls' then list_cmd()
    elseif cmd == 'show' or cmd == 'hide' or cmd == 'toggle' or cmd == 'lock' or cmd == 'unlock' then
        if not a1 then chat('Usage: //nx ' .. cmd .. ' <addon|all>'); return end
        each_target(a1, function(a, folder)
            if not a then chat((folder or a1) .. ' isn\'t running.'); return end
            if not do_verb(a, cmd) then chat(a.name .. ' has no command to ' .. cmd .. ' its window.') end
        end)
    elseif cmd == 'top' or cmd == 'bottom' or cmd == 'auto' then
        if not a1 then chat('Usage: //nx ' .. cmd .. ' <addon>'); return end
        each_target(a1, function(a, folder)
            local k = lc(folder)
            pins[k] = (cmd ~= 'auto') and cmd or nil
            chat((a and a.name or folder) .. ': ' .. (cmd == 'top' and 'always drawn on top' or cmd == 'bottom'
                and 'always drawn underneath' or 'drawn by where it is (lower windows on top)') .. '.')
        end)
        save_lists()
        order_dirty = true
        mark_panel()
    elseif cmd == 'load' or cmd == 'unload' or cmd == 'reload' then
        if not a1 and cmd == 'reload' then lua_cmd('reload', 'nexus'); return end
        if not a1 then chat('Usage: //nx ' .. cmd .. ' <addon|all>'); return end
        if lc(a1) == 'all' and cmd == 'load' then
            local n = 0
            for k, v in pairs(on_disk) do if not app_by_folder(k) then load_folder(v); n = n + 1 end end
            chat(n > 0 and ('Loading ' .. n .. ' addon(s).') or 'Every addon found is already running.')
            return
        end
        each_target(a1, function(a, folder)
            if cmd == 'load' then
                if a or silent[lc(folder)] then chat((a and a.name or folder) .. ' is already running.') else load_folder(folder) end
            elseif cmd == 'unload' then unload_folder(folder)
            else reload_folder(folder) end
        end)
    elseif cmd == 'autoload' then
        if not a1 then
            local t = {}
            for k in pairs(autoload) do t[#t + 1] = (known[k] and known[k].name) or on_disk[k] or k end
            table.sort(t)
            chat(#t > 0 and ('Loaded with Nexus: ' .. table.concat(t, ', ') .. '.') or 'Nothing is loaded with Nexus (//nx autoload <addon> on).')
            return
        end
        local a, folder = find(a1)
        if not folder then chat('No addon called "' .. a1 .. '".'); return end
        local k = lc(folder)
        local s = lc(args[3])
        if s == 'on' then autoload[k] = true elseif s == 'off' then autoload[k] = nil else autoload[k] = (not autoload[k]) or nil end
        save_lists()
        chat((a and a.name or folder) .. (autoload[k] and ' loads with Nexus.' or ' no longer loads with Nexus.'))
    elseif cmd == 'send' then
        local a = a1 and find(a1)
        if not a then chat('Usage: //nx send <running addon> <words>'); return end
        local words = table.concat({select(3, ...)}, ' ')
        if words == '' then chat('Send what? e.g. //nx send ' .. a.cmd .. ' help'); return end
        tell(a, words)
    elseif cmd == 'hover' then
        local s = lc(a1)
        if s == 'on' then settings.hover = true
        elseif s == 'off' then settings.hover = false
        elseif tonumber(s) then settings.hover_delay = max(0, min(5, tonumber(s))); settings.hover = true
        elseif s == '' then settings.hover = not settings.hover end
        if not settings.hover then hovered, hover_pending = nil, nil; order_dirty = true end
        config.save(settings)
        mark_panel()
        chat('Hover raise ' .. (settings.hover and fmt('on (after %g s).', settings.hover_delay) or 'off.'))
    elseif cmd == 'order' then order_cmd()
    elseif cmd == 'scale' then
        local s = lc(a1)
        if s == 'ui' or s == 'one' or (tonumber(s) and tonumber(s) >= 0.5 and tonumber(s) <= 4) then
            settings.scale = s; config.save(settings); apply_screen(); clamp_panel(); mark_panel()
        end
        chat('Panel scale: ' .. tostring(settings.scale) .. fmt(' (%g window pixels per unit).', f_scale))
    elseif cmd == 'mouse' then
        local s = lc(a1)
        if s == 'ui' or s == 'window' then settings.mouse = s; config.save(settings) end
        chat('Mouse coordinates read as ' .. settings.mouse .. ' pixels.')
    elseif cmd == 'pos' then
        local x, y = tonumber(args[2]), tonumber(args[3])
        local which = (lc(args[2]) == 'bar') and bar or panel     -- (1.6) //nx pos bar <x> <y> moves the small bar
        if which == bar then x, y = tonumber(args[3]), tonumber(args[4]) end
        if x and y then set_spot(which, x, y); clamp_panel(); config.save(settings); mark_panel() end
        local sx, sy = spot(which)
        chat(fmt('%s at %d, %d.', which == bar and 'Bar' or 'Panel', sx, sy))
    elseif cmd == 'rescan' or cmd == 'scan' then
        scan()
        local n = 0
        for _ in pairs(on_disk) do n = n + 1 end
        chat(n .. ' addon folder(s) carry nexus_client.lua.')
        mark_panel()
    elseif cmd == 'status' or cmd == 'ui' then
        chat('nui: ' .. nui_state .. (nui_msg ~= '' and (' (' .. nui_msg .. ')') or ''))
        if nui and nui_state == 'live' then
            local ok, st = pcall(nui.status)
            if ok and type(st) == 'table' then
                windower.add_to_chat(207, '  ' .. tostring(st.describe))
                windower.add_to_chat(207, fmt('  Nexus drives the frame: %s (revision %s)', tostring(st.owner), tostring(st.rev)))
            end
        end
    elseif cmd == 'r' then windower.send_command('lua r nexus')
    elseif cmd == 'help' then help()
    else
        -- //nx <addon> <words>: the same as //nx send
        local a = find(cmd)
        if a and a1 then tell(a, table.concat({select(2, ...)}, ' ')); return end
        help()
    end
end)

-------------------------------------------------------------------------------------------------
-- Game events
-------------------------------------------------------------------------------------------------
windower.register_event('login', function()
    -- config has loaded this character's settings
    read_lists()
    compute_scale()
    if nui_state == 'live' then apply_screen() end
    order_dirty = true
    mark_panel()
end)

windower.register_event('logout', function()
    hovered, hover_pending, press, drag = nil, nil, nil, nil
    mark_panel()
end)

windower.register_event('status change', function() mark_panel() end)

windower.register_event('unload', function()
    for _, a in pairs(apps) do tell(a, 'nexus bye') end
    if nui then
        clear_orders()
        if nui_state == 'live' then nui.layer(LAYER_PANEL); nui.layer(LAYER_BAR) end
        if nui_state == 'live' or nui_state == 'waiting' then nui.stop() end
    end
end)

scan()
start_nui()
autoload_at = os.time() + 6
chat(('Author: Valdimar @ Phoenix v%s  -  //nx for the panel, //nx help for commands'):format(_addon.version))
