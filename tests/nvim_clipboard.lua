-- Intent (dotfiles review, "Neovim" findings): a paste must not wait on a terminal that never
-- answers an OSC 52 query, so OSC 52 is the clipboard only over SSH (or with no tool to use).
local root = assert(arg[1])
vim.opt.rtp:prepend(root .. "/.config/nvim")

local bin = vim.fn.tempname()
vim.fn.mkdir(bin, "p")
local store = bin .. "/clipboard.txt"

local function tool(name, body)
	vim.fn.writefile({ "#!/bin/sh", body }, bin .. "/" .. name)
	vim.fn.setfperm(bin .. "/" .. name, "rwxr-xr-x")
end

-- Stands in for the terminal: Neovim's OSC 52 module writes to a different stream in different
-- releases, and a headless one has no terminal to answer.
local terminal = [[
package.loaded["vim.ui.clipboard.osc52"] = {
	copy = function()
		return function(lines)
			io.stdout:write("<copy " .. table.concat(lines, "\n") .. ">")
		end
	end,
	paste = function()
		return function()
			io.stdout:write("<query>")
			return { { "from the terminal" }, "v" }
		end
	end,
}]]

-- A fresh Neovim per host: the clipboard provider latches what it finds.
local function run(env, lua)
	local script = bin .. "/case.lua"
	local lines = vim.split(terminal, "\n")
	vim.list_extend(lines, {
		"vim.opt.rtp:prepend(" .. ("%q"):format(root .. "/.config/nvim") .. ")",
		"require('customize.clipboard').setup()",
	})
	vim.list_extend(lines, vim.split(lua, "\n"))
	vim.fn.writefile(lines, script)
	local result = vim.system(
		{ vim.v.progpath, "--headless", "-u", "NONE", "-i", "NONE", "-l", script },
		{ clear_env = true, env = env, text = true, timeout = 30000 }
	):wait()
	assert(result.code == 0, result.stderr)
	return result.stdout
end

local function env(extra)
	return vim.tbl_extend("force", { PATH = bin, HOME = bin }, extra)
end

local roundtrip = [[
vim.fn.setreg("+", "from neovim")
io.stdout:write("[" .. vim.fn.getreg("+") .. "]")
]]

local mac = vim.uv.os_uname().sysname == "Darwin"

-- A container shell: no SSH, no clipboard tool. Copy still goes to the terminal, paste never asks it.
-- Neovim picks pbcopy on macOS without looking for it, so a Mac never takes this path.
local out
if not mac then
	out = run(env({}), roundtrip)
	assert(out:find("<copy from neovim>", 1, true), "copy did not reach the terminal: " .. vim.inspect(out))
	assert(not out:find("<query>", 1, true), "paste queried the terminal: " .. vim.inspect(out))
	assert(out:find("[from neovim]", 1, true), "paste lost the copied text: " .. vim.inspect(out))
end

-- A desktop: the host's own tool serves both directions and nothing is sent to the terminal.
local copier, paster = "wl-copy", "wl-paste"
if mac then
	copier, paster = "pbcopy", "pbpaste"
end
tool(copier, "/bin/cat > " .. store)
tool(paster, "printf 'from the desktop'")
-- Paste first: while wl-copy still runs, Neovim answers from its own cache.
out = run(
	env({ WAYLAND_DISPLAY = "wayland-0" }),
	[[
io.stdout:write("[" .. vim.fn.getreg("+") .. "]")
vim.fn.setreg("+", "from neovim")
vim.wait(200)
]]
)
assert(not out:find("<", 1, true), "a desktop clipboard went to the terminal: " .. vim.inspect(out))
assert(out:find("[from the desktop]", 1, true), vim.inspect(out))
assert(table.concat(vim.fn.readfile(store), "\n") == "from neovim", "copy did not reach " .. copier)

-- Over SSH the terminal is the user's clipboard, even when the server has a tool of its own.
out = run(env({ SSH_TTY = "/dev/pts/0", WAYLAND_DISPLAY = "wayland-0" }), roundtrip)
assert(out:find("<copy from neovim>", 1, true), "SSH copy did not use OSC 52: " .. vim.inspect(out))
assert(out:find("<query>[from the terminal]", 1, true), "SSH paste did not ask the terminal: " .. vim.inspect(out))
