local love = require("love")

function love.conf(t)
    t.title = "3DS Native Runner"
    t.version = "11.5"
    t.window.width = 1280
    t.window.height = 720
    t.window.resizable = false
    t.modules.physics = false
    t.modules.video = false
end
