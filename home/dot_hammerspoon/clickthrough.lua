-- Focus on mouse-down, before macOS delivers the original click to the app.
-- Never add an extra click: delayed Brave clicks replace the original events.
local clickthrough = {}
local ax = require("hs.axuielement")
local log = hs.logger.new("clickthrough", "warning")
local types = hs.eventtap.event.types
local sourceData = hs.eventtap.event.properties.eventSourceUserData
local replayTag = 0x43544C
local pendingClick

local function focusClickedWindow(event)
    -- Leave modified clicks (context menus, background links, etc.) unchanged.
    if next(event:getFlags()) then return false end
    local element = ax.systemWideElement():elementAtPosition(event:location())
    if not element then return false end
    local role = element:attributeValue("AXRole")
    if role == "AXMenu" or role == "AXMenuItem" or role == "AXMenuBarItem"
        or role == "AXMenuBar" then return false end

    local windowElement
    -- Web controls may expose AXWindow only on an ancestor. Bound the walk
    -- so a malformed accessibility tree cannot hold up the mouse event tap.
    for _ = 1, 64 do
        windowElement = element:attributeValue("AXWindow")
        if not windowElement and element:attributeValue("AXRole") == "AXWindow" then
            windowElement = element
        end
        if windowElement then break end
        element = element:attributeValue("AXParent")
        if not element then break end
    end
    local window = windowElement and windowElement:asHSWindow()
    if not window or not window:isStandard() then return false end
    local focused = hs.window.focusedWindow()
    if not focused or focused:id() ~= window:id() then
        window:focus()
        -- Chromium can consume the click while activation is still in flight.
        -- Hold the original pair, rather than adding a second playback toggle.
        local app = window:application()
        if app and app:bundleID() == "com.brave.Browser"
            and (window:title() or ""):find("YouTube", 1, true) then
            local click = {down = event:copy()}
            pendingClick = click
            click.timer = hs.timer.doAfter(0.08, function()
                click.down:setProperty(sourceData, replayTag):post()
                if click.up then click.up:setProperty(sourceData, replayTag):post() end
                if pendingClick == click then pendingClick = nil end
            end)
            return true
        end
    end
    return false
end

clickthrough.tap = hs.eventtap.new({types.leftMouseDown, types.leftMouseUp}, function(event)
    if event:getProperty(sourceData) == replayTag then return false end
    if pendingClick then
        if event:getType() == types.leftMouseUp then
            pendingClick.up = event:copy()
            return true
        end
        -- Preserve ordering if another click arrives before the delay expires.
        pendingClick.timer:stop()
        pendingClick.down:setProperty(sourceData, replayTag):post()
        if pendingClick.up then pendingClick.up:setProperty(sourceData, replayTag):post() end
        pendingClick = nil
    end
    if event:getType() ~= types.leftMouseDown then return false end
    local ok, result = pcall(focusClickedWindow, event)
    if ok then return result end
    log.w(tostring(result))
    return false -- Always pass through the original click, including on errors.
end)

function clickthrough.toggle()
    clickthrough.enabled = not clickthrough.enabled
    if clickthrough.enabled then clickthrough.tap:start() else clickthrough.tap:stop() end
end

clickthrough.enabled = true
clickthrough.tap:start()
-- macOS can disable event taps after sleep or a slow accessibility response.
clickthrough.watchdog = hs.timer.doEvery(5, function()
    if clickthrough.enabled and not clickthrough.tap:isEnabled() then
        clickthrough.tap:start()
    end
end)

return clickthrough
