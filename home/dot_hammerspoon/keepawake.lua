-- Temporary idle-sleep assertions; macOS releases them when Hammerspoon exits.
local keepawake = {}
local enabled = false
local deadline
local refresh

local function makeIcon(awake)
    local canvas = hs.canvas.new({x = 0, y = 0, w = 18, h = 18})
    if awake then
        canvas:appendElements({type = "circle", action = "stroke",
            center = {x = 9, y = 9}, radius = 3.5,
            strokeColor = {white = 0}, strokeWidth = 1.5})
        for index = 0, 7 do
            local angle = index * math.pi / 4
            canvas:appendElements({type = "segments", action = "stroke",
                coordinates = {
                    {x = 9 + 5.5 * math.cos(angle), y = 9 + 5.5 * math.sin(angle)},
                    {x = 9 + 8 * math.cos(angle), y = 9 + 8 * math.sin(angle)},
                }, strokeColor = {white = 0}, strokeWidth = 1.5})
        end
    else
        canvas:appendElements({type = "segments", action = "fill",
            closed = true, fillColor = {white = 0}, coordinates = {
                {x = 10, y = 2}, {x = 6, y = 3}, {x = 3, y = 6},
                {x = 2, y = 10}, {x = 4, y = 14}, {x = 8, y = 16},
                {x = 12, y = 15}, {x = 15, y = 12}, {x = 11, y = 13},
                {x = 7, y = 11}, {x = 6, y = 7}, {x = 7, y = 4},
            }})
    end
    local image = assert(canvas:imageFromCanvas()):template(true)
    canvas:delete()
    return image
end

local icons = {awake = makeIcon(true), sleep = makeIcon(false)}
keepawake.menu = assert(hs.menubar.new(), "Unable to create Keep Awake menu")

function keepawake.set(active, minutes)
    if minutes ~= nil then
        assert(type(minutes) == "number" and minutes > 0 and minutes <= 10080,
            "Duration must be between 1 and 10080 minutes")
    end
    hs.caffeinate.set("systemIdle", active)
    enabled = hs.caffeinate.get("systemIdle") == true
    deadline = enabled and minutes and (hs.timer.secondsSinceEpoch() + minutes * 60) or nil
    refresh()
end

function keepawake.toggle()
    keepawake.set(not enabled)
end

local function customTimer()
    local button, text = hs.dialog.textPrompt("Keep Awake", "Duration in minutes (1-10080):",
        "60", "Start", "Cancel")
    if button ~= "Start" then return end
    local minutes = tonumber(text)
    if not minutes or minutes ~= math.floor(minutes) or minutes < 1 or minutes > 10080 then
        hs.alert.show("Enter a whole number from 1 to 10080 minutes")
        return
    end
    keepawake.set(true, minutes)
end

refresh = function()
    if deadline and hs.timer.secondsSinceEpoch() >= deadline then
        keepawake.set(false)
        return
    end
    local title = deadline and (math.ceil(
        (deadline - hs.timer.secondsSinceEpoch()) / 60) .. "m") or ""
    keepawake.menu:setIcon(enabled and icons.awake or icons.sleep, true)
    keepawake.menu:setTitle(title)
    keepawake.menu:setTooltip(enabled and "Idle system sleep is prevented; display may sleep"
        or "Normal system sleep settings apply")
end

keepawake.menu:setMenu(function()
    refresh()
    local items = {
        {title = enabled and "Keep awake enabled" or "Normal sleep allowed", disabled = true},
        {title = "Keep awake", checked = enabled, fn = keepawake.toggle},
        {title = "-"},
        {title = "Keep awake indefinitely", fn = function() keepawake.set(true) end},
    }
    for _, minutes in ipairs({15, 30, 60, 120, 240}) do
        table.insert(items, {title = "Keep awake for " .. minutes .. " minutes",
            fn = function() keepawake.set(true, minutes) end})
    end
    table.insert(items, {title = "Custom timer...", fn = customTimer})
    table.insert(items, {title = "Allow sleep now", disabled = not enabled,
        fn = function() keepawake.set(false) end})
    return items
end)

-- Use a wall-clock deadline so a forced sleep does not pause the countdown.
keepawake.timer = hs.timer.doEvery(5, refresh)
keepawake.watcher = hs.caffeinate.watcher.new(function(event)
    if event == hs.caffeinate.watcher.systemDidWake then refresh() end
end):start()
keepawake.set(false)

return keepawake
