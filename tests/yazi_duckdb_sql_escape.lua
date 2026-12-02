-- Intent (DOTF-2 high finding): a crafted csv/tsv/parquet/xlsx file name must
-- not be able to end the SQL string literal in duckdb.yazi and run its own
-- statements. Runs offline: yazi's globals are stubbed, the plugin's real
-- main.lua is loaded, and the real duckdb binary is used when installed.
local root = arg and arg[1] or vim.fn.getcwd()
local plugin = root .. "/.config/yazi/plugins/duckdb.yazi/main.lua"
local tmp = vim.fn.tempname()
vim.fn.mkdir(tmp, "p")
local canary = tmp .. "/pwned"

local captured = {}
local have_duckdb = vim.fn.executable("duckdb") == 1

local function mkurl(path)
	return setmetatable({ name = path:match("[^/]*$") }, { __tostring = function() return path end })
end

_G.Url = mkurl
_G.ya = {
	sync = function(fn)
		local state = {}
		return function(...) return fn(state, ...) end
	end,
	-- Distinct per file so the plugin's bad_cache list from one run cannot skip the next.
	file_cache = function(job) return mkurl(tmp .. "/cache_" .. tostring(job.file.url):match("%.(%w+)$")) end,
	err = function() end,
	dbg = function() end,
}
_G.fs = { cha = function() return nil end }
_G.Command = { PIPED = 1 }
setmetatable(_G.Command, {
	__call = function()
		local cmd = { args = {} }
		function cmd:arg(a) self.args = a return self end
		function cmd:stdout() return self end
		function cmd:stderr() return self end
		function cmd:spawn()
			table.insert(captured, self.args)
			local args = self.args
			return {
				wait_with_output = function()
					local out = { status = { success = true }, stdout = "", stderr = "" }
					if have_duckdb then
						local r = vim.system(vim.list_extend({ "duckdb", "-init", "/dev/null" }, args)):wait()
						out.status.success = r.code == 0
						out.stdout, out.stderr = r.stdout, r.stderr
					end
					return out
				end,
			}
		end
		return cmd
	end,
})

local M = dofile(plugin)
local failures = {}
for _, ext in ipairs({ "csv", "tsv", "parquet", "xlsx" }) do
	vim.fn.delete(canary)
	captured = {}
	-- Doubling the quote and appending a COPY would write `canary` if unescaped.
	local name = string.format("x');COPY (SELECT 1) TO '%s' (FORMAT csv);--.%s", canary, ext)
	M:preload({ file = { url = mkurl(tmp .. "/" .. name) }, skip = 0 })
	local seen_name = false
	for _, args in ipairs(captured) do
		for _, a in ipairs(args) do
			-- The name must appear only with every ' doubled.
			if a:find("x'');COPY", 1, true) then seen_name = true end
			if a:find("x');COPY", 1, true) then
				table.insert(failures, ext .. ": unescaped quote reached SQL: " .. a)
			end
		end
	end
	if ext ~= "parquet" and ext ~= "xlsx" and not seen_name then
		-- csv/tsv go through the read_csv probe, which embeds the name.
		table.insert(failures, ext .. ": file name never reached SQL, test is not exercising the plugin")
	end
	if vim.uv.fs_stat(canary) then
		table.insert(failures, ext .. ": crafted file name wrote " .. canary)
	end
end

vim.fn.delete(tmp, "rf")
if #failures > 0 then
	io.stderr:write("FAIL:\n" .. table.concat(failures, "\n") .. "\n")
	os.exit(1)
end
print("yazi duckdb sql escape OK" .. (have_duckdb and " (with real duckdb)" or " (no duckdb: SQL text only)"))
