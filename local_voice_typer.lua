-- ~/.hammerspoon/local_voice_typer.lua
-- Hold-to-Record Voice Typer: Hold → Record → Process chunks → Type in real-time
local M = {}

-- Simple state flags (matching API version exactly)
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
-- Initialization: Clean up any orphaned processes
------------------------------------------------------------
os.execute("pkill -f 'ffmpeg.*local_voice_input' 2>/dev/null")
os.remove(audioPath)
print("🔧 Local voice typer initialized")

------------------------------------------------------------
-- Wave Indicator (same as API version)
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
end


local function showIndicator(text)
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

  indicatorCanvas = hs.canvas.new({
    x = x,
    y = y,
    w = totalWidth,
    h = height
  })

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
      fillColor = { red = 0.0, green = 0.8, blue = 1.0, alpha = 0.9 }  -- Blue for local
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
-- Transcribe chunk with prompt context
------------------------------------------------------------
local function transcribeChunk(audioPath, callback)
  -- Build prompt from history for better punctuation and context
  local prompt = ""
  if transcriptHistory ~= "" then
    -- Keep only last MAX_HISTORY_WORDS words
    local words = {}
    for word in transcriptHistory:gmatch("%S+") do
      table.insert(words, word)
    end

    local startIdx = math.max(1, #words - MAX_HISTORY_WORDS + 1)
    local historyWords = {}
    for i = startIdx, #words do
      table.insert(historyWords, words[i])
    end

    prompt = table.concat(historyWords, " ")
  end

  -- Build whisper command with prompt
  local args = {
    "-m", modelPath,
    "-f", audioPath,
    "-t", "4",  -- 4 threads
    "-nt",  -- No timestamps
  }

  if prompt ~= "" then
    table.insert(args, "--prompt")
    table.insert(args, prompt)
  end

  local transcribeTask = hs.task.new(
    whisperPath,
    function(exitCode, stdOut, stdErr)
      if exitCode == 0 and stdOut and stdOut ~= "" then
        -- Clean up the output
        local text = stdOut:match("%[.-%]%s*(.+)") or stdOut
        text = text:gsub("^%s+", ""):gsub("%s+$", "")

        -- Filter out common hallucinations and [BLANK_AUDIO]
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
          callback(text)
        end
      end
    end,
    args
  )

  transcribeTask:start()
end

------------------------------------------------------------
-- Type transcribed text
------------------------------------------------------------
local function typeText(text)
  print("📝 Typing: " .. text)

  -- Ensure focus is on the original window before typing
  if previousWindow and previousWindow:isVisible() then
    previousWindow:focus()
    hs.timer.usleep(100000)  -- 100ms for reliable focus
  end

  -- Use clipboard method for reliability
  local tempClipboard = hs.pasteboard.uniquePasteboard()
  hs.pasteboard.writeAllData(tempClipboard, hs.pasteboard.readAllData(nil))

  -- Add space if there's existing history
  local textToType = text
  if transcriptHistory ~= "" then
    textToType = " " .. textToType
  end

  hs.pasteboard.setContents(textToType)
  hs.timer.usleep(30000)  -- 30ms for clipboard reliability
  hs.eventtap.keyStroke({"cmd"}, "v")

  -- Restore clipboard (but don't restore focus here - do it at the end)
  hs.timer.doAfter(0.1, function()
    hs.pasteboard.writeAllData(nil, hs.pasteboard.readAllData(tempClipboard))
    hs.pasteboard.deletePasteboard(tempClipboard)
  end)

  -- Update history
  transcriptHistory = transcriptHistory .. textToType

  -- Decrement pending chunks counter
  pendingChunks = pendingChunks - 1

  -- If all chunks processed and we're done, restore focus
  if pendingChunks == 0 and isProcessing then
    hs.timer.doAfter(0.2, function()
      finalCleanupAndRestore()
    end)
  end
end

------------------------------------------------------------
-- Process a specific chunk (can be called during or after recording)
------------------------------------------------------------
local function processSpecificChunk(chunkNum)
  -- Don't process the same chunk twice
  if processedChunks[chunkNum] then
    print("⚠️ Chunk " .. chunkNum .. " already processed, skipping")
    return
  end

  local chunkPath = audioChunkPath .. "_" .. chunkNum .. ".wav"

  -- Check if chunk exists
  local f = io.open(chunkPath, "r")
  if not f then
    print("⚠️ Chunk " .. chunkNum .. " not found: " .. chunkPath)
    return
  end
  f:close()

  print("📝 Processing chunk " .. chunkNum .. "/" .. totalChunksExpected)

  -- Mark as processed
  processedChunks[chunkNum] = true

  -- Increment pending chunks
  pendingChunks = pendingChunks + 1

  -- Transcribe this chunk
  transcribeChunk(chunkPath, function(text)
    typeText(text)

    -- Clean up chunk file
    os.remove(chunkPath)
  end)
end

------------------------------------------------------------
-- Process audio chunks in real-time (timer callback)
------------------------------------------------------------
local function processChunk()
  if not isRecording then
    -- Don't start new chunks if recording stopped, but let existing ones finish
    return
  end

  chunkIndex = chunkIndex + 1
  local currentChunkPath = audioChunkPath .. "_" .. chunkIndex .. ".wav"

  -- Stop current recording process to close the file
  if recordProcess then
    recordProcess:terminate()
    recordProcess = nil
  end

  -- Give ffmpeg time to flush the file
  hs.timer.doAfter(0.2, function()
    -- Check if chunk exists
    local f = io.open(currentChunkPath, "r")
    if f then
      f:close()
      -- Process this chunk
      processSpecificChunk(chunkIndex)
    else
      print("⚠️ Chunk " .. chunkIndex .. " not created")
    end

    -- Start recording next chunk ONLY if still recording
    if isRecording then
      local nextChunkPath = audioChunkPath .. "_" .. (chunkIndex + 1) .. ".wav"
      recordProcess = hs.task.new(
        ffmpegPath,
        function(exitCode, stdOut, stdErr)
          recordProcess = nil
        end,
        {"-f", "avfoundation", "-i", ":1", "-ar", "16000", "-ac", "1", "-y", nextChunkPath}
      )
      recordProcess:start()
    end
  end)
end

------------------------------------------------------------
-- Start real-time recording
------------------------------------------------------------
local function startRecording()
  if isRecording then
    print("⚠️ Already recording")
    return
  end

  print("🎤 Starting real-time local transcription...")
  showIndicator("Recording...")

  isRecording = true
  chunkIndex = 0
  transcriptHistory = ""
  pendingChunks = 0
  recordingStartTime = hs.timer.secondsSinceEpoch()
  totalChunksExpected = 0
  processedChunks = {}

  -- Start recording first chunk
  local firstChunkPath = audioChunkPath .. "_1.wav"
  recordProcess = hs.task.new(
    ffmpegPath,
    function(exitCode, stdOut, stdErr)
      print("ffmpeg exited with code: " .. exitCode)
      recordProcess = nil
    end,
    {"-f", "avfoundation", "-i", ":1", "-ar", "16000", "-ac", "1", "-y", firstChunkPath}
  )

  local started = recordProcess:start()
  if started then
    print("✅ Recording started")

    -- Process chunks every CHUNK_DURATION seconds
    chunkTimer = hs.timer.doEvery(CHUNK_DURATION, processChunk)
  else
    print("❌ Failed to start recording")
    isRecording = false
    hideIndicator()
  end
end

------------------------------------------------------------
-- Stop recording and process final chunk
------------------------------------------------------------
local function stopRecording()
  if not isRecording then
    print("⚠️ Not recording")
    return
  end

  print("🛑 Stopping real-time transcription...")

  -- Calculate recording duration and total chunks needed
  local recordingEndTime = hs.timer.secondsSinceEpoch()
  local totalDuration = recordingEndTime - recordingStartTime
  totalChunksExpected = math.ceil(totalDuration / CHUNK_DURATION)

  print("📊 Recording duration: " .. string.format("%.1f", totalDuration) .. "s, expecting " .. totalChunksExpected .. " chunks")

  isRecording = false
  isProcessing = true

  -- Hide indicator immediately when user releases key
  hideIndicator()

  -- Stop chunk timer immediately
  if chunkTimer then
    chunkTimer:stop()
    chunkTimer = nil
  end

  -- Terminate current recording to close the current chunk file
  if recordProcess then
    recordProcess:terminate()
    recordProcess = nil
  end

  -- Wait for final chunk file to be written
  hs.timer.doAfter(0.3, function()
    -- Process the final chunk (the one that was recording when we stopped)
    local finalChunkNum = chunkIndex + 1
    local finalChunkPath = audioChunkPath .. "_" .. finalChunkNum .. ".wav"

    local f = io.open(finalChunkPath, "r")
    if f then
      f:close()
      print("📝 Processing final chunk: " .. finalChunkNum)
      processSpecificChunk(finalChunkNum)
    else
      print("⚠️ Final chunk not found: " .. finalChunkPath)
    end

    -- Also check for any other unprocessed chunks
    for i = 1, totalChunksExpected do
      if not processedChunks[i] and i ~= finalChunkNum then
        local chunkPath = audioChunkPath .. "_" .. i .. ".wav"
        local cf = io.open(chunkPath, "r")
        if cf then
          cf:close()
          print("⏳ Processing missed chunk " .. i)
          processSpecificChunk(i)
        end
      end
    end

    -- If no chunks pending, cleanup immediately
    if pendingChunks == 0 then
      print("✅ No pending chunks, cleaning up")
      finalCleanupAndRestore()
    else
      print("⏳ Waiting for " .. pendingChunks .. " chunks to finish transcribing")
    end
  end)
end

------------------------------------------------------------
-- Public interface (matching API version)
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
  print("🧹 Cleaning up local voice typer...")

  -- Stop any running recording process
  if recordProcess then
    local pid = recordProcess:pid()
    if pid then
      os.execute("kill -9 " .. pid)  -- Force kill
      print("🔫 Killed ffmpeg process: " .. pid)
    end
    recordProcess:terminate()
    recordProcess = nil
  end

  -- Kill any orphaned ffmpeg processes recording to our temp files
  os.execute("pkill -f 'ffmpeg.*voice_chunk'")

  -- Stop chunk timer
  if chunkTimer then
    chunkTimer:stop()
    chunkTimer = nil
  end

  -- Stop pulse timer
  if pulseTimer then
    pulseTimer:stop()
    pulseTimer = nil
  end

  -- Hide indicator and restore UI
  hideIndicator()
  hs.dockicon.show()

  -- Reset state flags
  isRecording = false
  isProcessing = false
  pendingChunks = 0
  chunkIndex = 0

  -- Clean up chunk files
  os.execute("rm -f /tmp/voice_chunk_*.wav")

  print("✅ Local voice typer cleanup complete")
end

return M
