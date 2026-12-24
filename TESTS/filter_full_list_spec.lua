-- TESTS/filter_full_list_spec.lua -- a filter searches all results, not what the filter before it left over.
--
-- Real cache, filter and sort; the UI stays closed, so nothing is drawn and nothing is fetched.

return function(H)
  local cache = require("reposcope.cache.repository_cache")
  local ui_state = require("reposcope.state.ui.ui_state")
  local was_closed = ui_state.is_closed()
  ui_state.set_closed(true)

  local function repo(name, stars, description)
    return { name = name, owner = { login = "o" }, description = description, stargazers_count = stars }
  end

  ---@param fn fun(filter: table, sort: table, view: fun(): string): nil
  local function with_results(fn)
    H.with_stubs(nil, { "reposcope.ui.actions.filter_repos", "reposcope.ui.actions.sort_prompt" }, function()
      local filter = require("reposcope.ui.actions.filter_repos")
      local sort = require("reposcope.ui.actions.sort_prompt")
      cache.set({
        total_count = 4,
        items = { repo("lamp", 1, "lua"), repo("ember", 5, "rust"), repo("torch", 9, "lua"), repo("candle", 3, "c") },
      }, true)
      fn(filter, sort, function()
        local names = vim.tbl_map(function(item) return item.name end, cache.get().items)
        return table.concat(names, ",") .. "|" .. filter.get_current_filter() .. "|" .. sort.get_current_sort()
      end)
    end)
  end

  local ok, err = pcall(function()
    with_results(function(filter, _, view)
      filter.apply_filter("lua")
      H.eq(view(), "lamp,torch|lua|relevance", "the first filter")
      filter.apply_filter("rust")
      H.eq(view(), "ember|rust|relevance", "the second one finds what the first had hidden")
      filter.apply_filter("no such text")
      filter.apply_filter("l")
      H.eq(view(), "lamp,torch,candle|l|relevance", "also after one that matched nothing")
      H.eq(#cache.get_all_items(), 4, "the full list stays complete")
    end)

    with_results(function(filter, sort, view)
      sort.apply_sort("stars")
      filter.apply_filter("lua")
      H.eq(view(), "torch,lamp|lua|stars", "the matches come in the chosen order")
      filter.apply_filter("l")
      H.eq(view(), "torch,candle,lamp|l|stars", "for the next filter too")
    end)

    -- A search is on its way: its results are not there yet, the former list is what can be filtered.
    with_results(function(filter, _, view)
      cache.clear_relevance_result()
      filter.apply_filter("rust")
      H.eq(view(), "ember|rust|relevance", "the list on screen is filtered")
    end)

    -- The full list is the answer as it came, with the gaps an API leaves.
    with_results(function(filter)
      cache.set({ total_count = 2, items = { { name = "bare" }, repo("lamp", 1, "lua") } }, true)
      filter.apply_filter("bare")
      H.eq(#cache.get().items, 1, "a repository without owner and description is found")
    end)
  end)

  cache.clear()
  cache.clear_relevance_result()
  ui_state.set_closed(was_closed)
  if not ok then error(err, 0) end
end
