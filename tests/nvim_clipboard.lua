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

-- A fresh Neovim per host: the clipboard provider latches what it finds.
local function run(env, lua)
	local script = bin .. "/case.lua"
	vim.fn.writefile({
		"vim.opt.rtp:prepend(" .. ("%q"):format(root .. "/.config/nvim") .. ")",
		"require('customize.clipboard').setup()",
		unpack(vim.split(lua, "\n")),
	}, script)
	local result = vim.system(
		{ vim.v.progpath, "--headless", "-u", "NONE", "-i", "NONE", "-l", script },
		{ clear_env = true, env = env, text = true, timeout = 30000 }
	):wait()
	assert(result.code == 0, result.stderr)
	return result.stdout, result.stderr
end

local function env(extra)
	return vim.tbl_extend("force", { PATH = bin, HOME = bin }, extra)
end

local roundtrip = [[
vim.fn.setreg("+", "from neovim")
io.stdout:write("[" .. vim.fn.getreg("+") .. "]")
]]

-- A container shell: no SSH, no clipboard tool. Copy still goes to the terminal, paste never asks it.
-- Neovim writes an OSC 52 copy to stderr and an OSC 52 paste query to stdout.
local out, err = run(env({}), roundtrip)
assert(
	err:find("\27]52;c;" .. vim.base64.encode("from neovim"), 1, true),
	"copy did not reach the terminal: " .. vim.inspect(err)
)
assert(not out:find("\27]52;c;?", 1, true), "paste queried the terminal: " .. vim.inspect(out))
assert(out:find("[from neovim]", 1, true), "paste lost the copied text: " .. vim.inspect(out))

-- A desktop: the host's own tool serves both directions and nothing is sent to the terminal.
if vim.uv.os_uname().sysname == "Linux" then
	tool("wl-copy", "/bin/cat > " .. store)
	tool("wl-paste", "printf 'from the desktop'")
	-- Paste first: while wl-copy still runs, Neovim answers from its own cache.
	out, err = run(
		env({ WAYLAND_DISPLAY = "wayland-0" }),
		[[
io.stdout:write("[" .. vim.fn.getreg("+") .. "]")
vim.fn.setreg("+", "from neovim")
vim.wait(200)
]]
	)
	assert(not (out .. err):find("\27]52", 1, true), "a desktop paste used OSC 52: " .. vim.inspect(out))
	assert(out:find("[from the desktop]", 1, true), vim.inspect(out))
	assert(table.concat(vim.fn.readfile(store), "\n") == "from neovim", "copy did not reach wl-copy")
end

-- Over SSH the terminal is the user's clipboard, even when the server has a tool of its own.
out, err = run(
	env({ SSH_TTY = "/dev/pts/0", WAYLAND_DISPLAY = "wayland-0" }),
	[[
vim.fn.setreg("+", "over ssh")
io.stdout:write("[" .. vim.g.clipboard.name .. "]")
]]
)
assert(
	err:find("\27]52;c;" .. vim.base64.encode("over ssh"), 1, true),
	"SSH copy did not use OSC 52: " .. vim.inspect(err)
)
