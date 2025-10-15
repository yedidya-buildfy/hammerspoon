-- ~/.hammerspoon/local_voice_typer_simple.lua
-- Simple Local Voice Typer: Hold → Record → Release → Transcribe → Type
local M = {}

local isRecording = false
local recordProcess = nil
local indicatorCanvas = nil
local pulseTimer = nil
local previousWindow = nil

local ffmpegPath = "/opt/homebrew/bin/ffmpeg"
local whisperPath = os.getenv("HOME") .. "/.hammerspoon/whisper/whisper-cli"
local modelPath = os.getenv("HOME") .. "/.hammerspoon/whisper/ggml-tiny.en.bin"
local audioPath = "/tmp/local_voice_input.wav"

------------------------------------------------------------
-- Wave Indicator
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
  if not isRecording then
    hs.dockicon.show()
  end
end

local function showIndicator()
  if indicatorCanvas then
    return
  end

  previousWindow = hs.window.focusedWindow()
  hs.dockicon.hide()
  hs.timer.usleep(50000)

  local screen = hs.screen.mainScreen()
  local screenFrame = screen:frame()

  local numDots = 10
  local dotSize = 6
  local dotSpacing = 12
  local totalWidth = (numDots * dotSpacing) + 20
  local height = 40

  local x = screenFrame.x + (screenFrame.w - totalWidth) / 2
  local y = screenFrame.y + screenFrame.h - 100

  indicatorCanvas = hs.canvas.new({x = x, y = y, w = totalWidth, h = height})

  indicatorCanvas[1] = {
    type = "rectangle",
    action = "fill",
    fillColor = { red = 0.1, green = 0.1, blue = 0.1, alpha = 0.85 },
    roundedRectRadii = { xRadius = 20, yRadius = 20 }
  }

  for i = 1, numDots do
    local xPos = 10 + (i - 1) * dotSpacing
    indicatorCanvas[i + 1] = {
      type = "circle",
      action = "fill",
      center = { x = xPos, y = height / 2 },
      radius = dotSize / 2,
      fillColor = { red = 0.0, green = 0.8, blue = 1.0, alpha = 0.9 }
    }
  end

  indicatorCanvas:level(hs.canvas.windowLevels.screenSaver)
  indicatorCanvas:behavior(hs.canvas.windowBehaviors.canJoinAllSpaces)
  indicatorCanvas:clickActivating(false)
  indicatorCanvas:show()
  indicatorCanvas:bringToFront(true)

  hs.timer.doAfter(0.05, function()
    if indicatorCanvas then
      indicatorCanvas:bringToFront(true)
    end
    hs.timer.doAfter(0.05, function()
      if previousWindow and previousWindow:isVisible() then
        previousWindow:focus()
      end
    end)
  end)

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
      local sizeVariation = 1 + (math.sin((frame + i) * 0.2) * 0.3)
      local currentSize = (dotSize / 2) * sizeVariation

      indicatorCanvas[i + 1] = {
        type = "circle",
        action = "fill",
        center = { x = xPos, y = yPos },
        radius = currentSize,
        fillColor = { red = 0.0, green = 0.8, blue = 1.0, alpha = 0.9 }
      }
    end
  end)
end

------------------------------------------------------------
-- Start recording
------------------------------------------------------------
local function startRecording()
  if isRecording then
    return
  end

  print("🎤 Starting local recording...")
  showIndicator()

  os.remove(audioPath)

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
  end
end

------------------------------------------------------------
-- Stop recording and transcribe
------------------------------------------------------------
local function stopRecording()
  if not isRecording or not recordProcess then
    hideIndicator()
    return
  end

  print("🛑 Stopping recording...")

  -- Send SIGINT (Ctrl+C) to ffmpeg for clean shutdown
  local pid = recordProcess:pid()
  if pid then
    os.execute(string.format("kill -INT %d", pid))
  end

  -- Fallback: use terminate if kill didn't work
  recordProcess:terminate()
  isRecording = false

  hs.timer.doAfter(0.3, function()
    local f = io.open(audioPath, "r")
    if not f then
      print("❌ No audio file found")
      hideIndicator()
      hs.alert.show("No audio recorded")
      return
    end
    f:close()

    print("📝 Transcribing with Whisper...")

    local transcribeTask = hs.task.new(
      whisperPath,
      function(exitCode, stdOut, stdErr)
        hideIndicator()

        if exitCode == 0 and stdOut and stdOut ~= "" then
          local text = stdOut:match("%[.-%]%s*(.+)") or stdOut
          text = text:gsub("^%s+", ""):gsub("%s+$", "")

          local textLower = text:lower()
          local hallucinations = {"thank you", "thanks for watching", "bye", "goodbye", "you", "[blank_audio]"}
          local isHallucination = false
          for _, phrase in ipairs(hallucinations) do
            if textLower == phrase or textLower:match("%[blank_audio%]") then
              isHallucination = true
              break
            end
          end

          if text ~= "" and not isHallucination then
            print("📝 Typing: " .. text)

            if previousWindow and previousWindow:isVisible() then
              previousWindow:focus()
              hs.timer.usleep(50000)
            end

            local tempClipboard = hs.pasteboard.uniquePasteboard()
            hs.pasteboard.writeAllData(tempClipboard, hs.pasteboard.readAllData(nil))

            hs.pasteboard.setContents(text)
            hs.timer.usleep(20000)
            hs.eventtap.keyStroke({"cmd"}, "v")

            hs.timer.doAfter(0.1, function()
              hs.pasteboard.writeAllData(nil, hs.pasteboard.readAllData(tempClipboard))
              hs.pasteboard.deletePasteboard(tempClipboard)
            end)

            hs.timer.doAfter(0.3, function()
              hs.dockicon.show()
              if previousWindow and previousWindow:isVisible() then
                previousWindow:focus()
              end
            end)
          else
            hs.dockicon.show()
          end
        else
          print("❌ Transcription failed")
          hs.alert.show("Transcription failed")
          hs.dockicon.show()
        end
      end,
      {"-m", modelPath, "-f", audioPath, "-t", "4", "-nt"}
    )

    transcribeTask:start()
  end)
end

------------------------------------------------------------
-- Public interface
------------------------------------------------------------
function M.onKeyDown()
  if not isRecording then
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
  os.remove(audioPath)
end

return M
