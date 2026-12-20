-- ╔══════════════════════════════════════════════════════╗
-- ║   Note Splashes (Player & Opponent) — RGB + Pixel    ║
-- ║   Psych Engine 0.6.3  [v6]                           ║
-- ║   Universe Engine 0.5.5	                          ║
-- ║   By Mr YMR (@ymrgame2009)				              ║
-- ╚══════════════════════════════════════════════════════╝

-- ==================== SETTINGS (edit these) ====================
local DEBUG = false         -- set back to true if you ever need to diagnose something
local RATING_MODE = 'sick'  -- 'sick' = engine real behavior | 'good' = sick+good | 'all' = every hit
local TXT_NAME_OVERRIDE = '' -- '' = auto (txt named like the skin). Set e.g. 'noteSplashes-nRGB' to force ONE txt for every splash
local OFFSET_PLUS_TEN = false -- true = add the engine's classic +10 on top of the txt offsets
local forcePixelSplash = false
local usePixelTextureFallback = true
local pixelSplashSize = 3
-- ===============================================================

-- direction 0..3 -> color word used by splash xml names
local COLOR_NAMES = { 'purple', 'blue', 'green', 'red' }

local pixelStages = {
    school = true, idk = true, block = true,
    missingblock = true, undertale = true
}

local DEFAULT_FPS = 24
local HARD_KILL_FRAMES = 300 -- ~5s at 60fps, pure-Lua failsafe (not a timer)

local useRGB = false
local isPixelStage = false
local txtCache = {}        -- texture -> {fps, offsets[1..8]}
local counter = 0
local activeSplashes = {} -- tag -> {life = n}

-- call an engine function without letting one error kill this script - somehow lol
local function try(fn, ...)
    local ok, res = pcall(fn, ...)
    if ok then return res end
    return nil
end

-- getRandomInt with math.random fallback
local function rnd(min, max)
    local r = try(getRandomInt, min, max)
    if r == nil then r = math.random(min, max) end
    return r
end

-- ============ V6 IMAGE SYSTEM ============
local function detectPixelStage()
    local pixel = try(getPropertyFromClass, 'states.PlayState', 'isPixelStage')
    if pixel == nil then pixel = try(getPropertyFromClass, 'PlayState', 'isPixelStage') end
    if pixel == nil then pixel = try(getPropertyFromClass, 'states.PlayState', 'stageData.isPixelStage') end
    if pixel == nil then pixel = try(getPropertyFromClass, 'PlayState', 'stageData.isPixelStage') end
    if pixel == nil then pixel = try(getProperty, 'isPixelStage') end
    if pixel == nil then pixel = try(getProperty, 'stageData.isPixelStage') end

    if forcePixelSplash or pixel == true or pixel == 'true' then
        return true
    end

    local stage = try(getPropertyFromClass, 'states.PlayState', 'curStage')
    if stage == nil then stage = try(getPropertyFromClass, 'PlayState', 'curStage') end
    if stage == nil then stage = try(getProperty, 'curStage') end
    if stage == nil then stage = try(getProperty, 'SONG.stage') end

    if stage ~= nil then
        return pixelStages[string.lower(tostring(stage))] == true
    end
    return false
end

local function getNoteSplashTexture(noteId)
    local splashTexture = try(getPropertyFromGroup, 'notes', noteId, 'noteSplashTexture')
    if splashTexture == nil or splashTexture == '' then
        splashTexture = try(getPropertyFromGroup, 'unspawnNotes', noteId, 'noteSplashTexture')
    end
    if splashTexture == nil or splashTexture == '' then
        splashTexture = useRGB and 'noteSplashes' or 'noteSplashes-nRGB'
        if isPixelStage and usePixelTextureFallback then
            splashTexture = useRGB and 'noteSplashes-pixel' or 'noteSplashes-nRGB-pixel'
        end
    end
    return splashTexture
end

local function getNoteRgbMult(noteId)
    local mult = try(getPropertyFromGroup, 'notes', noteId, 'rgbShader.mult')
    if mult == nil then
        mult = try(getPropertyFromGroup, 'unspawnNotes', noteId, 'rgbShader.mult')
    end
    if mult == nil then mult = 1 end
    return mult
end
-- =====================================================================

-- ========== TXT OFFSETS + FPS + ANIM NAME (per texture, cached) ==========
    local searchDirs = {}
    if modDir ~= '' then
        table.insert(searchDirs, 'mods/' .. modDir .. '/images/')
    end
    table.insert(searchDirs, 'mods/images/')
    table.insert(searchDirs, 'assets/images/')
    table.insert(searchDirs, 'assets/shared/images/')
    table.insert(searchDirs, 'assets/preload/images/')
    table.insert(searchDirs, 'images/')

    -- find + parse the txt
    local foundPath = nil
    for i = 1, #searchDirs do
        local p = searchDirs[i] .. splashName .. '.txt'
        local file = io.open(p, 'r')
        if file then
            foundPath = p
            local lineNum = 0
            for line in file:lines() do
                line = line:gsub('\r$', '')
                line = line:match('^%s*(.-)%s*$') or line -- trim stray spaces/tabs
                lineNum = lineNum + 1
                if lineNum == 1 then
                    if line ~= '' then data.base = line end -- ANIM NAME BASE (like 0.7.x from source code)
                elseif lineNum == 2 then
                    local minF, maxF = line:match('^([%d]+)[%s,]+([%d]+)$')
                    if minF and maxF then
                        data.fps = (tonumber(minF) + tonumber(maxF)) / 2
                    end
                elseif lineNum > 2 then
                    local x, y = line:match('^([%-%d]+)[%s,]+([%-%d]+)$')
                    if x and y then
                        table.insert(data.offsets, { x = tonumber(x), y = tonumber(y) })
                    end
                end
            end
            file:close()
            break
        end
    end

    while #data.offsets < 8 do
        table.insert(data.offsets, { x = 0, y = 0 })
    end

    -- find and read the xml (the folder of the found txt gets priority)
    local xmlDirs = {}
    if foundPath ~= nil then
        local d = foundPath:match('^(.*/)[^/]+$')
        if d ~= nil then table.insert(xmlDirs, d) end
    end
    for i = 1, #searchDirs do table.insert(xmlDirs, searchDirs[i]) end

    local xmlContent = nil
    for i = 1, #xmlDirs do
        local f = io.open(xmlDirs[i] .. splashName .. '.xml', 'r')
        if f then
            xmlContent = f:read('*a')
            f:close()
            break
        end
    end

    local names = {}
    if xmlContent ~= nil then
        for nm in xmlContent:gmatch('name="([^"]+)"') do
            names[#names + 1] = nm
        end
    end

    local function hasPrefix(p)
        for j = 1, #names do
            if names[j]:sub(1, #p) == p then return true end
        end
        return false
    end

    local function variantsFor(base)
        local max = 0
        for v = 1, 9 do
            local all = true
            for ci = 1, #COLOR_NAMES do
                if not hasPrefix(base .. ' ' .. COLOR_NAMES[ci] .. ' ' .. v) then
                    all = false
                    break
                end
            end
            if not all then break end
            max = v
        end
        return max
    end

    if #names > 0 then
        local base = tostring(data.base)
        local maxV = variantsFor(base)
        if maxV == 0 and base ~= 'note splash' then
            -- txt line 1 does not match the xml names: classic fallback
            local classic = variantsFor('note splash')
            if classic > 0 then
                base = 'note splash'
                maxV = classic
            end
        end
        if maxV > 0 then
            data.base = base
            data.maxVariants = maxV
        else
            data.maxVariants = 1 -- try once; the frame check reports it
        end
    else
        -- xml not readable by Lua: keep the classic behavior
        data.base = 'note splash'
        data.maxVariants = 2
    end

    -- DEBUG: tells you EXACTLY what was loaded
    if DEBUG then
        if foundPath ~= nil then
            local parts = {}
            for i = 1, #data.offsets do
                parts[i] = data.offsets[i].x .. ',' .. data.offsets[i].y
            end
            debugPrint('[DEBUG] TXT OK: ' .. foundPath ..
                ' | fps ' .. tostring(data.fps) ..
                ' | base "' .. tostring(data.base) .. '"' ..
                ' | anims x' .. tostring(data.maxVariants) ..
                ' | offs: ' .. table.concat(parts, '  '))
        else
            local tried = {}
            for i = 1, #searchDirs do
                tried[#tried + 1] = searchDirs[i] .. splashName .. '.txt'
            end
            debugPrint('[DEBUG] WARNING: no txt for ' .. splashName ..
                ' -> tried: ' .. table.concat(tried, ' ; '))
        end
    end

    txtCache[splashName] = data
    return data
end
-- =============================================================

local function ratingAllows(noteId)
    if RATING_MODE == 'all' then return true end
    local rating = try(getPropertyFromGroup, 'notes', noteId, 'rating')
    -- a broken/missing rating read must never block the splash
    if rating == nil or rating == '' or tostring(rating) == 'unknown' then
        return true
    end
    local r = tostring(rating)
    if RATING_MODE == 'sick' then return r == 'sick' end
    return r == 'sick' or r == 'good' -- 'good' mode
end

-- ================== splash spawning ==================
local function spawnSplash(dir, noteId, strumGroup)
    isPixelStage = detectPixelStage()

    local splashTexture = getNoteSplashTexture(noteId)
    local txtName = splashTexture
    if TXT_NAME_OVERRIDE ~= nil and TXT_NAME_OVERRIDE ~= '' then
        txtName = TXT_NAME_OVERRIDE
    end
    local data = loadOffsetsFromTxt(txtName)
    local fps = data.fps

    -- engine-faithful anim pick: random variant among the ones the xml has
    local colorName = COLOR_NAMES[dir + 1]
    local variant = rnd(1, data.maxVariants or 2)
    local prefix = tostring(data.base) .. ' ' .. colorName .. ' ' .. variant
    local slot = dir * 2 + math.min(variant, 2) -- YMR txt pair order
    local off = data.offsets[slot] or data.offsets[dir * 2 + 1] or { x = 0, y = 0 }

    counter = counter + 1
    local tag = 'splash' .. rnd(0, 100000) .. '_' .. counter

    local sx = try(getPropertyFromGroup, strumGroup, dir, 'x')
    local sy = try(getPropertyFromGroup, strumGroup, dir, 'y')
    if sx == nil or sy == nil then return end

    local extra = OFFSET_PLUS_TEN and 10 or 0
    local x = sx - 120
    local y = sy - 120

    local made = pcall(makeAnimatedLuaSprite, tag, splashTexture, x, y)
    if not made then
        if DEBUG then
            debugPrint('[DEBUG] ERROR: cannot load image -> ' .. tostring(splashTexture))
        end
        return
    end

    pcall(addAnimationByPrefix, tag, 'splash', prefix, fps, false)

    pcall(setObjectCamera, tag, 'camHUD')

    local vis = try(getPropertyFromGroup, strumGroup, dir, 'visible')
    if vis ~= nil then pcall(setProperty, tag .. '.visible', vis) end

    local alpha = try(getPropertyFromGroup, strumGroup, dir, 'alpha')
    if alpha ~= nil then pcall(setProperty, tag .. '.alpha', alpha) end

    if isPixelStage then
        pcall(setProperty, tag .. '.antialiasing', false)
    else
        local aa = try(getPropertyFromGroup, strumGroup, dir, 'antialiasing')
        if aa ~= nil then pcall(setProperty, tag .. '.antialiasing', aa) end
    end

    pcall(addLuaSprite, tag, true)
    pcall(playAnim, tag, 'splash', true)
    pcall(setProperty, tag .. '.animation.curAnim.frameRate', fps)

    local nf = try(getProperty, tag .. '.animation.curAnim.numFrames')
    if nf ~= nil and nf <= 0 then
        pcall(removeLuaSprite, tag, true)
        if DEBUG then
            debugPrint('[DEBUG] ERROR: no frames for prefix "' .. tostring(prefix) ..
                '" -> check txt line 1 / xml anim names')
        end
        return
    end

    if isPixelStage then
        pcall(runHaxeCode,
            'var spr = game.modchartSprites.get("' .. tag .. '");'
         .. 'if (spr != null) {'
         ..     'spr.antialiasing = false;'
         ..     'if (spr.graphic != null && spr.graphic.bitmap != null) spr.graphic.bitmap.smoothing = false;'
         .. '}'
        )
    end

    if useRGB and getNoteRgbMult(noteId) > 0 then
        local noteIndex = tostring(noteId)
        pcall(runHaxeCode,
            'var spr = game.modchartSprites.get("' .. tag .. '");'
         .. 'var note = game.notes.members[' .. noteIndex .. '];'
         .. 'if (note == null && game.unspawnNotes != null && game.unspawnNotes.members.length > ' .. noteIndex .. ') note = game.unspawnNotes.members[' .. noteIndex .. '];'
         .. 'if (spr != null && note != null) {'
         ..     'try {'
         ..         'var rgb:Dynamic = Reflect.field(note, "rgbShader");'
         ..         'if (rgb != null) {'
         ..             'try { Reflect.setField(spr, "rgbShader", rgb); } catch(e:Dynamic) {}'
         ..             'var rgbShader:Dynamic = Reflect.field(rgb, "shader");'
         ..             'if (rgbShader != null) spr.shader = rgbShader;'
         ..             'else if (note.shader != null) spr.shader = note.shader;'
         ..         '} else if (note.shader != null) {'
         ..             'spr.shader = note.shader;'
         ..         '}'
         ..     '} catch(e:Dynamic) {'
         ..         'if (note.shader != null) spr.shader = note.shader;'
         ..     '}'
         ..     'if (spr.shader == null) spr.color = note.color;'
         ..     'if (' .. tostring(isPixelStage) .. ') {'
         ..         'spr.antialiasing = false;'
         ..         'if (spr.graphic != null && spr.graphic.bitmap != null) spr.graphic.bitmap.smoothing = false;'
         ..     '}'
         .. '}'
        )
    end

    activeSplashes[tag] = { ox = off.x + extra, oy = off.y + extra, fps = fps, life = 0 }

    if DEBUG then
        debugPrint('[DEBUG] anim: ' .. prefix ..
            ' | slot ' .. slot ..
            ' | txt off: ' .. off.x .. ',' .. off.y ..
            ' | fps: ' .. tostring(fps) ..
            ' | skin: ' .. tostring(splashTexture))
    end
end

-- =========================== callbacks ===========================

function onCreatePost()
    isPixelStage = detectPixelStage()

    -- V6 useRGB detection (engine-specific fallbacks)
    useRGB = try(getPropertyFromClass, 'backend.ClientPrefs', 'data.noteRGB')
    if useRGB == nil then useRGB = try(getPropertyFromClass, 'ClientPrefs', 'data.noteRGB') end
    if useRGB == nil then useRGB = try(getPropertyFromClass, 'backend.ClientPrefs', 'noteRGB') end
    if useRGB == nil then useRGB = try(getPropertyFromClass, 'ClientPrefs', 'noteRGB') end
    if useRGB == nil then useRGB = true end

    if DEBUG then
        debugPrint('[DEBUG] RGB: ' .. tostring(useRGB) ..
            ' | pixel stage: ' .. tostring(isPixelStage) ..
            ' | rating mode: ' .. RATING_MODE)
    end
end

-- PLAYER notes:
function goodNoteHit(id, direction, noteType, isSustainNote)
    if isSustainNote then return end
    if not ratingAllows(id) then return end

    local disabled = try(getPropertyFromGroup, 'notes', id, 'noteSplashDisabled')
    if disabled == true then return end

    spawnSplash(direction, id, 'playerStrums')
end

-- OPPONENT notes:
function opponentNoteHit(id, direction, noteType, isSustainNote)
    if isSustainNote then return end
    if not ratingAllows(id) then return end

    local disabled = try(getPropertyFromGroup, 'notes', id, 'noteSplashDisabled')
    if disabled == true then return end

    spawnSplash(direction, id, 'opponentStrums')
end

function onUpdatePost(elapsed)
    for tag, info in pairs(activeSplashes) do
        pcall(setProperty, tag .. '.offset.x', info.ox)
        pcall(setProperty, tag .. '.offset.y', info.oy)
        pcall(setProperty, tag .. '.animation.curAnim.frameRate', info.fps)

        local finished = try(getProperty, tag .. '.animation.curAnim.finished')
        if finished == nil then
            finished = try(getProperty, tag .. '.animation.finished')
        end
        if finished == true then
            pcall(removeLuaSprite, tag, true)
            activeSplashes[tag] = nil
        else
            info.life = info.life + 1
            if info.life > HARD_KILL_FRAMES then
                pcall(removeLuaSprite, tag, true)
                activeSplashes[tag] = nil
            end
        end
    end
end
