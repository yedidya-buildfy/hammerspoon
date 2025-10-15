-- Hammerspoon shortcuts
local hotkeyManager = require("hotkey_manager")
local clipMan = require("clipboard_manager")
local screenRecorder = require("screen_recorder")
local voiceTyper = require("voice_typer")
local localVoiceTyper = require("local_voice_typer_simple")

local config = hotkeyManager.getConfig()

------------------------------------------------------------
-- Language converter
------------------------------------------------------------
local ENG_IDS = { "com.apple.keylayout.ABC", "com.apple.keylayout.US" }
local HEB_IDS = { "com.apple.keylayout.Hebrew" }

local function isIn(list, val)
  for _, v in ipairs(list) do if v == val then return true end end
  return false
end

local function setInputSourceByList(list)
  for _, id in ipairs(list) do
    if hs.keycodes.currentSourceID() == id then return true end
    if hs.keycodes.currentSourceID(id) then return true end
  end
  return false
end

local function switchToEnglish() setInputSourceByList(ENG_IDS) end
local function switchToHebrew() setInputSourceByList(HEB_IDS) end

local function isEnglish(text)
  local eng, heb = 0, 0
  for _, cp in utf8.codes(text) do
    if (cp >= 0x41 and cp <= 0x5A) or (cp >= 0x61 and cp <= 0x7A) then
      eng = eng + 1
    elseif (cp >= 0x05D0 and cp <= 0x05EA) or cp == utf8.codepoint("ם") or
           cp == utf8.codepoint("ן") or cp == utf8.codepoint("ף") or
           cp == utf8.codepoint("ץ") or cp == utf8.codepoint("ך") then
      heb = heb + 1
    end
  end
  return eng > heb
end

local engToHeb = {
  a="ש", b="נ", c="ב", d="ג", e="ק", f="כ", g="ע", h="י", i="ן", j="ח",
  k="ל", l="ך", m="צ", n="מ", o="ם", p="פ", q="/", r="ר", s="ד", t="א",
  u="ו", v="ה", w="'", x="ס", y="ט", z="ז",
  [","]="ת", ["."]="ץ", ["/"]=".", [";"]="ף", ["["]="]",
  ["]"]="[", ["`"]=";", ["-"]="-", ["="]="=", [" "]=" "
}

local hebToEng = {
  ["ש"]="a", ["נ"]="b", ["ב"]="c", ["ג"]="d", ["ק"]="e", ["כ"]="f", ["ע"]="g", ["י"]="h", ["ן"]="i",
  ["ח"]="j", ["ל"]="k", ["ך"]="l", ["צ"]="m", ["מ"]="n", ["ם"]="o", ["פ"]="p", ["/"]="q", ["ר"]="r",
  ["ד"]="s", ["א"]="t", ["ו"]="u", ["ה"]="v", ["'"]="w", ["ס"]="x", ["ט"]="y", ["ז"]="z",
  ["ת"]=",", ["ץ"]=".", ["."]="/", ["ף"]=";", ["]"]="[", ["["]="]", [";"]="`",
  ["-"]="-", ["="]="=", [" "]=" "
}

local function convertText(text, fromEnglish)
  local out = {}
  for _, cp in utf8.codes(text) do
    local ch = utf8.char(cp)
    if fromEnglish then
      table.insert(out, engToHeb[ch:lower()] or ch)
    else
      table.insert(out, hebToEng[ch] or ch)
    end
  end
  return table.concat(out)
end

local function copySelectionStrict()
  local prev = hs.pasteboard.getContents()
  hs.pasteboard.setContents("")
  hs.eventtap.keyStroke({"cmd"}, "c", 0)
  hs.timer.usleep(150000)
  local grabbed = hs.pasteboard.getContents() or ""
  return grabbed, grabbed ~= "", prev
end

local function pasteStringWithRestore(s, prevClipboard)
  hs.pasteboard.setContents(s)
  hs.eventtap.keyStroke({"cmd"}, "v", 0)
  hs.timer.usleep(120000)
  hs.pasteboard.setContents(prevClipboard or "")
end

hs.hotkey.bind(config.convertLanguage.mods, config.convertLanguage.key, function()
  hotkeyManager.incrementUsage('convertLanguage')

  local txt, hadSelection, prev = copySelectionStrict()

  if not hadSelection then
    local curr = hs.keycodes.currentSourceID()
    if isIn(ENG_IDS, curr) then switchToHebrew()
    elseif isIn(HEB_IDS, curr) then switchToEnglish()
    else switchToEnglish() end
    hs.pasteboard.setContents(prev or "")
    return
  end

  local fromEng = isEnglish(txt)
  local converted = convertText(txt, fromEng)
  pasteStringWithRestore(converted, prev)

  hs.timer.usleep(80000)
  if fromEng then switchToHebrew() else switchToEnglish() end
end)

hs.hotkey.bind({"cmd","alt"}, "H", function()
  hotkeyManager.openManager()
end)

clipMan.start(hotkeyManager)

hs.hotkey.bind(config.screenRecorder.mods, config.screenRecorder.key, function()
  hotkeyManager.incrementUsage('screenRecorder')
  screenRecorder.toggleRecording()
end)

-- Voice Typer - English (Alt+W)
hs.hotkey.bind(config.voiceTyper.mods, config.voiceTyper.key,
  function()
    hotkeyManager.incrementUsage('voiceTyper')
    voiceTyper.onKeyDown("en")
  end,
  function()
    voiceTyper.onKeyUp()
  end
)

-- Voice Typer - Hebrew (Alt+Q)
hs.hotkey.bind({"alt"}, "Q",
  function()
    hotkeyManager.incrementUsage('voiceTyperHebrew')
    voiceTyper.onKeyDown("he")
  end,
  function()
    voiceTyper.onKeyUp()
  end
)

-- Local Voice Typer - Real-time (Alt+S) - Hold to record
hs.hotkey.bind(config.localVoiceTyper.mods, config.localVoiceTyper.key,
  function()
    hotkeyManager.incrementUsage('localVoiceTyper')
    localVoiceTyper.onKeyDown()
  end,
  function()
    localVoiceTyper.onKeyUp()
  end
)

-- Cleanup on reload/exit
hs.shutdownCallback = function()
  print("🧹 Hammerspoon shutting down - cleaning up...")
  voiceTyper.cleanup()
  localVoiceTyper.cleanup()
end

hs.alert.show("✓ קיצורי דרך נטענו")
