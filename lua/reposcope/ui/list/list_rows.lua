---@module 'reposcope.ui.list.list_rows'
--- The rows of the list as the window draws them: each cut to the window's width. The repository cache keeps them
--- whole (selection, favorite marks and clone read them), so every way that draws them goes through `fit`.

local M = {}

local list_config = require("reposcope.ui.list.list_config")
local cut_text_for_line = require("reposcope.utils.text").cut_text_for_line

---@param rows string[]  "owner/name: description", whole
---@return string[]      a new table; `rows` stays as it is
function M.fit(rows)
  -- A favorited row gets `favorite_mark` drawn in front of it (inline virtual text), which takes columns of the
  -- window: every row leaves room for it, since a toggle redraws the marks only.
  local mark = require("reposcope.config").get_option("favorite_mark")
  local mark_width = type(mark) == "string" and vim.fn.strdisplaywidth(mark) or 0
  local width = math.floor(list_config.width - 1) - mark_width
  local out = {}
  for i = 1, #rows do
    out[i] = cut_text_for_line(0, width, rows[i])
  end
  return out
end

return M
