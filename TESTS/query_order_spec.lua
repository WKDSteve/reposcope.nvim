-- TESTS/query_order_spec.lua -- the same prompt is always the same query text.
--
-- `pairs` walks a table of strings in another order in every Neovim, and in one Neovim depending on how the table was
-- filled. The query text tells a refresh from a new search and is the key of the query statistics.

return function(H)
  local FIELDS = { "keywords", "language", "stars", "topic" }
  local WANT = {
    github = "k language:l stars:s topic:t",
    gitlab = "k l s t",
    codeberg = "k l s t",
  }

  ---Calls `fn` with every order of `list`.
  local function permute(list, n, fn)
    if n == 0 then return fn(list) end
    for i = 1, n do
      list[i], list[n] = list[n], list[i]
      permute(list, n - 1, fn)
      list[i], list[n] = list[n], list[i]
    end
  end

  for name, want in pairs(WANT) do
    local build = require("reposcope.providers." .. name .. ".query_builder").build
    local seen = {}
    permute(vim.deepcopy(FIELDS), #FIELDS, function(order)
      local input = { prefix = ">" }
      for _, field in ipairs(order) do
        input[field] = field:sub(1, 1)
      end
      seen[build(input)] = true
    end)
    H.eq(table.concat(vim.tbl_keys(seen), " / "), want, name .. ": one text, however the prompt was filled")
  end
end
