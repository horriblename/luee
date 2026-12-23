---@module 'luee.types'
--[[
This module impements a pretty printer to the AST
]]
local pp = {}

---@class Ctx
---@field id integer
---@field key_id integer
local Ctx = {}
Ctx.__index = Ctx

local function new_ctx()
  return setmetatable({ id = 0, key_id = 0 }, Ctx)
end

function Ctx:next_dot_arg()
  self.id = self.id + 1
  return "_dot_arg_" .. self.id
end

function Ctx:next_dot_key()
  self.key_id = self.key_id + 1
  return "_dot_key_" .. self.key_id
end

local function iscntrl(x)
  if (x >= 0 and x <= 31) or (x == 127) then return true end
  return false
end

local function isprint(x)
  return not iscntrl(x)
end

local function fixed_string(str)
  local new_str = ""
  for i = 1, string.len(str) do
    local char = string.byte(str, i)
    if char == 34 then
      new_str = new_str .. string.format("\\\"")
    elseif char == 92 then
      new_str = new_str .. string.format("\\\\")
    elseif char == 7 then
      new_str = new_str .. string.format("\\a")
    elseif char == 8 then
      new_str = new_str .. string.format("\\b")
    elseif char == 12 then
      new_str = new_str .. string.format("\\f")
    elseif char == 10 then
      new_str = new_str .. string.format("\\n")
    elseif char == 13 then
      new_str = new_str .. string.format("\\r")
    elseif char == 9 then
      new_str = new_str .. string.format("\\t")
    elseif char == 11 then
      new_str = new_str .. string.format("\\v")
    else
      if isprint(char) then
        new_str = new_str .. string.format("%c", char)
      else
        new_str = new_str .. string.format("\\%03d", char)
      end
    end
  end
  return new_str
end

local function name2str(name)
  -- do we need escape? for e.g. {["for"] = 1}
  return name
end

local lua_keywords = {
  ["and"] = true, ["break"] = true, ["do"] = true, ["else"] = true,
  ["elseif"] = true, ["end"] = true, ["false"] = true, ["for"] = true,
  ["function"] = true, ["goto"] = true, ["if"] = true, ["in"] = true,
  ["local"] = true, ["nil"] = true, ["not"] = true, ["or"] = true,
  ["repeat"] = true, ["return"] = true, ["then"] = true, ["true"] = true,
  ["until"] = true, ["while"] = true,
}

local function is_lua_name(name)
  return type(name) == "string"
      and name:match("^[%a_][%w_]*$") ~= nil
      and not lua_keywords[name]
end

local function boolean2str(b)
  return tostring(b)
end

local function number2str(n)
  return tostring(n)
end

local function string2str(s)
  return string.format('"%s"', fixed_string(s))
end

local function op2str(op)
  if op == "or" then
    return " or "
  elseif op == "and" then
    return " and "
  elseif op == "ne" then
    return "~="
  elseif op == "eq" then
    return "=="
  elseif op == "le" then
    return "<="
  elseif op == "ge" then
    return ">="
  elseif op == "lt" then
    return "<"
  elseif op == "gt" then
    return ">"
  elseif op == "bor" then
    return "|"
  elseif op == "bxor" then
    return "~"
  elseif op == "band" then
    return "&"
  elseif op == "shl" then
    return "<<"
  elseif op == "shr" then
    return ">>"
  elseif op == "concat" then
    return ".."
  elseif op == "add" then
    return "+"
  elseif op == "sub" then
    return "-"
  elseif op == "mul" then
    return "*"
  elseif op == "idiv" then
    return "//"
  elseif op == "div" then
    return "/"
  elseif op == "mod" then
    return "%"
  elseif op == "not" then
    return " not "
  elseif op == "unm" then
    return "-"
  elseif op == "len" then
    return "#"
  elseif op == "bnot" then
    return "~"
  elseif op == "pow" then
    return "^"
  elseif op == "assign" then
    error("BUG: tried to use assignment operator as a normal operator")
  end

  error("invalid operator: " .. op)
end


function Ctx:var2str(var)
  local tag = var.tag
  local str
  if tag == "Id" then        -- `Id{ <string> }
    str = var[1]
  elseif tag == "Index" then -- `Index{ expr expr }
    str = var[1].tag == "InterpStr" and "(" .. self:exp2str(var[1]) .. ")" or self:exp2str(var[1])
    str = str .. "["
    str = str .. self:exp2str(var[2])
    str = str .. "]"
  elseif tag == "ArrowIndex" then -- `ArrowIndex{ expr* }
    if var.is_method then
      str = self:exp2str(var[2]) .. ":" .. var[3][1]
    else
      str = self:exp2str(var[2])
    end
    str = str .. "(" .. self:exp2str(var[1])
    local first_arg = var.is_method and 4 or 3
    for i = first_arg, #var do
      str = str .. ", " .. self:exp2str(var[i])
    end
    str = str .. ")"
  elseif tag == "Commat" then -- `Commat{<char>}
    str = "reg[" .. string2str(var[1]) .. "]"
  else
    error("expecting a variable, but got a " .. tag)
  end
  return str
end

function Ctx:varlist2str(varlist)
  local l = {}
  for k, v in ipairs(varlist) do
    l[k] = self:var2str(v)
  end
  return table.concat(l, ", ")
end

function Ctx:parlist2str(parlist)
  local l = {}
  local len = #parlist
  local is_vararg = false
  if len > 0 and parlist[len].tag == "Dots" then
    is_vararg = true
    len = len - 1
  end
  local i = 1
  while i <= len do
    l[i] = self:var2str(parlist[i])
    i = i + 1
  end
  if is_vararg then
    l[i] = "..."
  end
  return "(" .. table.concat(l, ", ") .. ")"
end

function Ctx:fieldlist2str(fieldlist)
  local l = {}
  for k, v in ipairs(fieldlist) do
    local tag = v.tag
    if tag == "Pair" then -- `Pair{ expr expr }
      l[k] = string.format("[%s]", self:exp2str(v[1])) .. " = " .. self:exp2str(v[2])
    else                  -- expr
      l[k] = self:exp2str(v)
    end
  end
  if #l > 0 then
    return "{ " .. table.concat(l, ", ") .. " }"
  else
    return "{}"
  end
end

function Ctx:methpipe2str(exp)
  local lhs = exp[2]
  local rhs = exp[3]
  if rhs.tag == "Call" then
    local call = {
      tag = "Invoke",
      pos = exp.pos,
      end_pos = exp.end_pos,
      [1] = lhs,
      [2] = rhs[1],
      [3] = rhs[2],
    }
    for i = 3, #exp[3] do
      call[i + 1] = exp[3][i]
    end

    return self:exp2str(call)
  elseif rhs.tag == "Id" then
    local call = {
      tag = "Invoke",
      pos = exp.pos,
      end_pos = exp.end_pos,
      [1] = lhs,
      [2] = {
        tag = "String",
        pos = rhs.pos,
        end_pos = rhs.end_pos,
        rhs[1],
      },
    }

    return self:exp2str(call)
  end

  error("TODO: x >: anyExpression")
end

function Ctx:assignexpr2str(exp)
  local func = {
    tag = "Function",
    pos = exp.pos,
    end_pos = exp.end_pos,
    {},
    {
      tag = "Block",
      pos = exp.pos,
      end_pos = exp.end_pos,
      {
        tag = "Set",
        { exp[2] },
        { exp[3] },
      },
      {
        tag = "Return",
        exp[2],
      },
    },
  }
  local call = {
    tag = "Call",
    pos = exp.pos,
    end_pos = exp.end_pos,
    [1] = { tag = "Paren", func },
  }
  return self:exp2str(call)
end

function Ctx:pipe2str(exp)
  local lhs = exp[2]
  local rhs = exp[3]
  if rhs.tag == "Call" then
    local call = {
      tag = "Call",
      pos = exp.pos,
      end_pos = exp.end_pos,
      [1] = rhs[1],
      [2] = lhs,
    }

    for i = 2, #exp[3] do
      call[i + 1] = exp[3][i]
    end

    return self:exp2str(call)
  elseif rhs.tag == "Invoke" then
    local call = {
      tag = "Invoke",
      pos = exp.pos,
      end_pos = exp.end_pos,
      [1] = rhs[1],
      [2] = rhs[2],
      [3] = lhs,
    }

    for i = 3, #exp[3] do
      call[i + 1] = exp[3][i]
    end

    return self:exp2str(call)
  end

  local call = {
    tag = "Call",
    pos = exp.pos,
    end_pos = exp.end_pos,
    -- DotFn/DotPick already format as parenthesized function values.
    [1] = (rhs.tag == "DotFn" or rhs.tag == "DotPick") and rhs or {
      tag = "Paren",
      pos = exp[3].pos,
      end_pos = exp[3].end_pos,
      [1] = exp[3],
    },
    [2] = exp[2],
  }
  local ret = self:exp2str(call)
  return ret
end

function Ctx:exp2str(exp)
  local tag = exp.tag
  local str
  if tag == "Nil" then
    str = "nil"
  elseif tag == "Dots" then
    str = "..."
  elseif tag == "Boolean" then  -- `Boolean{ <boolean> }
    str = boolean2str(exp[1])
  elseif tag == "Number" then   -- `Number{ <number> }
    str = number2str(exp[1])
  elseif tag == "String" then   -- `String{ <string> }
    str = string2str(exp[1])
  elseif tag == "InterpStr" then -- `InterpStr{ ( `String | `InterpExpr )* }
    local parts = {}
    for _, v in ipairs(exp) do
      parts[#parts + 1] = self:exp2str(v)
    end
    str = #parts > 0 and table.concat(parts, " .. ") or '""'
  elseif tag == "InterpExpr" then -- `InterpExpr{ expr, debug?, fmt? }
    local value = exp.fmt
        and ("string.format(" .. string2str(exp.fmt) .. ", " .. self:exp2str(exp[1]) .. ")")
        or ("tostring(" .. self:exp2str(exp[1]) .. ")")
    if exp.debug then
      str = string2str(self:exp2str(exp[1]) .. " = ") .. " .. " .. value
    else
      str = value
    end
  elseif tag == "Function" then -- `Function{ { `Id{ <string> }* `Dots? } block }
    str = "function"
    str = str .. self:parlist2str(exp[1])
    str = str .. "\n"
    str = str .. self:block2str(exp[2])
    str = str .. " end "
  elseif tag == "Fn" then
    str = "function"
    str = str .. self:parlist2str(exp[1])
    str = str .. "return "
    str = str .. self:exp2str(exp[2])
    str = str .. " end "
  elseif tag == "DotFn" then -- `DotFn{ `String{ <string> } }
    local arg = self:next_dot_arg()
    str = "(function(" .. arg .. ")return " .. arg .. "[" .. self:exp2str(exp[1]) .. "] end)"
  elseif tag == "DotPick" then -- `DotPick{ expr* }
    local arg = self:next_dot_arg()
    local locals = {}
    local fields = {}
    for _, k in ipairs(exp) do
      local kstr = self:exp2str(k)
      if k.tag == "String" and is_lua_name(k[1]) then
        fields[#fields + 1] = k[1] .. "=" .. arg .. "[" .. kstr .. "]"
      elseif k.tag == "String" or k.tag == "Number" then
        fields[#fields + 1] = "[" .. kstr .. "]=" .. arg .. "[" .. kstr .. "]"
      else
        local key = self:next_dot_key()
        locals[#locals + 1] = "local " .. key .. "=" .. kstr
        fields[#fields + 1] = "[" .. key .. "]=" .. arg .. "[" .. key .. "]"
      end
    end
    local prefix = #locals > 0 and table.concat(locals, ";") .. ";" or ""
    str = "(function(" .. arg .. ")" .. prefix .. "return {" .. table.concat(fields, ", ") .. "} end)"
  elseif tag == "Table" then -- `Table{ ( `Pair{ expr expr } | expr )* }
    str = self:fieldlist2str(exp)
  elseif tag == "Op" then    -- `Op{ opid expr expr? }
    if exp[1] == "pipe" then
      return self:pipe2str(exp)
    elseif exp[1] == "methpipe" then
      return self:methpipe2str(exp)
    elseif exp[1] == "assign" then
      return self:assignexpr2str(exp)
    end
    if exp[3] ~= nil then
      str = self:exp2str(exp[2])
      str = str .. op2str(exp[1])
      str = str .. self:exp2str(exp[3])
    else
      str = op2str(exp[1]) .. self:exp2str(exp[2])
    end
  elseif tag == "Paren" then -- `Paren{ expr }
    str = "( " .. self:exp2str(exp[1]) .. " )"
  elseif tag == "Call" then  -- `Call{ expr expr* }
    str = exp[1].tag == "InterpStr" and "(" .. self:exp2str(exp[1]) .. ")" or self:exp2str(exp[1])
    str = str .. "("
    if exp[2] then
      str = str .. self:exp2str(exp[2])
      for i = 3, #exp do
        str = str .. ", " .. self:exp2str(exp[i])
      end
    end
    str = str .. ")"
  elseif tag == "Invoke" then -- `Invoke{ expr `String{ <string> } expr* }
    str = (exp[1].tag == "InterpStr" and "(" .. self:exp2str(exp[1]) .. ")" or self:exp2str(exp[1])) .. ":"
    str = str .. exp[2][1]    -- for some reason this is a `String
    str = str .. "("
    if exp[3] then
      str = str .. self:exp2str(exp[3])
      for i = 4, #exp do
        str = str .. ", " .. self:exp2str(exp[i])
      end
    end
    str = str .. ")"
  elseif tag == "Id" or        -- `Id{ <string> }
      tag == "Index" or        -- `Index{ expr expr }
      tag == "ArrowIndex" then -- `ArrowIndex{ expr expr expr* }
    str = self:var2str(exp)
  elseif tag == "Commat" then  -- `Commat{<char>}
    str = "reg[" .. string2str(exp[1]) .. "]"
  else
    error("expecting an expression, but got a " .. tag)
  end
  return str
end

function Ctx:explist2str(explist)
  local l = {}
  for k, v in ipairs(explist) do
    l[k] = self:exp2str(v)
  end
  if #l > 0 then
    return table.concat(l, ", ")
  else
    return ""
  end
end

---@param stm Stmt
---@return string
function Ctx:stm2str(stm)
  local tag = stm.tag
  local str = ''      --TODO: make nil
  if tag == "Do" then -- `Do{ stat* }
    local l = {}
    for k, v in ipairs(stm) do
      l[k] = self:stm2str(v)
    end
    str = "do\n" .. table.concat(l, "\n\t") .. "end\n"
  elseif tag == "Set" then -- `Set{ {lhs+} {expr+} }
    str = self:varlist2str(stm[1]) .. " = "
    str = str .. self:explist2str(stm[2])
  elseif tag == "While" then -- `While{ expr block }
    str = "while "
    str = str .. self:exp2str(stm[1]) .. " do\n"
    str = str .. self:block2str(stm[2])
    str = str .. "end\n"
  elseif tag == "Repeat" then -- `Repeat{ block expr }
    str = str .. "repeat\n"
    str = str .. self:block2str(stm[1]) .. "\n"
    str = str .. "until " .. self:exp2str(stm[2])
  elseif tag == "If" then -- `If{ (expr block)+ block? }
    str = "if "
    local len = #stm
    if len % 2 == 0 then
      local l = {}
      for i = 1, len - 2, 2 do
        str = str .. self:exp2str(stm[i]) .. ", " .. self:block2str(stm[i + 1]) .. "\n"
      end
      str = str .. self:exp2str(stm[len - 1]) .. ", " .. self:block2str(stm[len])
    else
      local l = {}
      for i = 1, len - 3, 2 do
        str = str .. self:exp2str(stm[i]) .. ", " .. self:block2str(stm[i + 1]) .. ", "
      end
      str = str .. self:exp2str(stm[len - 2]) .. ", " .. self:block2str(stm[len - 1]) .. ", "
      str = str .. self:block2str(stm[len])
    end
    str = str .. "end\n"
  elseif tag == "Fornum" then -- `Fornum{ ident expr expr expr? block }
    str = "for "
    str = str .. self:var2str(stm[1])
    str = str .. " = "
    str = str .. self:exp2str(stm[2]) .. ", "
    str = str .. self:exp2str(stm[3])
    if stm[5] then -- optional step
      str = str .. "," .. self:exp2str(stm[4])
    end
    str = str .. "\n"
    str = str .. self:block2str(stm[4])
    str = str .. "end\n"
  elseif tag == "Forin" then -- `Forin{ {ident+} {expr+} block }
    str = "for "
    str = str .. self:varlist2str(stm[1])
    str = str .. " in "
    str = str .. self:explist2str(stm[2]) .. "\n"
    str = str .. self:block2str(stm[3])
    str = str .. "\nend\n"
  elseif tag == "Local" then -- `Local{ {ident+} {expr+}? }
    str = "local "
    str = str .. self:varlist2str(stm[1])
    if #stm[2] > 0 then
      str = str .. " = "
      str = str .. self:explist2str(stm[2])
    end
  elseif tag == "Localrec" then -- `Localrec{ ident expr }
    str = "local function "
    str = str .. self:var2str(stm[1][1])
    local func = stm[2][1]
    str = str .. self:parlist2str(func[1])
    str = str .. "\n"
    str = str .. self:block2str(func[2])
    str = str .. "end\n"
  elseif tag == "Goto" then   -- `Goto{ <string> }
    str = "goto " .. name2str(stm[1]) .. "\n"
  elseif tag == "Label" then  -- `Label{ <string> }
    str = name2str(stm[1]) .. ":\n"
  elseif tag == "Return" then -- `Return{ <expr>* }
    str = "return " .. self:explist2str(stm) .. "\n"
  elseif tag == "Break" then
    str = "break\n"
  elseif tag == "Call" then -- `Call{ expr expr* }
    str = self:exp2str(stm[1]) .. "("
    if stm[2] then
      str = str .. self:exp2str(stm[2])
      for i = 3, #stm do
        str = str .. ", " .. self:exp2str(stm[i])
      end
    end
    str = str .. ")\n"
  elseif tag == "Invoke" then -- `Invoke{ expr `String{ <string> } expr* }
    str = self:exp2str(stm[1]) .. ":"

    str = str .. stm[2][1] .. "(" --for some reason this is a `String
    if stm[3] then
      str = str .. self:exp2str(stm[3])
      for i = 4, #stm do
        str = str .. ", " .. self:exp2str(stm[i])
      end
    end
    str = str .. ")"
  else
    error("expecting a statement, but got a " .. tag)
  end
  return str
end

function Ctx:block2str(block)
  local l = {}
  for k, v in ipairs(block) do
    l[k] = self:stm2str(v)
  end
  return table.concat(l, "\n")
end

function pp.tostring(t)
  assert(type(t) == "table")
  return new_ctx():block2str(t)
end

function pp.print(t)
  assert(type(t) == "table")
  print(pp.tostring(t))
end

function pp.dump(t, i)
  if i == nil then i = 0 end
  io.write(string.format("{\n"))
  io.write(string.format("%s[tag] = %s\n", string.rep(" ", i + 2), t.tag or "nil"))
  io.write(string.format("%s[pos] = %s\n", string.rep(" ", i + 2), t.pos or "nil"))
  for k, v in ipairs(t) do
    io.write(string.format("%s[%s] = ", string.rep(" ", i + 2), tostring(k)))
    if type(v) == "table" then
      pp.dump(v, i + 2)
    else
      io.write(string.format("%s\n", tostring(v)))
    end
  end
  io.write(string.format("%s}\n", string.rep(" ", i)))
end

---@class visitor
---@field on_stm fun(Stm): any
---@field on_exp fun(Expr): any

---@param exp Expr
---@param visitor visitor
---@return any
function Ctx:visit_exp(exp, visitor) end

---@param stm Stmt
---@param visitor visitor
---@return any
function Ctx:visit_stm(stm, visitor)
  visitor.on_stm(stm)
  local tag = stm.tag
  local str = ''
  if tag == "Do" then -- `Do{ stat* }
    local l = {}
    for k, v in ipairs(stm) do
      l[k] = self:visit_stm(v, visitor)
    end
  elseif tag == "Set" then -- `Set{ {lhs+} {expr+} }
    -- str = self:varlist2str(stm[1]) .. " = "
    for _, exp in ipairs(stm[2]) do
      self:visit_exp(exp, visitor)
    end
    str = str .. self:explist2str(stm[2])
  elseif tag == "While" then -- `While{ expr block }
    str = "while "
    str = str .. self:exp2str(stm[1]) .. " do\n"
    str = str .. self:block2str(stm[2])
    str = str .. "end\n"
  elseif tag == "Repeat" then -- `Repeat{ block expr }
    str = str .. "repeat\n"
    str = str .. self:block2str(stm[1]) .. "\n"
    str = str .. "until " .. self:exp2str(stm[2])
  elseif tag == "If" then -- `If{ (expr block)+ block? }
    str = "if "
    local len = #stm
    if len % 2 == 0 then
      local l = {}
      for i = 1, len - 2, 2 do
        str = str .. self:exp2str(stm[i]) .. ", " .. self:block2str(stm[i + 1]) .. "\n"
      end
      str = str .. self:exp2str(stm[len - 1]) .. ", " .. self:block2str(stm[len])
    else
      local l = {}
      for i = 1, len - 3, 2 do
        str = str .. self:exp2str(stm[i]) .. ", " .. self:block2str(stm[i + 1]) .. ", "
      end
      str = str .. self:exp2str(stm[len - 2]) .. ", " .. self:block2str(stm[len - 1]) .. ", "
      str = str .. self:block2str(stm[len])
    end
    str = str .. "end\n"
  elseif tag == "Fornum" then -- `Fornum{ ident expr expr expr? block }
    str = "for "
    str = str .. self:var2str(stm[1])
    str = str .. " = "
    str = str .. self:exp2str(stm[2]) .. ", "
    str = str .. self:exp2str(stm[3])
    if stm[5] then -- optional step
      str = str .. "," .. self:exp2str(stm[4])
    end
    str = str .. "\n"
    str = str .. self:block2str(stm[4])
    str = str .. "end\n"
  elseif tag == "Forin" then -- `Forin{ {ident+} {expr+} block }
    str = "for "
    str = str .. self:varlist2str(stm[1])
    str = str .. " in "
    str = str .. self:explist2str(stm[2]) .. "\n"
    str = str .. self:block2str(stm[3])
    str = str .. "\nend\n"
  elseif tag == "Local" then -- `Local{ {ident+} {expr+}? }
    str = "local "
    str = str .. self:varlist2str(stm[1])
    if #stm[2] > 0 then
      str = str .. " = "
      str = str .. self:explist2str(stm[2])
    end
  elseif tag == "Localrec" then -- `Localrec{ ident expr }
    str = "local function "
    str = str .. self:var2str(stm[1][1])
    local func = stm[2][1]
    str = str .. self:parlist2str(func[1])
    str = str .. "\n"
    str = str .. self:block2str(func[2])
    str = str .. "end\n"
  elseif tag == "Goto" then   -- `Goto{ <string> }
    str = "goto " .. name2str(stm[1]) .. "\n"
  elseif tag == "Label" then  -- `Label{ <string> }
    str = name2str(stm[1]) .. ":\n"
  elseif tag == "Return" then -- `Return{ <expr>* }
    str = "return " .. self:explist2str(stm) .. "\n"
  elseif tag == "Break" then
    str = "break\n"
  elseif tag == "Call" then -- `Call{ expr expr* }
    str = self:exp2str(stm[1]) .. "("
    if stm[2] then
      str = str .. self:exp2str(stm[2])
      for i = 3, #stm do
        str = str .. ", " .. self:exp2str(stm[i])
      end
    end
    str = str .. ")\n"
  elseif tag == "Invoke" then -- `Invoke{ expr `String{ <string> } expr* }
    str = self:exp2str(stm[1]) .. ":"

    str = str .. stm[2][1] .. "(" --for some reason this is a `String
    if stm[3] then
      str = str .. self:exp2str(stm[3])
      for i = 4, #stm do
        str = str .. ", " .. self:exp2str(stm[i])
      end
    end
    str = str .. ")"
  else
    error("expecting a statement, but got a " .. tag)
  end
  return str
end

---@param exp Expr
---@param diffs diff[]
function Ctx:diff_exp(exp, diffs)
  local tag = exp.tag
  if tag == "Fn" then
    ---@cast exp FnExpr
    diffs[#diffs + 1] = {
      start = exp.pos,
      finish = exp.pos + 1,
      text = "function",
    }
    diffs[#diffs + 1] = {
      start = exp.pos_body,
      finish = exp.pos_body,
      text = " return "
    }
    diffs[#diffs + 1] = {
      start = exp.end_pos,
      finish = exp.end_pos,
      text = "\nend"
    }
  elseif tag == "Op" and exp[1] == "pipe" then -- `Op{ opid expr expr? }
    diffs[#diffs + 1] = {
      start = exp.pos,
      finish = exp.pos,
      text = "function()\n local _temp = ",
    }
    diffs[#diffs + 1] = {
      -- idk if this is guaranteed to exist
      start = assert(exp[2].end_pos) + 1,
      finish = exp[2].end_pos + 1,
      text = "; "
    }
  elseif tag == "Paren" then -- `Paren{ expr }
    str = "( " .. self:exp2str(exp[1]) .. " )"
  elseif tag == "Call" then  -- `Call{ expr expr* }
    str = self:exp2str(exp[1])
    str = str .. "("
    if exp[2] then
      str = str .. self:exp2str(exp[2])
      for i = 3, #exp do
        str = str .. ", " .. self:exp2str(exp[i])
      end
    end
    str = str .. ")"
  elseif tag == "Invoke" then -- `Invoke{ expr `String{ <string> } expr* }
    str = self:exp2str(exp[1]) .. ":"
    str = str .. exp[2][1]    -- for some reason this is a `String
    str = str .. "("
    if exp[3] then
      str = str .. self:exp2str(exp[3])
      for i = 4, #exp do
        str = str .. ", " .. self:exp2str(exp[i])
      end
    end
    str = str .. ")"
  elseif tag == "Id" or   -- `Id{ <string> }
      tag == "Index" then -- `Index{ expr expr }
    str = self:var2str(exp)
  else
    error("expecting an expression, but got a " .. tag)
  end
  return str
end

function Ctx:diff_stm(stm, diffs) end

---@param stm Stmt
---@return diff[]
function pp.diff_stm(stm)
  local ctx = new_ctx()
  local visitor = { diffs = {} }
  visitor.on_exp = function(e) ctx:diff_exp(e, visitor.diffs) end
  visitor.on_stm = function(e) ctx:diff_stm(e, visitor.diffs) end
  ctx:visit_stm(stm, visitor)
  return visitor.diffs
end

return pp
