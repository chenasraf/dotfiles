-- Auto-switch AeroSpace layout based on external monitor presence.
--
--   1 screen  -> accordion         (stack windows; usable on the small laptop display)
--   2+ screens -> tiles horizontal  (spread out across the wide external monitor)
--
-- AeroSpace has no monitor connect/disconnect callback and no per-monitor
-- default layout, so we watch macOS display changes here and drive the
-- `aerospace` CLI. `layout ... --window-id` sets a window's container layout
-- without stealing focus.

-- Lets `hs -c '<lua>'` reach this Hammerspoon instance from a shell.
require("hs.ipc")

local aerospace = "/opt/homebrew/bin/aerospace"

-- Apps that have an AeroSpace `on-window-detected` floating rule. Never retile
-- these -- passing a tiling layout to a floating window would un-float it.
local floatingApps = {
  ["com.DanPristupov.Fork"] = true,
}

local function applyLayout()
  local layout = (#hs.screen.allScreens() >= 2) and "tiles horizontal" or "accordion"

  local out, ok = hs.execute(aerospace .. " list-windows --all --format '%{window-id}|%{app-bundle-id}'")
  if not ok or not out then return end

  for id, bundle in out:gmatch("(%d+)|(%S+)") do
    if not floatingApps[bundle] then
      hs.execute(aerospace .. " layout " .. layout .. " --window-id " .. id)
    end
  end
end

-- planck only: the work monitors park the browser on workspace 10 and the
-- terminal on workspace 11; without them both sit on workspace 1.
--
-- Work monitors count as connected when both Dell U2724DE screens are present.
-- Windows move only when that state flips, so a layout reapply or an unrelated
-- display change never yanks them around.

-- The alias sofmani derives from this machine's hardware ID (machine_aliases).
local function deviceAlias()
  local out, ok = hs.execute("/opt/homebrew/bin/sofmani --vars")
  if not ok or not out then return nil end
  return out:match("{{ %.DeviceIDAlias }}%s+(%S+)")
end

local isPlanck = deviceAlias() == "planck"

local workspaceByBundle = {
  ["app.zen-browser.zen"] = { docked = "10", undocked = "1" },
  ["com.mitchellh.ghostty"] = { docked = "11", undocked = "1" },
}

-- Zen's picture-in-picture-style "Little Zen" window floats and stays put.
local pinnedTitles = { ["Little Zen"] = true }

local function workMonitorsConnected()
  local found = 0
  for _, screen in ipairs(hs.screen.allScreens()) do
    if (screen:name() or ""):find("^DELL U2724DE") then found = found + 1 end
  end
  return found >= 2
end

local docked = nil

local function placeWorkWindows()
  local now = workMonitorsConnected()
  if docked == now then return end
  local first = docked == nil
  docked = now
  if first then return end

  local out, ok = hs.execute(aerospace .. " list-windows --all --format '%{window-id}|%{app-bundle-id}|%{window-title}'")
  if not ok or not out then return end

  for line in out:gmatch("[^\n]+") do
    local id, bundle, title = line:match("^(%d+)|([^|]+)|(.*)$")
    local target = id and workspaceByBundle[bundle]
    if target and not pinnedTitles[title] then
      hs.execute(aerospace .. " move-node-to-workspace " .. (now and target.docked or target.undocked) .. " --window-id " .. id)
    end
  end
end

-- Display changes arrive as a burst while macOS settles the new arrangement.
local settleTimer = nil
local function onScreensChanged()
  applyLayout()
  if not isPlanck then return end
  if settleTimer then settleTimer:stop() end
  settleTimer = hs.timer.doAfter(2, placeWorkWindows)
end

-- Fires on any display reconfiguration (plug/unplug, arrangement change).
screenWatcher = hs.screen.watcher.new(onScreensChanged)
screenWatcher:start()

-- Apply once on load so the layout is correct at login / config reload.
applyLayout()
if isPlanck then docked = workMonitorsConnected() end
