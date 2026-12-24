local LrTasks = import 'LrTasks'
local Inbox = require 'Inbox'

LrTasks.startAsyncTask(Inbox.run)
