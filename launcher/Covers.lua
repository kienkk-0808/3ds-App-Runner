local ThreeDSManager = require('ThreeDSManager')

local Covers = {
    cache = {},
    tick = 0,
    maxEntries = 16,
    default = nil
}

local extensions = {'.png', '.jpg', '.jpeg', '.PNG', '.JPG', '.JPEG'}

local function exists(path)
    local f = io.open(path, 'rb')
    if f then f:close(); return true end
    return false
end

local function applyFilter(image)
    if not image then return end
    local w, h = image:getDimensions()
    if w <= 64 or h <= 64 then
        image:setFilter('nearest', 'nearest')
    else
        image:setFilter('linear', 'linear')
    end
end

local function loadExternal(path)
    local f = io.open(path, 'rb')
    if not f then return nil end
    local data = f:read('*a')
    f:close()
    if not data or #data == 0 then return nil end
    local ok, image = pcall(function()
        local filename = path:match('[^/]+$') or 'cover.png'
        local fd = love.filesystem.newFileData(data, filename)
        return love.graphics.newImage(fd)
    end)
    if ok and image then
        applyFilter(image)
        return image
    end
    return nil
end

function Covers.init()
    local ok, img = pcall(love.graphics.newImage, 'Assets/default_cover.png')
    if ok and img then
        Covers.default = img
        applyFilter(img)
    end
end

function Covers.invalidate(game)
    if game and game.dir then
        Covers.cache[game.dir] = nil
    end
end

function Covers.get(game)
    if not game or not game.dir then return Covers.default end
    Covers.tick = Covers.tick + 1
    local cached = Covers.cache[game.dir]
    if cached then
        cached.used = Covers.tick
        return cached.image
    end

    local image = nil
    local candidates = {}

    for _, ext in ipairs(extensions) do
        candidates[#candidates + 1] = game.dir .. '/cover' .. ext
        candidates[#candidates + 1] = game.dir .. '/icon' .. ext
        if game.parent ~= '' then
            candidates[#candidates + 1] = game.parent .. '/.metadata/' .. game.folder .. ext
            if game.titleId and game.titleId ~= 'UNKNOWN' then
                candidates[#candidates + 1] = game.parent .. '/.metadata/' .. game.titleId .. ext
            end
        end
    end

    for _, path in ipairs(candidates) do
        if exists(path) then
            image = loadExternal(path)
            if image then break end
        end
    end

    if not image then
        local cachePng = (game.parent ~= '' and game.parent or game.dir) .. '/.metadata/' .. game.folder .. '.3ds.png'
        local ok, embedded = pcall(function()
            local pixels = ThreeDSManager.extractSmdhIcon(game.dir, cachePng)
            if pixels then return love.graphics.newImage(pixels) end
        end)
        if ok and embedded then
            image = embedded
            applyFilter(image)
        end
    end

    if not image then image = Covers.default end

    Covers.cache[game.dir] = { image = image, used = Covers.tick }

    local n, oldest, oldTick = 0, nil, nil
    for k, v in pairs(Covers.cache) do
        n = n + 1
        if not oldTick or v.used < oldTick then
            oldest, oldTick = k, v.used
        end
    end
    if n > Covers.maxEntries and oldest then
        Covers.cache[oldest] = nil
    end

    return image
end

return Covers
