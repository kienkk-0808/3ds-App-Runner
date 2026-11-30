local ThreeDSManager = require('ThreeDSManager')

local M = {}

local function cfgPath()
    local root = ThreeDSManager.appRoot()
    if not root then return nil end
    return root .. '/runtime/config/launcher.cfg'
end

function M.save(themeIndex, layoutIndex, swapButtons)
    local target = cfgPath()
    if not target then return false end
    local tmp = target .. '.tmp'
    local f = io.open(tmp, 'w')
    if not f then return false end
    local ok = f:write(tostring(themeIndex), '\n', tostring(layoutIndex), '\n', swapButtons == 1 and '1' or '0', '\n')
    local closed = f:close()
    if not ok or not closed then os.remove(tmp); return false end
    if not os.rename(tmp, target) then os.remove(tmp); return false end
    return true
end

function M.load(themeCount)
    local target = cfgPath()
    local f = target and io.open(target, 'r')
    local raw = nil
    if f then raw = f:read('*a'); f:close() end
    local a, b, c
    if raw then
        a, b, c = raw:match('^%s*(%d+)%s+(%d+)%s*([01]?)%s*$')
    end
    local theme = math.max(1, math.min(themeCount, tonumber(a) or 1))
    local layout = math.max(1, math.min(2, tonumber(b) or 1))
    local swap = (tonumber(c) == 1) and 1 or 0
    return theme, layout, swap
end

return M
