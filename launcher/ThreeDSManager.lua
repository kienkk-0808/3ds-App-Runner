local M = {}

local function trim(s)
    return (tostring(s or ''):gsub('^%s+', ''):gsub('%s+$', ''))
end

local function shellQuote(s)
    return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

function M.appRoot()
    local f = io.open('/tmp/3ds_runner_dir', 'r')
    if not f then return nil end
    local root = trim(f:read('*l') or '')
    f:close()
    if root == '' then return nil end
    return root
end

local function writeAtomic(path, data)
    local tmp = path .. '.tmp'
    local f = io.open(tmp, 'wb')
    if not f then return false end
    local ok = f:write(data)
    local closed = f:close()
    if ok and closed and os.rename(tmp, path) then
        return true
    end
    os.remove(tmp)
    return false
end

local function readAt(file, offset, size)
    if not file:seek('set', offset) then return nil end
    local data = file:read(size)
    if not data or #data ~= size then return nil end
    return data
end

local function u32(data, offset)
    local a, b, c, d = data:byte(offset + 1, offset + 4)
    return a + b * 256 + c * 65536 + d * 16777216
end

local function utf8FromCodepoint(code)
    if code < 0x80 then
        return string.char(code)
    elseif code < 0x800 then
        return string.char(0xC0 + math.floor(code / 64), 0x80 + code % 64)
    elseif code < 0x10000 then
        return string.char(
            0xE0 + math.floor(code / 4096),
            0x80 + math.floor(code / 64) % 64,
            0x80 + code % 64
        )
    else
        return string.char(
            0xF0 + math.floor(code / 262144),
            0x80 + math.floor(code / 4096) % 64,
            0x80 + math.floor(code / 64) % 64,
            0x80 + code % 64
        )
    end
end

local function unescapeJson(s)
    if not s then return '' end
    s = s:gsub('\\u([0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f])', function(hex)
        local cp = tonumber(hex, 16)
        if cp then return utf8FromCodepoint(cp) end
        return ''
    end)
    s = s:gsub('\\n', ' '):gsub('\\r', ' '):gsub('\\t', ' '):gsub('\\"', '"'):gsub('\\\\', '\\')
    return trim(s)
end

local function readGameInfoJson(dir)
    local f = io.open(dir .. '/game-info.json', 'rb')
    if not f then return nil end
    local raw = f:read('*a') or ''
    f:close()
    local titleId = raw:match('"title_id"%s*:%s*"([0-9A-Fa-f]+)"')
    local name = raw:match('"name"%s*:%s*"([^"\r\n]+)"')
    local publisher = raw:match('"publisher"%s*:%s*"([^"\r\n]+)"')
    return {
        titleId = titleId and titleId:upper() or nil,
        name = name and unescapeJson(name) or nil,
        publisher = publisher and unescapeJson(publisher) or nil
    }
end

local function readProfileToml(dir)
    local f = io.open(dir .. '/profile.toml', 'rb')
    if not f then return nil, {} end
    local name = nil
    local options = {}
    for line in f:lines() do
        local clean = line:gsub('\r$', '')
        if not name then
            local n = clean:match('^%s*name%s*=%s*"([^"]+)"%s*$')
            if n then name = trim(n) end
        end
        local opt = clean:match('^%s*name%s*=%s*"([^"]+)"')
        if opt and opt ~= name then
            options[#options + 1] = opt
        end
    end
    f:close()
    return name, options
end

local function utf16(data, offset, length)
    local out = {}
    local high = nil
    for index = offset + 1, offset + length, 2 do
        local low, upper = data:byte(index, index + 1)
        if not low or not upper then break end
        local code = low + upper * 256
        if code == 0 then break end
        if code >= 0xD800 and code <= 0xDBFF then
            high = code
        else
            if high and code >= 0xDC00 and code <= 0xDFFF then
                code = 0x10000 + (high - 0xD800) * 1024 + code - 0xDC00
            elseif code >= 0xDC00 and code <= 0xDFFF then
                code = 0xFFFD
            end
            high = nil
            out[#out + 1] = utf8FromCodepoint(code)
        end
    end
    return trim(table.concat(out):gsub('[\r\n]+', ' '))
end

function M.readSmdh(directory)
    local file = io.open(directory .. '/game.3ds', 'rb')
    if not file then return nil end
    local ok, result = pcall(function()
        local header = readAt(file, 0, 0x200)
        if not header then return nil end
        local ncchOffset = 0
        if header:sub(0x101, 0x104) == 'NCSD' then
            ncchOffset = u32(header, 0x120) * 0x200
            if ncchOffset == 0 then return nil end
            header = readAt(file, ncchOffset, 0x200)
        end
        if not header or header:sub(0x101, 0x104) ~= 'NCCH' then
            return nil
        end
        if math.floor(header:byte(0x190) / 4) % 2 ~= 1 then
            return nil
        end
        local exefsOffset = u32(header, 0x1A0) * 0x200
        if exefsOffset == 0 then return nil end
        local exefs = readAt(file, ncchOffset + exefsOffset, 0x200)
        if not exefs then return nil end
        for entry = 0, 9 do
            local offset = entry * 16
            local name = exefs:sub(offset + 1, offset + 8):gsub('%z.*', '')
            if name == 'icon' and u32(exefs, offset + 12) >= 0x36C0 then
                local iconOffset = ncchOffset + exefsOffset + 0x200 + u32(exefs, offset + 8)
                local icon = readAt(file, iconOffset, 0x36C0)
                if icon and icon:sub(1, 4) == 'SMDH' then
                    return icon
                end
                return nil
            end
        end
    end)
    file:close()
    return ok and result or nil
end

function M.extractSmdhMeta(directory)
    local icon = M.readSmdh(directory)
    if not icon then return nil, nil end
    local languages = {1, 0, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15}
    for _, language in ipairs(languages) do
        local offset = 8 + language * 0x200
        local name = utf16(icon, offset, 0x80)
        if name == '' then
            name = utf16(icon, offset + 0x80, 0x100)
        end
        if name ~= '' then
            local vendor = utf16(icon, offset + 0x180, 0x80)
            return name, vendor
        end
    end
    return nil, nil
end

function M.extractSmdhIcon(gameDir, cachePath)
    if cachePath then
        local f = io.open(cachePath, 'rb')
        if f then
            local data = f:read('*a')
            f:close()
            local ok, pixels = pcall(function()
                return love.image.newImageData(love.filesystem.newFileData(data, 'icon.png'))
            end)
            if ok and pixels then return pixels end
        end
    end
    local icon = M.readSmdh(gameDir)
    if not icon then return nil end
    local pixels = love.image.newImageData(48, 48)
    for index = 0, 48 * 48 - 1 do
        local tile = math.floor(index / 64)
        local inside = index % 64
        local x = (tile % 6) * 8 + inside % 2 + math.floor(inside / 4) % 2 * 2 + math.floor(inside / 16) % 2 * 4
        local y = math.floor(tile / 6) * 8 + math.floor(inside / 2) % 2 + math.floor(inside / 8) % 2 * 2 + math.floor(inside / 32) % 2 * 4
        local low, high = icon:byte(0x24C0 + index * 2 + 1, 0x24C0 + index * 2 + 2)
        local c = low + high * 256
        pixels:setPixel(x, y, math.floor(c / 2048) / 31, math.floor(c / 32) % 64 / 63, c % 32 / 31, 1)
    end
    if cachePath then
        pcall(function()
            local dir = cachePath:match('^(.*)/[^/]+$')
            if dir then os.execute('mkdir -p ' .. shellQuote(dir)) end
            local encoded = pixels:encode('png'):getString()
            writeAtomic(cachePath, encoded)
        end)
    end
    return pixels
end

function M.graphicsApi(gameDir)
    local f = io.open(gameDir .. '/data/settings.toml', 'rb')
    if not f then return 'gles' end
    local api = 'gles'
    for line in f:lines() do
        if line:match('^%s*%[') then break end
        local value = line:match('^%s*graphics_api%s*=%s*"([^"]+)"')
        if value == 'vulkan' then api = 'vulkan' end
    end
    f:close()
    return api
end

function M.setGraphicsApi(gameDir, api)
    if api ~= 'gles' and api ~= 'vulkan' then return false end
    local path = gameDir .. '/data/settings.toml'
    local f, _, err = io.open(path, 'rb')
    local content = ''
    if f then
        content = f:read('*a') or ''
        f:close()
    elseif err == 2 or not err then
        os.execute('mkdir -p ' .. shellQuote(gameDir .. '/data'))
    else
        return false
    end
    local lines = {'graphics_api = "' .. api .. '"\n'}
    local root = true
    local terminated = (content == '' or content:sub(-1) == '\n') and content or (content .. '\n')
    for line in terminated:gmatch('(.-)\n') do
        if line:match('^%s*%[') then root = false end
        if not (root and line:match('^%s*graphics_api%s*=')) then
            lines[#lines + 1] = line .. '\n'
        end
    end
    return writeAtomic(path, table.concat(lines))
end

function M.loadRunnerConfig()
    local cfg = {
        display_mode = 'kms',
        logging = '1',
        power_mode = 'auto',
        fast_mode = '1'
    }
    local root = M.appRoot()
    if not root then return cfg end
    local f = io.open(root .. '/runtime/config/runner.cfg', 'r')
    if not f then return cfg end
    for line in f:lines() do
        local k, v = line:match('^([A-Za-z0-9_]+)%s*=%s*(.-)%s*$')
        if k and v and cfg[k] ~= nil then
            cfg[k] = v
        end
    end
    f:close()
    return cfg
end

function M.saveRunnerConfig(cfg)
    local root = M.appRoot()
    if not root then return false end
    local path = root .. '/runtime/config/runner.cfg'
    local out = string.format(
        "display_mode=%s\nlogging=%s\npower_mode=%s\nfast_mode=%s\n",
        cfg.display_mode or 'kms',
        cfg.logging or '1',
        cfg.power_mode or 'auto',
        cfg.fast_mode or '1'
    )
    return writeAtomic(path, out)
end

local function fileSizeText(path)
    local f = io.open(path, 'rb')
    if not f then return '-' end
    local bytes = f:seek('end')
    f:close()
    if not bytes then return '-' end
    if bytes >= 1024 * 1024 * 1024 then
        return string.format('%.2f GB', bytes / (1024 * 1024 * 1024))
    elseif bytes >= 1024 * 1024 then
        return string.format('%.1f MB', bytes / (1024 * 1024))
    else
        return string.format('%.0f KB', bytes / 1024)
    end
end

local function fileExists(path)
    local f = io.open(path, 'rb')
    if f then f:close(); return true end
    return false
end

function M.scan()
    local root = M.appRoot()
    if root then
        os.execute('bash ' .. shellQuote(root .. '/runtime/scan-3ds.sh') .. ' ' .. shellQuote(root))
    end
    return M.load()
end

function M.load()
    local games = {}
    local seen = {}
    local f = io.open('/tmp/3ds_runner_list', 'r')
    if not f then return games end
    for line in f:lines() do
        local dir = trim(line)
        if dir ~= '' and not seen[dir] then
            seen[dir] = true
            local parent, folder = dir:match('^(.*)/([^/]+)$')
            folder = folder or dir
            local info = readGameInfoJson(dir)
            local profileName, profileOpts = readProfileToml(dir)
            local titleId = (info and info.titleId) or (folder:match('^[0-9A-Fa-f]+$') and #folder == 16 and folder:upper()) or 'UNKNOWN'
            local name = (info and info.name) or profileName
            local publisher = (info and info.publisher) or ''

            if not name or name == '' then
                local smdhName, smdhPub = M.extractSmdhMeta(dir)
                name = smdhName or folder
                if publisher == '' then publisher = smdhPub or '' end
            end

            games[#games + 1] = {
                dir = dir,
                parent = parent or '',
                folder = folder,
                titleId = titleId,
                name = name,
                publisher = publisher,
                sizeText = fileSizeText(dir .. '/game.3ds'),
                hasProfile = fileExists(dir .. '/profile.toml'),
                hasSave = fileExists(dir .. '/data/sdmc') or fileExists(dir .. '/data/settings.toml'),
                hasLog = fileExists(dir .. '/data/log.txt'),
                profileOptions = profileOpts or {}
            }
        end
    end
    f:close()
    table.sort(games, function(a, b)
        local na, nb = a.name:lower(), b.name:lower()
        if na ~= nb then return na < nb end
        return a.dir < b.dir
    end)
    return games
end

function M.play(game)
    if not game or not game.dir then return false, 'Chưa chọn game' end
    if not fileExists(game.dir .. '/game.3ds') or not fileExists(game.dir .. '/title.so') then
        return false, 'Thiếu file game.3ds hoặc title.so'
    end
    if not writeAtomic('/tmp/3ds_runner_launch_path', game.dir .. '\n') then
        return false, 'Không thể ghi đường dẫn khởi chạy'
    end
    love.event.quit(2)
    return true
end

function M.deleteGame(game)
    if not game or not game.dir then return false, 'Chưa chọn game' end
    local root = M.appRoot()
    if not root then return false, 'Thiếu thư mục app' end
    local folder = game.folder
    local shFile = game.parent .. '/' .. folder .. '.sh'
    os.execute('rm -rf -- ' .. shellQuote(game.dir))
    if fileExists(shFile) then
        os.execute('rm -f -- ' .. shellQuote(shFile))
    end
    M.scan()
    return true
end

function M.readLogTail(game, maxLines)
    if not game then return {} end
    local f = io.open(game.dir .. '/data/log.txt', 'rb')
    if not f then return {'Chưa có file log (data/log.txt).', 'Hãy chạy game ít nhất 1 lần với chế độ Ghi log Bật.'} end
    local all = {}
    for line in f:lines() do
        all[#all + 1] = line:gsub('\r$', '')
    end
    f:close()
    local limit = maxLines or 24
    local start = math.max(1, #all - limit + 1)
    local out = {}
    for i = start, #all do
        out[#out + 1] = all[i]
    end
    if #out == 0 then out[1] = '(File log trống)' end
    return out
end

return M
