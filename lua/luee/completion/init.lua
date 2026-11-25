local M = {}

local function is_ident(s)
  return string.match(s, "^[%w_][%w%d_]*$") ~= nil
end

local function get_keys(tbl, prefix)
  if type(tbl) ~= "table" then return {} end
  local items = {}
  for k in pairs(tbl) do
    if type(k) == "string" and k:sub(1, #prefix) == prefix
        or type(k) == "integer"
    then
      items[#items + 1] = k
    end
  end
  -- `pairs` order is unstable; prefer plain identifiers, then sort the rest
  -- ignoring punctuation so `abc.def` comes before `a word`.
  table.sort(items, function(a, b)
    local a_ident = type(a) == "string" and is_ident(a)
    local b_ident = type(b) == "string" and is_ident(b)
    if a_ident ~= b_ident then return a_ident end
    return (tostring(a):gsub("%W", "")) < (tostring(b):gsub("%W", ""))
  end)
  return items
end

---@param before string
---@return (string|integer)[] path indexing path
local function parse_parts(before)
  local parts = {}
  while true do
    local prefix = "^(.*)"
    local rest, index = before:match(prefix .. "%.([%w_]+)$")
    if not rest then
      rest, index = before:match(prefix .. "%.'([^']*)'$")
    end
    if not rest then
      rest, index = before:match(prefix .. '%."([^"]*)"$')
    end
    if not rest then
      rest, index = before:match(prefix .. "%['([^']+)'%]$")
    end
    if not rest then
      rest, index = before:match(prefix .. '%["([^"]+)"%]$')
    end
    if not rest then
      rest, index = before:match(prefix .. '%[(%d+)%]')
      index = tonumber(index)
    end

    if not rest then
      break
    end

    table.insert(parts, 1, index)
    before = rest
  end

  if before ~= "" then
    table.insert(parts, 1, before)
  end

  return parts
end

---@param arg string
---@return (string|integer)[] path indexing path
---@return string ending_ident last identifier we want to complete
local function parse_path(arg)
  -- cursor inside an unfinished dot-quoted key: `tbl.'foo `
  local before, quoted = arg:match("^(.*)%.'([^']*)$")
  if not before then
    before, quoted = arg:match('^(.*)%."([^"]*)$')
  end
  if before then
    return parse_parts(before), quoted
  end

  local ending_ident = arg:match "([%w_][%w%d_]*)$" or ""
  before = arg:sub(1, #arg - #ending_ident)
  if before:sub(-1) == "." then
    before = before:sub(1, -2)
  end

  return parse_parts(before), ending_ident
end

---@param parts (string|integer)[] path segments
---@return string?
local function index_path_to_expr(parts)
  local path = ''
  for _, part in ipairs(parts) do
    if path == '' then -- first loop
      path = tostring(part)
    elseif type(part) == "string" and is_ident(part) then
      path = path .. '.' .. part
    elseif type(part) == "string" then
      path = path .. ".'" .. part .. "'"
    else
      path = path .. '[' .. vim.inspect(part) .. ']'
    end
  end

  return path
end

---@param ArgLead string
---@param CmdLine string
---@param CursorPos string
---@return table
function M.complete(ArgLead, CmdLine, CursorPos)
  local parts, prefix = parse_path(ArgLead)
  if prefix == "" and #parts == 0 then
    return {}
  end
  local tbl = _G
  for _, part in ipairs(parts) do
    tbl = tbl[part]
    if tbl == nil then return {} end
  end
  local keys = get_keys(tbl, prefix)
  local head = #parts > 0
      and (index_path_to_expr(parts) or "")
      or ""
  for i, k in ipairs(keys) do
    if #parts > 0 then
      keys[i] = index_path_to_expr({ head, k })
    else
      keys[i] = k
    end
  end
  return keys
end

return M
