-- TESTS/filter_and_sort_spec.lua -- the filter and the sort mode act together: undoing one keeps the other.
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
    with_results(function(filter, sort, view)
      filter.apply_filter("lua")
      sort.apply_sort("stars")
      H.eq(view(), "torch,lamp|lua|stars", "filtered and sorted")
      sort.apply_sort("relevance")
      H.eq(view(), "lamp,torch|lua|relevance", "`sort relevance` keeps the filter")
      filter.apply_filter("")
      H.eq(view(), "lamp,ember,torch,candle||relevance", "without either the results are as they came")
    end)

    with_results(function(filter, sort, view)
      sort.apply_sort("stars")
      filter.apply_filter("lua")
      filter.apply_filter("")
      H.eq(view(), "torch,ember,candle,lamp||stars", "clearing the filter keeps the sort mode")
      sort.apply_sort("relevance")
      H.eq(view(), "lamp,ember,torch,candle||relevance", "and the order they came in is still known")
    end)

    -- Nothing matches: no list to sort, and both are still undone one by one.
    with_results(function(filter, sort, view)
      sort.apply_sort("name")
      filter.apply_filter("no such text")
      H.eq(view(), "|no such text|name", "a filter without a match")
      sort.apply_sort("relevance")
      H.eq(view(), "|no such text|relevance", "is kept by `sort relevance` as well")
      filter.apply_filter("")
      H.eq(view(), "lamp,ember,torch,candle||relevance", "and cleared")
    end)
  end)

  cache.clear()
  cache.clear_relevance_result()
  ui_state.set_closed(was_closed)
  if not ok then error(err, 0) end
end
