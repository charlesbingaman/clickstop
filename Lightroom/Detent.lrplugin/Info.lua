return {
	LrSdkVersion = 10.0,
	LrSdkMinimumVersion = 6.0,
	LrToolkitIdentifier = 'app.detent.lightroom',
	LrPluginName = 'Detent',
	LrPluginInfoUrl = 'https://github.com/charlesbingaman/open-tether',
	-- Starts with Lightroom, not only when a menu item is chosen.
	LrInitPlugin = 'Start.lua',
	LrForceInitPlugin = true,
	LrEnablePlugin = 'Start.lua',
	LrDisablePlugin = 'Stop.lua',
	LrShutdownPlugin = 'Stop.lua',
	VERSION = { major = 0, minor = 2, revision = 0 },
}
