-- TESTS/new_search_spec.lua -- what a search does with the filter and sort mode of the one before.
--
-- A new search forgets both; the same search again (a refresh) applies them to the new results. Real cache, filter,
-- sort, provider chain and session; only the API client is replaced, so no request is made. The UI stays closed.

return function(H)
  local dir, cleanup = H.fixture("new_search")
  local config = require("reposcope.config")
  local cache = require("reposcope.cache.repository_cache")
  local prompt_config = require("reposcope.ui.prompt.prompt_config")
  local prompt_state = require("reposcope.state.ui.prompt_state")

  local ui_state = require("reposcope.state.ui.ui_state")

  local saved = {
    closed = ui_state.is_closed(),
    path_fn = config.get_session_path,
    provider = config.options.provider,
    fields = vim.deepcopy(prompt_config.get_fields()),
    input = vim.deepcopy(prompt_state.input),
  }
  ui_state.set_closed(true) -- no list to draw, no README to fetch
  config.get_session_path = function() return dir .. "/session.json" end

  local BODY = vim.json.encode({
    total_count = 3,
    items = {
      { name = "lamp", description = "lua", owner = { login = "a" }, stargazers_count = 1 },
      { name = "ember", description = "rust", owner = { login = "b" }, stargazers_count = 5 },
      { name = "torch", description = "lua", owner = { login = "c" }, stargazers_count = 9 },
    },
  })

  ---@param fn fun(m: table): nil
  local function with_search(fn)
    local requests = {}
    H.with_stubs({
      ["reposcope.network.clients.api_client"] = {
        request = function(_, url, callback) requests[#requests + 1] = { url = url, answer = callback } end,
      },
      ["reposcope.state.query_stats"] = { record = function() end },
    }, {
      "reposcope.providers.github.repositories.repository_fetcher",
      "reposcope.providers.github.repositories.repository_manager",
      "reposcope.providers.github.entrypoint",
      "reposcope.providers.gitlab.repositories.repository_fetcher",
      "reposcope.providers.gitlab.repositories.repository_manager",
      "reposcope.providers.gitlab.entrypoint",
      "reposcope.controllers.provider_controller",
      "reposcope.ui.actions.filter_repos",
      "reposcope.ui.actions.sort_prompt",
      "reposcope.ui.prompt.prompt_input",
      "reposcope.state.session_state",
    }, function()
      config.options.provider = "github"
      prompt_config.set_fields({ "keywords" })
      cache.clear()
      cache.origin = nil

      local m = {
        requests = requests,
        filter = require("reposcope.ui.actions.filter_repos"),
        sort = require("reposcope.ui.actions.sort_prompt"),
        input = require("reposcope.ui.prompt.prompt_input"),
        session = require("reposcope.state.session_state"),
      }
      ---Answers the last request and lets the scheduled part of the search run.
      function m.answer(body)
        requests[#requests].answer(body or BODY)
        H.drain()
      end
      ---<CR> with `text` in the prompt.
      function m.enter(text)
        prompt_state.set_field_text("keywords", text)
        m.input.on_enter()
      end
      ---The names in the list, in order, and the remembered filter and sort mode.
      function m.view()
        local names = vim.tbl_map(function(repo) return repo.name end, cache.get().items)
        return table.concat(names, ",") .. "|" .. m.filter.get_current_filter() .. "|" .. m.sort.get_current_sort()
      end
      ---A search for `light`, filtered and sorted.
      function m.narrowed()
        m.enter("light")
        m.answer()
        m.filter.apply_filter("lua")
        m.sort.apply_sort("stars")
        H.eq(m.view(), "torch,lamp|lua|stars", "the results are filtered and sorted")
      end
      fn(m)
    end)
  end

  local ok, err = pcall(function()
    -- Another text ------------------------------------------------------------
    with_search(function(m)
      m.narrowed()
      m.enter("other")
      m.answer()
      H.eq(m.view(), "lamp,ember,torch||relevance", "a new search starts without the former filter and sort mode")
    end)

    -- Set while the answer was on its way: that was for the former list --------
    with_search(function(m)
      m.narrowed()
      m.enter("other")
      m.filter.apply_filter("lamp")
      m.sort.apply_sort("name")
      m.answer()
      H.eq(m.view(), "lamp,ember,torch||relevance", "what is remembered is what the new list shows")
    end)

    -- The same search again ---------------------------------------------------
    with_search(function(m)
      m.narrowed()
      m.enter("light")
      m.answer()
      H.eq(#m.requests, 2, "the same text asks again")
      H.eq(m.view(), "torch,lamp|lua|stars", "and the refreshed results are filtered and sorted as before")

      m.enter("light")
      m.answer('{"total_count":0,"items":[]}')
      H.eq(m.view(), "|lua|stars", "a refresh without a hit has nothing to sort")
    end)

    -- The same text on another provider is another search ---------------------
    with_search(function(m)
      m.narrowed()
      config.options.provider = "gitlab"
      m.enter("light")
      H.contains(m.requests[2].url, "gitlab.com", "the other provider is asked")
      m.answer('[{"path":"glow","description":"go","namespace":{"full_path":"g"},"star_count":1}]')
      H.eq(m.view(), "glow||relevance", "and its results come as they are")
    end)

    -- The start view put the favorites into the list --------------------------
    with_search(function(m)
      m.narrowed()
      cache.set({ total_count = 1, items = { { name = "fav", owner = { login = "f" }, description = "d" } } }, true)
      cache.origin = "favorites"
      m.enter("light")
      m.answer()
      H.eq(m.view(), "lamp,ember,torch||relevance", "with the favorites on screen it is no refresh")
    end)

    -- A restored session ------------------------------------------------------
    with_search(function(m)
      m.enter("light")
      m.answer()
      m.session.save()

      m.filter.apply_filter("lua")
      m.sort.apply_sort("stars")
      m.session.restore()
      m.answer()
      H.eq(m.view(), "lamp,ember,torch||relevance", "a session without filter and sort mode resets both")
    end)
    with_search(function(m)
      m.narrowed()
      m.session.save()
      m.enter("other")
      m.answer()

      m.session.restore()
      m.answer()
      H.eq(m.view(), "torch,lamp|lua|stars", "a session brings its own filter and sort mode")
      H.eq(m.input.get_last_query(), "light", "its search is the last one, so saving again keeps it")
      m.enter("light")
      m.answer()
      H.eq(m.view(), "torch,lamp|lua|stars", "and <CR> on the restored prompt refreshes it")
    end)
  end)

  ui_state.set_closed(saved.closed)
  config.get_session_path = saved.path_fn
  config.options.provider = saved.provider
  prompt_config.set_fields(saved.fields)
  prompt_state.input = saved.input
  cache.clear()
  cache.clear_relevance_result()
  cache.origin = nil
  require("reposcope.state.requests_state").clear_all_requests()
  cleanup()
  if not ok then error(err, 0) end
end
