-- TESTS/stats_view_spec.lua — `:Reposcope stats` (reposcope.utils.stats.show_stats).
--
-- Nothing is counted with `metrics = false`, the default. The window then says
-- so and how to turn counting on, instead of showing zeros that read like a
-- broken counter.

return function(H)
  local config = require("reposcope.config")
  local stats = require("reposcope.utils.stats")
  local saved = config.options.metrics
  local saved_stats = config.options.stats

  local function shown()
    stats.show_stats()
    local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
    local text = table.concat(lines, "\n")
    -- The float wraps: a line wider than the window pushes the last line out of its height.
    local win_width = vim.api.nvim_win_get_width(0)
    for _, line in ipairs(lines) do
      H.ok(vim.fn.strdisplaywidth(line) <= win_width, "the window fits the line: " .. line)
    end
    stats.close_stats()
    return text
  end

  local ok, err = pcall(function()
    config.options.metrics = false
    local off = shown()
    H.contains(off, "Reposcope Request Statistics", "the window opens")
    H.contains(off, "Counting is off (metrics = false)", "and says that nothing is counted")
    H.contains(off, "setup({ metrics = true })", "and how to turn it on")

    config.options.metrics = true
    local on = shown()
    H.excludes(on, "Counting is off", "with metrics on there is no such line")
    H.contains(on, "Successful requests", "only the counters")

    if vim.fn.exists("&winborder") == 1 then
      local winborder, seen = vim.o.winborder, {}
      for _, option in ipairs({ "", "double" }) do
        vim.o.winborder = option
        stats.show_stats()
        seen[#seen + 1] = vim.api.nvim_win_get_config(0).border[1]
        stats.close_stats()
      end
      vim.o.winborder = winborder
      H.eq(table.concat(seen, " "), "╭ ╔", "the border is ours until 'winborder' is set")
    end

    local function border_with(opts)
      if opts then config.options.stats = opts end
      stats.show_stats()
      local border = vim.api.nvim_win_get_config(0).border
      stats.close_stats()
      return border
    end
    H.eq(border_with()[1], "╭", "the border is rounded by default")
    H.eq(border_with({ border = "double" })[1], "╔", "stats.border picks another")
    H.eq(border_with({ border = { "x" } })[1], "x", "or its own characters")
    local none = border_with({ border = "none" })
    H.ok(none == nil or none == "none", "or none")
    if vim.fn.exists("&winborder") == 1 then
      local winborder = vim.o.winborder
      vim.o.winborder = "double"
      local single, empty = border_with({ border = "single" }), border_with({ border = "" })
      vim.o.winborder = winborder
      H.eq(single[1], "┌", "stats.border wins over 'winborder'")
      H.ok(empty == nil or empty == "none", "an empty one too")
    end
  end)

  config.options.metrics = saved
  config.options.stats = saved_stats
  if not ok then error(err, 0) end
end
