---@module 'reposcope.providers.github.query_builder'
---@brief Builds GitHub-compatible search query strings from prompt input.
---@description
--- This module transforms a structured input table (from `prompt_input.collect()`)
--- into a GitHub search query string, respecting filter keys like `owner`, `language`, `topic`
--- and appending all other text as loose keywords.
---
--- The account a repository belongs to is `user:` in GitHub's documentation of the repository search. The prompt
--- calls it "owner", so `owner:` is written as `user:`, from the field as well as typed into the text.

---@class QueryBuilder : QueryBuilderModule
local M = {}

-- Prompt fields that are a qualifier of GitHub's search, and the name GitHub gives each
local FILTER_KEYS = {
  owner = "user",
  topic = "topic",
  language = "language",
  stars = "stars",
  org = "org",
}

---Writes the qualifier `owner:` as `user:`. Only at the start of a word (`-owner:`, its negation, included) and with
---a value behind it, never inside double quotes: there it is text to search for.
---@param text string
---@return string
function M.owner_to_user(text)
  local out = {}
  local quoted, word_start = false, true
  local i = 1
  while i <= #text do
    local minus, value = text:match("^(%-?)[Oo][Ww][Nn][Ee][Rr]:()%S", i)
    if minus and word_start and not quoted then
      out[#out + 1] = minus .. "user:"
      i = value
      word_start = false
    else
      local char = text:sub(i, i)
      if char == "\\" then -- an escaped quote opens and closes nothing
        char = text:sub(i, i + 1)
      elseif char == '"' then
        quoted = not quoted
      end
      out[#out + 1] = char
      i = i + #char
      word_start = char:find("^%s$") ~= nil
    end
  end
  return table.concat(out)
end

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
        table.insert(query_parts, M.owner_to_user(value))
      end
    end
  end

  local final_query = table.concat(query_parts, " ")

  return final_query
end

return M
