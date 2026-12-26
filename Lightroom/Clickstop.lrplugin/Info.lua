return {
	LrSdkVersion = 10.0,
	LrSdkMinimumVersion = 6.0,
	LrToolkitIdentifier = 'app.clickstop.lightroom',
	LrPluginName = 'Clickstop',
	LrPluginInfoUrl = 'https://github.com/charlesbingaman/clickstop',
	-- Starts with Lightroom, not only when a menu item is chosen. Lightroom does this only for a plug-in that has one.
	LrInitPlugin = 'Start.lua',
	LrForceInitPlugin = true,
	LrLibraryMenuItems = { { title = 'Clickstop Status', file = 'Status.lua' } },
	LrEnablePlugin = 'Start.lua',
	LrDisablePlugin = 'Stop.lua',
	LrShutdownPlugin = 'Stop.lua',
	VERSION = { major = 0, minor = 5, revision = 0 },
}
