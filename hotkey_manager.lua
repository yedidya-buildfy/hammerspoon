-- ~/.hammerspoon/hotkey_manager.lua
local M = {}

local configPath = os.getenv("HOME") .. "/.hammerspoon/hotkeys.json"
local usageStatsPath = os.getenv("HOME") .. "/.hammerspoon/hotkey_usage.json"
local managerPanel = nil
local clickWatcher = nil

-- Default hotkeys configuration
local defaultConfig = {
  convertLanguage = { mods = {"cmd","alt"}, key = "K" },
  clipboardManager = { mods = {"cmd","alt"}, key = "V" },
  screenRecorder = { mods = {"cmd","alt"}, key = "R" },
  voiceTyper = { mods = {"alt"}, key = "W" },
  voiceTyperHebrew = { mods = {"alt"}, key = "Q" },
  localVoiceTyper = { mods = {"alt"}, key = "S" }
}

local function loadConfig()
  local config = {}

  -- Start with defaults
  for key, value in pairs(defaultConfig) do
    config[key] = {
      mods = {},
      key = value.key
    }
    for _, mod in ipairs(value.mods) do
      table.insert(config[key].mods, mod)
    end
  end

  -- Load saved config and merge
  local f = io.open(configPath, "r")
  if f then
    local data = f:read("*a")
    f:close()
    local ok, parsed = pcall(hs.json.decode, data)
    if ok and type(parsed) == "table" then
      -- Merge saved config with defaults
      for key, value in pairs(parsed) do
        if config[key] then
          config[key] = value
        end
      end
    end
  end

  return config
end

local function saveConfig(config)
  local f = io.open(configPath, "w")
  if f then
    f:write(hs.json.encode(config, true))
    f:close()
  end
end

------------------------------------------------------------
-- Usage Stats
------------------------------------------------------------
local function fileExists(path)
  local f = io.open(path, "r")
  if f then f:close() return true end
  return false
end

local function loadUsageStats()
  if fileExists(usageStatsPath) then
    local f = io.open(usageStatsPath, "r")
    local data = f:read("*a")
    f:close()
    local ok, parsed = pcall(hs.json.decode, data)
    if ok and type(parsed) == "table" then
      return parsed
    end
  end
  return { convertLanguage = 0, clipboardManager = 0, screenRecorder = 0, voiceTyper = 0, voiceTyperHebrew = 0, localVoiceTyper = 0 }
end

local function saveUsageStats(stats)
  local f = io.open(usageStatsPath, "w")
  if f then
    f:write(hs.json.encode(stats, true))
    f:close()
  end
end

function M.incrementUsage(hotkeyName)
  local stats = loadUsageStats()
  if stats[hotkeyName] then
    stats[hotkeyName] = stats[hotkeyName] + 1
  else
    stats[hotkeyName] = 1
  end
  saveUsageStats(stats)
end

function M.getUsageStats()
  return loadUsageStats()
end

function M.resetUsageStats()
  saveUsageStats({ convertLanguage = 0, clipboardManager = 0, screenRecorder = 0, voiceTyper = 0, voiceTyperHebrew = 0, localVoiceTyper = 0 })
end

local function buildManagerHTML(config, usageStats)
  local configJSON = hs.json.encode(config)
  local usageJSON = hs.json.encode(usageStats)

  return string.format([[
<!doctype html>
<html><head><meta charset="utf-8">
<style>
html,body{margin:0;padding:0;font-family:-apple-system,Helvetica,Arial;background:#111;color:#eee;border-radius:12px;overflow:hidden;direction:rtl}
.container{padding:12px;background:#111;border-radius:12px}
h2{color:#4a9eff;margin:0 0 10px 0;font-size:16px;font-weight:600;letter-spacing:.3px;text-align:right}
.hotkey-row{background:#1c1c1c;padding:10px 12px;margin:6px 0;border-radius:8px;border:1px solid #333;display:grid;grid-template-columns:140px 1fr auto;gap:12px;align-items:center}
.hotkey-row-title{font-weight:600;font-size:12px;text-align:right}
.hotkey-controls{display:flex;align-items:center;gap:6px;flex-wrap:wrap;justify-content:flex-start}
.hotkey-controls label{font-weight:500;font-size:11px;white-space:nowrap}
.hotkey-row input[type="text"]{background:#111;color:#eee;border:1px solid #333;padding:4px 6px;border-radius:6px;transition:border .2s;width:40px;text-align:center;font-size:12px}
.hotkey-row input:focus{border-color:#4a9eff;outline:none}
.checkbox{margin-left:4px;transform:scale(0.9)}
.buttons{display:flex;gap:6px;margin-top:10px}
button{background:#333;color:#eee;border:none;padding:6px 12px;border-radius:6px;cursor:pointer;font-size:11px;transition:background .2s;flex:1}
button:hover{background:#444}
button.primary{background:#4a9eff}
button.primary:hover{background:#3a8eef}
.status{padding:8px;margin:6px 0;border-radius:6px;display:none;font-size:11px}
.status.success{background:#2d5;color:#fff}
.status.error{background:#d52;color:#fff}
.usage-badge{background:#333;color:#4a9eff;padding:3px 8px;border-radius:5px;font-size:10px;font-weight:600;display:inline-block}
</style>
</head>
<body>
<div class="container">
<h2>⌨️ ניהול קיצורי מקלדת</h2>

<div id="status" class="status"></div>

<div class="hotkey-row">
  <div class="hotkey-row-title">המרת שפה (EN⇄HE):</div>
  <div class="hotkey-controls">
    <label><input type="checkbox" class="checkbox" id="cmd_convert"> ⌘ Cmd</label>
    <label><input type="checkbox" class="checkbox" id="alt_convert"> ⌥ Opt</label>
    <label><input type="checkbox" class="checkbox" id="ctrl_convert"> ⌃ Ctrl</label>
    <label><input type="checkbox" class="checkbox" id="shift_convert"> ⇧ Shift</label>
    <input type="text" id="key_convert" maxlength="1" placeholder="K">
  </div>
  <span class="usage-badge" id="usage_convert">0×</span>
</div>

<div class="hotkey-row">
  <div class="hotkey-row-title">מנהל Clipboard:</div>
  <div class="hotkey-controls">
    <label><input type="checkbox" class="checkbox" id="cmd_clip"> ⌘ Cmd</label>
    <label><input type="checkbox" class="checkbox" id="alt_clip"> ⌥ Opt</label>
    <label><input type="checkbox" class="checkbox" id="ctrl_clip"> ⌃ Ctrl</label>
    <label><input type="checkbox" class="checkbox" id="shift_clip"> ⇧ Shift</label>
    <input type="text" id="key_clip" maxlength="1" placeholder="V">
  </div>
  <span class="usage-badge" id="usage_clip">0×</span>
</div>

<div class="hotkey-row">
  <div class="hotkey-row-title">הקלטת מסך:</div>
  <div class="hotkey-controls">
    <label><input type="checkbox" class="checkbox" id="cmd_recorder"> ⌘ Cmd</label>
    <label><input type="checkbox" class="checkbox" id="alt_recorder"> ⌥ Opt</label>
    <label><input type="checkbox" class="checkbox" id="ctrl_recorder"> ⌃ Ctrl</label>
    <label><input type="checkbox" class="checkbox" id="shift_recorder"> ⇧ Shift</label>
    <input type="text" id="key_recorder" maxlength="1" placeholder="R">
  </div>
  <span class="usage-badge" id="usage_recorder">0×</span>
</div>

<div class="hotkey-row">
  <div class="hotkey-row-title">הקלדה קולית (EN):</div>
  <div class="hotkey-controls">
    <label><input type="checkbox" class="checkbox" id="cmd_voice"> ⌘ Cmd</label>
    <label><input type="checkbox" class="checkbox" id="alt_voice"> ⌥ Opt</label>
    <label><input type="checkbox" class="checkbox" id="ctrl_voice"> ⌃ Ctrl</label>
    <label><input type="checkbox" class="checkbox" id="shift_voice"> ⇧ Shift</label>
    <input type="text" id="key_voice" maxlength="1" placeholder="W">
  </div>
  <span class="usage-badge" id="usage_voice">0×</span>
</div>

<div class="hotkey-row">
  <div class="hotkey-row-title">הקלדה קולית (HE):</div>
  <div class="hotkey-controls">
    <label><input type="checkbox" class="checkbox" id="cmd_voicehe"> ⌘ Cmd</label>
    <label><input type="checkbox" class="checkbox" id="alt_voicehe"> ⌥ Opt</label>
    <label><input type="checkbox" class="checkbox" id="ctrl_voicehe"> ⌃ Ctrl</label>
    <label><input type="checkbox" class="checkbox" id="shift_voicehe"> ⇧ Shift</label>
    <input type="text" id="key_voicehe" maxlength="1" placeholder="Q">
  </div>
  <span class="usage-badge" id="usage_voicehe">0×</span>
</div>

<div class="hotkey-row">
  <div class="hotkey-row-title">הקלדה קולית מקומית:</div>
  <div class="hotkey-controls">
    <label><input type="checkbox" class="checkbox" id="cmd_localvoice"> ⌘ Cmd</label>
    <label><input type="checkbox" class="checkbox" id="alt_localvoice"> ⌥ Opt</label>
    <label><input type="checkbox" class="checkbox" id="ctrl_localvoice"> ⌃ Ctrl</label>
    <label><input type="checkbox" class="checkbox" id="shift_localvoice"> ⇧ Shift</label>
    <input type="text" id="key_localvoice" maxlength="1" placeholder="S">
  </div>
  <span class="usage-badge" id="usage_localvoice">0×</span>
</div>

<div class="buttons">
<button class="primary" onclick="saveHotkeys()">💾 שמור הגדרות</button>
<button onclick="resetToDefaults()">🔄 אפס לברירת מחדל</button>
<button onclick="resetStats()">📊 אפס מונים</button>
<button onclick="closeManager()">✕ סגור</button>
</div>
</div>

<script>
const config = %s;
const usage = %s;

function loadCurrentConfig() {
  // Convert Language
  document.getElementById('cmd_convert').checked = config.convertLanguage.mods.includes('cmd');
  document.getElementById('alt_convert').checked = config.convertLanguage.mods.includes('alt');
  document.getElementById('ctrl_convert').checked = config.convertLanguage.mods.includes('ctrl');
  document.getElementById('shift_convert').checked = config.convertLanguage.mods.includes('shift');
  document.getElementById('key_convert').value = config.convertLanguage.key;

  // Clipboard Manager
  document.getElementById('cmd_clip').checked = config.clipboardManager.mods.includes('cmd');
  document.getElementById('alt_clip').checked = config.clipboardManager.mods.includes('alt');
  document.getElementById('ctrl_clip').checked = config.clipboardManager.mods.includes('ctrl');
  document.getElementById('shift_clip').checked = config.clipboardManager.mods.includes('shift');
  document.getElementById('key_clip').value = config.clipboardManager.key;

  // Screen Recorder
  document.getElementById('cmd_recorder').checked = config.screenRecorder.mods.includes('cmd');
  document.getElementById('alt_recorder').checked = config.screenRecorder.mods.includes('alt');
  document.getElementById('ctrl_recorder').checked = config.screenRecorder.mods.includes('ctrl');
  document.getElementById('shift_recorder').checked = config.screenRecorder.mods.includes('shift');
  document.getElementById('key_recorder').value = config.screenRecorder.key;

  // Voice Typer (English)
  document.getElementById('cmd_voice').checked = config.voiceTyper.mods.includes('cmd');
  document.getElementById('alt_voice').checked = config.voiceTyper.mods.includes('alt');
  document.getElementById('ctrl_voice').checked = config.voiceTyper.mods.includes('ctrl');
  document.getElementById('shift_voice').checked = config.voiceTyper.mods.includes('shift');
  document.getElementById('key_voice').value = config.voiceTyper.key;

  // Voice Typer (Hebrew)
  document.getElementById('cmd_voicehe').checked = config.voiceTyperHebrew.mods.includes('cmd');
  document.getElementById('alt_voicehe').checked = config.voiceTyperHebrew.mods.includes('alt');
  document.getElementById('ctrl_voicehe').checked = config.voiceTyperHebrew.mods.includes('ctrl');
  document.getElementById('shift_voicehe').checked = config.voiceTyperHebrew.mods.includes('shift');
  document.getElementById('key_voicehe').value = config.voiceTyperHebrew.key;

  // Local Voice Typer
  document.getElementById('cmd_localvoice').checked = config.localVoiceTyper.mods.includes('cmd');
  document.getElementById('alt_localvoice').checked = config.localVoiceTyper.mods.includes('alt');
  document.getElementById('ctrl_localvoice').checked = config.localVoiceTyper.mods.includes('ctrl');
  document.getElementById('shift_localvoice').checked = config.localVoiceTyper.mods.includes('shift');
  document.getElementById('key_localvoice').value = config.localVoiceTyper.key;

  // Usage stats
  document.getElementById('usage_convert').textContent = (usage.convertLanguage || 0) + '×';
  document.getElementById('usage_clip').textContent = (usage.clipboardManager || 0) + '×';
  document.getElementById('usage_recorder').textContent = (usage.screenRecorder || 0) + '×';
  document.getElementById('usage_voice').textContent = (usage.voiceTyper || 0) + '×';
  document.getElementById('usage_voicehe').textContent = (usage.voiceTyperHebrew || 0) + '×';
  document.getElementById('usage_localvoice').textContent = (usage.localVoiceTyper || 0) + '×';
}

function getMods(prefix) {
  const mods = [];
  if (document.getElementById('cmd_' + prefix).checked) mods.push('cmd');
  if (document.getElementById('alt_' + prefix).checked) mods.push('alt');
  if (document.getElementById('ctrl_' + prefix).checked) mods.push('ctrl');
  if (document.getElementById('shift_' + prefix).checked) mods.push('shift');
  return mods;
}

function saveHotkeys() {
  const newConfig = {
    convertLanguage: {
      mods: getMods('convert'),
      key: document.getElementById('key_convert').value.toUpperCase() || 'K'
    },
    clipboardManager: {
      mods: getMods('clip'),
      key: document.getElementById('key_clip').value.toUpperCase() || 'V'
    },
    screenRecorder: {
      mods: getMods('recorder'),
      key: document.getElementById('key_recorder').value.toUpperCase() || 'R'
    },
    voiceTyper: {
      mods: getMods('voice'),
      key: document.getElementById('key_voice').value.toUpperCase() || 'W'
    },
    voiceTyperHebrew: {
      mods: getMods('voicehe'),
      key: document.getElementById('key_voicehe').value.toUpperCase() || 'Q'
    },
    localVoiceTyper: {
      mods: getMods('localvoice'),
      key: document.getElementById('key_localvoice').value.toUpperCase() || 'S'
    }
  };
  
  try {
    window.webkit.messageHandlers.hotkeyManager.postMessage({
      action: 'save',
      config: newConfig
    });
    showStatus('✓ הגדרות נשמרו בהצלחה! טוען מחדש...', 'success');
  } catch(e) {
    showStatus('✗ שגיאה בשמירה', 'error');
  }
}

function resetToDefaults() {
  try {
    window.webkit.messageHandlers.hotkeyManager.postMessage({
      action: 'reset'
    });
    showStatus('✓ אופס לברירת מחדל! טוען מחדש...', 'success');
  } catch(e) {}
}

function resetStats() {
  try {
    window.webkit.messageHandlers.hotkeyManager.postMessage({
      action: 'resetStats'
    });
    showStatus('✓ מונים אופסו בהצלחה!', 'success');
    document.getElementById('usage_convert').textContent = '0×';
    document.getElementById('usage_clip').textContent = '0×';
    document.getElementById('usage_recorder').textContent = '0×';
    document.getElementById('usage_voice').textContent = '0×';
    document.getElementById('usage_voicehe').textContent = '0×';
    document.getElementById('usage_localvoice').textContent = '0×';
  } catch(e) {
    showStatus('✗ שגיאה באיפוס מונים', 'error');
  }
}

function closeManager() {
  try {
    window.webkit.messageHandlers.hotkeyManager.postMessage({
      action: 'close'
    });
  } catch(e) {}
}

function showStatus(msg, type) {
  const status = document.getElementById('status');
  status.textContent = msg;
  status.className = 'status ' + type;
  status.style.display = 'block';
  setTimeout(() => status.style.display = 'none', 3000);
}

window.addEventListener('load', loadCurrentConfig);
</script>
</body></html>
]], configJSON, usageJSON)
end

------------------------------------------------------------
-- Smart anchor near mouse (flip + clamp into the mouse's screen)
------------------------------------------------------------
local function computeSmartRect(w, h)
  local mouseAbs = hs.mouse.absolutePosition() or hs.mouse.getAbsolutePosition()
  local screen = hs.mouse.getCurrentScreen() or hs.screen.mainScreen()
  local sf = screen:fullFrame()  -- use fullFrame for absolute coordinates
  local margin, offset = 8, 16

  local x = mouseAbs.x + offset
  local y = mouseAbs.y + offset

  -- flip horizontally if crossing right edge
  if x + w > sf.x + sf.w - margin then
    x = mouseAbs.x - w - offset
  end
  -- flip vertically if crossing bottom edge
  if y + h > sf.y + sf.h - margin then
    y = mouseAbs.y - h - offset
  end

  -- final clamp to the current screen frame
  if x < sf.x + margin then x = sf.x + margin end
  if y < sf.y + margin then y = sf.y + margin end
  if x + w > sf.x + sf.w - margin then x = sf.x + sf.w - w - margin end
  if y + h > sf.y + sf.h - margin then y = sf.y + sf.h - h - margin end

  return hs.geometry.rect(x, y, w, h), screen, {x = x, y = y}
end

------------------------------------------------------------
-- Elevate panel above full-screen & join all spaces
------------------------------------------------------------
local function elevatePanel(p)
  -- 1. מצב behavior עם fullScreenAuxiliary (מאפשר להיכנס ל-spaces של fullscreen)
  if hs.webview and hs.webview.windowBehaviors then
    pcall(function()
      local behaviors = hs.webview.windowBehaviors
      if behaviors.canJoinAllSpaces and behaviors.fullScreenAuxiliary then
        p:behavior(behaviors.canJoinAllSpaces + behaviors.fullScreenAuxiliary)
      end
    end)
  end

  -- 2. רמת חלון גבוהה (mainMenu level)
  pcall(function()
    if hs.drawing and hs.drawing.windowLevels and hs.drawing.windowLevels.mainMenu then
      p:level(hs.drawing.windowLevels.mainMenu)
    end
  end)

  -- 3. הבאה לחזית
  p:bringToFront(true)
end

------------------------------------------------------------
-- Close panel helper
------------------------------------------------------------
local function closePanel()
  if managerPanel then
    managerPanel:delete()
    managerPanel = nil
  end
  if clickWatcher then
    clickWatcher:stop()
    clickWatcher = nil
  end
  hs.dockicon.show()
end

------------------------------------------------------------
-- Panel
------------------------------------------------------------
function M.openManager()
  -- סגירת חלון קיים אם פתוח
  if managerPanel then
    closePanel()
  end

  -- CRITICAL: הסתרת dock icon לפני יצירת החלון
  -- זה הכרחי כדי שהחלון יופיע מעל Full Screen apps
  hs.dockicon.hide()

  -- המתנה קצרה לוודא שה-dock icon התחבא
  hs.timer.usleep(50000)  -- 50ms

  local w, h = 700, 480
  local rect, screen, tl = computeSmartRect(w, h)

  local ucc = hs.webview.usercontent.new("hotkeyManager")
  ucc:setCallback(function(msg)
    if not msg or not msg.body then return end

    if msg.body.action == "save" then
      saveConfig(msg.body.config)
      closePanel()
      hs.alert.show("♻️ Reloading Hammerspoon...")
      hs.timer.doAfter(0.5, function() hs.reload() end)

    elseif msg.body.action == "reset" then
      saveConfig(defaultConfig)
      closePanel()
      hs.alert.show("♻️ Reset complete. Reloading...")
      hs.timer.doAfter(0.5, function() hs.reload() end)

    elseif msg.body.action == "resetStats" then
      M.resetUsageStats()
      -- Don't close panel, just refresh it
      if managerPanel then
        local config = loadConfig()
        local stats = loadUsageStats()
        managerPanel:html(buildManagerHTML(config, stats))
      end

    elseif msg.body.action == "close" then
      closePanel()
    end
  end)

  local config = loadConfig()
  local usageStats = loadUsageStats()

  managerPanel = hs.webview.new(rect, ucc)
           :windowStyle({"borderless"})
           :allowTextEntry(true)
           :shadow(true)

  -- Load HTML first (before show)
  managerPanel:html(buildManagerHTML(config, usageStats))

  -- Set position explicitly before showing
  managerPanel:topLeft({ x = tl.x, y = tl.y })

  -- Show the panel
  managerPanel:show()

  -- CRITICAL: elevate only AFTER show() for proper window level
  elevatePanel(managerPanel)

  -- Double-check position after elevation (some macOS versions may reposition)
  hs.timer.doAfter(0.01, function()
    if managerPanel then
      managerPanel:topLeft({ x = tl.x, y = tl.y })
      managerPanel:bringToFront(true)
    end
  end)

  -- הוספת click watcher לסגירה בלחיצה מחוץ לחלון
  -- המתנה קצרה כדי שהלחיצה שפתחה את החלון לא תסגור אותו מיד
  hs.timer.doAfter(0.1, function()
    if not managerPanel then return end

    clickWatcher = hs.eventtap.new({hs.eventtap.event.types.leftMouseDown}, function(event)
      if not managerPanel then
        if clickWatcher then clickWatcher:stop(); clickWatcher = nil end
        return false
      end

      local mousePos = hs.mouse.absolutePosition()
      local panelFrame = managerPanel:frame()

      -- בדיקה אם הלחיצה מחוץ לחלון
      if mousePos.x < panelFrame.x or mousePos.x > panelFrame.x + panelFrame.w or
         mousePos.y < panelFrame.y or mousePos.y > panelFrame.y + panelFrame.h then
        closePanel()
        return false  -- מעביר את האירוע הלאה
      end

      return false  -- מעביר את האירוע הלאה
    end)

    clickWatcher:start()
  end)
end

function M.getConfig()
  return loadConfig()
end

return M