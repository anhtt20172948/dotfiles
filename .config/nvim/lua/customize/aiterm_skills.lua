-- Skills for the AI tools: the directories each tool reads, and the vercel-labs/skills CLI
-- (`npx skills add/find/use/init`). The CLI keeps NO source/lockfile, so provenance is recorded
-- here by diffing the skill dir before and after an add, for <leader>aS to show.
local M = {}

-- What the actions need from the AI terminal; customize.aiterm passes it to M.setup().
local host

function M.setup(h)
	host = h
end

-- "Universal" dir the vercel skills CLI often writes to; claude/codex/opencode do NOT read it.
-- M.activate() symlinks from here into the tool's real dir.
local AGENTS_SKILLS = vim.fn.expand("~/.agents/skills")

local function xdg_config()
	local x = vim.env.XDG_CONFIG_HOME
	return (x and x ~= "") and x or vim.fn.expand("~/.config")
end

local function codex_home()
	local x = vim.env.CODEX_HOME
	return (x and x ~= "") and x or vim.fn.expand("~/.codex")
end

-- The one list of skill directories per tool and scope, in read priority (the earliest wins on a
-- repeated name). `install` is the entry `npx skills add` writes to (the CLI's path table), so
-- nothing is installed where the picker does not look. codex keeps its built-in skills one level
-- deeper in .system/; ECC writes opencode skills to ~/.opencode/skills.
local function global_dirs(name)
	if name == "claude" then
		return { install = 1, vim.fn.expand("~/.claude/skills") }
	elseif name == "codex" then
		return { install = 1, codex_home() .. "/skills", codex_home() .. "/skills/.system" }
	elseif name == "opencode" then
		return { install = 2, vim.fn.expand("~/.opencode/skills"), xdg_config() .. "/opencode/skills" }
	end
end

-- Relative to the repo.
local PROJECT_DIRS = {
	claude = { install = 1, ".claude/skills" },
	codex = { install = 2, ".codex/skills", ".agents/skills" },
	opencode = { install = 2, ".opencode/skills", ".agents/skills" },
}

-- Dir the CLI installs into for (tool, scope "global"|"project").
function M.install_dir(tool, scope, cwd)
	if scope == "project" then
		local d = PROJECT_DIRS[tool.name]
		return d and cwd .. "/" .. d[d.install]
	end
	local d = global_dirs(tool.name)
	return d and d[d.install]
end

-- Directories the tool reads skills from, as { dir, scope }: the repo's own (only with cwd), then
-- the HOME ones, then the not-yet-activated shared dir. ~/.agents/skills is scope="shared" because
-- the tools do not read it: listing it as usable would advertise a skill the tool cannot see.
function M.read_dirs(name, cwd)
	local global = global_dirs(name)
	if not global then
		return {}
	end
	local out = {}
	for _, rel in ipairs(cwd and PROJECT_DIRS[name] or {}) do
		out[#out + 1] = { dir = cwd .. "/" .. rel, scope = "project" }
	end
	for _, dir in ipairs(global) do
		out[#out + 1] = { dir = dir, scope = "global" }
	end
	out[#out + 1] = { dir = AGENTS_SKILLS, scope = "shared" }
	return out
end

local function have_npx()
	if vim.fn.executable("npx") == 1 then
		return true
	end
	host.notify("aiterm: `npx` not on PATH (Node is needed) to run the skills CLI", "warn")
	return false
end

-- Skill names (subdirectories) in a skills dir - the basis for the diff.
local function skill_dir_names(dir)
	local set = {}
	if not dir then
		return set
	end
	local ok, it = pcall(vim.fs.dir, dir)
	if not ok then
		return set
	end
	for n, kind in it do
		if kind == "directory" then
			set[n] = true
		end
	end
	return set
end

-- provenance: tool -> { skillName -> { source, scope } }. Persisted across nvim runs.
local skill_src = {}
local function skill_src_file()
	return vim.fs.joinpath(vim.fn.stdpath("state"), "aiterm-skill-sources.json")
end
function M.load_sources()
	local ok, lines = pcall(vim.fn.readfile, skill_src_file())
	if not ok or not lines or #lines == 0 then
		return
	end
	local ok2, d = pcall(vim.json.decode, table.concat(lines, "\n"))
	if ok2 and type(d) == "table" then
		skill_src = d
	end
end
local function save_skill_src()
	pcall(vim.fn.writefile, { vim.json.encode(skill_src) }, skill_src_file())
end
-- Provenance of 1 skill (nil when it was not added by aiterm).
function M.source(tool, name)
	return (skill_src[tool] or {})[name]
end

-- Record provenance for skills that NEWLY appear in the dir after add.
local function record_new_skills(tname, dir, before, source, scope)
	local after = skill_dir_names(dir)
	skill_src[tname] = skill_src[tname] or {}
	local n = 0
	for name in pairs(after) do
		if not before[name] then
			skill_src[tname][name] = { source = source, scope = scope }
			n = n + 1
		end
	end
	if n > 0 then
		save_skill_src()
	end
	return n
end

-- add: confirm -> run `npx skills add` in the pane (the skill selection TUI is interactive,
-- so NO -y) -> on_exit records provenance + refreshes the ECC cache.
function M.add()
	if not have_npx() then
		return
	end
	local cfg = host.config().skills
	-- items: each source is {src,desc}; plus an {enter=true} sentinel.
	local items = {}
	for _, s in ipairs(cfg.sources or {}) do
		items[#items + 1] = s
	end
	items[#items + 1] = { enter = true }
	vim.ui.select(items, {
		prompt = "Skills source:",
		format_item = function(it)
			if it.enter then
				return "Enter source…"
			end
			return it.src .. "  —  " .. (it.desc or "")
		end,
	}, function(it)
		if not it then
			return
		end
		local src
		if it.enter then
			src = vim.fn.input("owner/repo or URL: ")
			if src == "" then
				return
			end
		else
			src = it.src
		end
		local names = {}
		for _, t in ipairs(host.config().tools) do
			names[#names + 1] = t.name
		end
		vim.ui.select(names, { prompt = "Install skills into which tool?" }, function(tname)
			if not tname then
				return
			end
			local tool = host.find_tool(tname)
			if not tool then
				return
			end
			local agent = (cfg.agent_id or {})[tname] or tname
			local argv = { "npx", "skills", "add", src, "-a", agent }
			if cfg.scope == "global" then
				argv[#argv + 1] = "-g"
			end
			if cfg.copy then
				argv[#argv + 1] = "--copy"
			end
			local prompt = ("Run: %s\n\nDownload & install third-party skills into %s (scope %s)."):format(
				table.concat(argv, " "),
				tname,
				cfg.scope
			)
			if vim.fn.confirm(prompt, "&Yes\n&No", 2) ~= 1 then
				return
			end
			-- snapshot the target dir BEFORE installing to diff out the new skills.
			local dir = M.install_dir(tool, cfg.scope, host.project_cwd())
			local before = skill_dir_names(dir)
			host.run(tool, {
				cmd = argv,
				cwd = host.project_cwd(),
				title = "skills add",
				on_exit = function()
					local added = record_new_skills(tname, dir, before, src, cfg.scope)
					local e = host.ecc()
					if e then
						e.refresh() -- new skills show up in <leader>aS
					end
					host.notify(("skills add: +%d skill(s) from %s -> %s"):format(added, src, tname), "info")
				end,
			})
		end)
	end)
end

-- find: `npx skills find [query]` - fzf TUI to discover skills (skills.sh + GitHub) in the pane.
function M.find()
	if not have_npx() then
		return
	end
	local q = vim.fn.input("skills find (query, empty = browse): ")
	local argv = { "npx", "skills", "find" }
	if q ~= "" then
		argv[#argv + 1] = q
	end
	host.run(host.pane_tool(), {
		cmd = argv,
		cwd = host.project_cwd(),
		title = "skills find",
		on_exit = function()
			local e = host.ecc()
			if e then
				e.refresh()
			end
		end,
	})
end

-- use: `npx skills use <source[@skill]>` generates a prompt (does NOT install) and sends it
-- to the AI session.
-- Runs via vim.system (no TTY), so @skill SHOULD be given; a timeout prevents hangs.
function M.use()
	if not have_npx() then
		return
	end
	local cfg = host.config().skills
	local first = cfg.sources and cfg.sources[1]
	local default = type(first) == "table" and first.src or (first or "")
	local spec = vim.fn.input({ prompt = "skills use source[@skill]: ", default = default })
	if spec == "" then
		return
	end
	host.notify(("skills use: resolving %s…"):format(spec), "info")
	vim.system(
		{ "npx", "skills", "use", spec },
		{ text = true, timeout = 60000 },
		vim.schedule_wrap(function(r)
			local out = r.stdout and vim.trim(r.stdout) or ""
			if r.code ~= 0 or out == "" then
				local why = (r.stderr and vim.trim(r.stderr) ~= "") and vim.trim(r.stderr)
					or ("exit " .. tostring(r.code))
				host.notify(("skills use failed (%s) - try adding @skill"):format(why), "warn")
				return
			end
			host.send(r.stdout, { submit = true })
		end)
	)
end

-- init: `npx skills init [name]` scaffolds a SKILL.md in the repo (project-level skill).
function M.init()
	if not have_npx() then
		return
	end
	local name = vim.fn.input("new skill name (empty = current directory): ")
	local argv = { "npx", "skills", "init" }
	if name ~= "" then
		argv[#argv + 1] = name
	end
	host.run(host.pane_tool(), {
		cmd = argv,
		cwd = host.project_cwd(),
		title = "skills init",
	})
end

-- Skill names (subdirectories with a SKILL.md) in ~/.agents/skills.
local function agents_skill_names()
	local out = {}
	local ok, it = pcall(vim.fs.dir, AGENTS_SKILLS)
	if not ok then
		return out
	end
	for n, kind in it do
		if (kind == "directory" or kind == "link") and vim.uv.fs_stat(AGENTS_SKILLS .. "/" .. n .. "/SKILL.md") then
			out[#out + 1] = n
		end
	end
	return out
end

-- Symlink ~/.agents/skills/<name> -> <the tool's real global skill dir>/<name> so the tool
-- can READ it. Returns "ok" | "exists" | "error". Idempotent.
function M.activate(tool, name)
	local dst = M.install_dir(tool, "global") .. "/" .. name
	if vim.uv.fs_stat(dst) then
		return "exists"
	end
	vim.fn.mkdir(vim.fn.fnamemodify(dst, ":h"), "p")
	local ok = vim.uv.fs_symlink(AGENTS_SKILLS .. "/" .. name, dst)
	return ok and "ok" or "error"
end

-- Activate a 'shared' skill (~/.agents/skills) into the tool's real dir: pick a skill (or
-- all) + tool -> symlink. Afterwards the skill shows scope=global and the tool reads it.
function M.activate_shared()
	local names = agents_skill_names()
	if #names == 0 then
		host.notify("~/.agents/skills is empty - no skill to activate", "info")
		return
	end
	local ALL = "★ all"
	local choices = { ALL }
	vim.list_extend(choices, names)
	vim.ui.select(choices, { prompt = "Activate shared skill:" }, function(pick)
		if not pick then
			return
		end
		local toolnames = {}
		for _, t in ipairs(host.config().tools) do
			toolnames[#toolnames + 1] = t.name
		end
		vim.ui.select(toolnames, { prompt = "Activate into which tool?" }, function(tn)
			if not tn then
				return
			end
			local tool = host.find_tool(tn)
			if not tool then
				return
			end
			local list = pick == ALL and names or { pick }
			local ok = 0
			for _, n in ipairs(list) do
				if M.activate(tool, n) ~= "error" then
					ok = ok + 1
				end
			end
			local e = host.ecc()
			if e then
				e.refresh()
			end
			host.notify(("activated %d skill(s) -> %s (open <leader>aS)"):format(ok, tn), "info")
		end)
	end)
end

-- Menu skills (<leader>aV): Add / Find / Use / Init / Activate / Browse.
function M.menu()
	vim.ui.select({
		{ k = "add", label = "Add skills…" },
		{ k = "find", label = "Find / discover…" },
		{ k = "use", label = "Use one-off (send to session)…" },
		{ k = "init", label = "Init new skill…" },
		{ k = "activate", label = "Activate shared (~/.agents/skills)…" },
		{ k = "browse", label = "Browse installed  (<leader>aS)" },
	}, {
		prompt = "Skills:",
		format_item = function(a)
			return a.label
		end,
	}, function(c)
		if not c then
			return
		end
		local fn = ({
			add = M.add,
			find = M.find,
			use = M.use,
			init = M.init,
			activate = M.activate_shared,
			browse = host.browse,
		})[c.k]
		if fn then
			fn()
		end
	end)
end

return M
