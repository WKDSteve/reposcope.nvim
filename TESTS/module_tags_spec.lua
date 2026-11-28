-- TESTS/module_tags_spec.lua — every `---@module` tag under lua/ names the module its file is: `lua/a/b.lua` is
-- `a.b`, and `lua/a/b/init.lua` is `a.b` too, never `a.b.init`. docmap.nvim reports a tag that differs as the error
-- `module-path-mismatch` (four init.lua files carried `.init` until 2026-11-28), and LuaLS takes the tag as the name of
-- the module.
-- @scans-data

return function(H)
  local root = vim.fn.getcwd():gsub("\\", "/")
  local files = vim.fn.globpath(root .. "/lua", "**/*.lua", false, true)
  H.ok(#files > 0, "lua/ holds the modules of the plugin")
  local wrong = {}
  for _, file in ipairs(files) do
    file = file:gsub("\\", "/")
    local rel = file:sub(#root + 6) -- after "<root>/lua/"
    local expected = rel:gsub("/init%.lua$", ""):gsub("%.lua$", ""):gsub("/", ".")
    for _, line in ipairs(vim.fn.readfile(file, "", 5)) do
      local tag = line:match("^%-%-%-@module%s+['\"]?([%w%._%-@]+)['\"]?")
      if tag then
        if tag ~= expected then wrong[#wrong + 1] = ("%s: @module %s, expected %s"):format(rel, tag, expected) end
        break
      end
    end
  end
  H.eq(table.concat(wrong, "; "), "", "every @module tag matches its path")
end
