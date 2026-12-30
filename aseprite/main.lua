-- This Source Code Form is subject to the terms of the Mozilla Public
-- License, v. 2.0. If a copy of the MPL was not distributed with this
-- file, You can obtain one at https://mozilla.org/MPL/2.0/.

-- Lets Claude paint in the open Aseprite window while you watch. Starts with Aseprite.
-- Runs each tools/live/in.lua that appears in the project folder, a stroke at a time, then reports in out.txt.
-- View > Live Painting turns it on and off; the status bar says when something is being painted.

local prefs, timer, job, label, tipped
local busy = false

local function file(name) return app.fs.joinPath(prefs.root, "tools", "live", name) end

local function valid(root) return root and root ~= "" and app.fs.isFile(app.fs.joinPath(root, "project.godot")) end

-- Optional live_painting.json next to project.godot: where the art is, and names for rows of the palette.
local config = {}
local function readConfig()
  config = { art = "art", layer = "paint", ramps = {}, steps = 1 }
  local f = io.open(app.fs.joinPath(prefs.root, "live_painting.json"), "r")
  if not f then return end
  local ok, given = pcall(json.decode, f:read("a")); f:close()
  if not ok then app.tip("Live painting: live_painting.json is not valid JSON", 6) return end
  for _, key in ipairs{ "art", "layer", "ramps", "steps" } do
    if given[key] ~= nil then config[key] = given[key] end
  end
end

local function report(text)
  local f = io.open(file("out.txt"), "w")
  if f then f:write(text .. "\n"); f:close() end
end

-- Helpers the incoming strokes can use.
local env = setmetatable({}, { __index = _G })
function env.c(ramp, step)                                           -- palette index of a named colour
  local row = config.ramps[ramp] or error("no ramp called " .. tostring(ramp) .. " in live_painting.json")
  return 1 + math.floor(row) * math.floor(config.steps) + step
end
function env.edit(name, layer)                                       -- open a texture, or switch to it
  local path = app.fs.joinPath(prefs.root, config.art, name .. ".aseprite")
  local s
  for _, open in ipairs(app.sprites) do if open.filename == path then s = open end end
  s = s or app.open(path)
  app.sprite = s
  for _, l in ipairs(s.layers) do if l.name == (layer or config.layer) then app.layer = l end end
  label, tipped = name, nil
  return s
end
local function stroke(tool, color, points)                           -- undoable, on the current layer
  app.useTool{ tool = tool, color = Color{ index = color }, brush = Brush(1), points = points,
    layer = app.layer, frame = app.frame }
end
function env.dot(x, y, color) stroke("pencil", color, { Point(x, y) }) end
function env.line(x0, y0, x1, y1, color) stroke("line", color, { Point(x0, y0), Point(x1, y1) }) end
function env.rect(x, y, w, h, color)
  stroke("filled_rectangle", color, { Point(x, y), Point(x + w - 1, y + h - 1) })
end
function env.pause() coroutine.yield() end                           -- show progress, carry on next tick
function env.save() app.sprite:saveAs(app.sprite.filename) end

local function finish(text, tip)
  job, label, tipped = nil, nil, nil
  report(text)
  app.tip(tip, 4)
end

local function tick()
  if not job then
    if not app.fs.isFile(file("in.lua")) then return end
    local f = io.open(file("in.lua"), "r")
    if not f then return end
    local code = f:read("a"); f:close(); os.remove(file("in.lua"))
    env.root = prefs.root
    readConfig()                             -- so edits to it count at once
    local fn, err = load(code, "strokes", "t", env)
    if not fn then return finish("error: " .. err, "Live painting: could not read the strokes") end
    job = coroutine.create(fn)
    report("painting")
  end
  local ok, err = coroutine.resume(job)
  if not tipped or os.time() - tipped >= 1 then                      -- keep the status bar message up
    app.tip("Claude is painting" .. (label and " " .. label or "") .. "...", 3)
    tipped = os.time()
  end
  app.refresh()
  local name = label
  if not ok then finish("error: " .. tostring(err), "Live painting stopped: " .. tostring(err))
  elseif coroutine.status(job) == "dead" then
    finish("done", name and "Claude finished painting " .. name or "Live painting: done")
  end
end

-- Godot's "Open in Aseprite" plugin leaves a path here: Aseprite sometimes drops files that macOS hands it.
local function openRequest()
  if not app.fs.isFile(file("open.txt")) then return end
  local f = io.open(file("open.txt"), "r")
  if not f then return end
  local path = f:read("l"); f:close(); os.remove(file("open.txt"))
  if not path or not app.fs.isFile(path) then return end
  for _, open in ipairs(app.sprites) do if open.filename == path then app.sprite = open; return end end
  app.open(path)
end

local function start()
  if timer then timer:stop(); timer = nil end
  if not valid(prefs.root) then return end
  app.fs.makeAllDirectories(app.fs.joinPath(prefs.root, "tools", "live"))
  local greeted = false
  timer = Timer{ interval = 0.06, ontick = function()
    if busy then return end                  -- a dialog may be open inside the last tick
    busy = true
    local ok, err = pcall(function()
      if not greeted then                    -- say hello once the window is up
        greeted = true
        report(prefs.on and "ready" or "closed")
        if prefs.on then app.tip("Live painting is on", 3) end
      end
      if not job then openRequest() end      -- never switch files under a half-finished painting
      if prefs.on then tick() end
    end)
    busy = false
    if not ok then job = nil; app.tip("Live painting: " .. tostring(err), 6) end
  end }
  timer:start()
end

local function allow(on)
  prefs.on = on
  job, label, tipped = nil, nil, nil
  if app.fs.isFile(file("in.lua")) then os.remove(file("in.lua")) end   -- old strokes never run by surprise
  report(on and "ready" or "closed")
  app.tip(on and "Live painting is on" or "Live painting is off", 3)
end

local function choose()
  local dlg = Dialog("Live Painting")
  dlg:file{ id = "project", label = "Project:", title = "Choose the project.godot of your game", open = true,
    filetypes = { "godot" }, filename = valid(prefs.root) and app.fs.joinPath(prefs.root, "project.godot") or "" }
  dlg:button{ id = "ok", text = "&OK", focus = true }
  dlg:button{ text = "&Cancel" }
  dlg:show()
  if not dlg.data.ok then return false end
  local root = app.fs.filePath(dlg.data.project)
  if not valid(root) then app.alert("That is not a Godot project."); return false end
  job, label, tipped = nil, nil, nil
  prefs.root = root
  start()
  return true
end

function init(plugin)
  if not app.isUIAvailable then return end   -- batch runs, such as Godot importing a texture
  prefs = plugin.preferences
  if prefs.on == nil then prefs.on = true end

  plugin:newMenuSeparator{ group = "view_extras" }
  plugin:newMenuGroup{ id = "live_painting", title = "Live Painting", group = "view_extras" }
  plugin:newCommand{ id = "LivePaintingToggle", title = "Let Claude Paint", group = "live_painting",
    onchecked = function() return prefs.on and timer ~= nil end,
    onclick = function()
      if timer then allow(not prefs.on) elseif choose() then allow(true) end
    end }
  plugin:newCommand{ id = "LivePaintingProject", title = "Choose Project...", group = "live_painting",
    onclick = choose }

  start()
end

function exit(plugin)
  if timer then timer:stop(); report("closed") end
end
