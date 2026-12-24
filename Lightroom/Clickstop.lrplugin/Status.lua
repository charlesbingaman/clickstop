-- Tells whether the plug-in is at work, and starts it if it is not.
-- Lightroom only starts a plug-in by itself if it has a menu item, so this one must stay.

local LrDialogs = import 'LrDialogs'
local LrTasks = import 'LrTasks'
local Inbox = require 'Inbox'

LrTasks.startAsyncTask(function()
	if Inbox.isWorking() then
		LrDialogs.message('Clickstop is connected.', 'New photos from Clickstop are added to this catalog where they are.', 'info')
		return
	end
	LrTasks.startAsyncTask(Inbox.run)
	LrTasks.sleep(1)
	if Inbox.isWorking() then
		LrDialogs.message('Clickstop is connected now.', 'It was not running, and has been started.', 'info')
	else
		LrDialogs.message('Clickstop could not start.', 'Lightroom cannot write to this folder:\n' .. Inbox.folder, 'warning')
	end
end)
