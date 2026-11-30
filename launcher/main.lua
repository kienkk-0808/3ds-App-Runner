local love = require('love')
local ThreeDSManager = require('ThreeDSManager')
local Covers = require('Covers')
local Preferences = require('Preferences')

local W, H = 1280, 720
local HEADER_H = 74
local FOOTER_H = 56
local FONT_PATH = 'Assets/Font/Font.ttf'

local RESUME_FILE = '/tmp/3ds_runner_resume'
local STATE_FILE = '/tmp/3ds_runner_state'

local themes = {
    { name = 'Ocean',   bg1 = {10, 18, 36},  bg2 = {18, 34, 68},  accent = {76, 178, 255},  pill = {32, 92, 160} },
    { name = 'Crimson', bg1 = {28, 12, 22},  bg2 = {58, 18, 36},  accent = {255, 92, 124},  pill = {156, 38, 68} },
    { name = 'Emerald', bg1 = {10, 26, 22},  bg2 = {18, 52, 42},  accent = {72, 224, 152},  pill = {28, 126, 86} },
    { name = 'Violet',  bg1 = {22, 14, 38},  bg2 = {44, 24, 76},  accent = {174, 122, 255}, pill = {98, 56, 168} },
    { name = 'Gold',    bg1 = {28, 22, 12},  bg2 = {54, 42, 18},  accent = {255, 200, 72},  pill = {152, 112, 28} },
    { name = 'Slate',   bg1 = {18, 20, 26},  bg2 = {34, 38, 48},  accent = {180, 200, 225}, pill = {78, 92, 112} }
}

local themeIndex = 1
local layoutIndex = 1 -- 1 = Carousel, 2 = Grid
local swapButtons = 0
local swappedMap = { a = 'b', b = 'a', x = 'y', y = 'x' }

local games = {}
local selectedIndex = 1
local carouselPos = 1
local runnerCfg = {}

local font = {}
local floatTime = 0
local toastMsg = ''
local toastTimer = 0
local batteryText = '--%'
local batteryTimer = 0

local settingsOpen = false
local settingsRow = 1
local deleteTarget = nil
local infoModal = { open = false, lines = {}, scroll = 1, title = '' }

local launchAnim = { active = false, time = 0, duration = 0.35, game = nil, done = false }
local exitAnim = { active = false, time = 0, duration = 0.25, done = false }

local heldKey = nil
local heldTimer = 0
local repeatNext = 0
local hatPrev = {}
local axisPrev = {}

local function trim(s)
    return (tostring(s or ''):gsub('^%s+', ''):gsub('%s+$', ''))
end

local function notify(msg)
    toastMsg = tostring(msg or '')
    toastTimer = 2.6
end

local function currentGame()
    return games[selectedIndex]
end

local function mapKey(key)
    if swapButtons == 1 then
        return swappedMap[key] or key
    end
    return key
end

local function readBattery()
    local paths = {
        '/sys/class/power_supply/axp2202-battery/capacity',
        '/sys/class/power_supply/battery/capacity',
        '/sys/class/power_supply/BAT0/capacity'
    }
    for _, p in ipairs(paths) do
        local f = io.open(p, 'r')
        if f then
            local val = trim(f:read('*l'))
            f:close()
            if val ~= '' then
                batteryText = val .. '%'
                return
            end
        end
    end
    batteryText = ''
end

local function saveState()
    local g = currentGame()
    if not g then return end
    local f = io.open(STATE_FILE, 'w')
    if f then
        f:write(g.dir, '\n')
        f:close()
    end
end

local function restoreState()
    local rf = io.open(RESUME_FILE, 'r')
    if not rf then return end
    rf:close()
    os.remove(RESUME_FILE)
    local sf = io.open(STATE_FILE, 'r')
    if not sf then return end
    local lastDir = trim(sf:read('*l'))
    sf:close()
    for i, g in ipairs(games) do
        if g.dir == lastDir then
            selectedIndex = i
            carouselPos = i
            return
        end
    end
end

local function savePrefs()
    Preferences.save(themeIndex, layoutIndex, swapButtons)
end

local function setColor(rgb, alpha)
    love.graphics.setColor(rgb[1] / 255, rgb[2] / 255, rgb[3] / 255, alpha or 1)
end

local function powerLabel(mode)
    if mode == 'performance' then return 'Hiệu năng cao'
    elseif mode == 'balanced' then return 'Cân bằng'
    elseif mode == 'saver' then return 'Tiết kiệm pin'
    else return 'Tự động' end
end

local function buildSettingsRows()
    local g = currentGame()
    local rows = {}
    if g then
        local api = ThreeDSManager.graphicsApi(g.dir)
        rows[#rows + 1] = {
            id = 'graphics_api',
            label = 'Graphics API (game này)',
            value = api == 'vulkan' and 'Vulkan' or 'OpenGL ES'
        }
    end
    rows[#rows + 1] = {
        id = 'display_mode',
        label = 'Hiển thị (Display)',
        value = runnerCfg.display_mode == 'sdl2' and 'SDL2' or 'KMS (Mặc định)'
    }
    rows[#rows + 1] = {
        id = 'power_mode',
        label = 'Chế độ hiệu năng',
        value = powerLabel(runnerCfg.power_mode)
    }
    rows[#rows + 1] = {
        id = 'fast_mode',
        label = 'Fast Vertex Math',
        value = runnerCfg.fast_mode == '1' and 'Bật' or 'Tắt'
    }
    rows[#rows + 1] = {
        id = 'logging',
        label = 'Ghi log (data/log.txt)',
        value = runnerCfg.logging == '1' and 'Bật' or 'Tắt'
    }
    rows[#rows + 1] = {
        id = 'layout',
        label = 'Kiểu danh sách',
        value = layoutIndex == 1 and 'Carousel' or 'Lưới (Grid)'
    }
    rows[#rows + 1] = {
        id = 'theme',
        label = 'Giao diện màu',
        value = themes[themeIndex].name
    }
    rows[#rows + 1] = {
        id = 'swap',
        label = 'Đảo nút A/B, X/Y',
        value = swapButtons == 1 and 'Bật' or 'Tắt'
    }
    rows[#rows + 1] = {
        id = 'rescan',
        label = 'Quét lại thư mục game',
        value = 'A: Quét lại',
        action = true
    }
    if g then
        rows[#rows + 1] = {
            id = 'delete',
            label = 'Xóa game đang chọn',
            value = 'A: Xóa',
            action = true
        }
    end
    return rows
end

local function openInfoModal(g)
    if not g then return end
    local api = ThreeDSManager.graphicsApi(g.dir)
    local lines = {
        'Tên game: ' .. g.name,
        'Title ID: ' .. g.titleId,
        'Nhà phát hành: ' .. (g.publisher ~= '' and g.publisher or 'Không rõ'),
        'Dung lượng ROM: ' .. g.sizeText,
        'Graphics API: ' .. (api == 'vulkan' and 'Vulkan' or 'OpenGL ES'),
        'Profile tối ưu: ' .. (g.hasProfile and ('Có (' .. #g.profileOptions .. ' tùy chọn)') or 'Không có'),
        'Thư mục: ' .. g.dir,
        '------------------------------------------------------------',
        'Log gần nhất (data/log.txt):'
    }
    local logTail = ThreeDSManager.readLogTail(g, 28)
    for _, l in ipairs(logTail) do
        lines[#lines + 1] = l
    end
    infoModal.title = g.name
    infoModal.lines = lines
    infoModal.scroll = 1
    infoModal.open = true
end

local function launchSelected()
    if launchAnim.active or exitAnim.active then return end
    local g = currentGame()
    if not g then return end
    saveState()
    launchAnim.active = true
    launchAnim.time = 0
    launchAnim.game = g
    launchAnim.done = false
end

local function moveSelection(delta)
    if #games == 0 then return end
    selectedIndex = ((selectedIndex - 1 + delta) % #games) + 1
end

local function handleInput(rawKey, isRepeat)
    local key = mapKey(rawKey)
    if launchAnim.active or exitAnim.active then return end

    if infoModal.open then
        if key == 'b' or key == 'escape' or key == 'x' or key == 'y' then
            infoModal.open = false
        elseif key == 'up' then
            infoModal.scroll = math.max(1, infoModal.scroll - 1)
        elseif key == 'down' then
            infoModal.scroll = math.min(math.max(1, #infoModal.lines - 15), infoModal.scroll + 1)
        elseif key == 'l1' or key == 'left' then
            infoModal.scroll = math.max(1, infoModal.scroll - 8)
        elseif key == 'r1' or key == 'right' then
            infoModal.scroll = math.min(math.max(1, #infoModal.lines - 15), infoModal.scroll + 8)
        end
        return
    end

    if deleteTarget then
        if isRepeat then return end
        if key == 'b' or key == 'escape' or key == 'y' then
            deleteTarget = nil
        elseif key == 'a' or key == 'return' then
            local target = deleteTarget
            deleteTarget = nil
            Covers.invalidate(target)
            ThreeDSManager.deleteGame(target)
            games = ThreeDSManager.load()
            selectedIndex = math.max(1, math.min(#games, selectedIndex))
            carouselPos = selectedIndex
            settingsOpen = false
            notify('Đã xóa: ' .. target.name)
        end
        return
    end

    if settingsOpen then
        local rows = buildSettingsRows()
        settingsRow = math.max(1, math.min(#rows, settingsRow))
        local row = rows[settingsRow]
        if key == 'y' or key == 'b' or key == 'escape' then
            if isRepeat then return end
            settingsOpen = false
            savePrefs()
            ThreeDSManager.saveRunnerConfig(runnerCfg)
            return
        elseif key == 'up' then
            settingsRow = ((settingsRow - 2) % #rows) + 1
            return
        elseif key == 'down' then
            settingsRow = (settingsRow % #rows) + 1
            return
        elseif key == 'a' or key == 'return' then
            if isRepeat then return end
            if row.id == 'rescan' then
                games = ThreeDSManager.scan()
                selectedIndex = math.max(1, math.min(#games, selectedIndex))
                carouselPos = selectedIndex
                settingsOpen = false
                notify('Tìm thấy ' .. #games .. ' game 3DS native')
                return
            elseif row.id == 'delete' then
                deleteTarget = currentGame()
                return
            else
                key = 'right'
            end
        end

        if key == 'left' or key == 'right' then
            local delta = key == 'right' and 1 or -1
            if row.id == 'graphics_api' then
                local g = currentGame()
                if g then
                    local nextApi = ThreeDSManager.graphicsApi(g.dir) == 'vulkan' and 'gles' or 'vulkan'
                    if ThreeDSManager.setGraphicsApi(g.dir, nextApi) then
                        notify('Graphics API: ' .. (nextApi == 'vulkan' and 'Vulkan' or 'OpenGL ES'))
                    else
                        notify('Không thể lưu Graphics API')
                    end
                end
            elseif row.id == 'display_mode' then
                runnerCfg.display_mode = (runnerCfg.display_mode == 'kms') and 'sdl2' or 'kms'
                ThreeDSManager.saveRunnerConfig(runnerCfg)
            elseif row.id == 'power_mode' then
                local modes = {'auto', 'performance', 'balanced', 'saver'}
                local idx = 1
                for i, m in ipairs(modes) do if m == runnerCfg.power_mode then idx = i end end
                runnerCfg.power_mode = modes[((idx - 1 + delta) % #modes) + 1]
                ThreeDSManager.saveRunnerConfig(runnerCfg)
            elseif row.id == 'fast_mode' then
                runnerCfg.fast_mode = (runnerCfg.fast_mode == '1') and '0' or '1'
                ThreeDSManager.saveRunnerConfig(runnerCfg)
            elseif row.id == 'logging' then
                runnerCfg.logging = (runnerCfg.logging == '1') and '0' or '1'
                ThreeDSManager.saveRunnerConfig(runnerCfg)
            elseif row.id == 'layout' then
                layoutIndex = (layoutIndex == 1) and 2 or 1
                savePrefs()
            elseif row.id == 'theme' then
                themeIndex = ((themeIndex - 1 + delta) % #themes) + 1
                savePrefs()
            elseif row.id == 'swap' then
                swapButtons = 1 - swapButtons
                savePrefs()
            end
        end
        return
    end

    -- Main screen controls
    if key == 'b' or key == 'escape' then
        if isRepeat then return end
        exitAnim.active = true
        exitAnim.time = 0
        exitAnim.done = false
        return
    elseif key == 'y' then
        if isRepeat then return end
        settingsOpen = true
        settingsRow = 1
        return
    elseif key == 'x' then
        if isRepeat then return end
        if #games > 0 then
            openInfoModal(currentGame())
        else
            games = ThreeDSManager.scan()
            selectedIndex = 1
            carouselPos = 1
            notify('Đã quét lại: ' .. #games .. ' game')
        end
        return
    elseif key == 'start' then
        if isRepeat then return end
        games = ThreeDSManager.scan()
        selectedIndex = math.max(1, math.min(#games, selectedIndex))
        carouselPos = selectedIndex
        notify('Đã quét lại: ' .. #games .. ' game')
        return
    elseif key == 'select' then
        if isRepeat then return end
        local g = currentGame()
        if g then
            local nextApi = ThreeDSManager.graphicsApi(g.dir) == 'vulkan' and 'gles' or 'vulkan'
            if ThreeDSManager.setGraphicsApi(g.dir, nextApi) then
                notify(g.name .. ' -> ' .. (nextApi == 'vulkan' and 'Vulkan' or 'OpenGL ES'))
            end
        end
        return
    elseif key == 'a' or key == 'return' then
        if isRepeat then return end
        launchSelected()
        return
    end

    if #games == 0 then return end

    if layoutIndex == 1 then
        if key == 'left' then moveSelection(-1)
        elseif key == 'right' then moveSelection(1)
        elseif key == 'l1' then moveSelection(-5)
        elseif key == 'r1' then moveSelection(5)
        end
    else
        if key == 'left' then selectedIndex = math.max(1, selectedIndex - 1)
        elseif key == 'right' then selectedIndex = math.min(#games, selectedIndex + 1)
        elseif key == 'up' then selectedIndex = math.max(1, selectedIndex - 4)
        elseif key == 'down' then selectedIndex = math.min(#games, selectedIndex + 4)
        elseif key == 'l1' then selectedIndex = math.max(1, selectedIndex - 8)
        elseif key == 'r1' then selectedIndex = math.min(#games, selectedIndex + 8)
        end
    end
end

local function triggerKey(key)
    heldKey = key
    heldTimer = 0
    repeatNext = 0.28
    handleInput(key, false)
end

local function releaseKey(key)
    if heldKey == key then
        heldKey = nil
    end
end

function love.load()
    love.graphics.setDefaultFilter('linear', 'linear')
    font.title  = love.graphics.newFont(FONT_PATH, 30)
    font.big    = love.graphics.newFont(FONT_PATH, 24)
    font.normal = love.graphics.newFont(FONT_PATH, 19)
    font.small  = love.graphics.newFont(FONT_PATH, 15)
    font.tiny   = love.graphics.newFont(FONT_PATH, 13)

    themeIndex, layoutIndex, swapButtons = Preferences.load(#themes)
    runnerCfg = ThreeDSManager.loadRunnerConfig()
    Covers.init()
    games = ThreeDSManager.load()
    restoreState()
    readBattery()
end

function love.update(dt)
    local cdt = math.min(dt, 0.1)
    floatTime = floatTime + cdt
    toastTimer = math.max(0, toastTimer - cdt)
    batteryTimer = batteryTimer + cdt
    if batteryTimer >= 20 then
        batteryTimer = 0
        readBattery()
    end

    if heldKey then
        heldTimer = heldTimer + cdt
        if heldTimer >= repeatNext then
            repeatNext = heldTimer + 0.09
            if heldKey == 'left' or heldKey == 'right' or heldKey == 'up' or heldKey == 'down' then
                handleInput(heldKey, true)
            end
        end
    end

    -- Smooth carousel interpolation
    if #games > 0 then
        local diff = selectedIndex - carouselPos
        if math.abs(diff) > #games / 2 and layoutIndex == 1 then
            if diff > 0 then diff = diff - #games else diff = diff + #games end
        end
        carouselPos = carouselPos + diff * math.min(1, cdt * 12)
        if carouselPos < 0.5 then carouselPos = carouselPos + #games end
        if carouselPos >= #games + 0.5 then carouselPos = carouselPos - #games end
    end

    if launchAnim.active then
        launchAnim.time = math.min(launchAnim.duration, launchAnim.time + cdt)
        if launchAnim.time >= launchAnim.duration and not launchAnim.done then
            launchAnim.done = true
            local ok, err = ThreeDSManager.play(launchAnim.game)
            if not ok then
                launchAnim.active = false
                notify(err or 'Không thể khởi chạy game')
            end
        end
    end

    if exitAnim.active then
        exitAnim.time = math.min(exitAnim.duration, exitAnim.time + cdt)
        if exitAnim.time >= exitAnim.duration and not exitAnim.done then
            exitAnim.done = true
            love.event.quit(0)
        end
    end
end

local function drawBackground(t)
    setColor(t.bg1)
    love.graphics.rectangle('fill', 0, 0, W, H)
    -- Subtle vertical gradient bands
    local steps = 16
    for i = 0, steps - 1 do
        local k = i / (steps - 1)
        love.graphics.setColor(
            (t.bg1[1] + (t.bg2[1] - t.bg1[1]) * k) / 255,
            (t.bg1[2] + (t.bg2[2] - t.bg1[2]) * k) / 255,
            (t.bg1[3] + (t.bg2[3] - t.bg1[3]) * k) / 255,
            1
        )
        love.graphics.rectangle('fill', 0, (H / steps) * i, W, (H / steps) + 1)
    end
    -- Soft ambient glow behind main stage
    setColor(t.accent, 0.08)
    love.graphics.circle('fill', W * 0.5, H * 0.44, 340)
end

local function drawHeader(t)
    love.graphics.setColor(0, 0, 0, 0.32)
    love.graphics.rectangle('fill', 0, 0, W, HEADER_H)
    setColor(t.accent, 0.25)
    love.graphics.rectangle('fill', 0, HEADER_H - 2, W, 2)

    -- Badge 3DS
    setColor(t.pill)
    love.graphics.rectangle('fill', 28, 17, 74, 38, 10, 10)
    love.graphics.setFont(font.big)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.printf('3DS', 28, 22, 74, 'center')

    love.graphics.setFont(font.title)
    love.graphics.setColor(1, 1, 1, 0.96)
    love.graphics.print('NATIVE RUNNER', 114, 17)

    love.graphics.setFont(font.small)
    setColor(t.accent, 0.95)
    love.graphics.print('TrimUI Smart Pro S  •  Pocket Native JM', 116, 48)

    -- Right status pills
    local clockStr = os.date('%H:%M')
    local statusStr = string.format('%d game   |   %s%s', #games, clockStr, batteryText ~= '' and ('   |   ' .. batteryText) or '')
    love.graphics.setFont(font.normal)
    love.graphics.setColor(0.92, 0.95, 1, 0.9)
    love.graphics.printf(statusStr, W - 460, 24, 430, 'right')
end

local function drawCoverImage(img, x, y, boxW, boxH, alpha)
    if not img then return end
    local iw, ih = img:getDimensions()
    local scale = math.min(boxW / iw, boxH / ih)
    local dw, dh = iw * scale, ih * scale
    love.graphics.setColor(1, 1, 1, alpha or 1)
    love.graphics.draw(img, x + (boxW - dw) / 2, y + (boxH - dh) / 2, 0, scale, scale)
end

local function drawCarousel(t)
    local stageY = HEADER_H + 26
    local centerX = W * 0.5
    local centerY = stageY + 185

    for idx, g in ipairs(games) do
        local offset = idx - carouselPos
        if offset > #games / 2 then offset = offset - #games end
        if offset < -#games / 2 then offset = offset + #games end

        if math.abs(offset) <= 3.2 then
            local dist = math.abs(offset)
            local scale = math.max(0.62, 1.0 - dist * 0.16)
            local cardW = 248 * scale
            local cardH = 264 * scale
            local x = centerX + offset * 246 - cardW / 2
            local bob = (idx == selectedIndex) and (math.sin(floatTime * 2.4) * 4) or 0
            local y = centerY - cardH / 2 + bob
            local alpha = math.max(0.28, 1.0 - dist * 0.25)

            -- Card shadow
            love.graphics.setColor(0, 0, 0, 0.42 * alpha)
            love.graphics.rectangle('fill', x + 6, y + 10, cardW, cardH, 16, 16)

            -- Card background
            if idx == selectedIndex then
                setColor(t.accent, 0.24)
                love.graphics.rectangle('fill', x - 4, y - 4, cardW + 8, cardH + 8, 19, 19)
            end
            love.graphics.setColor(0.09, 0.12, 0.20, 0.96 * alpha)
            love.graphics.rectangle('fill', x, y, cardW, cardH, 16, 16)

            if idx == selectedIndex then
                setColor(t.accent, 0.95)
                love.graphics.setLineWidth(3)
                love.graphics.rectangle('line', x, y, cardW, cardH, 16, 16)
                love.graphics.setLineWidth(1)
            else
                love.graphics.setColor(1, 1, 1, 0.12 * alpha)
                love.graphics.rectangle('line', x, y, cardW, cardH, 16, 16)
            end

            local pad = 16 * scale
            local img = Covers.get(g)
            drawCoverImage(img, x + pad, y + pad, cardW - pad * 2, cardH - pad * 2, alpha)
        end
    end

    -- Selected game detail panel
    local g = currentGame()
    if g then
        local panelX, panelY, panelW, panelH = 84, 480, W - 168, 158
        love.graphics.setColor(0, 0, 0, 0.44)
        love.graphics.rectangle('fill', panelX, panelY, panelW, panelH, 16, 16)
        love.graphics.setColor(1, 1, 1, 0.12)
        love.graphics.rectangle('line', panelX, panelY, panelW, panelH, 16, 16)

        love.graphics.setFont(font.title)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.printf(g.name, panelX + 26, panelY + 18, panelW - 260, 'left')

        local api = ThreeDSManager.graphicsApi(g.dir)
        local apiLabel = api == 'vulkan' and 'VULKAN' or 'OPENGL ES'
        local apiBg = api == 'vulkan' and {210, 74, 88} or {46, 146, 224}
        setColor(apiBg)
        love.graphics.rectangle('fill', panelX + panelW - 178, panelY + 20, 150, 34, 9, 9)
        love.graphics.setFont(font.small)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.printf(apiLabel, panelX + panelW - 178, panelY + 27, 150, 'center')

        love.graphics.setFont(font.normal)
        love.graphics.setColor(0.76, 0.85, 0.96, 0.95)
        local sub = string.format(
            'Title ID: %s    •    Hãng: %s    •    ROM: %s',
            g.titleId,
            g.publisher ~= '' and g.publisher or 'Nintendo 3DS',
            g.sizeText
        )
        love.graphics.print(sub, panelX + 26, panelY + 66)

        love.graphics.setFont(font.small)
        setColor(t.accent, 0.9)
        local flags = {}
        flags[#flags + 1] = g.hasProfile and 'Profile tối ưu: Có' or 'Profile: Mặc định'
        flags[#flags + 1] = g.hasSave and 'Save/Data: Đã tạo' or 'Save/Data: Mới'
        flags[#flags + 1] = 'Display: ' .. (runnerCfg.display_mode == 'sdl2' and 'SDL2' or 'KMS')
        flags[#flags + 1] = 'Power: ' .. powerLabel(runnerCfg.power_mode)
        love.graphics.print(table.concat(flags, '   |   '), panelX + 26, panelY + 104)
    end
end

local function drawGrid(t)
    local cols, rows = 4, 2
    local pageSize = cols * rows
    local page = math.floor((selectedIndex - 1) / pageSize)
    local startIdx = page * pageSize + 1
    local endIdx = math.min(#games, startIdx + pageSize - 1)

    local marginX = 56
    local gapX, gapY = 24, 20
    local cellW = (W - marginX * 2 - gapX * (cols - 1)) / cols
    local cellH = 264
    local startY = HEADER_H + 26

    for idx = startIdx, endIdx do
        local localIdx = idx - startIdx
        local col = localIdx % cols
        local row = math.floor(localIdx / cols)
        local x = marginX + col * (cellW + gapX)
        local y = startY + row * (cellH + gapY)
        local g = games[idx]
        local isSel = (idx == selectedIndex)

        if isSel then
            setColor(t.accent, 0.25)
            love.graphics.rectangle('fill', x - 4, y - 4, cellW + 8, cellH + 8, 16, 16)
        end
        love.graphics.setColor(0.09, 0.12, 0.20, isSel and 0.98 or 0.84)
        love.graphics.rectangle('fill', x, y, cellW, cellH, 14, 14)

        if isSel then
            setColor(t.accent)
            love.graphics.setLineWidth(3)
            love.graphics.rectangle('line', x, y, cellW, cellH, 14, 14)
            love.graphics.setLineWidth(1)
        else
            love.graphics.setColor(1, 1, 1, 0.12)
            love.graphics.rectangle('line', x, y, cellW, cellH, 14, 14)
        end

        drawCoverImage(Covers.get(g), x + 18, y + 14, cellW - 36, 178, isSel and 1 or 0.85)

        love.graphics.setFont(font.normal)
        love.graphics.setColor(1, 1, 1, isSel and 1 or 0.85)
        love.graphics.printf(g.name, x + 12, y + 200, cellW - 24, 'center')

        local api = ThreeDSManager.graphicsApi(g.dir)
        love.graphics.setFont(font.tiny)
        setColor(t.accent, 0.9)
        love.graphics.printf((api == 'vulkan' and 'Vulkan' or 'GLES') .. ' • ' .. g.sizeText, x + 12, y + 236, cellW - 24, 'center')
    end
end

local function drawEmptyState(t)
    local bx, by, bw, bh = 140, 160, W - 280, 390
    love.graphics.setColor(0, 0, 0, 0.48)
    love.graphics.rectangle('fill', bx, by, bw, bh, 18, 18)
    setColor(t.accent, 0.45)
    love.graphics.rectangle('line', bx, by, bw, bh, 18, 18)

    love.graphics.setFont(font.title)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.printf('Chưa tìm thấy game 3DS native nào', bx, by + 40, bw, 'center')

    love.graphics.setFont(font.normal)
    love.graphics.setColor(0.84, 0.90, 0.98, 0.95)
    local guide = table.concat({
        'Hãy chép thư mục game đã dịch từ pocket_native_jm-kit (gồm game.3ds và title.so)',
        'vào một trong các thư mục sau trên thẻ nhớ TrimUI Smart Pro S:',
        '',
        '•  /mnt/SDCARD/Apps/3ds App Runner/native/<TitleID>/',
        '•  /mnt/SDCARD/native/<TitleID>/',
        '•  /mnt/SDCARD/Roms/3DS_NATIVE/<TitleID>/',
        '',
        'Sau đó nhấn X hoặc START để quét lại.'
    }, '\n')
    love.graphics.printf(guide, bx + 48, by + 110, bw - 96, 'left')
end

local function drawFooter(t)
    love.graphics.setColor(0, 0, 0, 0.46)
    love.graphics.rectangle('fill', 0, H - FOOTER_H, W, FOOTER_H)
    setColor(t.accent, 0.22)
    love.graphics.rectangle('fill', 0, H - FOOTER_H, W, 2)

    love.graphics.setFont(font.small)
    love.graphics.setColor(0.92, 0.96, 1, 0.92)
    local hints = {
        'A: Chơi game',
        'X: Chi tiết & Log',
        'Y: Cài đặt',
        'SELECT: Đổi GLES/Vulkan',
        'START: Quét lại',
        'B: Thoát'
    }
    love.graphics.printf(table.concat(hints, '     •     '), 24, H - FOOTER_H + 18, W - 48, 'center')
end

local function drawSettingsModal(t)
    love.graphics.setColor(0, 0, 0, 0.65)
    love.graphics.rectangle('fill', 0, 0, W, H)

    local mw, mh = 780, 560
    local mx, my = (W - mw) / 2, (H - mh) / 2
    love.graphics.setColor(0.06, 0.09, 0.16, 0.98)
    love.graphics.rectangle('fill', mx, my, mw, mh, 18, 18)
    setColor(t.accent, 0.65)
    love.graphics.setLineWidth(2)
    love.graphics.rectangle('line', mx, my, mw, mh, 18, 18)
    love.graphics.setLineWidth(1)

    love.graphics.setFont(font.big)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.printf('CÀI ĐẶT 3DS RUNNER', mx, my + 22, mw, 'center')

    local rows = buildSettingsRows()
    local rowH = 42
    local listY = my + 74
    for i, row in ipairs(rows) do
        local y = listY + (i - 1) * rowH
        if i == settingsRow then
            setColor(t.pill, 0.85)
            love.graphics.rectangle('fill', mx + 28, y - 4, mw - 56, rowH - 4, 10, 10)
        end
        love.graphics.setFont(font.normal)
        love.graphics.setColor(0.94, 0.97, 1, 1)
        love.graphics.print(row.label, mx + 46, y + 4)

        local valText = row.action and row.value or ('<  ' .. row.value .. '  >')
        setColor(i == settingsRow and {255, 255, 255} or t.accent)
        love.graphics.printf(valText, mx + 360, y + 4, mw - 406, 'right')
    end

    love.graphics.setFont(font.small)
    love.graphics.setColor(0.75, 0.84, 0.95, 0.9)
    love.graphics.printf('TRÁI/PHẢI: Đổi giá trị     •     A: Thực thi     •     B / Y: Đóng', mx, my + mh - 36, mw, 'center')
end

local function drawDeleteModal(t)
    love.graphics.setColor(0, 0, 0, 0.72)
    love.graphics.rectangle('fill', 0, 0, W, H)
    local mw, mh = 680, 280
    local mx, my = (W - mw) / 2, (H - mh) / 2
    love.graphics.setColor(0.10, 0.07, 0.10, 0.98)
    love.graphics.rectangle('fill', mx, my, mw, mh, 18, 18)
    love.graphics.setColor(0.95, 0.35, 0.42, 0.9)
    love.graphics.setLineWidth(2)
    love.graphics.rectangle('line', mx, my, mw, mh, 18, 18)
    love.graphics.setLineWidth(1)

    love.graphics.setFont(font.big)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.printf('XÓA GAME NÀY?', mx, my + 32, mw, 'center')

    love.graphics.setFont(font.normal)
    setColor(t.accent)
    love.graphics.printf(deleteTarget.name, mx + 32, my + 90, mw - 64, 'center')

    love.graphics.setFont(font.small)
    love.graphics.setColor(0.9, 0.85, 0.88, 0.9)
    love.graphics.printf('Toàn bộ thư mục game, save data và shader cache sẽ bị xóa khỏi thẻ nhớ.', mx + 40, my + 140, mw - 80, 'center')

    love.graphics.setFont(font.normal)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.printf('A: Xác nhận xóa          •          B / Y: Hủy', mx, my + 218, mw, 'center')
end

local function drawInfoModal(t)
    love.graphics.setColor(0, 0, 0, 0.72)
    love.graphics.rectangle('fill', 0, 0, W, H)
    local mw, mh = 1060, 590
    local mx, my = (W - mw) / 2, (H - mh) / 2
    love.graphics.setColor(0.05, 0.08, 0.14, 0.98)
    love.graphics.rectangle('fill', mx, my, mw, mh, 18, 18)
    setColor(t.accent, 0.65)
    love.graphics.setLineWidth(2)
    love.graphics.rectangle('line', mx, my, mw, mh, 18, 18)
    love.graphics.setLineWidth(1)

    love.graphics.setFont(font.big)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.printf(infoModal.title, mx + 32, my + 20, mw - 64, 'center')

    love.graphics.setFont(font.small)
    love.graphics.setColor(0.84, 0.91, 0.98, 0.95)
    local visible = 18
    local last = math.min(#infoModal.lines, infoModal.scroll + visible - 1)
    for i = infoModal.scroll, last do
        local y = my + 70 + (i - infoModal.scroll) * 25
        love.graphics.printf(infoModal.lines[i], mx + 34, y, mw - 68, 'left')
    end

    love.graphics.setFont(font.small)
    setColor(t.accent)
    love.graphics.printf(
        string.format('Dòng %d-%d / %d     •     LÊN/XUỐNG: Cuộn     •     B / X: Đóng', infoModal.scroll, last, #infoModal.lines),
        mx, my + mh - 36, mw, 'center'
    )
end

function love.draw()
    local sw, sh = love.graphics.getDimensions()
    local s = math.min(sw / W, sh / H)
    love.graphics.push()
    love.graphics.translate((sw - W * s) / 2, (sh - H * s) / 2)
    love.graphics.scale(s)

    local t = themes[themeIndex]
    drawBackground(t)
    drawHeader(t)

    if #games == 0 then
        drawEmptyState(t)
    elseif layoutIndex == 1 then
        drawCarousel(t)
    else
        drawGrid(t)
    end

    drawFooter(t)

    if settingsOpen then drawSettingsModal(t) end
    if deleteTarget then drawDeleteModal(t) end
    if infoModal.open then drawInfoModal(t) end

    if toastTimer > 0 and toastMsg ~= '' then
        local tw = math.min(W - 120, font.normal:getWidth(toastMsg) + 56)
        local tx = (W - tw) / 2
        local ty = HEADER_H + 14
        love.graphics.setColor(0.04, 0.07, 0.14, 0.92)
        love.graphics.rectangle('fill', tx, ty, tw, 42, 12, 12)
        setColor(t.accent, 0.85)
        love.graphics.rectangle('line', tx, ty, tw, 42, 12, 12)
        love.graphics.setFont(font.normal)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.printf(toastMsg, tx, ty + 9, tw, 'center')
    end

    if launchAnim.active then
        local a = math.min(1, launchAnim.time / launchAnim.duration)
        love.graphics.setColor(0, 0, 0, a)
        love.graphics.rectangle('fill', 0, 0, W, H)
    end
    if exitAnim.active then
        local a = math.min(1, exitAnim.time / exitAnim.duration)
        love.graphics.setColor(0, 0, 0, a)
        love.graphics.rectangle('fill', 0, 0, W, H)
    end

    love.graphics.pop()
end

--------------------------------------------------
-- INPUT EVENTS (Keyboard + Gamepad + Raw Joystick fallback)
--------------------------------------------------

local keyMap = {
    space = 'a',
    ['return'] = 'a',
    backspace = 'b',
    escape = 'b',
    tab = 'select',
    delete = 'start',
    pageup = 'l1',
    pagedown = 'r1',
    f2 = 'y'
}

function love.keypressed(key)
    triggerKey(keyMap[key] or key)
end

function love.keyreleased(key)
    releaseKey(keyMap[key] or key)
end

local gpMap = {
    dpleft = 'left',
    dpright = 'right',
    dpup = 'up',
    dpdown = 'down',
    leftshoulder = 'l1',
    rightshoulder = 'r1',
    back = 'select',
    start = 'start'
}

function love.gamepadpressed(_, button)
    triggerKey(gpMap[button] or button)
end

function love.gamepadreleased(_, button)
    releaseKey(gpMap[button] or button)
end

local joyBtnMap = {
    [1] = 'b',
    [2] = 'a',
    [3] = 'y',
    [4] = 'x',
    [5] = 'l1',
    [6] = 'r1',
    [7] = 'select',
    [8] = 'start'
}

function love.joystickpressed(joystick, button)
    if joystick:isGamepad() then return end
    local mapped = joyBtnMap[button]
    if mapped then triggerKey(mapped) end
end

function love.joystickreleased(joystick, button)
    if joystick:isGamepad() then return end
    local mapped = joyBtnMap[button]
    if mapped then releaseKey(mapped) end
end

function love.joystickhat(joystick, hat, direction)
    if joystick:isGamepad() then return end
    local keyId = tostring(joystick:getID()) .. ':' .. tostring(hat)
    local prev = hatPrev[keyId]
    hatPrev[keyId] = direction
    if prev and prev ~= 'c' then
        if prev:find('l') then releaseKey('left') end
        if prev:find('r') then releaseKey('right') end
        if prev:find('u') then releaseKey('up') end
        if prev:find('d') then releaseKey('down') end
    end
    if direction:find('l') then triggerKey('left')
    elseif direction:find('r') then triggerKey('right')
    elseif direction:find('u') then triggerKey('up')
    elseif direction:find('d') then triggerKey('down')
    end
end

function love.joystickaxis(joystick, axis, value)
    if joystick:isGamepad() then return end
    if axis ~= 1 and axis ~= 2 then return end
    local keyId = tostring(joystick:getID()) .. ':' .. tostring(axis)
    local state = 0
    if value < -0.55 then state = -1 elseif value > 0.55 then state = 1 end
    local prev = axisPrev[keyId] or 0
    if state == prev then return end
    axisPrev[keyId] = state
    if axis == 1 then
        if prev == -1 then releaseKey('left') elseif prev == 1 then releaseKey('right') end
        if state == -1 then triggerKey('left') elseif state == 1 then triggerKey('right') end
    elseif axis == 2 then
        if prev == -1 then releaseKey('up') elseif prev == 1 then releaseKey('down') end
        if state == -1 then triggerKey('up') elseif state == 1 then triggerKey('down') end
    end
end
