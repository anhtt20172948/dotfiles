return {
	{
		"nvim-treesitter/nvim-treesitter",
		build = ":TSUpdate",
		-- At startup, so its compiled parsers are on the runtimepath before the
		-- first file buffer: picker previews and LSP hover floats use them too.
		lazy = false,
		-- The `main` branch needs Neovim 0.12 and tree-sitter-cli 0.26.1 or later,
		-- so .github/ci-tools.txt and the workstation's Neovim move with this commit.
		commit = "bd2f04e914c14758628908b07439165861055615",
		opts = {
			ensure_installed = {
				"lua",
				"vim",
				"vimdoc",
				"python",
				"cpp",
				"c",
				"cmake",
				"make",
				"doxygen",
				"comment",
				"printf",
				"toml",
				"json",
				"yaml",
				"bash",
			},
		},

		-- Parsers are listed explicitly and installed only through install(); the
		-- plugin never installs one on its own. Highlighting is Neovim's, started per
		-- buffer. A filetype with no parser is not an error, so the start is pcall'd.
		config = function(_, opts)
			require("nvim-treesitter").install(opts.ensure_installed)
			vim.api.nvim_create_autocmd("FileType", {
				callback = function(args)
					pcall(vim.treesitter.start, args.buf)
				end,
			})
		end,
	},
}
