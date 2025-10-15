-- ~/.hammerspoon/screen_recorder.lua
local M = {}

local isRecording = false
local recordingProcess = nil
local selectedScreenIndex = nil
local screenPickerPanel = nil
local clickWatcher = nil
local ffmpegPath = "/opt/homebrew/bin/ffmpeg"
local ffplayPath = "/opt/homebrew/bin/ffplay"
local cameraPreviewProcess = nil

local function getDesktopPath()
  return os.getenv("HOME") .. "/Desktop"
end

local function getTimestamp()
  return os.date("%Y-%m-%d-%H-%M-%S")
end

local function getOutputPath()
  local desktopPath = getDesktopPath()
  local screenRecordsPath = desktopPath .. "/screenrecords"

  -- Check if screenrecords folder exists
  local f = io.open(screenRecordsPath, "r")
  if f then
    f:close()
    -- Folder exists, save there
    return screenRecordsPath .. "/screen-recording-" .. getTimestamp() .. ".mov"
  else
    -- Folder doesn't exist, save to desktop
    return desktopPath .. "/screen-recording-" .. getTimestamp() .. ".mov"
  end
end

------------------------------------------------------------
-- Close panel helper
------------------------------------------------------------
local function closePanel()
  if screenPickerPanel then
    screenPickerPanel:delete()
    screenPickerPanel = nil
  end
  if clickWatcher then
    clickWatcher:stop()
    clickWatcher = nil
  end
  hs.dockicon.show()
end

------------------------------------------------------------
-- Build screen picker HTML
------------------------------------------------------------
local function buildScreenPickerHTML(screens)
  local screensJSON = {}
  for i, screen in ipairs(screens) do
    local name = screen:name() or ("Display " .. i)
    local frame = screen:frame()
    table.insert(screensJSON, {
      index = i,
      name = name,
      width = frame.w,
      height = frame.h
    })
  end

  local screensJSONStr = hs.json.encode(screensJSON)

  return string.format([[
<!doctype html>
<html><head><meta charset="utf-8">
<style>
html,body{margin:0;padding:0;font-family:-apple-system,Helvetica,Arial;background:#111;color:#eee;border-radius:12px;overflow:hidden}
.container{padding:20px;background:#111;border-radius:12px}
h2{color:#4a9eff;margin:0 0 20px 0;font-size:20px;font-weight:600;letter-spacing:.3px;text-align:center}
.screen-grid{display:grid;gap:12px;margin:20px 0}
.screen-item{background:#1c1c1c;padding:16px;border-radius:10px;border:2px solid #333;cursor:pointer;transition:all .2s;text-align:center}
.screen-item:hover{background:#252525;border-color:#4a9eff;transform:scale(1.02)}
.screen-name{font-weight:600;font-size:16px;margin-bottom:8px;color:#4a9eff}
.screen-info{font-size:13px;color:#999}
.buttons{display:flex;gap:10px;margin-top:20px}
button{background:#333;color:#eee;border:none;padding:10px 20px;border-radius:8px;cursor:pointer;font-size:14px;transition:background .2s;width:100%%}
button:hover{background:#444}
</style>
</head>
<body>
<div class="container">
<h2>Choose Screen to Record</h2>
<div class="screen-grid" id="screenGrid"></div>
<div class="buttons">
<button onclick="closePanel()">Cancel</button>
</div>
</div>

<script>
const screens = %s;

function renderScreens() {
  const grid = document.getElementById('screenGrid');
  screens.forEach(screen => {
    const div = document.createElement('div');
    div.className = 'screen-item';
    div.innerHTML = '<div class="screen-name">' + screen.name + '</div>' +
                    '<div class="screen-info">' + screen.width + ' × ' + screen.height + '</div>';
    div.onclick = () => selectScreen(screen.index);
    grid.appendChild(div);
  });
}

function selectScreen(index) {
  try {
    window.webkit.messageHandlers.screenRecorder.postMessage({
      action: 'selectScreen',
      screenIndex: index
    });
  } catch(e) {}
}

function closePanel() {
  try {
    window.webkit.messageHandlers.screenRecorder.postMessage({
      action: 'close'
    });
  } catch(e) {}
}

window.addEventListener('load', renderScreens);
</script>
</body></html>
]], screensJSONStr)
end

------------------------------------------------------------
-- Smart anchor near mouse
------------------------------------------------------------
local function computeSmartRect(w, h)
  local mouseAbs = hs.mouse.absolutePosition() or hs.mouse.getAbsolutePosition()
  local screen = hs.mouse.getCurrentScreen() or hs.screen.mainScreen()
  local sf = screen:fullFrame()
  local margin, offset = 8, 16

  local x = mouseAbs.x + offset
  local y = mouseAbs.y + offset

  if x + w > sf.x + sf.w - margin then
    x = mouseAbs.x - w - offset
  end
  if y + h > sf.y + sf.h - margin then
    y = mouseAbs.y - h - offset
  end

  if x < sf.x + margin then x = sf.x + margin end
  if y < sf.y + margin then y = sf.y + margin end
  if x + w > sf.x + sf.w - margin then x = sf.x + sf.w - w - margin end
  if y + h > sf.y + sf.h - margin then y = sf.y + sf.h - h - margin end

  return hs.geometry.rect(x, y, w, h), screen, {x = x, y = y}
end

------------------------------------------------------------
-- Elevate panel above full-screen
------------------------------------------------------------
local function elevatePanel(p)
  if hs.webview and hs.webview.windowBehaviors then
    pcall(function()
      local behaviors = hs.webview.windowBehaviors
      if behaviors.canJoinAllSpaces and behaviors.fullScreenAuxiliary then
        p:behavior(behaviors.canJoinAllSpaces + behaviors.fullScreenAuxiliary)
      end
    end)
  end

  pcall(function()
    if hs.drawing and hs.drawing.windowLevels and hs.drawing.windowLevels.mainMenu then
      p:level(hs.drawing.windowLevels.mainMenu)
    end
  end)

  p:bringToFront(true)
end

------------------------------------------------------------
-- Show screen picker
------------------------------------------------------------
local function showScreenPicker(callback)
  if screenPickerPanel then
    closePanel()
  end

  local screens = hs.screen.allScreens()

  if #screens == 1 then
    -- Only one screen, skip picker and start recording immediately
    callback(1)
    return
  end

  hs.dockicon.hide()
  hs.timer.usleep(50000)

  local w, h = 400, 300
  local rect, screen, tl = computeSmartRect(w, h)

  local ucc = hs.webview.usercontent.new("screenRecorder")
  ucc:setCallback(function(msg)
    if not msg or not msg.body then return end

    if msg.body.action == "selectScreen" then
      local screenIndex = msg.body.screenIndex
      closePanel()
      callback(screenIndex)
    elseif msg.body.action == "close" then
      closePanel()
    end
  end)

  screenPickerPanel = hs.webview.new(rect, ucc)
           :windowStyle({"borderless"})
           :allowTextEntry(false)
           :shadow(true)

  screenPickerPanel:html(buildScreenPickerHTML(screens))
  screenPickerPanel:topLeft({ x = tl.x, y = tl.y })
  screenPickerPanel:show()
  elevatePanel(screenPickerPanel)

  hs.timer.doAfter(0.01, function()
    if screenPickerPanel then
      screenPickerPanel:topLeft({ x = tl.x, y = tl.y })
      screenPickerPanel:bringToFront(true)
    end
  end)

  -- Click outside to close
  hs.timer.doAfter(0.1, function()
    if not screenPickerPanel then return end

    clickWatcher = hs.eventtap.new({hs.eventtap.event.types.leftMouseDown}, function(event)
      if not screenPickerPanel then
        if clickWatcher then clickWatcher:stop(); clickWatcher = nil end
        return false
      end

      local mousePos = hs.mouse.absolutePosition()
      local panelFrame = screenPickerPanel:frame()

      if mousePos.x < panelFrame.x or mousePos.x > panelFrame.x + panelFrame.w or
         mousePos.y < panelFrame.y or mousePos.y > panelFrame.y + panelFrame.h then
        closePanel()
        return false
      end

      return false
    end)

    clickWatcher:start()
  end)
end

------------------------------------------------------------
-- Elevate panel above full-screen (same as clipboard manager)
------------------------------------------------------------
local function elevatePanel(p)
  -- 1. behavior with fullScreenAuxiliary (allows entering fullscreen spaces)
  if hs.webview and hs.webview.windowBehaviors then
    pcall(function()
      local behaviors = hs.webview.windowBehaviors
      if behaviors.canJoinAllSpaces and behaviors.fullScreenAuxiliary then
        p:behavior(behaviors.canJoinAllSpaces + behaviors.fullScreenAuxiliary)
      end
    end)
  end

  -- 2. High window level (mainMenu level)
  pcall(function()
    if hs.drawing and hs.drawing.windowLevels and hs.drawing.windowLevels.mainMenu then
      p:level(hs.drawing.windowLevels.mainMenu)
    end
  end)

  -- 3. Bring to front
  p:bringToFront(true)
end

------------------------------------------------------------
-- Show camera preview with ffplay (works on desktop, not in fullscreen)
------------------------------------------------------------
local function showCameraPreview(screenIndex)
  if cameraPreviewProcess then
    return  -- Already showing
  end

  local screens = hs.screen.allScreens()
  local targetScreen = screens[screenIndex]
  if not targetScreen then return end

  local screenFrame = targetScreen:frame()

  -- Camera preview position: 20px from left, 20px from bottom
  local camSize = 200
  local camX = screenFrame.x + 20
  local camY = screenFrame.y + screenFrame.h - camSize - 20

  -- Start ffplay with circular camera feed
  local videoFilter = "crop=ih:ih,hflip,scale=" .. camSize .. ":" .. camSize

  cameraPreviewProcess = hs.task.new(ffplayPath, function(exitCode, stdOut, stdErr)
    cameraPreviewProcess = nil
  end, {
    "-f", "avfoundation",
    "-framerate", "30",
    "-video_size", "640x480",
    "-i", "0",
    "-vf", videoFilter,
    "-window_title", "Camera",
    "-noborder",
    "-alwaysontop",
    "-left", tostring(math.floor(camX)),
    "-top", tostring(math.floor(camY)),
    "-x", tostring(camSize),
    "-y", tostring(camSize)
  })

  cameraPreviewProcess:start()

  hs.alert.show("Note: Camera preview won't show in fullscreen apps", 2)
end

------------------------------------------------------------
-- Hide camera preview
------------------------------------------------------------
local function hideCameraPreview()
  if cameraPreviewProcess then
    cameraPreviewProcess:terminate()
    cameraPreviewProcess = nil
  end
end

------------------------------------------------------------
-- Check if ffmpeg is installed
------------------------------------------------------------
local function isFFmpegInstalled()
  local f = io.open(ffmpegPath, "r")
  if f then
    f:close()
    return true
  end
  return false
end

------------------------------------------------------------
-- Install ffmpeg helper
------------------------------------------------------------
local function installFFmpeg()
  hs.alert.show("Installing ffmpeg... This may take a few minutes")

  hs.task.new("/opt/homebrew/bin/brew", function(exitCode, stdOut, stdErr)
    if exitCode == 0 then
      hs.alert.show("ffmpeg installed! Press Cmd+Alt+R again to record")
    else
      hs.alert.show("Failed to install ffmpeg. Run: brew install ffmpeg")
    end
  end, {"install", "ffmpeg"}):start()
end

------------------------------------------------------------
-- Start recording using ffmpeg
------------------------------------------------------------
local function startRecording(screenIndex)
  if isRecording then
    hs.alert.show("Already recording")
    return
  end

  -- Check if ffmpeg is installed
  if not isFFmpegInstalled() then
    installFFmpeg()
    return
  end

  local screens = hs.screen.allScreens()
  if not screens[screenIndex] then
    hs.alert.show("Invalid screen selection")
    return
  end

  selectedScreenIndex = screenIndex
  local outputPath = getOutputPath()

  -- ffmpeg AVFoundation device numbers:
  -- Device [0] = FaceTime HD Camera (front camera)
  -- Device [1] = MacBook Air Microphone
  -- Device [3] = Capture screen 0 (first screen)
  -- Device [4] = Capture screen 1 (second screen)
  local screenDevice = tostring(screenIndex + 2)

  hs.alert.show("Recording screen " .. screenIndex .. " with camera...")

  -- Show camera indicator (always on top, even in fullscreen)
  showCameraPreview(screenIndex)

  -- Small delay to let indicator show
  hs.timer.usleep(300000)  -- 300ms

  -- Start ffmpeg recording (screen only - will capture camera preview as part of screen)
  recordingProcess = hs.task.new(ffmpegPath, function(exitCode, stdOut, stdErr)
    isRecording = false
    recordingProcess = nil
    selectedScreenIndex = nil

    -- Hide camera indicator when recording stops
    hideCameraPreview()

    if exitCode == 0 or exitCode == 255 then  -- 255 is normal for Ctrl+C interrupt
      hs.alert.show("Recording saved to Desktop")
    else
      hs.alert.show("Recording ended")
      if stdErr and stdErr ~= "" then
        print("ffmpeg stderr: " .. stdErr)
      end
    end
  end, {
    "-f", "avfoundation",
    "-capture_cursor", "1",
    "-capture_mouse_clicks", "1",
    "-pixel_format", "uyvy422",
    "-i", screenDevice .. ":1",  -- Screen + MacBook microphone (no separate camera input)
    "-c:v", "h264_videotoolbox",  -- Hardware encoding (faster, no filters needed)
    "-b:v", "5000k",
    "-c:a", "aac",
    "-b:a", "128k",
    "-y",
    outputPath
  })

  recordingProcess:start()
  isRecording = true

  hs.timer.doAfter(0.5, function()
    hs.alert.show("Recording... Press Cmd+Alt+R to stop")
  end)
end

------------------------------------------------------------
-- Stop recording
------------------------------------------------------------
local function stopRecording()
  if not isRecording or not recordingProcess then
    hs.alert.show("Not recording")
    return
  end

  hs.alert.show("Stopping recording...")

  -- Hide camera preview
  hideCameraPreview()

  -- Send 'q' command to ffmpeg to stop gracefully
  recordingProcess:terminate()
end

------------------------------------------------------------
-- Toggle recording
------------------------------------------------------------
function M.toggleRecording()
  if isRecording then
    stopRecording()
  else
    showScreenPicker(function(screenIndex)
      startRecording(screenIndex)
    end)
  end
end

return M
