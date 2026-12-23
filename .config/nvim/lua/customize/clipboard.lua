local M = {}

-- Neovim sources an autoload script once, so clearing the latch alone would leave the session
-- with no clipboard: the script has to be run again to read g:clipboard.
local function reload()
	vim.g.loaded_clipboard_provider = nil
	vim.cmd("runtime autoload/provider/clipboard.vim")
end

-- Which clipboard Neovim gets. An OSC 52 paste waits up to 10 s for the terminal to answer, so it
-- is used only over SSH, where the terminal is the only route to the user's clipboard. Elsewhere
-- Neovim picks the host's own tool. A local host without one (a container shell) still copies
-- through OSC 52, and pastes what Neovim copied last instead of asking the terminal.
function M.setup()
	local ssh = (vim.env.SSH_TTY or "") ~= ""
	-- Asking loads the provider, which settles on a tool (or none) right then; see reload() below.
	if not ssh and vim.fn["provider#clipboard#Executable"]() ~= "" then
		return
	end

	local osc52 = require("vim.ui.clipboard.osc52")
	local copy, paste = {}, {}
	for _, reg in ipairs({ "+", "*" }) do
		local send = osc52.copy(reg)
		local last = { {}, "v" }
		copy[reg] = function(lines, regtype)
			last = { lines, regtype }
			send(lines)
		end
		paste[reg] = ssh and osc52.paste(reg) or function()
			return last
		end
	end
	vim.g.clipboard = { name = "OSC 52", copy = copy, paste = paste }
	reload()
end

return M
