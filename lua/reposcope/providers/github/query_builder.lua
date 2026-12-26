---@module 'reposcope.providers.github.query_builder'
---@brief Builds GitHub-compatible search query strings from prompt input.
---@description
--- This module transforms a structured input table (from `prompt_input.collect()`)
--- into a GitHub search query string, respecting filter keys like `owner`, `language`, `topic`
--- and appending all other text as loose keywords.

---@class QueryBuilder : QueryBuilderModule
local M = {}

-- List of Reposcope Prompt filter keys for Github
local FILTER_KEYS = {
  owner = "user",
  topic = "topic",
  language = "language",
  stars = "stars",
  org = "org",
}

---Builds a search query string from prompt input
---@see reposcope.providers.codeberg.query_builder.build, reposcope.providers.gitlab.query_builder.build
---@param input table<string, string>
---@return Query
function M.build(input)
  if type(input) ~= "table" then return "" end

  local query_parts = {}

  for field, value in vim.spairs(input) do -- a fixed order: the text is what tells a refresh from a new search
    if type(value) == "string" and value ~= "" then
      if FILTER_KEYS[field] then
        table.insert(query_parts, FILTER_KEYS[field] .. ":" .. value)
      elseif field ~= "prefix" then
        table.insert(query_parts, value)
      end
    end
  end

  local final_query = table.concat(query_parts, " ")

  return final_query
end

return M
