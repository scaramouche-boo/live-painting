-- This Source Code Form is subject to the terms of the Mozilla Public
-- License, v. 2.0. If a copy of the MPL was not distributed with this
-- file, You can obtain one at https://mozilla.org/MPL/2.0/.

-- Lets Claude paint in the open Aseprite window while you watch. Starts with Aseprite.
-- Runs each tools/live/in.lua that appears in the project folder, a stroke at a time, then leaves a picture of the
-- result in preview.png and reports in out.txt. Strokes can only draw: see "What strokes may use" below.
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

-- What strokes may use: these helpers and plain Lua. Not app, io, os, load or any Aseprite object, since through those
-- a script could reach other files and programs. Never hand one of them out from a helper.
local target, layer                                                  -- what is being painted

local function focus()                                               -- the user may have clicked elsewhere meanwhile
  if not target then target, layer = app.sprite or error("no drawing is open: start with edit(name)"), app.layer end
  if app.sprite ~= target then app.sprite = target end
end
local function whole(...)
  for _, n in ipairs{ ... } do
    if type(n) ~= "number" or n ~= math.floor(n) then error("expected a whole number, got " .. tostring(n), 3) end
  end
end
local function stroke(tool, color, points)                           -- undoable
  focus()
  app.useTool{ tool = tool, color = Color{ index = color }, brush = Brush(1), points = points,
    layer = layer, frame = app.frame }
end
local function line(x0, y0, x1, y1, color) stroke("line", color, { Point(x0, y0), Point(x1, y1) }) end

local function copy(from)
  local to = {}
  for k, v in pairs(from) do to[k] = v end
  return to
end

local function helpers()                                             -- fresh for every script
  local env = { math = copy(math), string = copy(string), table = copy(table), assert = assert, error = error,
    ipairs = ipairs, next = next, pairs = pairs, select = select, tonumber = tonumber, tostring = tostring,
    type = type }
  function env.c(ramp, step)                                         -- palette index of a named colour
    local row = config.ramps[ramp] or error("no ramp called " .. tostring(ramp) .. " in live_painting.json", 2)
    return 1 + math.floor(row) * math.floor(config.steps) + step
  end
  function env.edit(name, on)                                        -- open a drawing, or switch to it
    if type(name) ~= "string" or name:find("[%c\\:]") or name:find("^/") or ("/" .. name .. "/"):find("/%.%.?/") then
      error("edit takes the name of a drawing in the art folder", 2)
    end
    local path = app.fs.joinPath(prefs.root, config.art, name .. ".aseprite")
    if not app.fs.isFile(path) then error("no drawing called " .. name, 2) end
    local s
    for _, open in ipairs(app.sprites) do if open.filename == path then s = open end end
    s = s or app.open(path) or error("could not open " .. name, 2)
    target, layer, label, tipped = s, nil, name, nil
    app.sprite = s
    for _, l in ipairs(s.layers) do if l.name == (on or config.layer) then layer = l end end
    if on and not layer then error("no layer called " .. tostring(on) .. " in " .. name, 2) end
    layer = layer or app.layer
    app.layer = layer
  end
  function env.dot(x, y, color) whole(x, y, color); stroke("pencil", color, { Point(x, y) }) end
  function env.line(x0, y0, x1, y1, color) whole(x0, y0, x1, y1, color); line(x0, y0, x1, y1, color) end
  function env.rect(x, y, w, h, color)
    whole(x, y, w, h, color)
    stroke("filled_rectangle", color, { Point(x, y), Point(x + w - 1, y + h - 1) })
  end
  function env.rows(x, y, lines, legend)                             -- a detail drawn as text, one undo step
    whole(x, y)
    local runs = {}
    for j, text in ipairs(lines) do
      local i = 1
      while i <= #text do
        local key, last = text:sub(i, i), i
        while text:sub(last + 1, last + 1) == key do last = last + 1 end
        if key ~= "." and key ~= " " then
          local color = legend[key] or error("row " .. j .. ": '" .. key .. "' is not in the legend", 2)
          whole(color)
          runs[#runs + 1] = { x + i - 1, y + j - 1, x + last - 1, y + j - 1, color }
        end
        i = last + 1
      end
    end
    focus()
    app.transaction("Live painting rows", function() for _, run in ipairs(runs) do line(table.unpack(run)) end end)
  end
  function env.pause() coroutine.yield() end                         -- show progress, carry on next tick
  function env.save()
    focus()
    if not app.fs.isFile(target.filename) then error("this drawing was never saved: save it by hand first", 2) end
    target:saveAs(target.filename)
  end
  return env
end

-- What is visible now, enlarged, so that the painter can look at its work. The drawing itself is not touched.
local function preview()
  local ok, err = pcall(function()
    os.remove(file("preview.png"))
    if not target then return end
    local image = Image(target.width, target.height, ColorMode.RGB)
    image:drawSprite(target, app.sprite == target and app.frame or 1)
    local scale = math.max(1, 512 // math.max(target.width, target.height))
    image:resize(target.width * scale, target.height * scale)
    image:saveAs(file("preview.png"))
  end)
  return ok and "" or "\nno preview: " .. tostring(err)
end

local function finish(text, tip)
  report(text .. preview())                  -- the picture is there before the answer is
  job, label, tipped, target, layer = nil, nil, nil, nil, nil
  app.tip(tip, 4)
end

local function tick()
  if not job then
    if not app.fs.isFile(file("in.lua")) then return end
    local f = io.open(file("in.lua"), "r")
    if not f then return end
    local code = f:read("a"); f:close(); os.remove(file("in.lua"))
    readConfig()                             -- so edits to it count at once
    local fn, err = load(code, "strokes", "t", helpers())
    if not fn then return finish("error: " .. err, "Live painting: could not read the strokes") end
    target, layer = nil, nil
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
  local kind = path and app.fs.fileExtension(path):lower()
  if kind ~= "aseprite" and kind ~= "ase" or not app.fs.isFile(path) then return end
  for _, open in ipairs(app.sprites) do if open.filename == path then app.sprite = open; return end end
  app.open(path)
end

local function start()
  if timer then timer:stop(); timer = nil end
  if not valid(prefs.root) then return end
  app.fs.makeAllDirectories(app.fs.joinPath(prefs.root, "tools", "live"))
  if not app.fs.isFile(file(".gdignore")) then                       -- or Godot would import preview.png
    local f = io.open(file(".gdignore"), "w")
    if f then f:close() end
  end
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
