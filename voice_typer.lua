-- ~/.hammerspoon/voice_typer.lua
-- Simple Voice Typer: Record → Upload → Transcribe → Type
local M = {}

local isRecording = false
local recordProcess = nil
local audioMonitorProcess = nil
local indicatorCanvas = nil
local pulseTimer = nil
local currentAudioLevel = 0
local currentLanguage = "en"  -- Default language (en or he)
local previousWindow = nil  -- Store focused window before showing indicator

local ffmpegPath = "/opt/homebrew/bin/ffmpeg"
local python3Path = "/opt/homebrew/bin/python3"
local scriptPath = os.getenv("HOME") .. "/.hammerspoon/voice_typer.py"
local audioMonitorScript = os.getenv("HOME") .. "/.hammerspoon/audio_level_monitor.py"
local configPath = os.getenv("HOME") .. "/.hammerspoon/voice_typer_config.json"
local audioPath = "/tmp/voice_input.wav"

-- Load environment variables from .env file
local function loadEnv()
  local envPath = os.getenv("HOME") .. "/.hammerspoon/.env"
  local f = io.open(envPath, "r")
  if f then
    for line in f:lines() do
      local key, value = line:match("^([^=]+)=(.+)$")
      if key and value then
        os.setenv(key, value)
      end
    end
    f:close()
  end
end

-- Load .env on module load
loadEnv()

------------------------------------------------------------
-- Minimal Wave Visualization Indicator
------------------------------------------------------------
local function hideIndicator()
  if pulseTimer then
    pulseTimer:stop()
    pulseTimer = nil
  end
  if indicatorCanvas then
    indicatorCanvas:delete()
    indicatorCanvas = nil
  end
  -- Restore dock icon (but don't steal focus)
  if not isRecording then
    hs.dockicon.show()
  end
end

local function showIndicator(text)
  if indicatorCanvas then
    return
  end

  -- Save the focused window BEFORE hiding dock icon (critical for focus restoration)
  previousWindow = hs.window.focusedWindow()

  -- CRITICAL: Hide dock icon to appear above fullscreen apps
  hs.dockicon.hide()
  hs.timer.usleep(50000)  -- 50ms wait

  local screen = hs.screen.mainScreen()
  local screenFrame = screen:frame()

  local numDots = 10
  local dotSize = 6
  local dotSpacing = 12
  local totalWidth = (numDots * dotSpacing) + 20
  local height = 40

  local x = screenFrame.x + (screenFrame.w - totalWidth) / 2
  local y = screenFrame.y + screenFrame.h - 100

  indicatorCanvas = hs.canvas.new({
    x = x,
    y = y,
    w = totalWidth,
    h = height
  })

  -- Background with blur effect
  indicatorCanvas[1] = {
    type = "rectangle",
    action = "fill",
    fillColor = { red = 0.1, green = 0.1, blue = 0.1, alpha = 0.85 },
    roundedRectRadii = { xRadius = 20, yRadius = 20 }
  }

  -- Create animated wave dots
  local barHeights = {}
  for i = 1, numDots do
    barHeights[i] = math.random(8, 20)
    local xPos = 10 + (i - 1) * dotSpacing
    indicatorCanvas[i + 1] = {
      type = "circle",
      action = "fill",
      center = { x = xPos, y = height / 2 },
      radius = dotSize / 2,
      fillColor = { red = 1.0, green = 1.0, blue = 1.0, alpha = 0.9 }
    }
  end

  -- Set highest window level and behavior to appear above fullscreen apps
  indicatorCanvas:level(hs.canvas.windowLevels.screenSaver)
  indicatorCanvas:behavior(hs.canvas.windowBehaviors.canJoinAllSpaces)

  -- Prevent canvas from stealing focus (like clipboard manager)
  indicatorCanvas:clickActivating(false)

  indicatorCanvas:show()

  -- CRITICAL: Bring to front above everything (including fullscreen)
  indicatorCanvas:bringToFront(true)

  -- Restore focus after indicator is shown (matching clipboard timing)
  hs.timer.doAfter(0.05, function()
    if indicatorCanvas then
      indicatorCanvas:bringToFront(true)
    end

    -- Restore focus to original window (critical delay)
    hs.timer.doAfter(0.05, function()
      if previousWindow and previousWindow:isVisible() then
        previousWindow:focus()
      end
    end)
  end)

  -- Animate wave (smooth continuous motion)
  local frame = 0
  pulseTimer = hs.timer.doEvery(0.08, function()
    if not indicatorCanvas then
      return false
    end

    frame = frame + 1

    for i = 1, numDots do
      local xPos = 10 + (i - 1) * dotSpacing
      local wave = math.sin((frame + i * 2) * 0.3) * 4
      local yPos = (height / 2) + wave

      -- Randomize size slightly for organic feel
      local sizeVariation = 1 + (math.sin((frame + i) * 0.2) * 0.3)
      local currentSize = (dotSize / 2) * sizeVariation

      indicatorCanvas[i + 1] = {
        type = "circle",
        action = "fill",
        center = { x = xPos, y = yPos },
        radius = currentSize,
        fillColor = { red = 1.0, green = 1.0, blue = 1.0, alpha = 0.9 }
      }
    end
  end)
end

------------------------------------------------------------
-- Check prerequisites
------------------------------------------------------------
local function checkPrerequisites()
  local f = io.open(scriptPath, "r")
  if not f then
    hs.alert.show("voice_typer.py not found")
    return false
  end
  f:close()

  f = io.open(configPath, "r")
  if not f then
    hs.alert.show("Config not found")
    return false
  end
  f:close()

  return true
end

------------------------------------------------------------
-- Start recording
------------------------------------------------------------
local function startRecording()
  if isRecording then
    print("⚠️ Already recording")
    return
  end

  if not checkPrerequisites() then
    return
  end

  print("🎤 Starting recording...")
  showIndicator("Recording...")

  -- Clean up old audio file
  os.remove(audioPath)

  -- Record audio: ffmpeg -f avfoundation -i ":1" -ar 16000 -ac 1 -y /tmp/voice_input.wav
  recordProcess = hs.task.new(
    ffmpegPath,
    function(exitCode, stdOut, stdErr)
      recordProcess = nil
      if exitCode == 0 or exitCode == 255 then
        print("✅ Recording saved to " .. audioPath)
      else
        print("❌ Recording failed: " .. (stdErr or "unknown error"))
        hideIndicator()
        hs.alert.show("Recording failed")
      end
    end,
    {"-f", "avfoundation", "-i", ":1", "-ar", "16000", "-ac", "1", "-y", audioPath}
  )

  local started = recordProcess:start()
  if started then
    isRecording = true
    print("✅ Recording started")
  else
    print("❌ Failed to start recording")
    hideIndicator()
    recordProcess = nil
    if audioMonitorProcess then
      audioMonitorProcess:terminate()
      audioMonitorProcess = nil
    end
  end
end

------------------------------------------------------------
-- Stop recording and transcribe
------------------------------------------------------------
local function stopRecording()
  if not isRecording or not recordProcess then
    print("⚠️ Not recording")
    hideIndicator()
    return
  end

  print("🛑 Stopping recording...")
  showIndicator("Processing...")

  -- Stop ffmpeg
  recordProcess:terminate()
  isRecording = false

  -- Wait a moment for file to be written
  hs.timer.doAfter(0.3, function()
    -- Check if audio file exists
    local f = io.open(audioPath, "r")
    if not f then
      print("❌ No audio file found")
      hideIndicator()
      hs.alert.show("No audio recorded")
      return
    end
    f:close()

    print("📤 Uploading to AssemblyAI...")

    -- Run Python transcription
    local transcribeTask = hs.task.new(
      python3Path,
      function(exitCode, stdOut, stdErr)
        hideIndicator()

        if exitCode == 0 then
          print("✅ Transcription complete")
        else
          print("❌ Transcription failed: " .. (stdErr or "unknown error"))
          hs.alert.show("Transcription failed")
        end
      end,
      function(task, stdOut, stdErr)
        if stdOut then
          local msgType, msgData = stdOut:match("^(%w+)|(.*)$")

          if msgType == "PROCESSING" then
            print("⏳ " .. (msgData or "Processing..."))
          elseif msgType == "TRANSCRIPT" then
            print("📝 Typing: " .. msgData)

            -- Restore focus to original window BEFORE typing
            if previousWindow and previousWindow:isVisible() then
              previousWindow:focus()
              hs.timer.usleep(50000)  -- 50ms - ensure focus is set
            end

            -- Use clipboard method for reliable long text pasting
            -- Save current clipboard
            local tempClipboard = hs.pasteboard.uniquePasteboard()
            hs.pasteboard.writeAllData(tempClipboard, hs.pasteboard.readAllData(nil))

            -- Put transcribed text in clipboard and paste
            hs.pasteboard.setContents(msgData)
            hs.timer.usleep(20000)  -- 20ms - ensure clipboard is set
            hs.eventtap.keyStroke({"cmd"}, "v")

            -- Restore original clipboard after short delay
            hs.timer.doAfter(0.1, function()
              hs.pasteboard.writeAllData(nil, hs.pasteboard.readAllData(tempClipboard))
              hs.pasteboard.deletePasteboard(tempClipboard)
            end)

            -- Hide indicator AFTER typing completes
            hs.timer.doAfter(0.3, function()
              hideIndicator()
              -- Restore focus one more time after hiding
              if previousWindow and previousWindow:isVisible() then
                previousWindow:focus()
              end
            end)
          elseif msgType == "ERROR" then
            print("❌ Error: " .. (msgData or "unknown"))
            hs.alert.show("Transcription error")
            hideIndicator()
          end
        end

        if stdErr and stdErr ~= "" then
          print("Transcription stderr: " .. stdErr)
        end

        return true
      end,
      {scriptPath, configPath, audioPath, currentLanguage}
    )

    transcribeTask:start()
  end)
end

------------------------------------------------------------
-- Public interface
------------------------------------------------------------
function M.onKeyDown(language)
  if not isRecording then
    currentLanguage = language or "en"
    startRecording()
  end
end

function M.onKeyUp()
  if isRecording then
    stopRecording()
  end
end

function M.isRecording()
  return isRecording
end

function M.cleanup()
  if recordProcess then
    recordProcess:terminate()
    recordProcess = nil
  end
  isRecording = false
  hideIndicator()
end

return M
