-- Adds the photos that Clickstop has saved to the open catalog, where they are.
-- Each .job file in the inbox names one photo with its shoot and set, with its marks, its look, or a caption and keywords.

local LrApplication = import 'LrApplication'
local LrDate = import 'LrDate'
local LrFileUtils = import 'LrFileUtils'
local LrPathUtils = import 'LrPathUtils'
local LrTasks = import 'LrTasks'

local Inbox = {}

local home = LrPathUtils.getStandardFilePath('home')
-- The copy of Clickstop from the App Store may only write next to Lightroom's own files, and says so in Place.lua.
local hasPlace, place = pcall(require, 'Place')
if not hasPlace or type(place) ~= 'string' then place = 'Clickstop/Lightroom' end
local folder = home .. '/Library/Application Support/' .. place
Inbox.folder = folder
local failedFolder = folder .. '/failed'
local signOfLife = folder .. '/plugin.txt'
local presetList = folder .. '/presets.txt'
local presetsWanted = folder .. '/presets.wanted'
local maxAttempts = 3
local attempts = {}
-- Photos that this run has added and that still wait for their preset.
local isNew = {}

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
		change(catalog, 'New Clickstop shoot', function()
			parent = catalog:createCollectionSet(job.shoot, nil, true)
		end)
	end
	local name = job.set ~= '' and job.set or 'All photos'
	local found = named(name, parent:getChildCollections())
	if not found then
		change(catalog, 'New Clickstop set', function()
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
	change(catalog, 'Photo info from Clickstop', function()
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
		change(catalog, 'Add photo from Clickstop', function()
			local other, position = partner(catalog, job.photo)
			if other then
				photo = catalog:addPhoto(job.photo, other, position)
			else
				photo = catalog:addPhoto(job.photo)
			end
		end)
		isNew[job.photo] = photo ~= nil
	end
	if not photo then error('Lightroom did not add the photo.') end
	-- Only once, right after a photo is added, so that later work on it is never undone.
	if job.preset and isNew[job.photo] then
		local preset = LrApplication.developPresetByUuid(job.preset)
		if preset then
			change(catalog, 'Preset from Clickstop', function() photo:applyDevelopPreset(preset) end)
		end
	end
	isNew[job.photo] = nil
	local target = collection(catalog, job)
	change(catalog, 'Add to Clickstop set', function() target:addPhotos({ photo }) end)
	describe(catalog, photo, job)
end

-- Flag, stars and color. A photo that is no longer in the catalog stays out of it.
local function mark(catalog, job)
	local photo = catalog:findPhotoByPath(job.photo)
	if not photo then return end
	local rating = tonumber(job.rating)
	change(catalog, 'Marks from Clickstop', function()
		photo:setRawMetadata('rating', rating > 0 and rating or nil)
		photo:setRawMetadata('colorNameForLabel', job.color)
		photo:setRawMetadata('pickStatus', tonumber(job.pick))
	end)
end

-- Exposure, white balance and crop, as one step in the photo's history. Everything else that was developed stays.
local function adjust(catalog, job)
	local photo = catalog:findPhotoByPath(job.photo)
	if not photo then return end
	local settings = { Exposure2012 = tonumber(job.exposure), WhiteBalance = 'As Shot' }
	if job.kelvin then
		settings.WhiteBalance = 'Custom'
		settings.Temperature, settings.Tint = tonumber(job.kelvin), tonumber(job.tint)
	elseif job.warmth then
		settings.WhiteBalance = 'Custom'
		settings.IncrementalTemperature, settings.IncrementalTint = tonumber(job.warmth), tonumber(job.tint)
	end
	settings.HasCrop = job.left ~= nil
	settings.CropLeft, settings.CropTop = tonumber(job.left or 0), tonumber(job.top or 0)
	settings.CropRight, settings.CropBottom = tonumber(job.right or 1), tonumber(job.bottom or 1)
	settings.CropAngle = 0
	change(catalog, 'Adjusted in Clickstop', function() photo:applyDevelopSettings(settings, 'Adjusted in Clickstop') end)
end

-- What the Mac saw in the photo. A caption that is already there was written by someone and stays.
local function words(catalog, job)
	local photo = catalog:findPhotoByPath(job.photo)
	if not photo then return end
	local caption = photo:getFormattedMetadata('caption')
	if caption and caption ~= '' then job.caption = nil end
	describe(catalog, photo, { caption = job.caption, keywords = job.keywords })
end

local function giveUp(path, reason)
	LrFileUtils.createAllDirectories(failedFolder)
	local target = failedFolder .. '/' .. LrPathUtils.leafName(path)
	LrFileUtils.move(path, target)
	write(target .. '.txt', tostring(reason))
	attempts[path] = nil
end

-- Writes the develop presets down for Clickstop. Long lists take Lightroom a few seconds, so only when asked.
function Inbox.listPresets()
	local lines = {}
	local function clean(text) return (string.gsub(tostring(text), '[%c]', ' ')) end
	for _, group in ipairs(LrApplication.developPresetFolders()) do
		for _, preset in ipairs(group:getDevelopPresets()) do
			lines[#lines + 1] = clean(preset:getUuid()) .. '\t' .. clean(group:getName()) .. '\t' .. clean(preset:getName()) .. '\n'
		end
	end
	write(presetList, table.concat(lines))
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
		local action = job.shoot and job.set and add or job.rating and job.color and job.pick and mark or job.look and adjust or job.words and words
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
	if not LrFileUtils.exists(presetList) then write(presetsWanted, '') end
	while isMine() do
		LrTasks.pcall(Inbox.work, isMine)
		if LrFileUtils.exists(presetsWanted) then
			LrFileUtils.delete(presetsWanted)
			LrTasks.pcall(Inbox.listPresets)
		end
		LrTasks.sleep(0.5)
	end
end

-- A run that works renews its sign of life every few seconds, so an old one means that it has ended.
function Inbox.isWorking()
	local text = read(signOfLife)
	if not text or text == 'stopped' then return false end
	local attributes = LrFileUtils.fileAttributes(signOfLife)
	local written = attributes and attributes.fileModificationDate
	return written ~= nil and LrDate.currentTime() - written < 20
end

function Inbox.stop()
	write(signOfLife, 'stopped')
end

return Inbox
