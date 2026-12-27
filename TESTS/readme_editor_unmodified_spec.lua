-- TESTS/readme_editor_unmodified_spec.lua — the buffer `open_editor` fills is not one the user edited: a modified one
-- holds up `:qa`, and `:wqa` fails on its `reposcope://` name.

return function(H)
  local names = { "reposcope.cache.repository_cache", "reposcope.ui.actions.readme_editor" }
  local saved = {}
  for _, name in ipairs(names) do
    saved[name] = package.loaded[name]
  end

  local repo = { name = "unmodified-repo", owner = { login = "o" } }
  require("reposcope.cache.readme_cache").set_ram("o", repo.name, "# Title\n\nbody")
  package.loaded["reposcope.cache.repository_cache"] = { get_selected = function() return repo end }
  package.loaded["reposcope.ui.actions.readme_editor"] = nil

  local ok, err = pcall(function()
    require("reposcope.ui.actions.readme_editor").open_editor()

    local found
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
      if vim.api.nvim_buf_get_name(buf):find("README.md (unmodified-repo)", 1, true) then found = buf end
    end
    H.ok(found, "the README has its buffer")
    H.eq(vim.api.nvim_buf_get_lines(found, 0, 1, false)[1], "# Title", "with the text")
    H.eq(vim.bo[found].modified, false, "and nothing to save")
    vim.api.nvim_buf_delete(found, { force = true })
  end)

  for _, name in ipairs(names) do
    package.loaded[name] = saved[name]
  end
  if not ok then error(err, 0) end
end
