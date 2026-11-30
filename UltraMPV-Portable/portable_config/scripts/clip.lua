-- ========================================================
-- UltraMPV Clipping Script v2.33.0 - BEST Real Human 4K/60
-- Author: Trevor Morin | Superklok Labs ➔ superklok.com
-- ========================================================

local recording = false
local start_time = 0
local live_timer = nil

-- Global tracking for active clipping context status
local clip_type = "Lossless"
local record_start_wall = 0

function update_live_osd()
    local elapsed = mp.get_time() - record_start_wall
    mp.osd_message(string.format("⏺️ Recording %s Clip... (%.1fs)", clip_type, elapsed), 1.1)
end

function toggle_record()
    local path = mp.get_property("path")
    if not path then
        mp.osd_message("❌ No media playing")
        return
    end

    -- Strictly blocks web streams from using this script, local file clipping ONLY
    if path:find("^http://") or path:find("^https://") or path:find("^rtmp://") then
        mp.osd_message("❌ Local file clipping ONLY!")
        return
    end

    if not recording then
        -- =========================================================================
        -- Start local file cutting checkpoint
        -- =========================================================================
        recording = true
        start_time = mp.get_property_number("time-pos", 0)
        record_start_wall = mp.get_time()

        -- Pre-determine video format type to inject into live notifications
        local ext = path:match("^.+(%..+)$") or ".mp4"
        local lower_ext = ext:lower()
        if lower_ext == ".wmv" or lower_ext == ".asf" or lower_ext == ".avi" or lower_ext == ".flv" then
            clip_type = "Legacy"
        else
            clip_type = "Lossless"
        end

        -- Initialize a recording indicator with a time counter
        live_timer = mp.add_periodic_timer(0.1, update_live_osd)
        update_live_osd()
    else
        -- =========================================================================
        -- Calculate length and spin up background FFmpeg sub-thread
        -- =========================================================================
        recording = false
        
        -- Instantly disable the live notification timer loop
        if live_timer then
            live_timer:kill()
            live_timer = nil
        end
        
        local end_time = mp.get_property_number("time-pos", 0)
        local duration = end_time - start_time
        
        if duration <= 0 then
            mp.osd_message("❌ Error: Invalid clip duration", 2)
            return
        end
        
        -- '~~/' resolves directly to portable_config, use native expand-path to fix windows slashes
        local config_dir = mp.command_native({"expand-path", "~~/"})
        local output_dir = config_dir .. "/clips"
        
        -- Safe cross-platform folder creation
        os.execute('mkdir "' .. output_dir .. '" 2>nul')
        
        -- Calculate the parent directory tree correctly without breaking paths
        local root_dir = config_dir:match("(.*[/\\])[^/\\]+[/\\]?$") or config_dir
        local ffmpeg_path = root_dir .. "ffmpeg.exe"

        -- Extract the file extension from the source path, defaulting to mp4 if none found
        local ext = path:match("^.+(%..+)$") or ".mp4"
        local lower_ext = ext:lower()
        
        -- Default output path and standard lossless stream copying arguments
        local output = output_dir .. "/UltraMPV_Lossless_Clip_" .. os.time() .. lower_ext
        local ffmpeg_args = {
            ffmpeg_path, "-y", 
            "-ss", tostring(start_time), 
            "-i", path, 
            "-t", tostring(duration), 
            "-c", "copy", 
            "-avoid_negative_ts", "make_zero", 
            output
        }

        -- =========================================================================
        -- Intelligent Clipping Fallback Logic
        -- Legacy format clips break or freeze due to sparse keyframes.
        -- Transcode these formats to pristine MP4, and maintain zero-drift.
        -- =========================================================================
        if lower_ext == ".wmv" or lower_ext == ".asf" or lower_ext == ".avi" or lower_ext == ".flv" then
            output = output_dir .. "/UltraMPV_Legacy_Clip_" .. os.time() .. ".mp4"
            ffmpeg_args = {
                ffmpeg_path, "-y",
                "-ss", tostring(start_time),
                "-i", path,
                "-t", tostring(duration),
                "-c:v", "libx264",
                "-preset", "superfast",
                "-crf", "18",         -- Visually lossless quality threshold
                "-c:a", "aac",
                "-b:a", "192k",
                "-avoid_negative_ts", "make_zero",
                output
            }
        end

        -- Initialize a processing indicator with a time counter
        local process_start = mp.get_time()
        local processing_timer
        
        processing_timer = mp.add_periodic_timer(0.1, function()
            local p_elapsed = mp.get_time() - process_start
            mp.osd_message(string.format("⏳ Processing %s Clip... (%.1fs)", clip_type, p_elapsed), 0.2)
        end)

        -- Subprocess with precise arguments array to handle the process space flawlessly
        mp.command_native_async({
            name = "subprocess",
            playback_only = false,
            capture_stdout = true,
            capture_stderr = true,
            args = ffmpeg_args
        }, function(success, result, error)
            -- Disable processing screen loop immediately upon sub-thread exit handshake
            if processing_timer then
                processing_timer:kill()
                processing_timer = nil
            end

            -- Format the clip duration length string for the final confirmation message
            local duration_string = string.format("%.2fs", duration)

            -- Evaluates the precise OS process exit codes
            if success and result and result.status == 0 then
                mp.osd_message("🎬 Local Clip Saved! (" .. duration_string .. ")", 3)
            else
                mp.osd_message("❌ Recording Failed", 3)
            end
        end)
    end
end

mp.add_key_binding(nil, "clip_toggle", toggle_record)