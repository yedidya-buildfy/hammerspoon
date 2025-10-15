-- ~/.hammerspoon/clipboard_manager.lua
-- Two-column clipboard manager: Recent (left) and Pinned (right).
-- Open with: alt+Z. Navigate with arrows; Enter to paste; Esc to close.
-- Spawns by the mouse on its current screen (smart flip + clamp) and floats above full-screen apps.

local M = {}

local storePath = os.getenv("HOME") .. "/.hammerspoon/clipboard.json"
local maxRecent = 100
local store = { pinned = {}, recent = {} }
local watcher, panel, clickWatcher, keyWatcher = nil, nil, nil, nil

------------------------------------------------------------
-- Input source helpers (reliable Cmd+V regardless of layout)
------------------------------------------------------------
local ENG_IDS = { "com.apple.keylayout.ABC", "com.apple.keylayout.US" }

local function setInputSourceByList(list)
  for _, id in ipairs(list) do
    if hs.keycodes.currentSourceID() == id then return true end
    if hs.keycodes.currentSourceID(id) then return true end
  end
  return false
end

local function pasteWithCmdV()
  local prev = hs.keycodes.currentSourceID()
  setInputSourceByList(ENG_IDS)           -- temporary switch to English so 'v' is mapped
  hs.eventtap.keyStroke({"cmd"}, "v", 0)
  if prev then hs.keycodes.currentSourceID(prev) end
end

------------------------------------------------------------
-- Storage
------------------------------------------------------------
local function fileExists(path)
  local f = io.open(path, "r")
  if f then f:close() return true end
  return false
end

local function saveStore()
  local f = io.open(storePath, "w")
  if not f then return end
  f:write(hs.json.encode(store, true))
  f:close()
end

local function loadStore()
  if fileExists(storePath) then
    local f = io.open(storePath, "r"); local data = f:read("*a"); f:close()
    local ok, parsed = pcall(hs.json.decode, data)
    if ok and type(parsed) == "table" then
      store = parsed
      store.pinned = store.pinned or {}
      store.recent = store.recent or {}
    end
  end
  saveStore()
end

local function titleForText(s)
  s = (s or ""):gsub("%s+", " ")
  if #s > 60 then s = s:sub(1,57) .. "…" end
  return s ~= "" and s or "(empty)"
end

local function pushRecent(text)
  text = text or ""
  if text == "" then return end
  local last = store.recent[1] and store.recent[1].text or nil
  if last == text then return end
  table.insert(store.recent, 1, { text = text, ts = hs.timer.secondsSinceEpoch() })
  while #store.recent > maxRecent do table.remove(store.recent) end
  saveStore()
end

local function addPinned(title, text)
  if not text or text == "" then return false end
  table.insert(store.pinned, { title = title or titleForText(text), text = text })
  saveStore()
  return true
end

local function deletePinned(index)
  if index < 1 or index > #store.pinned then return false end
  table.remove(store.pinned, index)
  saveStore()
  return true
end

------------------------------------------------------------
-- HTML UI
------------------------------------------------------------
local function buildHTML()
  local pinnedJSON = hs.json.encode(store.pinned)
  local recentJSON = hs.json.encode(store.recent)
  return string.format([[
<!doctype html><html><head><meta charset="utf-8">
<style>
html,body{margin:0;padding:0;font-family:-apple-system,Helvetica,Arial;background:#111;color:#eee;border-radius:12px;overflow:hidden}
.container{display:grid;grid-template-columns:1fr 1fr;gap:12px;padding:12px;height:100vh;box-sizing:border-box;background:#111;border-radius:12px}
.column{display:flex;flex-direction:column;border:1px solid #333;border-radius:10px;overflow:hidden}
.header{background:#1c1c1c;padding:8px 10px;font-weight:600;letter-spacing:.3px;display:flex;justify-content:space-between;align-items:center}
.header-title{flex:1}
.header-actions{display:flex;gap:6px}
.header-btn{background:#333;border:none;color:#eee;padding:4px 8px;border-radius:6px;cursor:pointer;font-size:16px;line-height:1;transition:background .2s}
.header-btn:hover{background:#444}
.list{flex:1;overflow:auto;outline:none}
.item{padding:8px 10px;border-bottom:1px solid #222;cursor:pointer;display:flex;justify-content:space-between;align-items:center;gap:8px}
.item:last-child{border-bottom:none}
.item.sel{background:#2b2b2b}
.item .title{white-space:nowrap;overflow:hidden;text-overflow:ellipsis;flex:1}
.item .delete-btn{opacity:0;background:#c44;border:none;color:#fff;padding:2px 8px;border-radius:4px;cursor:pointer;font-size:12px;transition:all .2s}
.item:hover .delete-btn{opacity:1}
.delete-btn:hover{background:#e55}
.search{grid-column:1 / span 2;padding:8px 10px;background:#1c1c1c;border-radius:10px;margin-bottom:-6px;display:flex;gap:10px;align-items:center}
.search input{flex:1;background:#111;border:1px solid #333;color:#eee;padding:8px 10px;border-radius:8px}
.hint{font-size:12px;opacity:.7;direction:rtl;text-align:right;white-space:nowrap}
</style></head><body>
<div class="container">
  <div class="search">
    <input id="q" type="text" placeholder="חיפוש...">
    <div class="hint">⌥Z פתיחה • Enter הדבקה • ←→ החלף עמודה • ↑↓ ניווט</div>
  </div>
  <div class="column" id="recentCol" tabindex="0" aria-label="Recent">
    <div class="header">
      <span class="header-title">🕘 Recent</span>
      <div class="header-actions">
        <button class="header-btn" onclick="pinSelected()" title="Pin selected item">📌</button>
      </div>
    </div>
    <div class="list" id="recentList"></div>
  </div>
  <div class="column" id="pinnedCol" tabindex="0" aria-label="Pinned">
    <div class="header">
      <span class="header-title">📌 Pinned</span>
      <div class="header-actions">
        <button class="header-btn" onclick="addNewPinned()" title="Add new pinned item">+</button>
      </div>
    </div>
    <div class="list" id="pinnedList"></div>
  </div>
</div>
<script>
const pinned=%s, recent=%s;
let selCol='recent', selIdx=0, filter='';
const norm=s=>(s||'').toLowerCase();
const filtered=arr=>!filter?arr:arr.filter(it=>norm(it.text||'').includes(filter)|| (it.title&&norm(it.title).includes(filter)));
function render(){
  const r=filtered(recent), p=filtered(pinned);
  const rList=document.getElementById('recentList'), pList=document.getElementById('pinnedList');
  rList.innerHTML=''; pList.innerHTML='';
  r.forEach((it,i)=>{const el=document.createElement('div'); el.className='item'+(selCol==='recent'&&selIdx===i?' sel':'');
    el.innerHTML='<div class="title">'+((it.title||it.text||'').replace(/\s+/g,' ').slice(0,60)||'(empty)')+'</div>';
    el.onclick=()=>selectAndCommit('recent',i); rList.appendChild(el);});
  p.forEach((it,i)=>{const el=document.createElement('div'); el.className='item'+(selCol==='pinned'&&selIdx===i?' sel':'');
    el.innerHTML='<div class="title">'+((it.title||it.text||'').replace(/\s+/g,' ').slice(0,60)||'(empty)')+'</div>'+
      '<button class="delete-btn" onclick="event.stopPropagation();deletePinned('+i+')">✕</button>';
    el.onclick=()=>selectAndCommit('pinned',i); pList.appendChild(el);});
}
function clampSel(){const r=filtered(recent), p=filtered(pinned); const len=(selCol==='recent'?r.length:p.length);
  if(len===0){selIdx=0;return;} if(selIdx<0)selIdx=0; if(selIdx>len-1)selIdx=len-1;}
function move(d){selIdx+=d;clampSel();render();ensureVisible();}
function ensureVisible(){const list=document.getElementById(selCol==='recent'?'recentList':'pinnedList'); const item=list.children[selIdx];
  if(!item)return; const r=item.getBoundingClientRect(), lr=list.getBoundingClientRect();
  if(r.top<lr.top) list.scrollTop-= (lr.top-r.top+8);
  if(r.bottom>lr.bottom) list.scrollTop+= (r.bottom-lr.bottom+8);}
function switchCol(){const r=filtered(recent), p=filtered(pinned);
  if(selCol==='recent'){selCol='pinned'; if(selIdx>p.length-1) selIdx=p.length-1; if(selIdx<0) selIdx=0;}
  else{selCol='recent'; if(selIdx>r.length-1) selIdx=r.length-1; if(selIdx<0) selIdx=0;}
  render(); ensureVisible();}
function selectAndCommit(col, idx){
  selCol=col; selIdx=idx; clampSel(); render();
  const arr=(col==='recent'?filtered(recent):filtered(pinned)); const it=arr[selIdx]; if(!it) return;
  try{window.webkit.messageHandlers.clips.postMessage({action:'select', text: it.text||'', title: it.title||''});}catch(e){}}
function pinSelected(){
  try{window.webkit.messageHandlers.clips.postMessage({action:'enableTextEntry'});}catch(e){}
  const arr=filtered(recent); const it=arr[selIdx]; if(!it||selCol!=='recent') return;
  const title=prompt('שם להדבקה קבועה:', (it.title||it.text||'').slice(0,60));
  try{window.webkit.messageHandlers.clips.postMessage({action:'disableTextEntry'});}catch(e){}
  if(title===null) return;
  try{window.webkit.messageHandlers.clips.postMessage({action:'addPinned', text: it.text||'', title: title||''});}catch(e){}
}
function addNewPinned(){
  try{window.webkit.messageHandlers.clips.postMessage({action:'enableTextEntry'});}catch(e){}
  const text=prompt('הדבק טקסט:');
  if(!text){try{window.webkit.messageHandlers.clips.postMessage({action:'disableTextEntry'});}catch(e){}return;}
  const title=prompt('שם להדבקה:', text.slice(0,60));
  try{window.webkit.messageHandlers.clips.postMessage({action:'disableTextEntry'});}catch(e){}
  if(title===null) return;
  try{window.webkit.messageHandlers.clips.postMessage({action:'addPinned', text: text, title: title||text.slice(0,60)});}catch(e){}
}
function deletePinned(idx){
  const arr=filtered(pinned); const it=arr[idx]; if(!it) return;
  if(!confirm('למחוק "'+((it.title||it.text||'').slice(0,40))+'"?')) return;
  try{window.webkit.messageHandlers.clips.postMessage({action:'deletePinned', index: idx});}catch(e){}
}
document.addEventListener('keydown',e=>{
  if(e.key==='ArrowDown'){e.preventDefault();move(1);}
  else if(e.key==='ArrowUp'){e.preventDefault();move(-1);}
  else if(e.key==='ArrowLeft'||e.key==='ArrowRight'){e.preventDefault();switchCol();}
  else if(e.key==='Enter'){e.preventDefault();selectAndCommit(selCol,selIdx);}
  else if(e.key==='Escape'){e.preventDefault();try{window.webkit.messageHandlers.clips.postMessage({action:'close'});}catch(e){}}
});
const searchInput=document.getElementById('q');
searchInput.addEventListener('focus',()=>{try{window.webkit.messageHandlers.clips.postMessage({action:'enableTextEntry'});}catch(e){}});
searchInput.addEventListener('blur',()=>{try{window.webkit.messageHandlers.clips.postMessage({action:'disableTextEntry'});}catch(e){}});
searchInput.addEventListener('input',e=>{filter=norm(e.target.value||''); selIdx=0; render();});
window.addEventListener('load',()=>{render();});
</script></body></html>
]], pinnedJSON, recentJSON)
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
  if keyWatcher then
    keyWatcher:stop()
    keyWatcher = nil
  end
  if clickWatcher then
    clickWatcher:stop()
    clickWatcher = nil
  end
  if panel then
    panel:delete()
    panel = nil
  end
  hs.dockicon.show()
end

------------------------------------------------------------
-- Panel
------------------------------------------------------------
local function openPanel()
  -- סגירת חלון קיים אם פתוח
  if panel then
    closePanel()
  end

  -- שמירת החלון שבפוקוס לפני פתיחת הפאנל
  local previousWindow = hs.window.focusedWindow()

  -- CRITICAL: הסתרת dock icon לפני יצירת החלון
  -- זה הכרחי כדי שהחלון יופיע מעל Full Screen apps
  hs.dockicon.hide()

  -- המתנה קצרה לוודא שה-dock icon התחבא
  hs.timer.usleep(50000)  -- 50ms

  local w, h = 760, 520
  local rect, screen, tl = computeSmartRect(w, h)

  local ucc = hs.webview.usercontent.new("clips")
  ucc:setCallback(function(msg)
    if not msg or not msg.body then return end
    local body = msg.body
    if body.action == "select" then
      local text = body.text or ""
      if text ~= "" then
        -- Ensure focus is on the original window before pasting
        if previousWindow and previousWindow:isVisible() then
          previousWindow:focus()
        end
        -- Wait a moment for focus to settle, then paste
        hs.timer.doAfter(0.05, function()
          hs.pasteboard.setContents(text)
          pasteWithCmdV()
          -- Close panel after paste completes
          hs.timer.doAfter(0.1, function()
            closePanel()
          end)
        end)
      else
        closePanel()
      end
    elseif body.action == "close" then
      closePanel()
    elseif body.action == "addPinned" then
      local text = body.text or ""
      local title = body.title or titleForText(text)
      if addPinned(title, text) then
        -- רענון החלון עם הנתונים המעודכנים
        if panel then
          panel:html(buildHTML())
        end
      end
    elseif body.action == "deletePinned" then
      local index = body.index
      if index and deletePinned(index + 1) then  -- JS מתחיל מ-0, Lua מ-1
        -- רענון החלון עם הנתונים המעודכנים
        if panel then
          panel:html(buildHTML())
        end
      end
    elseif body.action == "enableTextEntry" then
      -- אפשר קלט טקסט כשהמשתמש לוחץ על חיפוש
      if panel then panel:allowTextEntry(true) end
    elseif body.action == "disableTextEntry" then
      -- בטל קלט טקסט כשהמשתמש יוצא מהחיפוש
      if panel then panel:allowTextEntry(false) end
    end
  end)

  panel = hs.webview.new(rect, ucc)
           :windowStyle({"borderless"})
           :allowTextEntry(false)
           :shadow(true)

  -- Load HTML first (before show)
  panel:html(buildHTML())
  
  -- Set position explicitly before showing
  panel:topLeft({ x = tl.x, y = tl.y })
  
  -- Show the panel
  panel:show()

  -- CRITICAL: elevate only AFTER show() for proper window level
  elevatePanel(panel)

  -- Double-check position after elevation (some macOS versions may reposition)
  hs.timer.doAfter(0.01, function()
    if panel then
      panel:topLeft({ x = tl.x, y = tl.y })
      panel:bringToFront(true)
    end
  end)

  -- הוספת keyboard eventtap לשליטה בפאנל בלי לגנוב פוקוס
  hs.timer.doAfter(0.05, function()
    if not panel then return end

    keyWatcher = hs.eventtap.new({hs.eventtap.event.types.keyDown}, function(event)
      if not panel then
        if keyWatcher then keyWatcher:stop(); keyWatcher = nil end
        return false
      end

      local keyCode = event:getKeyCode()
      local key = hs.keycodes.map[keyCode]
      local flags = event:getFlags()

      -- אם יש modifiers (Cmd, Ctrl, וכו'), תן לאירוע לעבור
      if flags.cmd or flags.ctrl or flags.alt or flags.shift or flags.fn then
        return false
      end

      -- חיצי ניווט
      if key == "down" then
        if panel then panel:evaluateJavaScript("move(1);") end
        return true  -- חוסם את האירוע
      elseif key == "up" then
        if panel then panel:evaluateJavaScript("move(-1);") end
        return true
      elseif key == "left" or key == "right" then
        if panel then panel:evaluateJavaScript("switchCol();") end
        return true
      elseif key == "return" then
        if panel then panel:evaluateJavaScript("selectAndCommit(selCol,selIdx);") end
        return true
      elseif key == "escape" then
        closePanel()
        return true
      end

      -- כל שאר המקשים - אל תחסום (כדי שהכתיבה תעבוד בשדה הטקסט)
      return false
    end)

    keyWatcher:start()

    -- החזרת הפוקוס לחלון הקודם אחרי שה-eventtap התחיל
    hs.timer.doAfter(0.05, function()
      if previousWindow and previousWindow:isVisible() then
        previousWindow:focus()
      end
    end)
  end)

  -- הוספת click watcher לסגירה בלחיצה מחוץ לחלון
  -- המתנה קצרה כדי שהלחיצה שפתחה את החלון לא תסגור אותו מיד
  hs.timer.doAfter(0.1, function()
    if not panel then return end

    clickWatcher = hs.eventtap.new({hs.eventtap.event.types.leftMouseDown}, function(event)
      if not panel then
        if clickWatcher then clickWatcher:stop(); clickWatcher = nil end
        return false
      end

      local mousePos = hs.mouse.absolutePosition()
      local panelFrame = panel:frame()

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

------------------------------------------------------------
-- Clipboard watcher
------------------------------------------------------------
local function startWatcher()
  if watcher then watcher:stop() end
  watcher = hs.pasteboard.watcher.new(function(newText)
    if type(newText) == "string" then pushRecent(newText) end
  end)
  watcher:start()
end

------------------------------------------------------------
-- Extra hotkey: pin current clipboard (alt+shift+Z)
------------------------------------------------------------
local function addPinnedFromClipboard()
  local text = hs.pasteboard.getContents() or ""
  if text == "" then hs.alert.show("Clipboard is empty"); return end
  local title = titleForText(text)
  local ok, dlg = pcall(function()
    return hs.dialog.textPrompt("Add Pinned", "Title for this snippet:", title, "Save", "Cancel")
  end)
  if ok and dlg and dlg.text and dlg.button == "Save" then
    title = dlg.text
  end
  if addPinned(title, text) then hs.alert.show("Pinned: " .. title) else hs.alert.show("Failed to pin") end
end

------------------------------------------------------------
-- API
------------------------------------------------------------
function M.start(hotkeyManager)
  loadStore()
  startWatcher()
  hs.hotkey.bind({"alt"}, "Z", function()
    if hotkeyManager then hotkeyManager.incrementUsage('clipboardManager') end
    openPanel()
  end)
  hs.hotkey.bind({"alt","shift"}, "Z", addPinnedFromClipboard)
end

return M