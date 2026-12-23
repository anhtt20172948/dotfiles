-- Central switches for plugins that have no spec file of their own.
return {
	-- nvzone/menu is only declared here (it has no separate spec file).
	{ "nvzone/menu", enabled = true },
	-- Retired plugins live only as explicit disables, without dormant setup.
	{ "akinsho/bufferline.nvim", enabled = false },
	{ "rasulomaroff/reactive.nvim", enabled = false },
	{ "nvim-zh/colorful-winsep.nvim", enabled = false },
	{ "nvim-tree/nvim-tree.lua", enabled = false },
	{ "folke/persistence.nvim", enabled = false },
}
