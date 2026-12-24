-- Adds the photos that Detent has saved to the open catalog, where they are.
-- Each .job file in the inbox names one photo with its shoot and set, or with its marks.

local LrApplication = import 'LrApplication'
local LrDate = import 'LrDate'
local LrFileUtils = import 'LrFileUtils'
local LrPathUtils = import 'LrPathUtils'
local LrTasks = import 'LrTasks'

local Inbox = {}

local home = LrPathUtils.getStandardFilePath('home')
local folder = home .. '/Library/Application Support/Detent/Lightroom'
local failedFolder = folder .. '/failed'
local signOfLife = folder .. '/plugin.txt'
local maxAttempts = 3
local attempts = {}

local function read(path)
	local file = io.open(path, 'r')
	if not file then return nil end
	local text = file:read('*a')
	file:close()
	return text
end

local function write(path, text)
	local file = io.open(path, 'w')
	if not file then return end
	file:write(text)
	file:close()
end

local function parse(text)
	local job = {}
	for key, value in string.gmatch(text or '', '(%a+)=([^\n]*)\n') do job[key] = value end
	return job
end

-- Runs one change to the catalog. A busy catalog is not an error: the job waits.
local function change(catalog, title, action)
	local result = catalog:withWriteAccessDo(title, action, { timeout = 10 })
	if result ~= nil and result ~= 'executed' then error({ isBusy = true }) end
end

local function named(name, list)
	for _, item in ipairs(list) do
		if item:getName() == name then return item end
	end
end

-- The set "Pears" of a shoot is the collection "Pears" in a collection set named after the shoot.
-- A new collection can only be used once the change that made it is complete.
local function collection(catalog, job)
	local parent = named(job.shoot, catalog:getChildCollectionSets())
	if not parent then
		change(catalog, 'New Detent shoot', function()
			parent = catalog:createCollectionSet(job.shoot, nil, true)
		end)
	end
	local name = job.set ~= '' and job.set or 'All photos'
	local found = named(name, parent:getChildCollections())
	if not found then
		change(catalog, 'New Detent set', function()
			found = catalog:createCollection(name, parent, true)
		end)
	end
	return found
end

-- The other half of a RAW and JPEG pair, if it is already in the catalog.
local function partner(catalog, path)
	local stem, extension = string.match(path, '^(.*)%.([^.]*)$')
	if not stem then return nil end
	local isRaw = string.match(string.upper(extension), '^CR%d$') ~= nil
	for _, other in ipairs(isRaw and { 'JPG', 'HIF' } or { 'CR3', 'CR2' }) do
		local photo = catalog:findPhotoByPath(stem .. '.' .. other)
		if photo then return photo, isRaw and 'above' or 'below' end
	end
end

-- Creator, copyright, caption and keywords, only where the job has them.
local function describe(catalog, photo, job)
	if not (job.creator or job.copyright or job.caption or job.keywords) then return end
	change(catalog, 'Photo info from Detent', function()
		if job.creator then photo:setRawMetadata('creator', job.creator) end
		if job.caption then photo:setRawMetadata('caption', job.caption) end
		if job.copyright then
			photo:setRawMetadata('copyright', job.copyright)
			photo:setRawMetadata('copyrightState', 'copyrighted')
		end
		for word in string.gmatch(job.keywords or '', '[^,]+') do
			-- The last argument gives back a keyword that is already in the catalog.
			photo:addKeyword(catalog:createKeyword(word, {}, true, nil, true))
		end
	end)
end

local function add(catalog, job)
	-- A job that was cut short is safe to repeat.
	local photo = catalog:findPhotoByPath(job.photo)
	if not photo then
		change(catalog, 'Add photo from Detent', function()
			local other, position = partner(catalog, job.photo)
			if other then
				photo = catalog:addPhoto(job.photo, other, position)
			else
				photo = catalog:addPhoto(job.photo)
			end
		end)
	end
	if not photo then error('Lightroom did not add the photo.') end
	local target = collection(catalog, job)
	change(catalog, 'Add to Detent set', function() target:addPhotos({ photo }) end)
	describe(catalog, photo, job)
end

-- Flag, stars and color. A photo that is no longer in the catalog stays out of it.
local function mark(catalog, job)
	local photo = catalog:findPhotoByPath(job.photo)
	if not photo then return end
	local rating = tonumber(job.rating)
	change(catalog, 'Marks from Detent', function()
		photo:setRawMetadata('rating', rating > 0 and rating or nil)
		photo:setRawMetadata('colorNameForLabel', job.color)
		photo:setRawMetadata('pickStatus', tonumber(job.pick))
	end)
end

local function giveUp(path, reason)
	LrFileUtils.createAllDirectories(failedFolder)
	local target = failedFolder .. '/' .. LrPathUtils.leafName(path)
	LrFileUtils.move(path, target)
	write(target .. '.txt', tostring(reason))
	attempts[path] = nil
end

function Inbox.work(isStillMine)
	local jobs = {}
	for path in LrFileUtils.files(folder) do
		if LrPathUtils.extension(path) == 'job' then jobs[#jobs + 1] = path end
	end
	table.sort(jobs)
	for _, path in ipairs(jobs) do
		if not isStillMine() then return end
		local job = parse(read(path))
		local action = job.shoot and job.set and add or job.rating and job.color and job.pick and mark
		if not (job.photo and action) then
			giveUp(path, 'The note could not be read.')
		elseif LrFileUtils.exists(job.photo) then
			-- Lua's own pcall cannot contain calls that wait, as these do.
			local isDone, problem = LrTasks.pcall(action, LrApplication.activeCatalog(), job)
			if isDone then
				attempts[path] = nil
				LrFileUtils.delete(path)
			elseif type(problem) == 'table' and problem.isBusy then
				return
			else
				attempts[path] = (attempts[path] or 0) + 1
				if attempts[path] >= maxAttempts then giveUp(path, problem) end
			end
		end
		-- A photo that is missing may be on a drive that is unplugged, so its job stays.
	end
end

-- Only the newest run works on. An older one sees another name in the file and ends.
function Inbox.run()
	LrFileUtils.createAllDirectories(folder)
	local name = string.format('%.3f-%d', LrDate.currentTime(), math.random(1000000))
	write(signOfLife, name)
	local written = LrDate.currentTime()
	local function isMine()
		if read(signOfLife) ~= name then return false end
		if LrDate.currentTime() - written > 3 then
			write(signOfLife, name)
			written = LrDate.currentTime()
		end
		return true
	end
	while isMine() do
		LrTasks.pcall(Inbox.work, isMine)
		LrTasks.sleep(0.5)
	end
end

function Inbox.stop()
	write(signOfLife, 'stopped')
end

return Inbox
