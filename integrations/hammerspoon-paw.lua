-- hammerspoon-paw.lua
-- Bridge macOS IME switches, app events, and quick pet hotkeys to 爪爪 (PawTrio).
--
-- Usage in ~/.hammerspoon/init.lua:
--   local paw = require("hammerspoon-paw")
--   paw.start({
--     pawBin = "/Applications/爪爪.app/Contents/MacOS/paw", -- optional
--     watchIME = false, -- 爪爪 has its own input-source badge
--     watchApps = false,
--     bindHotkeys = true,
--   })

local M = {}

M.config = {
  pawBin = "/Applications/爪爪.app/Contents/MacOS/paw",
  watchIME = false,
  watchApps = false,
  bindHotkeys = false,
  notifyName = "local.pawtrio.bridge.command",
}

local appWatcher = nil
local sourceWatcher = nil
local lastSourceID = nil
local hotkeys, tasks = {}, {}

local function hasPawCLI()
  return M.config.pawBin and hs.fs.attributes(M.config.pawBin) ~= nil
end

--- Run `paw <args...>` asynchronously without blocking Hammerspoon.
function M.cli(args, onExit)
  if not hasPawCLI() then
    return false
  end
  local task
  task = hs.task.new(M.config.pawBin, function(exitCode, stdOut, stdErr)
    if not tasks[task] then return end
    tasks[task] = nil
    if onExit then onExit(exitCode, stdOut, stdErr) end
  end, args)
  if task then
    tasks[task] = true
    if task:start() then return true end
    tasks[task] = nil
  end
  return false
end

--- Return answers as private data to this callback. Never run them as code.
local function exchange(args, callback)
  return M.cli(args, function(code, data)
    local ok, result = pcall(hs.json.decode, data or "")
    if ok and type(result) == "table" and (code == 0 or code == 2) then
      callback(result)
    else
      callback({ status = "unavailable" })
    end
  end)
end

function M.ask(prompt, choices, callback)
  local args = { "ask", prompt, "--source", "Hammerspoon", "--timeout", "90" }
  for _, choice in ipairs(choices) do
    table.insert(args, "--choice")
    table.insert(args, choice)
  end
  return exchange(args, callback)
end

function M.listen(callback)
  return exchange({ "listen", "--source", "Hammerspoon", "--timeout", "120" }, callback)
end

--- Zero-spawn fire-and-forget command via macOS DistributedNotificationCenter.
function M.postNotification(payload)
  local ok, encoded = pcall(hs.json.encode, payload)
  if not ok or not encoded then return end
  hs.distributednotifications.post(M.config.notifyName, nil, { json = encoded })
end

--- Fire-and-forget command via the `pawtrio://` URL scheme.
function M.openURL(route, params)
  local parts = {}
  for k, v in pairs(params or {}) do
    table.insert(parts, hs.http.encodeForQuery(tostring(k)) .. "=" .. hs.http.encodeForQuery(tostring(v)))
  end
  local url = "pawtrio://" .. route
  if #parts > 0 then
    url = url .. "?" .. table.concat(parts, "&")
  end
  hs.urlevent.openURL(url)
end

--- Show a pet speech bubble.
function M.say(text, opts)
  opts = opts or {}
  if hasPawCLI() then
    local args = { "say", text, "--source", opts.source or "hammerspoon" }
    if opts.mood then table.insert(args, "--mood"); table.insert(args, opts.mood) end
    if opts.title then table.insert(args, "--title"); table.insert(args, opts.title) end
    if opts.pet then table.insert(args, "--pet"); table.insert(args, opts.pet) end
    if opts.ttl then table.insert(args, "--ttl"); table.insert(args, tostring(opts.ttl)) end
    if opts.sound then table.insert(args, "--sound") end
    M.cli(args)
  else
    M.postNotification({
      cmd = "say",
      source = opts.source or "hammerspoon",
      text = text,
      mood = opts.mood or "neutral",
      title = opts.title,
      ttl = opts.ttl or 4.5,
      sound = opts.sound or false,
    })
  end
end

--- Trigger a pet behavior/animation.
function M.act(action, pet)
  if hasPawCLI() then
    local args = { "act", action, "--source", "hammerspoon" }
    if pet then table.insert(args, "--pet"); table.insert(args, pet) end
    M.cli(args)
  else
    M.postNotification({ cmd = "act", action = action, pet = pet, source = "hammerspoon" })
  end
end

--- Map a macOS input source ID/name to a compact badge.
local function imeBadgeFor(sourceID, sourceName)
  local s = string.lower((sourceID or "") .. " " .. (sourceName or ""))
  if s:find("pinyin") or s:find("wubi") or s:find("shuangpin") or s:find("zhuyin")
     or s:find("rime") or s:find("squirrel") or s:find("sogou") or s:find("wechat") or s:find("scim") then
    return "中"
  elseif s:find("japanese") or s:find("hiragana") or s:find("kotoeri") then
    return "あ"
  elseif s:find("korean") or s:find("hangul") then
    return "한"
  elseif s:find("abc") or s:find("us") or s:find("british") or s:find("colemak") or s:find("dvorak") then
    return "En"
  end
  return "IM"
end

local function onInputSourceChanged()
  local sourceID = hs.keycodes.currentSourceID()
  if not sourceID or sourceID == lastSourceID then
    return
  end
  lastSourceID = sourceID
  local sourceName = hs.keycodes.currentMethod() or hs.keycodes.currentLayout() or sourceID
  local badge = imeBadgeFor(sourceID, sourceName)

  if hasPawCLI() then
    M.cli({
      "ime",
      "--source", "hammerspoon-ime",
      "--lang", sourceID,
      "--badge", badge,
      "--text", sourceName,
      "--ttl", "1.8",
    })
  else
    M.postNotification({
      cmd = "ime",
      source = "hammerspoon-ime",
      language = sourceID,
      badge = badge,
      text = sourceName,
      ttl = 1.8,
    })
  end
end

--- Start watchers and optional hotkeys.
function M.start(userConfig)
  M.stop()
  for k, v in pairs(userConfig or {}) do
    M.config[k] = v
  end

  if M.config.watchIME then
    lastSourceID = hs.keycodes.currentSourceID()
    -- Keep other modules' singleton hs.keycodes callback intact.
    sourceWatcher = hs.distributednotifications.new(onInputSourceChanged,
      "com.apple.Carbon.TISNotifySelectedKeyboardInputSourceChanged")
    sourceWatcher:start()
  end

  if M.config.watchApps then
    local appMoods = {
      ["Xcode"] = { state = "working", label = "正在 Xcode 写代码" },
      ["Cursor"] = { state = "working", label = "正在 Cursor 写代码" },
      ["Terminal"] = { state = "working", label = "终端操作中" },
      ["Ghostty"] = { state = "working", label = "终端操作中" },
    }
    appWatcher = hs.application.watcher.new(function(appName, eventType)
      if eventType ~= hs.application.watcher.activated then return end
      local info = appMoods[appName]
      if info then
        M.cli({
          "status", "set",
          "--source", "hammerspoon-app",
          "--state", info.state,
          "--text", info.label,
          "--ttl", "12",
        })
      end
    end)
    appWatcher:start()
  end

  if M.config.bindHotkeys then
    -- Cmd+Alt+Ctrl+P: Quick-say prompt to 爪爪
    hotkeys.P = hs.hotkey.bind({ "cmd", "alt", "ctrl" }, "P", function()
      local button, text = hs.dialog.textPrompt("告诉爪爪", "输入想让桌宠说的话：", "", "发送", "取消")
      if button == "发送" and text and #text > 0 then
        M.say(text, { mood = "happy", ttl = 5, sound = true })
      end
    end)

    -- Cmd+Alt+Ctrl+J: Cheerful jump celebration
    hotkeys.J = hs.hotkey.bind({ "cmd", "alt", "ctrl" }, "J", function()
      M.act("jump")
    end)

    -- Cmd+Alt+Ctrl+D: Dismiss active bubble
    hotkeys.D = hs.hotkey.bind({ "cmd", "alt", "ctrl" }, "D", function()
      if hasPawCLI() then
        M.cli({ "dismiss" })
      else
        -- A shortcut can dismiss only messages sent over its own channel.
        M.postNotification({ cmd = "dismiss" })
      end
    end)
  end
end

function M.stop()
  for _, key in pairs(hotkeys) do key:delete() end
  hotkeys = {}
  local running = tasks
  tasks = {}
  for task in pairs(running) do
    if task:isRunning() then task:terminate() end
  end
  if sourceWatcher then
    sourceWatcher:stop()
    sourceWatcher = nil
    lastSourceID = nil
  end
  if appWatcher then
    appWatcher:stop()
    appWatcher = nil
  end
end

return M
