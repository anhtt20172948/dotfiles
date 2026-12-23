-- Intent (dotfiles review, "Neovim" findings): the skill directories live in one place, so what
-- aiterm installs or activates is what its skill picker lists; a module that fails to load says why.
local root = assert(arg[1], "repository root is required")
package.path = root .. "/.config/nvim/lua/?.lua;" .. root .. "/.config/nvim/lua/?/init.lua;" .. package.path

local notifications = {}
vim.notify = function(message, level)
	notifications[#notifications + 1] = { message = message, level = level }
end

local skills = require("customize.aiterm_skills")
local ecc = require("customize.aiterm_ecc")
local project = vim.fn.tempname()

local function write_skill(dir, name)
	vim.fn.mkdir(dir .. "/" .. name, "p")
	vim.fn.writefile({ "---", "name: " .. name, "description: " .. name, "---" }, dir .. "/" .. name .. "/SKILL.md")
end

local function origin(tool, name)
	for _, skill in ipairs(ecc.skill_list(tool, project)) do
		if skill.name == name then
			return skill.origin
		end
	end
end

for _, tool in ipairs({ "claude", "codex", "opencode" }) do
	for _, scope in ipairs({ "global", "project" }) do
		local name = tool .. "-" .. scope
		write_skill(skills.install_dir({ name = tool }, scope, project), name)
		ecc.refresh()
		assert(origin(tool, name) == (scope == "project" and "project" or "user"), name .. " is not listed")
	end

	local shared = tool .. "-shared"
	write_skill(vim.fn.expand("~/.agents/skills"), shared)
	ecc.refresh()
	assert(origin(tool, shared) == "shared")
	assert(skills.activate({ name = tool }, shared) == "ok")
	ecc.refresh()
	assert(origin(tool, shared) == "user", shared .. " is still shared after activation")
end

-- A broken optional module reports its own error once, not just "failed".
package.loaded["customize.aiterm_ecc"] = nil
package.preload["customize.aiterm_ecc"] = function()
	error("broken ecc module")
end
local reported
package.loaded["customize.aiterm_history"] = {
	doctor = function(lines)
		reported = table.concat(lines, "\n")
	end,
}
package.loaded["customize.aiterm_flow"] = nil
package.preload["customize.aiterm_flow"] = function()
	error("broken flow module")
end
require("customize.aiterm").doctor()
assert(reported:find("broken ecc module", 1, true), reported)
assert(reported:find("broken flow module", 1, true), reported)
assert(vim.wait(1000, function()
	return #notifications > 0
end))
assert(notifications[1].level == vim.log.levels.ERROR, "not reported as an error")
assert(notifications[1].message:find("broken ecc module", 1, true), notifications[1].message)
