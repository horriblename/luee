-- luacheck: globals vim, no max line length

local parser = require "luee.parser"
local pp = require "luee.pp"
local format = require "luee.format"
local validator = require "luee.validator"

-- expected result, result, subject
local e, r, s, l

local filename = "test.lua"

local pass_count = 0
local fail_count = 0
local elapsed_ok = {}
local elapsed_err = {}

local function assert_eq(a, b)
  local ok = a == b
  if not ok then
    fail_count = fail_count + 1

    local maybe_source_file = debug.getinfo(2).source:gsub('^@', '')
    print(maybe_source_file .. ':' .. debug.getinfo(2).currentline .. ':',
      "failed assertion a == b")
    local ta = vim.inspect(a)
    local tb = vim.inspect(b)
    print("  left: ", ta)
    print("  right:", tb)
  else
    pass_count = pass_count + 1
  end
  return ok
end

local function parse(src)
  local start = os.clock()
  local ast, err = parser.parse(src, filename)
  local elapsed = os.clock() - start
  local result
  if not ast then
    elapsed_err[#elapsed_err + 1] = elapsed
    result = err
  else
    elapsed_ok[#elapsed_ok + 1] = elapsed
    result = pp.tostring(ast)
  end
  return result .. "\n"
end

local function sum(xs)
  return vim.iter(xs):fold(0, function(acc, x)
    return acc + x
  end)
end

local function summary()
  if fail_count > 0 then
    print('passed:', pass_count, 'failed:', fail_count)
  else
    print("OK passed:", pass_count)
  end

  local sum_ok = sum(elapsed_ok)
  local sum_err = sum(elapsed_err)
  local avg_all = (sum_ok + sum_err) / (#elapsed_ok + #elapsed_err)
  print('average time for ok cases (ms):  ', (sum_ok / #elapsed_ok) * 1000)
  print('average time for err cases (ms): ', (sum_err / #elapsed_err) * 1000)
  print('total average time (ms):         ', avg_all * 1000)
end

local function fixint(str)
  return _VERSION < "Lua 5.3" and str:gsub("%.0", "") or str
end

print("> testing lexer...")

-- utility functions

local pos

-- offset on first char
pos = validator.offset_to_pos("abc\ndef", 1)
assert_eq(pos.line, 1)
assert_eq(pos.col, 1)
assert_eq(pos.line_start, 1)

-- newline is part of previous line
pos = validator.offset_to_pos("abc\ndef", 4)
assert_eq(pos.line, 1)
assert_eq(pos.col, 4)
assert_eq(pos.line_start, 1)

-- offset on end of first line
pos = validator.offset_to_pos("abc\ndef", 3)
assert_eq(pos.line, 1)
assert_eq(pos.col, 3)
assert_eq(pos.line_start, 1)

-- offset on start of second line
pos = validator.offset_to_pos("abc\ndef", 5)
assert_eq(pos.line, 2)
assert_eq(pos.col, 1)
assert_eq(pos.line_start, 5)

-- offset on end of first line
pos = validator.offset_to_pos("abc\ndef", 7)
assert_eq(pos.line, 2)
assert_eq(pos.col, 3)
assert_eq(pos.line_start, 5)

-- syntax ok

-- empty files

s = [=[
]=]
e = [=[
{  }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
-- testing empty file
]=]
e = [=[
{  }
]=]

r = parse(s)
assert_eq(r, e)

-- expressions

s = [=[
_nil,_false,_true,_dots = nil,false,true,...
]=]
e = [=[
{ `Set{ { `Id "_nil", `Id "_false", `Id "_true", `Id "_dots" }, { `Nil, `Boolean "false", `Boolean "true", `Dots } } }
]=]

r = parse(s)
assert_eq(r, e)

-- pipes

s = [[
x = 0 |> f()

y = f() |> g() >: h
]]
e = [=[
{ `Set{ { `Id "x" }, { `Op{ "pipe", `Number "0", `Call{ `Id "f" } } } }, `Set{ { `Id "y" }, { `Op{ "methpipe", `Op{ "pipe", `Call{ `Id "f" }, `Call{ `Id "g" } }, `Id "h" } } } }
]=]

r = parse(s)
assert_eq(r, e)

--- fn

s = [[
x = fn(x) x+1
y = 12 |> fn(y) y*3 |> g
]]
e = [=[
{ `Set{ { `Id "x" }, { Fn{ { `Id "x" }, `Op{ "add", `Id "x", `Number "1" } } } }, `Set{ { `Id "y" }, { `Op{ "pipe", `Op{ "pipe", `Number "12", Fn{ { `Id "y" }, `Op{ "mul", `Id "y", `Number "3" } } }, `Id "g" } } } }
]=]

r = parse(s)
assert_eq(r, e)

--- bar functions

s = [[
x = |a,b| a + b
y = 12 |> |y| y * 3 |> g
]]
e = [=[
{ `Set{ { `Id "x" }, { Fn{ { `Id "a", `Id "b" }, `Op{ "add", `Id "a", `Id "b" } } } }, `Set{ { `Id "y" }, { `Op{ "pipe", `Op{ "pipe", `Number "12", Fn{ { `Id "y" }, `Op{ "mul", `Id "y", `Number "3" } } }, `Id "g" } } } }
]=]

r = parse(s)
assert_eq(r, e)

--- dot function shorthand: .abc -> function(x) return x.abc end

s = [=[
x = .abc
y = z |> .abc
]=]
e = [=[
{ `Set{ { `Id "x" }, { `DotFn{ `String "abc" } } }, `Set{ { `Id "y" }, { `Op{ "pipe", `Id "z", `DotFn{ `String "abc" } } } } }
]=]

r = parse(s)
if assert_eq(r, e) then
  assert_eq(format.tostring(parser.parse(s, filename)), [=[
x = (function(_dot_arg_1)return _dot_arg_1["abc"] end)
y = (function(_dot_arg_2)return _dot_arg_2["abc"] end)(z)]=])
end

--- dot pick shorthand: .{x,y,z} -> function(x) return {x=x.x, y=x.y, z=x.z} end

s = [=[
f = .{x,y,z}
g = t |> .{x,y}
]=]
e = [=[
{ `Set{ { `Id "f" }, { `DotPick{ `String "x", `String "y", `String "z" } } }, `Set{ { `Id "g" }, { `Op{ "pipe", `Id "t", `DotPick{ `String "x", `String "y" } } } } }
]=]

r = parse(s)
if assert_eq(r, e) then
  assert_eq(format.tostring(parser.parse(s, filename)), [=[
f = (function(_dot_arg_1)return {x=_dot_arg_1["x"], y=_dot_arg_1["y"], z=_dot_arg_1["z"]} end)
g = (function(_dot_arg_2)return {x=_dot_arg_2["x"], y=_dot_arg_2["y"]} end)(t)]=])

  -- each formatter call starts from a fresh counter
  local ast = parser.parse(s, filename)
  assert_eq(format.tostring(ast), format.tostring(ast))
end

-- DotPickExpr binds tighter than multiplication but looser than unary operators
s = [=[
x = 1 * .{a,b}
y = fn(z) .{a}
]=]
e = [=[
{ `Set{ { `Id "x" }, { `Op{ "mul", `Number "1", `DotPick{ `String "a", `String "b" } } } }, `Set{ { `Id "y" }, { Fn{ { `Id "z" }, `DotPick{ `String "a" } } } } }
]=]

r = parse(s)
if assert_eq(r, e) then
  assert_eq(format.tostring(parser.parse(s, filename)), [=[
x = 1*(function(_dot_arg_1)return {a=_dot_arg_1["a"], b=_dot_arg_1["b"]} end)
y = function(z)return (function(_dot_arg_2)return {a=_dot_arg_2["a"]} end) end ]=])
end

-- dot pick fields: numbers, strings, interpolated strings, bracketed exprs
s = [=[
f = .{1, 'str-11', `key {x}`, [lua_var], other_key}
]=]
e = [=[
{ `Set{ { `Id "f" }, { `DotPick{ `Number "1", `String "str-11", `InterpStr{ `String "key ", `InterpExpr{ `Id "x" } }, `Id "lua_var", `String "other_key" } } } }
]=]

r = parse(s)
if assert_eq(r, e) then
  assert_eq(format.tostring(parser.parse(s, filename)), [=[
f = (function(_dot_arg_1)local _dot_key_1="key " .. tostring(x);local _dot_key_2=lua_var;return {[1]=_dot_arg_1[1], ["str-11"]=_dot_arg_1["str-11"], [_dot_key_1]=_dot_arg_1[_dot_key_1], [_dot_key_2]=_dot_arg_1[_dot_key_2], other_key=_dot_arg_1["other_key"]} end)]=])
end

-- bracketed expressions are evaluated once as the key
s = [=[
f = .{[make_key()]}
]=]
e = [=[
{ `Set{ { `Id "f" }, { `DotPick{ `Call{ `Id "make_key" } } } } }
]=]

r = parse(s)
if assert_eq(r, e) then
  assert_eq(format.tostring(parser.parse(s, filename)), [=[
f = (function(_dot_arg_1)local _dot_key_1=make_key();return {[_dot_key_1]=_dot_arg_1[_dot_key_1]} end)]=])
end

-- DotFnExpr binds tighter than multiplication but looser than unary operators
s = [=[
x = 1 * .abc
y = fn(z) .abc
]=]
e = [=[
{ `Set{ { `Id "x" }, { `Op{ "mul", `Number "1", `DotFn{ `String "abc" } } } }, `Set{ { `Id "y" }, { Fn{ { `Id "z" }, `DotFn{ `String "abc" } } } } }
]=]

r = parse(s)
if assert_eq(r, e) then
  assert_eq(format.tostring(parser.parse(s, filename)), [=[
x = 1*(function(_dot_arg_1)return _dot_arg_1["abc"] end)
y = function(z)return (function(_dot_arg_2)return _dot_arg_2["abc"] end) end ]=])
end

-- leading-dot decimals are still numbers
s = [=[
x = .5
]=]
e = [=[
{ `Set{ { `Id "x" }, { `Number "0.5" } } }
]=]

r = parse(s)
assert_eq(r, e)

--- "@a"

s = [[
x = @a
@+ = @"
]]
e = [=[
{ `Set{ { `Id "x" }, { `Commat "a" } }, `Set{ { `Commat "+" }, { `Commat "\"" } } }
]=]

r = parse(s)
assert_eq(r, e)

-- assignment as expr

s = [[
x = a = b = c
]]
e = [=[
{ `Set{ { `Id "x" }, { `Op{ "assign", `Id "a", `Op{ "assign", `Id "b", `Id "c" } } } } }
]=]

r = parse(s)
assert_eq(r, e)

-- dot index with double-quoted string

s = [=[
x = a."b"
]=]
e = [=[
{ `Set{ { `Id "x" }, { `Index{ `Id "a", `String "b" } } } }
]=]

r = parse(s)
assert_eq(r, e)

-- dot index with single-quoted string

s = [=[
x = a.'b'
]=]
e = [=[
{ `Set{ { `Id "x" }, { `Index{ `Id "a", `String "b" } } } }
]=]

r = parse(s)
assert_eq(r, e)

-- dot index with integer

s = [=[
x = a.1
]=]
e = [=[
{ `Set{ { `Id "x" }, { `Index{ `Id "a", `Number "1" } } } }
]=]

r = parse(s)
assert_eq(r, e)

-- arrow "index"
s = [=[
x = a.b[3]->f(x)->(|x| x.y)()->as(1, 2):foo()
]=]
e = [=[
{ `Set{ { `Id "x" }, { `Invoke{ `ArrowIndex{ `ArrowIndex{ `ArrowIndex{ `Index{ `Index{ `Id "a", `String "b" }, `Number "3" }, `Id "f", `Id "x" }, `Paren{ Fn{ { `Id "x" }, `Index{ `Id "x", `String "y" } } } }, `Id "as", `Number "1", `Number "2" }, `String "foo" } } } }
]=]

r = parse(s)
assert_eq(r, e)

-- arrow "index" with indexed call on RHS
s = [=[
x = a.b->foo.bar()->faz.baz(1, 2)
z = a->foo[1]()
w = a->obj:method(1)
]=]
e = [=[
{ `Set{ { `Id "x" }, { `ArrowIndex{ `ArrowIndex{ `Index{ `Id "a", `String "b" }, `Index{ `Id "foo", `String "bar" } }, `Index{ `Id "faz", `String "baz" }, `Number "1", `Number "2" } } }, `Set{ { `Id "z" }, { `ArrowIndex{ `Id "a", `Index{ `Id "foo", `Number "1" } } } }, `Set{ { `Id "w" }, { `ArrowIndex{ is_method, `Id "a", `Id "obj", `String "method", `Number "1" } } } }
]=]

r = parse(s)
if assert_eq(r, e) then
  assert_eq(format.tostring(parser.parse(s, filename)), [=[
x = faz["baz"](foo["bar"](a["b"]), 1, 2)
z = foo[1](a)
w = obj:method(a, 1)]=])
end

-- chained dot index with string

s = [=[
x = a."b"."c"
]=]
e = [=[
{ `Set{ { `Id "x" }, { `Index{ `Index{ `Id "a", `String "b" }, `String "c" } } } }
]=]

r = parse(s)
assert_eq(r, e)

-- dot index with string followed by call

s = [=[
x = a."b"(1)
]=]
e = [=[
{ `Set{ { `Id "x" }, { `Call{ `Index{ `Id "a", `String "b" }, `Number "1" } } } }
]=]

r = parse(s)
assert_eq(r, e)

-- floating points

s = [=[
f1 = 1.
f2 = 1.1
]=]
e = [=[
{ `Set{ { `Id "f1" }, { `Number "1.0" } }, `Set{ { `Id "f2" }, { `Number "1.1" } } }
]=]

r = parse(s)
assert(r == fixint(e))

s = [=[
f1 = 1.e-1
f2 = 1.e1
]=]
e = [=[
{ `Set{ { `Id "f1" }, { `Number "0.1" } }, `Set{ { `Id "f2" }, { `Number "10.0" } } }
]=]

r = parse(s)
assert(r == fixint(e))

s = [=[
f1 = 1.1e+1
f2 = 1.1e1
]=]
e = [=[
{ `Set{ { `Id "f1" }, { `Number "11.0" } }, `Set{ { `Id "f2" }, { `Number "11.0" } } }
]=]

r = parse(s)
assert(r == fixint(e))

s = [=[
f1 = .1
f2 = .1e1
]=]
e = [=[
{ `Set{ { `Id "f1" }, { `Number "0.1" } }, `Set{ { `Id "f2" }, { `Number "1.0" } } }
]=]

r = parse(s)
assert(r == fixint(e))

s = [=[
f1 = 1E1
f2 = 1e-1
]=]
e = [=[
{ `Set{ { `Id "f1" }, { `Number "10.0" } }, `Set{ { `Id "f2" }, { `Number "0.1" } } }
]=]

r = parse(s)
assert(r == fixint(e))

-- integers

s = [=[
i = 1
h = 0xff
]=]
e = [=[
{ `Set{ { `Id "i" }, { `Number "1" } }, `Set{ { `Id "h" }, { `Number "255" } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
h = 0x76c
i = 4294967296 -- 2^32
]=]
e = [=[
{ `Set{ { `Id "h" }, { `Number "1900" } }, `Set{ { `Id "i" }, { `Number "4294967296" } } }
]=]

r = parse(s)
assert_eq(r, e)

-- long comments

s = [=[
--[======[
testing
long
comment
[==[ one ]==]
[===[ more ]===]
[====[ time ]====]
bye
]======]
]=]
e = [=[
{  }
]=]

r = parse(s)
assert_eq(r, e)

-- long strings

s = [=[
--[[
testing long string1 begin
]]

ls1 =
[[
testing long string
]]

--[[
testing long string1 end
]]
]=]
e = [=[
{ `Set{ { `Id "ls1" }, { `String "testing long string\n" } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
--[==[
testing long string2 begin
]==]

ls2 = [==[ testing \n [[ long ]] \t [===[ string ]===]
\a ]==]

--[==[
[[ testing long string2 end ]]
]==]
]=]
e = [=[
{ `Set{ { `Id "ls2" }, { `String " testing \\n [[ long ]] \\t [===[ string ]===]\n\\a " } } }
]=]

r = parse(s)
assert_eq(r, e)

-- short strings

s = [=[
-- short string test begin

ss1_a = "ola mundo\a"
ss1_b = 'ola mundo\a'

-- short string test end
]=]
e = [=[
{ `Set{ { `Id "ss1_a" }, { `String "ola mundo\a" } }, `Set{ { `Id "ss1_b" }, { `String "ola mundo\a" } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
-- short string test begin

ss2_a = "testando,\tteste\n1\n2\n3 --> \"tchau\""
ss2_b = 'testando,\tteste\n1\n2\n3 --> \'tchau\''

-- short string test end
]=]
e = [=[
{ `Set{ { `Id "ss2_a" }, { `String "testando,\tteste\n1\n2\n3 --> \"tchau\"" } }, `Set{ { `Id "ss2_b" }, { `String "testando,\tteste\n1\n2\n3 --> 'tchau'" } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
-- short string test begin

ss3_a = "ola \
'mundo'!"

ss3_b = 'ola \
"mundo"!'

-- short string test end
]=]
e = [=[
{ `Set{ { `Id "ss3_a" }, { `String "ola \n'mundo'!" } }, `Set{ { `Id "ss3_b" }, { `String "ola \n\"mundo\"!" } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
-- short string test begin

ss4_a = "C:\\Temp/"

ss4_b = 'C:\\Temp/'

-- short string test end
]=]
e = [=[
{ `Set{ { `Id "ss4_a" }, { `String "C:\\Temp/" } }, `Set{ { `Id "ss4_b" }, { `String "C:\\Temp/" } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
-- short string test begin

lf = "\\n"

-- short string test end
]=]
e = [=[
{ `Set{ { `Id "lf" }, { `String "\\n" } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
-- short string test begin

ss5_a = "ola \
mundo \\ \
cruel"

ss5_b = 'ola \
mundo \\ \
cruel'

-- short string test end
]=]
e = [=[
{ `Set{ { `Id "ss5_a" }, { `String "ola \nmundo \\ \ncruel" } }, `Set{ { `Id "ss5_b" }, { `String "ola \nmundo \\ \ncruel" } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
-- short string test begin

s1 = 'a \z  b'
s2 = "adeus \z
      mundo\
\z    maravilhoso"

-- short string test end
]=]
e = [=[
{ `Set{ { `Id "s1" }, { `String "a b" } }, `Set{ { `Id "s2" }, { `String "adeus mundo\nmaravilhoso" } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
-- short string test begin

deci = '\28'
hex = '\x1C'
uni = '\u{001C}'

-- short string test end
]=]
e = [=[
{ `Set{ { `Id "deci" }, { `String "\028" } }, `Set{ { `Id "hex" }, { `String "\028" } }, `Set{ { `Id "uni" }, { `String "\028" } } }
]=]

r = parse(s)
assert_eq(r, e)

-- interpolated strings: `abc {x}` -> "abc " .. tostring(x)
s = [=[
t = `abc {x}`
]=]
e = [=[
{ `Set{ { `Id "t" }, { `InterpStr{ `String "abc ", `InterpExpr{ `Id "x" } } } } }
]=]
l = [=[
t = "abc " .. tostring(x)]=]

r = parse(s)
if assert_eq(r, e) then
  assert_eq(format.tostring(parser.parse(s, filename)), l)
end

s = [=[
t = `a {x} b {y+1}`
]=]
e = [=[
{ `Set{ { `Id "t" }, { `InterpStr{ `String "a ", `InterpExpr{ `Id "x" }, `String " b ", `InterpExpr{ `Op{ "add", `Id "y", `Number "1" } } } } } }
]=]
l = [=[
t = "a " .. tostring(x) .. " b " .. tostring(y+1)]=]

r = parse(s)
if assert_eq(r, e) then
  assert_eq(format.tostring(parser.parse(s, filename)), l)
end

-- {{ and }} escape to literal braces
s = [=[
t = `{{x}} and {x}`
]=]
e = [=[
{ `Set{ { `Id "t" }, { `InterpStr{ `String "{x} and ", `InterpExpr{ `Id "x" } } } } }
]=]
l = [=[
t = "{x} and " .. tostring(x)]=]

r = parse(s)
if assert_eq(r, e) then
  assert_eq(format.tostring(parser.parse(s, filename)), l)
end

-- braces in expressions are parsed by the expression grammar
s = [=[
t = `{ {x = 1} }`
]=]
e = [=[
{ `Set{ { `Id "t" }, { `InterpStr{ `InterpExpr{ `Table{ `Pair{ `String "x", `Number "1" } } } } } } }
]=]
l = [=[
t = tostring({ ["x"] = 1 })]=]

r = parse(s)
if assert_eq(r, e) then
  assert_eq(format.tostring(parser.parse(s, filename)), l)
end

-- nested interpolated strings
s = [=[
t = `nested {`in {x}`}`
]=]
e = [=[
{ `Set{ { `Id "t" }, { `InterpStr{ `String "nested ", `InterpExpr{ `InterpStr{ `String "in ", `InterpExpr{ `Id "x" } } } } } } }
]=]
l = [=[
t = "nested " .. tostring("in " .. tostring(x))]=]

r = parse(s)
if assert_eq(r, e) then
  assert_eq(format.tostring(parser.parse(s, filename)), l)
end

-- suffixes apply to the interpolated string
s = [=[
t = `hi {x}`:sub(1)
]=]
e = [=[
{ `Set{ { `Id "t" }, { `Invoke{ `InterpStr{ `String "hi ", `InterpExpr{ `Id "x" } }, `String "sub", `Number "1" } } } }
]=]
l = [=[
t = ("hi " .. tostring(x)):sub(1)]=]

r = parse(s)
if assert_eq(r, e) then
  assert_eq(format.tostring(parser.parse(s, filename)), l)
end

-- interpolated String expressions are still passed through tostring
s = [=[
t = `{"hi"} {x}`
]=]
e = [=[
{ `Set{ { `Id "t" }, { `InterpStr{ `InterpExpr{ `String "hi" }, `String " ", `InterpExpr{ `Id "x" } } } } }
]=]
l = [=[
t = tostring("hi") .. " " .. tostring(x)]=]

r = parse(s)
if assert_eq(r, e) then
  assert_eq(format.tostring(parser.parse(s, filename)), l)
end

-- format modifiers in interpolated strings use string.format
s = [=[
t = `0x{value:%x}`
]=]
e = [=[
{ `Set{ { `Id "t" }, { `InterpStr{ `String "0x", `InterpExpr{ fmt="%x", `Id "value" } } } } }
]=]
l = [=[
t = "0x" .. string.format("%x", value)]=]

r = parse(s)
if assert_eq(r, e) then
  assert_eq(format.tostring(parser.parse(s, filename)), l)
end

-- format modifiers can include literal braces
s = [=[
t = `{value:%q}`
]=]
e = [=[
{ `Set{ { `Id "t" }, { `InterpStr{ `InterpExpr{ fmt="%q", `Id "value" } } } } }
]=]
l = [=[
t = string.format("%q", value)]=]

r = parse(s)
if assert_eq(r, e) then
  assert_eq(format.tostring(parser.parse(s, filename)), l)
end

-- format modifier width/precision forms
s = [=[
t = `{a:%10d} {b:%-10d} {c:%.10d} {d:%d}`
]=]
e = [=[
{ `Set{ { `Id "t" }, { `InterpStr{ `InterpExpr{ fmt="%10d", `Id "a" }, `String " ", `InterpExpr{ fmt="%-10d", `Id "b" }, `String " ", `InterpExpr{ fmt="%.10d", `Id "c" }, `String " ", `InterpExpr{ fmt="%d", `Id "d" } } } } }
]=]
l = [=[
t = string.format("%10d", a) .. " " .. string.format("%-10d", b) .. " " .. string.format("%.10d", c) .. " " .. string.format("%d", d)]=]

r = parse(s)
if assert_eq(r, e) then
  assert_eq(format.tostring(parser.parse(s, filename)), l)
end

-- method calls in interpolations
s = [=[
t = `hi {x:foo()}`
]=]
e = [=[
{ `Set{ { `Id "t" }, { `InterpStr{ `String "hi ", `InterpExpr{ `Invoke{ `Id "x", `String "foo" } } } } } }
]=]
l = [=[
t = "hi " .. tostring(x:foo())]=]

r = parse(s)
if assert_eq(r, e) then
  assert_eq(format.tostring(parser.parse(s, filename)), l)
end

-- method calls with format modifiers in interpolations
s = [=[
t = `hi {x:foo():%d}`
]=]
e = [=[
{ `Set{ { `Id "t" }, { `InterpStr{ `String "hi ", `InterpExpr{ fmt="%d", `Invoke{ `Id "x", `String "foo" } } } } } }
]=]
l = [=[
t = "hi " .. string.format("%d", x:foo())]=]

r = parse(s)
if assert_eq(r, e) then
  assert_eq(format.tostring(parser.parse(s, filename)), l)
end

-- debug interpolations: `{=expr}` renders "expr = <value>"
s = [=[
t = `ok. {=x}`
]=]
e = [=[
{ `Set{ { `Id "t" }, { `InterpStr{ `String "ok. ", `InterpExpr{ debug, `Id "x" } } } } }
]=]
l = [=[
t = "ok. " .. "x = " .. tostring(x)]=]

r = parse(s)
if assert_eq(r, e) then
  assert_eq(format.tostring(parser.parse(s, filename)), l)
end

-- debug interpolations can use format modifiers
s = [=[
t = `ok. {=x:%d}`
]=]
e = [=[
{ `Set{ { `Id "t" }, { `InterpStr{ `String "ok. ", `InterpExpr{ debug, fmt="%d", `Id "x" } } } } }
]=]
l = [=[
t = "ok. " .. "x = " .. string.format("%d", x)]=]

r = parse(s)
if assert_eq(r, e) then
  assert_eq(format.tostring(parser.parse(s, filename)), l)
end

-- debug interpolations work for arbitrary expressions
s = [=[
t = `{=x:foo():%d}`
]=]
e = [=[
{ `Set{ { `Id "t" }, { `InterpStr{ `InterpExpr{ debug, fmt="%d", `Invoke{ `Id "x", `String "foo" } } } } } }
]=]
l = [=[
t = "x:foo() = " .. string.format("%d", x:foo())]=]

r = parse(s)
if assert_eq(r, e) then
  assert_eq(format.tostring(parser.parse(s, filename)), l)
end

-- empty interpolated strings
s = [=[
t = ``
]=]
e = [=[
{ `Set{ { `Id "t" }, { `InterpStr{  } } } }
]=]
l = [=[
t = ""]=]

r = parse(s)
if assert_eq(r, e) then
  assert_eq(format.tostring(parser.parse(s, filename)), l)
end

-- syntax error

-- floating points

s = [=[
f = 9e
]=]
e = [=[
test.lua:1:7: syntax error, expected one or more digits for the exponent
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
f = 5.e
]=]
e = [=[
test.lua:1:8: syntax error, expected one or more digits for the exponent
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
f = .9e-
]=]
e = [=[
test.lua:1:9: syntax error, expected one or more digits for the exponent
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
f = 5.9e+
]=]
e = [=[
test.lua:1:10: syntax error, expected one or more digits for the exponent
]=]

r = parse(s)
assert_eq(r, e)

-- integers

s = [=[
-- invalid hexadecimal number

hex = 0xG
]=]
e = [=[
test.lua:3:9: syntax error, expected one or more hexadecimal digits after '0x'
]=]

r = parse(s)
assert_eq(r, e)

-- long strings

s = [=[
--[==[
testing long string3 begin
]==]

ls3 = [===[
testing
unfinised
long string
]==]

--[==[
[[ testing long string3 end ]]
]==]
]=]
e = [=[
test.lua:14:1: syntax error, unclosed long string
]=]

r = parse(s)
assert_eq(r, e)

-- short strings

s = [=[
-- short string test begin

ss6 = "testing unfinished string

-- short string test end
]=]
e = [=[
test.lua:3:33: syntax error, unclosed string
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
-- short string test begin

ss7 = 'testing \\
unfinished \\
string'

-- short string test end
]=]
e = [=[
test.lua:3:18: syntax error, unclosed string
]=]

r = parse(s)
assert_eq(r, e)

-- interpolated string errors

s = [=[
t = `abc
]=]
e = [=[
test.lua:2:1: syntax error, expected '`' to close the interpolated string
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
t = `{}`
]=]
e = [=[
test.lua:1:7: syntax error, expected an expression inside '{...}'
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
t = `{x`
]=]
e = [=[
test.lua:1:8: syntax error, expected '}' to close the interpolation
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
t = `{x.}`
]=]
e = [=[
test.lua:1:9: syntax error, expected a field name after '.'
]=]

r = parse(s)
assert_eq(r, e)

-- unfinished comments

s = [=[
--[[ testing
unfinished
comment
]=]
e = [=[
test.lua:4:1: syntax error, unclosed long string
]=]

r = parse(s)
assert_eq(r, e)

print("> testing parser...")

-- syntax ok

-- anonymous functions

s = [=[
local a,b,c = function () end
]=]
e = [=[
{ `Local{ { `Id "a", `Id "b", `Id "c" }, { `Function{ {  }, {  } } } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
local test = function ( a , b , ... ) end
]=]
e = [=[
{ `Local{ { `Id "test" }, { `Function{ { `Id "a", `Id "b", `Dots }, {  } } } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
test = function (...) return ...,0 end
]=]
e = [=[
{ `Set{ { `Id "test" }, { `Function{ { `Dots }, { `Return{ `Dots, `Number "0" } } } } } }
]=]

r = parse(s)
assert_eq(r, e)

-- arithmetic expressions

s = [=[
arithmetic = 1 - 2 * 3 + 4
]=]
e = [=[
{ `Set{ { `Id "arithmetic" }, { `Op{ "add", `Op{ "sub", `Number "1", `Op{ "mul", `Number "2", `Number "3" } }, `Number "4" } } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
pow = -3^-2^2
]=]
e = [=[
{ `Set{ { `Id "pow" }, { `Op{ "unm", `Op{ "pow", `Number "3", `Op{ "unm", `Op{ "pow", `Number "2", `Number "2" } } } } } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
q, r, f = 3//2, 3%2, 3/2
]=]
e = [=[
{ `Set{ { `Id "q", `Id "r", `Id "f" }, { `Op{ "idiv", `Number "3", `Number "2" }, `Op{ "mod", `Number "3", `Number "2" }, `Op{ "div", `Number "3", `Number "2" } } } }
]=]

r = parse(s)
assert_eq(r, e)

-- assignments

s = [=[
a = f()[1]
]=]
e = [=[
{ `Set{ { `Id "a" }, { `Index{ `Call{ `Id "f" }, `Number "1" } } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
a()[1] = 1;
]=]
e = [=[
{ `Set{ { `Index{ `Call{ `Id "a" }, `Number "1" } }, { `Number "1" } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
i = a.f(1)
]=]
e = [=[
{ `Set{ { `Id "i" }, { `Call{ `Index{ `Id "a", `String "f" }, `Number "1" } } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
i = a[f(1)]
]=]
e = [=[
{ `Set{ { `Id "i" }, { `Index{ `Id "a", `Call{ `Id "f", `Number "1" } } } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
a[f()] = sub
i = i + 1
]=]
e = [=[
{ `Set{ { `Index{ `Id "a", `Call{ `Id "f" } } }, { `Id "sub" } }, `Set{ { `Id "i" }, { `Op{ "add", `Id "i", `Number "1" } } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
a:b(1)._ = some_value
]=]
e = [=[
{ `Set{ { `Index{ `Invoke{ `Id "a", `String "b", `Number "1" }, `String "_" } }, { `Id "some_value" } } }
]=]

r = parse(s)
assert_eq(r, e)

-- bitwise expressions

s = [=[
b = 1 & 0 | 1 ~ 1
]=]
e = [=[
{ `Set{ { `Id "b" }, { `Op{ "bor", `Op{ "band", `Number "1", `Number "0" }, `Op{ "bxor", `Number "1", `Number "1" } } } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
b = 1 & 0 | 1 >> 1 ~ 1
]=]
e = [=[
{ `Set{ { `Id "b" }, { `Op{ "bor", `Op{ "band", `Number "1", `Number "0" }, `Op{ "bxor", `Op{ "shr", `Number "1", `Number "1" }, `Number "1" } } } } }
]=]

r = parse(s)
assert_eq(r, e)

-- break

s = [=[
while 1 do
  break
end
]=]
e = [=[
{ `While{ `Number "1", { `Break } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
while 1 do
  while 1 do
    break
  end
  break
end
]=]
e = [=[
{ `While{ `Number "1", { `While{ `Number "1", { `Break } }, `Break } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
repeat
  if 2 > 1 then break end
until 1
]=]
e = [=[
{ `Repeat{ { `If{ `Op{ "gt", `Number "2", `Number "1" }, { `Break } } }, `Number "1" } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
for i=1,10 do
  do
    break
    break
    return
  end
end
]=]
e = [=[
{ `Fornum{ `Id "i", `Number "1", `Number "10", { `Do{ `Break, `Break, `Return } } } }
]=]

r = parse(s)
assert_eq(r, e)

-- block statements

s = [=[
do
  var = 2+2;
  return
end
]=]
e = [=[
{ `Do{ `Set{ { `Id "var" }, { `Op{ "add", `Number "2", `Number "2" } } }, `Return } }
]=]

r = parse(s)
assert_eq(r, e)

-- concatenation expressions

s = [=[
concat1 = 1 .. 2^3
]=]
e = [=[
{ `Set{ { `Id "concat1" }, { `Op{ "concat", `Number "1", `Op{ "pow", `Number "2", `Number "3" } } } } }
]=]

r = parse(s)
assert_eq(r, e)

-- empty files

s = [=[
;
]=]
e = [=[
{  }
]=]

r = parse(s)
assert_eq(r, e)

-- for generic

s = [=[
for k,v in pairs(t) do print (k,v) end
]=]
e = [=[
{ `Forin{ { `Id "k", `Id "v" }, { `Call{ `Id "pairs", `Id "t" } }, { `Call{ `Id "print", `Id "k", `Id "v" } } } }
]=]

r = parse(s)
assert_eq(r, e)

-- for numeric

s = [=[
for i = 1 , 10 , 2 do end
]=]
e = [=[
{ `Fornum{ `Id "i", `Number "1", `Number "10", `Number "2", {  } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
for i=1,10 do end
]=]
e = [=[
{ `Fornum{ `Id "i", `Number "1", `Number "10", {  } } }
]=]

r = parse(s)
assert_eq(r, e)

-- global functions

s = [=[
function test(a , b , ...) end
]=]
e = [=[
{ `Set{ { `Id "test" }, { `Function{ { `Id "a", `Id "b", `Dots }, {  } } } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
function test (...) end
]=]
e = [=[
{ `Set{ { `Id "test" }, { `Function{ { `Dots }, {  } } } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
function t.a:b() end
]=]
e = [=[
{ `Set{ { `Index{ `Index{ `Id "t", `String "a" }, `String "b" } }, { `Function{ { `Id "self" }, {  } } } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
function t.a() end
]=]
e = [=[
{ `Set{ { `Index{ `Id "t", `String "a" } }, { `Function{ {  }, {  } } } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
function testando . funcao . com : espcacos ( e, com , parametros, ... ) end
]=]
e = [=[
{ `Set{ { `Index{ `Index{ `Index{ `Id "testando", `String "funcao" }, `String "com" }, `String "espcacos" } }, { `Function{ { `Id "self", `Id "e", `Id "com", `Id "parametros", `Dots }, {  } } } } }
]=]

r = parse(s)
assert_eq(r, e)

-- goto

s = [=[
goto label
:: label :: return
]=]
e = [=[
{ `Goto{ "label" }, `Label{ "label" }, `Return }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
::label::
goto label
]=]
e = [=[
{ `Label{ "label" }, `Goto{ "label" } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
goto label
::label::
]=]
e = [=[
{ `Goto{ "label" }, `Label{ "label" } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
::label::
do ::label:: goto label end
]=]
e = [=[
{ `Label{ "label" }, `Do{ `Label{ "label" }, `Goto{ "label" } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
::label::
do goto label ; ::label:: end
]=]
e = [=[
{ `Label{ "label" }, `Do{ `Goto{ "label" }, `Label{ "label" } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
::label::
do goto label end
]=]
e = [=[
{ `Label{ "label" }, `Do{ `Goto{ "label" } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
do goto label end
::label::
]=]
e = [=[
{ `Do{ `Goto{ "label" } }, `Label{ "label" } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
do do do do do goto label end end end end end
::label::
]=]
e = [=[
{ `Do{ `Do{ `Do{ `Do{ `Do{ `Goto{ "label" } } } } } }, `Label{ "label" } }
]=]

r = parse(s)
assert_eq(r, e)

-- if-else

s = [=[
if a then end
]=]
e = [=[
{ `If{ `Id "a", {  } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
if a then return a else return end
]=]
e = [=[
{ `If{ `Id "a", { `Return{ `Id "a" } }, { `Return } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
if a then
  return a
else
  local c = d
  d = d + 1
  return d
end
]=]
e = [=[
{ `If{ `Id "a", { `Return{ `Id "a" } }, { `Local{ { `Id "c" }, { `Id "d" } }, `Set{ { `Id "d" }, { `Op{ "add", `Id "d", `Number "1" } } }, `Return{ `Id "d" } } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
if a then
  return a
elseif b then
  return b
elseif c then
  return c
end
]=]
e = [=[
{ `If{ `Id "a", { `Return{ `Id "a" } }, `Id "b", { `Return{ `Id "b" } }, `Id "c", { `Return{ `Id "c" } } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
if a then return a
elseif b then return
else ;
end
]=]
e = [=[
{ `If{ `Id "a", { `Return{ `Id "a" } }, `Id "b", { `Return }, {  } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
if a then
  return
elseif c then
end
]=]
e = [=[
{ `If{ `Id "a", { `Return }, `Id "c", {  } } }
]=]

r = parse(s)
assert_eq(r, e)

-- labels

s = [=[
::label::
do ::label:: end
::other_label::
]=]
e = [=[
{ `Label{ "label" }, `Do{ `Label{ "label" } }, `Label{ "other_label" } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
local x = glob
::label::
foo()
]=]
e = [=[
{ `Local{ { `Id "x" }, { `Id "glob" } }, `Label{ "label" }, `Call{ `Id "foo" } }
]=]

r = parse(s)
assert_eq(r, e)

-- locals

s = [=[
local a
]=]
e = [=[
{ `Local{ { `Id "a" }, {  } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
local a,b,c
]=]
e = [=[
{ `Local{ { `Id "a", `Id "b", `Id "c" }, {  } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
local a = 1 , 1 + 2, 5.1
]=]
e = [=[
{ `Local{ { `Id "a" }, { `Number "1", `Op{ "add", `Number "1", `Number "2" }, `Number "5.1" } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
local a,b,c = 1.9
]=]
e = [=[
{ `Local{ { `Id "a", `Id "b", `Id "c" }, { `Number "1.9" } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
local function test() end
]=]
e = [=[
{ `Localrec{ { `Id "test" }, { `Function{ {  }, {  } } } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
local function test ( a , b , c , ... ) end
]=]
e = [=[
{ `Localrec{ { `Id "test" }, { `Function{ { `Id "a", `Id "b", `Id "c", `Dots }, {  } } } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
local function test(...) return ... end
]=]
e = [=[
{ `Localrec{ { `Id "test" }, { `Function{ { `Dots }, { `Return{ `Dots } } } } } }
]=]

r = parse(s)
assert_eq(r, e)

-- relational expressions

s = [=[
relational = 1 < 2 >= 3 == 4 ~= 5 < 6 <= 7
]=]
e = [=[
{ `Set{ { `Id "relational" }, { `Op{ "le", `Op{ "lt", `Op{ "ne", `Op{ "eq", `Op{ "ge", `Op{ "lt", `Number "1", `Number "2" }, `Number "3" }, `Number "4" }, `Number "5" }, `Number "6" }, `Number "7" } } } }
]=]

r = parse(s)
assert_eq(r, e)

-- repeat

s = [=[
repeat
  a,b,c = 1+1,2+2,3+3
  break
until a < 1
]=]
e = [=[
{ `Repeat{ { `Set{ { `Id "a", `Id "b", `Id "c" }, { `Op{ "add", `Number "1", `Number "1" }, `Op{ "add", `Number "2", `Number "2" }, `Op{ "add", `Number "3", `Number "3" } } }, `Break }, `Op{ "lt", `Id "a", `Number "1" } } }
]=]

r = parse(s)
assert_eq(r, e)

-- return

s = [=[
return
]=]
e = [=[
{ `Return }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
return 1
]=]
e = [=[
{ `Return{ `Number "1" } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
return 1,1-2*3+4,"alo"
]=]
e = [=[
{ `Return{ `Number "1", `Op{ "add", `Op{ "sub", `Number "1", `Op{ "mul", `Number "2", `Number "3" } }, `Number "4" }, `String "alo" } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
return;
]=]
e = [=[
{ `Return }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
return 1;
]=]
e = [=[
{ `Return{ `Number "1" } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
return 1,1-2*3+4,"alo";
]=]
e = [=[
{ `Return{ `Number "1", `Op{ "add", `Op{ "sub", `Number "1", `Op{ "mul", `Number "2", `Number "3" } }, `Number "4" }, `String "alo" } }
]=]

r = parse(s)
assert_eq(r, e)

-- tables

s = [=[
t = { [1] = "alo", alo = 1, 2; }
]=]
e = [=[
{ `Set{ { `Id "t" }, { `Table{ `Pair{ `Number "1", `String "alo" }, `Pair{ `String "alo", `Number "1" }, `Number "2" } } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
t = { 1.5 }
]=]
e = [=[
{ `Set{ { `Id "t" }, { `Table{ `Number "1.5" } } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
t = {1,2;
3,
4,



5}
]=]
e = [=[
{ `Set{ { `Id "t" }, { `Table{ `Number "1", `Number "2", `Number "3", `Number "4", `Number "5" } } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
t = {[1]=1,[2]=2;
[3]=3,
[4]=4,



[5]=5}
]=]
e = [=[
{ `Set{ { `Id "t" }, { `Table{ `Pair{ `Number "1", `Number "1" }, `Pair{ `Number "2", `Number "2" }, `Pair{ `Number "3", `Number "3" }, `Pair{ `Number "4", `Number "4" }, `Pair{ `Number "5", `Number "5" } } } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
local t = {{{}}, {"alo"}}
]=]
e = [=[
{ `Local{ { `Id "t" }, { `Table{ `Table{ `Table }, `Table{ `String "alo" } } } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
local x = 0
local t = {x}
]=]
e = [=[
{ `Local{ { `Id "x" }, { `Number "0" } }, `Local{ { `Id "t" }, { `Table{ `Id "x" } } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
local x = 0
local t = {x = 1}
]=]
e = [=[
{ `Local{ { `Id "x" }, { `Number "0" } }, `Local{ { `Id "t" }, { `Table{ `Pair{ `String "x", `Number "1" } } } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
local x = 0
local t = {x == 1}
]=]
e = [=[
{ `Local{ { `Id "x" }, { `Number "0" } }, `Local{ { `Id "t" }, { `Table{ `Op{ "eq", `Id "x", `Number "1" } } } } }
]=]

r = parse(s)
assert_eq(r, e)

-- dotted table keys: {x.y.z = v} -> {x = {y = {z = v}}}
s = [=[
t = {x.y = 3}
]=]
e = [=[
{ `Set{ { `Id "t" }, { `Table{ `Pair{ `String "x", `Table{ `Pair{ `String "y", `Number "3" } } } } } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
t = {x.y.z = 3}
]=]
e = [=[
{ `Set{ { `Id "t" }, { `Table{ `Pair{ `String "x", `Table{ `Pair{ `String "y", `Table{ `Pair{ `String "z", `Number "3" } } } } } } } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
t = { x . y . z = fn(q) q + 1 }
]=]
e = [=[
{ `Set{ { `Id "t" }, { `Table{ `Pair{ `String "x", `Table{ `Pair{ `String "y", `Table{ `Pair{ `String "z", Fn{ { `Id "q" }, `Op{ "add", `Id "q", `Number "1" } } } } } } } } } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
t = {x.y = {a.b = 2}, z = 4}
]=]
e = [=[
{ `Set{ { `Id "t" }, { `Table{ `Pair{ `String "x", `Table{ `Pair{ `String "y", `Table{ `Pair{ `String "a", `Table{ `Pair{ `String "b", `Number "2" } } } } } } }, `Pair{ `String "z", `Number "4" } } } } }
]=]

r = parse(s)
assert_eq(r, e)

-- dotted expressions without '=' stay expressions
s = [=[
t = {x.y, z}
]=]
e = [=[
{ `Set{ { `Id "t" }, { `Table{ `Index{ `Id "x", `String "y" }, `Id "z" } } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
t = {x.y == 1}
]=]
e = [=[
{ `Set{ { `Id "t" }, { `Table{ `Op{ "eq", `Index{ `Id "x", `String "y" }, `Number "1" } } } } }
]=]

r = parse(s)
assert_eq(r, e)

-- vararg

s = [=[
function f (...)
  return ...
end
]=]
e = [=[
{ `Set{ { `Id "f" }, { `Function{ { `Dots }, { `Return{ `Dots } } } } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
function f ()
  function g (x, y, ...)
    return ...,...,...
  end
end
]=]
e = [=[
{ `Set{ { `Id "f" }, { `Function{ {  }, { `Set{ { `Id "g" }, { `Function{ { `Id "x", `Id "y", `Dots }, { `Return{ `Dots, `Dots, `Dots } } } } } } } } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
local function f (x, ...)
  return ...
end
]=]
e = [=[
{ `Localrec{ { `Id "f" }, { `Function{ { `Id "x", `Dots }, { `Return{ `Dots } } } } } }
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
local f = function (x, ...)
  return ...
end
]=]
e = [=[
{ `Local{ { `Id "f" }, { `Function{ { `Id "x", `Dots }, { `Return{ `Dots } } } } } }
]=]

r = parse(s)
assert_eq(r, e)

-- while

s = [=[
i = 0
while (i < 10)
do
  i = i + 1
end
]=]
e = [=[
{ `Set{ { `Id "i" }, { `Number "0" } }, `While{ `Paren{ `Op{ "lt", `Id "i", `Number "10" } }, { `Set{ { `Id "i" }, { `Op{ "add", `Id "i", `Number "1" } } } } } }
]=]

r = parse(s)
assert_eq(r, e)

-- syntax error

-- anonymous functions

s = [=[
a = function (a,b,) end
]=]
e = [=[
test.lua:1:19: syntax error, expected a variable name or '...' after ','
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
a = function (...,a) end
]=]
e = [=[
test.lua:1:18: syntax error, expected ')' to close the parameter list
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
local a = function (1) end
]=]
e = [=[
test.lua:1:21: syntax error, expected ')' to close the parameter list
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
local test = function ( a , b , c , ... )
]=]
e = [=[
test.lua:2:1: syntax error, expected 'end' to close the function body
]=]

r = parse(s)
assert_eq(r, e)

-- arithmetic expressions

s = [=[
a = 3 / / 2
]=]
e = [=[
test.lua:1:9: syntax error, expected an expression after the multiplicative operator
]=]

r = parse(s)
assert_eq(r, e)

-- pipes

s = [=[
a = b |> fn(x) x + 1 |>
]=]
e = [=[
test.lua:2:1: syntax error, expected an expression after '|>'
]=]

r = parse(s)
assert_eq(r, e)

-- fn expressions

s = [=[
a = fn()
]=]
e = [=[
test.lua:2:1: syntax error, expected an expression after fn(...)
]=]

r = parse(s)
assert_eq(r, e)

-- bar function

s = [=[
a = |x|
]=]
e = [=[
test.lua:2:1: syntax error, expected an expression after |...|
]=]

r = parse(s)
assert_eq(r, e)

-- arrow "index"

s = [=[
a = x.1->
]=]
e = [=[
test.lua:2:1: syntax error, expected an expression after '->'
]=]

r = parse(s)
assert_eq(r, e)

-- arrow "index" without RHS call

s = [=[
a = x.1->y
]=]
e = [=[
test.lua:2:1: syntax error, expected a call on right-hand-side of '->'
]=]

r = parse(s)
assert_eq(r, e)

-- arrow "index" with non-call indexed RHS

s = [=[
a = x.1->y.z
]=]
e = [=[
test.lua:2:1: syntax error, expected a call on right-hand-side of '->'
]=]

r = parse(s)
assert_eq(r, e)


-- "@a"

s = [=[
@a = @
]=]
e = [=[
test.lua:1:7: syntax error, expected a non-whitespace character after '@'
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
@ = x
]=]
e = [=[
test.lua:1:2: syntax error, expected a non-whitespace character after '@'
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
@= x
]=]
e = [=[
test.lua:1:1: syntax error, unexpected token, invalid start of statement
]=]

r = parse(s)
assert_eq(r, e)

-- dot pick fields

s = [=[
f = .{}
]=]
e = [=[
test.lua:1:7: syntax error, expected a field name, literal, or bracketed expression in '.{...}'
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
f = .{x,}
]=]
e = [=[
test.lua:1:9: syntax error, expected a field name, literal, or bracketed expression after ',' in '.{...}'
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
f = .{[x}
]=]
e = [=[
test.lua:1:9: syntax error, expected ']' to close the pick expression
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
f = .{1 2}
]=]
e = [=[
test.lua:1:9: syntax error, expected '}' to close the field pick
]=]

r = parse(s)
assert_eq(r, e)

-- extended dot indexing

s = [=[
x = a."abc def
]=]
e = [=[
test.lua:1:15: syntax error, unclosed string
]=]

r = parse(s)
assert_eq(r, e)


s = [=[
x = a.'abc def
]=]
e = [=[
test.lua:1:15: syntax error, unclosed string
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
x = a.1e3
]=]
e = [=[
test.lua:1:8: syntax error, unexpected token, invalid start of statement
]=]

r = parse(s)
assert_eq(r, e)

-- bitwise expressions

s = [=[
b = 1 && 1
]=]
e = [=[
test.lua:1:8: syntax error, expected an expression after '&'
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
b = 1 <> 0
]=]
e = [=[
test.lua:1:8: syntax error, expected an expression after the relational operator
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
b = 1 < < 0
]=]
e = [=[
test.lua:1:9: syntax error, expected an expression after the relational operator
]=]

r = parse(s)
assert_eq(r, e)

-- break

s = [=[
break
]=]
e = [=[
test.lua:1:1: syntax error, <break> not inside a loop
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
function f (x)
  if 1 then break end
end
]=]
e = [=[
test.lua:2:13: syntax error, <break> not inside a loop
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
while 1 do
end
break
]=]
e = [=[
test.lua:3:1: syntax error, <break> not inside a loop
]=]

r = parse(s)
assert_eq(r, e)

-- concatenation expressions

s = [=[
concat2 = 2^3..1
]=]
e = [=[
test.lua:1:15: syntax error, unexpected token, invalid start of statement
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
local s = "1 + 1 = "
print(s .. 1+1)
]=]
e = [=[
{ `Local{ { `Id "s" }, { `String "1 + 1 = " } }, `Call{ `Id "print", `Op{ "concat", `Id "s", `Op{ "add", `Number "1", `Number "1" } } } }
]=]

r = parse(s)
assert_eq(r, e)

-- for generic

s = [=[
for k;v in pairs(t) do end
]=]
e = [=[
test.lua:1:6: syntax error, expected '=' or 'in' after the variable(s)
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
for k,v in pairs(t:any) do end
]=]
e = [=[
test.lua:1:23: syntax error, expected some arguments for the method call (or '()')
]=]

r = parse(s)
assert_eq(r, e)

-- for numeric

s = [=[
for i=1,10, do end
]=]
e = [=[
test.lua:1:13: syntax error, expected a step expression for the numeric range after ','
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
for i=1,n:number do end
]=]
e = [=[
test.lua:1:18: syntax error, expected some arguments for the method call (or '()')
]=]

r = parse(s)
assert_eq(r, e)

-- global functions

s = [=[
function func(a,b,c,) end
]=]
e = [=[
test.lua:1:21: syntax error, expected a variable name or '...' after ','
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
function func(...,a) end
]=]
e = [=[
test.lua:1:18: syntax error, expected ')' to close the parameter list
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
function a.b:c:d () end
]=]
e = [=[
test.lua:1:15: syntax error, expected '(' for the parameter list
]=]

r = parse(s)
assert_eq(r, e)

-- goto

s = [=[
:: label :: return
goto label
]=]
e = [=[
test.lua:2:1: syntax error, unexpected character(s), expected EOF
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
goto label
]=]
e = [=[
test.lua:1:1: syntax error, no visible label 'label' for <goto>
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
goto label
::other_label::
]=]
e = [=[
test.lua:1:1: syntax error, no visible label 'label' for <goto>
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
::other_label::
do do do goto label end end end
]=]
e = [=[
test.lua:2:10: syntax error, no visible label 'label' for <goto>
]=]

r = parse(s)
assert_eq(r, e)

-- if-else

s = [=[
if a then
]=]
e = [=[
test.lua:2:1: syntax error, expected 'end' to close the if statement
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
if a then else
]=]
e = [=[
test.lua:2:1: syntax error, expected 'end' to close the if statement
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
if a then
  return a
elseif b then
  return b
elseif

end
]=]
e = [=[
test.lua:7:1: syntax error, expected a condition after 'elseif'
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
if a:any then else end
]=]
e = [=[
test.lua:1:10: syntax error, expected some arguments for the method call (or '()')
]=]

r = parse(s)
assert_eq(r, e)

-- labels

s = [=[
:: blah ::
:: not ::
]=]
e = [=[
test.lua:2:4: syntax error, expected a label name after '::'
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
::label::
::other_label::
::label::
]=]
e = [=[
test.lua:3:1: syntax error, label 'label' already defined at line 1
]=]

r = parse(s)
assert_eq(r, e)

-- locals

s = [=[
local a =
]=]
e = [=[
test.lua:2:1: syntax error, expected one or more expressions after '='
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
local function t.a() end
]=]
e = [=[
test.lua:1:17: syntax error, expected '(' for the parameter list
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
local function test (a,) end
]=]
e = [=[
test.lua:1:24: syntax error, expected a variable name or '...' after ','
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
local function test(...,a) end
]=]
e = [=[
test.lua:1:24: syntax error, expected ')' to close the parameter list
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
local function (a, b, c, ...) end
]=]
e = [=[
test.lua:1:16: syntax error, expected a function name after 'function'
]=]

r = parse(s)
assert_eq(r, e)

-- repeat

s = [=[
repeat
  a,b,c = 1+1,2+2,3+3
  break
]=]
e = [=[
test.lua:4:1: syntax error, expected 'until' at the end of the repeat loop
]=]

r = parse(s)
assert_eq(r, e)

-- return

s = [=[
return
return 1
return 1,1-2*3+4,"alo"
return;
return 1;
return 1,1-2*3+4,"alo";
]=]
e = [=[
test.lua:2:1: syntax error, unexpected character(s), expected EOF
]=]

r = parse(s)
assert_eq(r, e)

-- tables

s = [=[
t = { , }
]=]
e = [=[
test.lua:1:7: syntax error, expected '}' to close the table constructor
]=]

r = parse(s)
assert_eq(r, e)

-- vararg

s = [=[
function f ()
  return ...
end
]=]
e = [=[
test.lua:2:10: syntax error, cannot use '...' outside a vararg function
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
function f ()
  function g (x, y)
    return ...,...,...
  end
end
]=]
e = [=[
test.lua:3:12: syntax error, cannot use '...' outside a vararg function
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
local function f (x)
  return ...
end
]=]
e = [=[
test.lua:2:10: syntax error, cannot use '...' outside a vararg function
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
local f = function (x)
  return ...
end
]=]
e = [=[
test.lua:2:10: syntax error, cannot use '...' outside a vararg function
]=]

r = parse(s)
assert_eq(r, e)

-- while

s = [=[
i = 0
while (i < 10)
  i = i + 1
end
]=]
e = [=[
test.lua:3:3: syntax error, expected 'do' after the condition
]=]

r = parse(s)
assert_eq(r, e)

print("> testing more syntax errors...")

-- ErrExtra
s = [=[
return; print("hello")
]=]
e = [=[
test.lua:1:9: syntax error, unexpected character(s), expected EOF
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
while foo do if bar then baz() end end end
]=]
e = [=[
test.lua:1:40: syntax error, unexpected character(s), expected EOF
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
local func f()
  g()
end
]=]
e = [=[
test.lua:3:1: syntax error, unexpected character(s), expected EOF
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
function qux()
  if false then
    -- do
    return 0
    end
  end
  return 1
end
print(qux())
]=]
e = [=[
test.lua:8:1: syntax error, unexpected character(s), expected EOF
]=]

r = parse(s)
assert_eq(r, e)

-- ErrInvalidStat
s = [=[
find_solution() ? print("yes") : print("no")
]=]
e = [=[
test.lua:1:17: syntax error, unexpected token, invalid start of statement
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
local i : int = 0
]=]
e = [=[
test.lua:1:9: syntax error, unexpected token, invalid start of statement
]=]

r = parse(s)
assert_eq(r, e)

-- NOTE: was syntax error in base lua
s = [=[
local a = 1, b = 2
]=]
e = [=[
{ `Local{ { `Id "a" }, { `Number "1", `Op{ "assign", `Id "b", `Number "2" } } } }
]=]

r = parse(s)
assert_eq(r, e)

-- NOTE: was syntax error in base lua
s = [=[
x = -
y = 2
]=]
e = [=[
test.lua:1:5: syntax error, expected one or more expressions after '='
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
obj::hello()
]=]
e = [=[
test.lua:1:1: syntax error, unexpected token, invalid start of statement
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
while foo() do
  // not a lua comment
  bar()
end
]=]
e = [=[
test.lua:2:3: syntax error, unexpected token, invalid start of statement
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
repeat:
  action()
until condition
end
]=]
e = [=[
test.lua:1:7: syntax error, unexpected token, invalid start of statement
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
function f(x)
  local result
  ... -- TODO: compute for the next result
  return result
end
]=]
e = [=[
test.lua:3:3: syntax error, unexpected token, invalid start of statement
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
x;
]=]
e = [=[
test.lua:1:1: syntax error, unexpected token, invalid start of statement
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
a, b, c
]=]
e = [=[
test.lua:1:1: syntax error, unexpected token, invalid start of statement
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
local x = 42 // the meaning of life
]=]
e = [=[
test.lua:1:21: syntax error, unexpected token, invalid start of statement
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
let x = 2
]=]
e = [=[
test.lua:1:1: syntax error, unexpected token, invalid start of statement
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
if p then
  f()
elif q then
  g()
end
]=]
e = [=[
test.lua:3:1: syntax error, unexpected token, invalid start of statement
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
function foo()
  bar()
emd
]=]
e = [=[
test.lua:3:1: syntax error, unexpected token, invalid start of statement
]=]

r = parse(s)
assert_eq(r, e)

-- ErrEndIf
s = [=[
if 1 > 2 then print("impossible")
]=]
e = [=[
test.lua:2:1: syntax error, expected 'end' to close the if statement
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
if 1 > 2 then return; print("impossible") end
]=]
e = [=[
test.lua:1:23: syntax error, expected 'end' to close the if statement
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
if condA then doThis()
else if condB then doThat() end
]=]
e = [=[
test.lua:3:1: syntax error, expected 'end' to close the if statement
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
if a then
  b()
else
  c()
else
  d()
end
]=]
e = [=[
test.lua:5:1: syntax error, expected 'end' to close the if statement
]=]

r = parse(s)
assert_eq(r, e)

-- ErrExprIf
s = [=[
if then print("that") end
]=]
e = [=[
test.lua:1:4: syntax error, expected a condition after 'if'
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
if !ok then error("fail") end
]=]
e = [=[
test.lua:1:4: syntax error, expected a condition after 'if'
]=]

r = parse(s)
assert_eq(r, e)

-- ErrThenIf
s = [=[
if age < 18
  print("too young!")
end
]=]
e = [=[
test.lua:2:3: syntax error, expected 'then' after the condition
]=]

r = parse(s)
assert_eq(r, e)

-- ErrExprEIf
s = [=[
if age < 18 then print("too young!")
elseif then print("too old") end
]=]
e = [=[
test.lua:2:8: syntax error, expected a condition after 'elseif'
]=]

r = parse(s)
assert_eq(r, e)

-- ErrThenEIf
s = [=[
if not result then error("fail")
elseif result > 0:
  process(result)
end
]=]
e = [=[
test.lua:2:18: syntax error, expected 'then' after the condition
]=]

r = parse(s)
assert_eq(r, e)

-- ErrEndDo
s = [=[
do something()
]=]
e = [=[
test.lua:2:1: syntax error, expected 'end' to close the do block
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
do
  return arr[i]
  i = i + 1
end
]=]
e = [=[
test.lua:3:3: syntax error, expected 'end' to close the do block
]=]

r = parse(s)
assert_eq(r, e)

-- ErrExprWhile
s = [=[
while !done do done = work() end
]=]
e = [=[
test.lua:1:7: syntax error, expected a condition after 'while'
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
while do print("hello again!") end
]=]
e = [=[
test.lua:1:7: syntax error, expected a condition after 'while'
]=]

r = parse(s)
assert_eq(r, e)

-- ErrDoWhile
s = [=[
while not done then work() end
]=]
e = [=[
test.lua:1:16: syntax error, expected 'do' after the condition
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
while not done
  work()
end
]=]
e = [=[
test.lua:2:3: syntax error, expected 'do' after the condition
]=]

r = parse(s)
assert_eq(r, e)

-- ErrEndWhile
s = [=[
while not found do i = i + 1
]=]
e = [=[
test.lua:2:1: syntax error, expected 'end' to close the while loop
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
while i < #arr do
  if arr[i] == target then break
  i = i +1
end
]=]
e = [=[
test.lua:5:1: syntax error, expected 'end' to close the while loop
]=]

r = parse(s)
assert_eq(r, e)

-- ErrUntilRep
s = [=[
repeat play_song()
]=]
e = [=[
test.lua:2:1: syntax error, expected 'until' at the end of the repeat loop
]=]

r = parse(s)
assert_eq(r, e)

-- ErrExprRep
s = [=[
repeat film() until end
]=]
e = [=[
test.lua:1:21: syntax error, expected a conditions after 'until'
]=]

r = parse(s)
assert_eq(r, e)

-- ErrForRange
s = [=[
for (key, val) in obj do
  print(key .. " -> " .. val)
end
]=]
e = [=[
test.lua:1:5: syntax error, expected a numeric or generic range after 'for'
]=]

r = parse(s)
assert_eq(r, e)

-- ErrEndFor
s = [=[
for i = 1,10 do print(i)
]=]
e = [=[
test.lua:2:1: syntax error, expected 'end' to close the for loop
]=]

r = parse(s)
assert_eq(r, e)

-- ErrExprFor1
s = [=[
for i = ,10 do print(i) end
]=]
e = [=[
test.lua:1:9: syntax error, expected a starting expression for the numeric range
]=]

r = parse(s)
assert_eq(r, e)

-- ErrCommaFor
s = [=[
for i = 1 to 10 do print(i) end
]=]
e = [=[
test.lua:1:11: syntax error, expected ',' to split the start and end of the range
]=]

r = parse(s)
assert_eq(r, e)

-- ErrExprFor2
s = [=[
for i = 1, do print(i) end
]=]
e = [=[
test.lua:1:12: syntax error, expected an ending expression for the numeric range
]=]

r = parse(s)
assert_eq(r, e)

-- ErrExprFor3
s = [=[
for i = 1,10, do print(i) end
]=]
e = [=[
test.lua:1:15: syntax error, expected a step expression for the numeric range after ','
]=]

r = parse(s)
assert_eq(r, e)

-- ErrInFor
s = [=[
for arr do print(arr[i]) end
]=]
e = [=[
test.lua:1:9: syntax error, expected '=' or 'in' after the variable(s)
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
for nums := 1,10 do print(i) end
]=]
e = [=[
test.lua:1:10: syntax error, expected '=' or 'in' after the variable(s)
]=]

r = parse(s)
assert_eq(r, e)

-- ErrEListFor
s = [=[
for i in ? do print(i) end
]=]
e = [=[
test.lua:1:10: syntax error, expected one or more expressions after 'in'
]=]

r = parse(s)
assert_eq(r, e)

-- ErrDoFor
s = [=[
for i = 1,10 doo print(i) end
]=]
e = [=[
test.lua:1:14: syntax error, expected 'do' after the range of the for loop
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
for _, elem in ipairs(list)
  print(elem)
end
]=]
e = [=[
test.lua:2:3: syntax error, expected 'do' after the range of the for loop
]=]

r = parse(s)
assert_eq(r, e)

-- ErrDefLocal
s = [=[
local
]=]
e = [=[
test.lua:2:1: syntax error, expected a function definition or assignment after local
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
local; x = 2
]=]
e = [=[
test.lua:1:6: syntax error, expected a function definition or assignment after local
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
local *p = nil
]=]
e = [=[
test.lua:1:7: syntax error, expected a function definition or assignment after local
]=]

r = parse(s)
assert_eq(r, e)

-- ErrNameLFunc
s = [=[
local function() return 0 end
]=]
e = [=[
test.lua:1:15: syntax error, expected a function name after 'function'
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
local function 3dprint(x, y, z) end
]=]
e = [=[
test.lua:1:16: syntax error, expected a function name after 'function'
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
local function repeat(f, ntimes) for i = 1,ntimes do f() end end
]=]
e = [=[
test.lua:1:16: syntax error, expected a function name after 'function'
]=]

r = parse(s)
assert_eq(r, e)

-- ErrEListLAssign
s = [=[
local x = ?
]=]
e = [=[
test.lua:1:11: syntax error, expected one or more expressions after '='
]=]

r = parse(s)
assert_eq(r, e)

-- ErrEListAssign
s = [=[
x = ?
]=]
e = [=[
test.lua:1:5: syntax error, expected one or more expressions after '='
]=]

r = parse(s)
assert_eq(r, e)

-- ErrFuncName
s = [=[
function() return 0 end
]=]
e = [=[
test.lua:1:9: syntax error, expected a function name after 'function'
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
function 3dprint(x, y, z) end
]=]
e = [=[
test.lua:1:10: syntax error, expected a function name after 'function'
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
function repeat(f, ntimes) for i = 1,ntimes do f() end end
]=]
e = [=[
test.lua:1:10: syntax error, expected a function name after 'function'
]=]

r = parse(s)
assert_eq(r, e)

-- ErrNameFunc1
s = [=[
function foo.() end
]=]
e = [=[
test.lua:1:14: syntax error, expected a function name after '.'
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
function foo.1() end
]=]
e = [=[
test.lua:1:14: syntax error, expected a function name after '.'
]=]

r = parse(s)
assert_eq(r, e)

-- ErrNameFunc2
s = [=[
function foo:() end
]=]
e = [=[
test.lua:1:14: syntax error, expected a method name after ':'
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
function foo:1() end
]=]
e = [=[
test.lua:1:14: syntax error, expected a method name after ':'
]=]

r = parse(s)
assert_eq(r, e)

-- ErrOParenPList
s = [=[
function foo
  return bar
end
]=]
e = [=[
test.lua:2:3: syntax error, expected '(' for the parameter list
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
function foo?(bar)
  return bar
end
]=]
e = [=[
test.lua:1:13: syntax error, expected '(' for the parameter list
]=]

r = parse(s)
assert_eq(r, e)

-- ErrCParenPList
s = [=[
function foo(bar
  return bar
end
]=]
e = [=[
test.lua:2:3: syntax error, expected ')' to close the parameter list
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
function foo(bar; baz)
  return bar
end
]=]
e = [=[
test.lua:1:17: syntax error, expected ')' to close the parameter list
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
function foo(a, b, ...rest) end
]=]
e = [=[
test.lua:1:23: syntax error, expected ')' to close the parameter list
]=]

r = parse(s)
assert_eq(r, e)

-- ErrEndFunc
s = [=[
function foo(bar)
  return bar
]=]
e = [=[
test.lua:3:1: syntax error, expected 'end' to close the function body
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
function foo() do
  bar()
end
]=]
e = [=[
test.lua:4:1: syntax error, expected 'end' to close the function body
]=]

r = parse(s)
assert_eq(r, e)

-- ErrParList
s = [=[
function foo(bar, baz,)
  return bar
end
]=]
e = [=[
test.lua:1:23: syntax error, expected a variable name or '...' after ','
]=]

r = parse(s)
assert_eq(r, e)

-- ErrLabel
s = [=[
::1::
]=]
e = [=[
test.lua:1:3: syntax error, expected a label name after '::'
]=]

r = parse(s)
assert_eq(r, e)

-- ErrCloseLabel
s = [=[
::loop
]=]
e = [=[
test.lua:2:1: syntax error, expected '::' after the label
]=]

r = parse(s)
assert_eq(r, e)

-- ErrGoto
s = [=[
goto;
]=]
e = [=[
test.lua:1:5: syntax error, expected a label after 'goto'
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
goto 1
]=]
e = [=[
test.lua:1:6: syntax error, expected a label after 'goto'
]=]

r = parse(s)
assert_eq(r, e)

-- ErrRetList
s = [=[
return a, b,
]=]
e = [=[
test.lua:2:1: syntax error, expected an expression after ',' in the return statement
]=]

r = parse(s)
assert_eq(r, e)

-- ErrVarList
s = [=[
x, y, = 0, 0
]=]
e = [=[
test.lua:1:7: syntax error, expected a variable name after ','
]=]

r = parse(s)
assert_eq(r, e)

-- ErrExprList
s = [=[
x, y = 0, 0,
]=]
e = [=[
test.lua:2:1: syntax error, expected an expression after ','
]=]

r = parse(s)
assert_eq(r, e)

-- ErrOrExpr
s = [=[
foo(a or)
]=]
e = [=[
test.lua:1:9: syntax error, expected an expression after 'or'
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
x = a or $b
]=]
e = [=[
test.lua:1:10: syntax error, expected an expression after 'or'
]=]

r = parse(s)
assert_eq(r, e)

-- ErrAndExpr
s = [=[
foo(a and)
]=]
e = [=[
test.lua:1:10: syntax error, expected an expression after 'and'
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
x = a and $b
]=]
e = [=[
test.lua:1:11: syntax error, expected an expression after 'and'
]=]

r = parse(s)
assert_eq(r, e)

-- ErrRelExpr
s = [=[
foo(a <)
]=]
e = [=[
test.lua:1:8: syntax error, expected an expression after the relational operator
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
x = a < $b
]=]
e = [=[
test.lua:1:9: syntax error, expected an expression after the relational operator
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
foo(a <=)
]=]
e = [=[
test.lua:1:9: syntax error, expected an expression after the relational operator
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
x = a <= $b
]=]
e = [=[
test.lua:1:10: syntax error, expected an expression after the relational operator
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
foo(a >)
]=]
e = [=[
test.lua:1:8: syntax error, expected an expression after the relational operator
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
x = a > $b
]=]
e = [=[
test.lua:1:9: syntax error, expected an expression after the relational operator
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
foo(a >=)
]=]
e = [=[
test.lua:1:9: syntax error, expected an expression after the relational operator
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
x = a >= $b
]=]
e = [=[
test.lua:1:10: syntax error, expected an expression after the relational operator
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
foo(a ==)
]=]
e = [=[
test.lua:1:9: syntax error, expected an expression after the relational operator
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
x = a == $b
]=]
e = [=[
test.lua:1:10: syntax error, expected an expression after the relational operator
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
foo(a ~=)
]=]
e = [=[
test.lua:1:9: syntax error, expected an expression after the relational operator
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
x = a ~= $b
]=]
e = [=[
test.lua:1:10: syntax error, expected an expression after the relational operator
]=]

r = parse(s)
assert_eq(r, e)

-- ErrBOrExpr
s = [=[
foo(a |)
]=]
e = [=[
test.lua:1:8: syntax error, expected an expression after '|'
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
x = a | $b
]=]
e = [=[
test.lua:1:9: syntax error, expected an expression after '|'
]=]

r = parse(s)
assert_eq(r, e)

-- ErrBXorExpr
s = [=[
foo(a ~)
]=]
e = [=[
test.lua:1:8: syntax error, expected an expression after '~'
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
x = a ~ $b
]=]
e = [=[
test.lua:1:9: syntax error, expected an expression after '~'
]=]

r = parse(s)
assert_eq(r, e)

-- ErrBAndExpr
s = [=[
foo(a &)
]=]
e = [=[
test.lua:1:8: syntax error, expected an expression after '&'
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
x = a & $b
]=]
e = [=[
test.lua:1:9: syntax error, expected an expression after '&'
]=]

r = parse(s)
assert_eq(r, e)

-- ErrShiftExpr
s = [=[
foo(a >>)
]=]
e = [=[
test.lua:1:9: syntax error, expected an expression after the bit shift
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
x = a >> $b
]=]
e = [=[
test.lua:1:10: syntax error, expected an expression after the bit shift
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
foo(a <<)
]=]
e = [=[
test.lua:1:9: syntax error, expected an expression after the bit shift
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
x = a >> $b
]=]
e = [=[
test.lua:1:10: syntax error, expected an expression after the bit shift
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
x = a >>> b
]=]
e = [=[
test.lua:1:9: syntax error, expected an expression after the bit shift
]=]

r = parse(s)
assert_eq(r, e)

-- ErrConcatExpr
s = [=[
foo(a ..)
]=]
e = [=[
test.lua:1:9: syntax error, expected an expression after '..'
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
x = a .. $b
]=]
e = [=[
test.lua:1:10: syntax error, expected an expression after '..'
]=]

r = parse(s)
assert_eq(r, e)

-- ErrAddExpr
s = [=[
foo(a +, b)
]=]
e = [=[
test.lua:1:8: syntax error, expected an expression after the additive operator
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
x = a + $b
]=]
e = [=[
test.lua:1:9: syntax error, expected an expression after the additive operator
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
foo(a -, b)
]=]
e = [=[
test.lua:1:8: syntax error, expected an expression after the additive operator
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
x = a - $b
]=]
e = [=[
test.lua:1:9: syntax error, expected an expression after the additive operator
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
arr[i++]
]=]
e = [=[
test.lua:1:7: syntax error, expected an expression after the additive operator
]=]

r = parse(s)
assert_eq(r, e)

-- ErrMulExpr
s = [=[
foo(b, a *)
]=]
e = [=[
test.lua:1:11: syntax error, expected an expression after the multiplicative operator
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
x = a * $b
]=]
e = [=[
test.lua:1:9: syntax error, expected an expression after the multiplicative operator
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
foo(b, a /)
]=]
e = [=[
test.lua:1:11: syntax error, expected an expression after the multiplicative operator
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
x = a / $b
]=]
e = [=[
test.lua:1:9: syntax error, expected an expression after the multiplicative operator
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
foo(b, a //)
]=]
e = [=[
test.lua:1:12: syntax error, expected an expression after the multiplicative operator
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
x = a // $b
]=]
e = [=[
test.lua:1:10: syntax error, expected an expression after the multiplicative operator
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
foo(b, a %)
]=]
e = [=[
test.lua:1:11: syntax error, expected an expression after the multiplicative operator
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
x = a % $b
]=]
e = [=[
test.lua:1:9: syntax error, expected an expression after the multiplicative operator
]=]

r = parse(s)
assert_eq(r, e)

-- ErrUnaryExpr
s = [=[
x, y = a + not, b
]=]
e = [=[
test.lua:1:15: syntax error, expected an expression after the unary operator
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
x, y = a + -, b
]=]
e = [=[
test.lua:1:13: syntax error, expected an expression after the unary operator
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
x, y = a + #, b
]=]
e = [=[
test.lua:1:13: syntax error, expected an expression after the unary operator
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
x, y = a + ~, b
]=]
e = [=[
test.lua:1:13: syntax error, expected an expression after the unary operator
]=]

r = parse(s)
assert_eq(r, e)

-- ErrPowExpr
s = [=[
foo(a ^)
]=]
e = [=[
test.lua:1:8: syntax error, expected an expression after '^'
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
x = a ^ $b
]=]
e = [=[
test.lua:1:9: syntax error, expected an expression after '^'
]=]

r = parse(s)
assert_eq(r, e)

-- ErrExprParen
s = [=[
x = ()
]=]
e = [=[
test.lua:1:6: syntax error, expected an expression after '('
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
y = (???)
]=]
e = [=[
test.lua:1:6: syntax error, expected an expression after '('
]=]

r = parse(s)
assert_eq(r, e)

-- ErrCParenExpr
s = [=[
z = a*(b+c
]=]
e = [=[
test.lua:2:1: syntax error, expected ')' to close the expression
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
w = (0xBV)
]=]
e = [=[
test.lua:1:9: syntax error, expected ')' to close the expression
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
ans = 2^(m*(n-1)
]=]
e = [=[
test.lua:2:1: syntax error, expected ')' to close the expression
]=]

r = parse(s)
assert_eq(r, e)

-- ErrNameIndex
s = [=[
f = t.
]=]
e = [=[
test.lua:2:1: syntax error, expected a field name after '.'
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
f = t.['f']
]=]
e = [=[
test.lua:1:7: syntax error, expected a field name after '.'
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
x.
]=]
e = [=[
test.lua:2:1: syntax error, expected a field name after '.'
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
t = {x. = 3}
]=]
e = [=[
test.lua:1:9: syntax error, expected a field name after '.'
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
t = {x.y. = 3}
]=]
e = [=[
test.lua:1:11: syntax error, expected a field name after '.'
]=]

r = parse(s)
assert_eq(r, e)

-- ErrExprIndex
s = [=[
f = t[]
]=]
e = [=[
test.lua:1:7: syntax error, expected an expression after '['
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
f = t[?]
]=]
e = [=[
test.lua:1:7: syntax error, expected an expression after '['
]=]

r = parse(s)
assert_eq(r, e)

-- ErrCBracketIndex
s = [=[
f = t[x[y]
]=]
e = [=[
test.lua:2:1: syntax error, expected ']' to close the indexing expression
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
f = t[x,y]
]=]
e = [=[
test.lua:1:8: syntax error, expected ']' to close the indexing expression
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
arr[i--]
]=]
e = [=[
test.lua:2:1: syntax error, expected ']' to close the indexing expression
]=]

r = parse(s)
assert_eq(r, e)

-- ErrNameMeth
s = [=[
x = obj:
]=]
e = [=[
test.lua:2:1: syntax error, expected a method name after ':'
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
x := 0
]=]
e = [=[
test.lua:1:4: syntax error, expected a method name after ':'
]=]

r = parse(s)
assert_eq(r, e)

-- ErrMethArgs
s = [=[
cow:moo
]=]
e = [=[
test.lua:2:1: syntax error, expected some arguments for the method call (or '()')
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
dog:bark msg
]=]
e = [=[
test.lua:1:10: syntax error, expected some arguments for the method call (or '()')
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
duck:quack[4]
]=]
e = [=[
test.lua:1:11: syntax error, expected some arguments for the method call (or '()')
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
local t = {
  x = X:
  y = Y;
}
]=]
e = [=[
test.lua:3:5: syntax error, expected some arguments for the method call (or '()')
]=]

r = parse(s)
assert_eq(r, e)

-- ErrArgList
s = [=[
foo(a, b, )
]=]
e = [=[
test.lua:1:11: syntax error, expected an expression after ',' in the argument list
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
foo(a, b, ..)
]=]
e = [=[
test.lua:1:11: syntax error, expected an expression after ',' in the argument list
]=]

r = parse(s)
assert_eq(r, e)

-- ErrCParenArgs
s = [=[
foo(a + (b - c)
]=]
e = [=[
test.lua:2:1: syntax error, expected ')' to close the argument list
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
foo(arg1 arg2)
]=]
e = [=[
test.lua:1:10: syntax error, expected ')' to close the argument list
]=]

r = parse(s)
assert_eq(r, e)

-- ErrCBraceTable
s = [=[
nums = {1, 2, 3]
]=]
e = [=[
test.lua:1:16: syntax error, expected '}' to close the table constructor
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
nums = {
  one = 1;
  two = 2
  three = 3;
  four = 4
}
]=]
e = [=[
test.lua:4:3: syntax error, expected '}' to close the table constructor
]=]

r = parse(s)
assert_eq(r, e)

-- ErrEqField
s = [=[
words2nums = { ['one'] -> 1 }
]=]
e = [=[
test.lua:1:24: syntax error, expected '=' after the table key
]=]

r = parse(s)
assert_eq(r, e)

-- ErrExprField
s = [=[
words2nums = { ['one'] => 2 }
]=]
e = [=[
test.lua:1:25: syntax error, expected an expression after '='
]=]

r = parse(s)
assert_eq(r, e)

-- ErrExprFKey
s = [=[
table = { [] = value }
]=]
e = [=[
test.lua:1:12: syntax error, expected an expression after '[' for the table key
]=]

r = parse(s)
assert_eq(r, e)

-- ErrCBracketFKey
-- NOTE: error location moved due to assignment expr
s = [=[
table = { [key = value }
]=]
e = [=[
test.lua:1:24: syntax error, expected ']' to close the table key
]=]

r = parse(s)
assert_eq(r, e)


-- ErrDigitHex
s = [=[
print(0x)
]=]
e = [=[
test.lua:1:9: syntax error, expected one or more hexadecimal digits after '0x'
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
print(0xGG)
]=]
e = [=[
test.lua:1:9: syntax error, expected one or more hexadecimal digits after '0x'
]=]

r = parse(s)
assert_eq(r, e)

-- ErrDigitDeci
s = [=[
print(1 + . 0625)
]=]
e = [=[
test.lua:1:12: syntax error, expected one or more digits after the decimal point
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
print(.)
]=]
e = [=[
test.lua:1:8: syntax error, expected one or more digits after the decimal point
]=]

r = parse(s)
assert_eq(r, e)

-- ErrDigitExpo
s = [=[
print(1.0E)
]=]
e = [=[
test.lua:1:11: syntax error, expected one or more digits for the exponent
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
print(3E)
]=]
e = [=[
test.lua:1:9: syntax error, expected one or more digits for the exponent
]=]

r = parse(s)
assert_eq(r, e)

-- ErrQuote
s = [=[
local message = "Hello
]=]
e = [=[
test.lua:1:23: syntax error, unclosed string
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
local message = "*******
Welcome
*******"
]=]
e = [=[
test.lua:1:25: syntax error, unclosed string
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
local message = 'Hello
]=]
e = [=[
test.lua:1:23: syntax error, unclosed string
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
local message = '*******
Welcome
*******'
]=]
e = [=[
test.lua:1:25: syntax error, unclosed string
]=]

r = parse(s)
assert_eq(r, e)

-- ErrHexEsc
s = [=[
print("\x")
]=]
e = [=[
test.lua:1:10: syntax error, expected exactly two hexadecimal digits after '\x'
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
print("\xF")
]=]
e = [=[
test.lua:1:10: syntax error, expected exactly two hexadecimal digits after '\x'
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
print("\xG")
]=]
e = [=[
test.lua:1:10: syntax error, expected exactly two hexadecimal digits after '\x'
]=]

r = parse(s)
assert_eq(r, e)

-- ErrOBraceUEsc
s = [=[
print("\u3D")
]=]
e = [=[
test.lua:1:10: syntax error, expected '{' after '\u'
]=]

r = parse(s)
assert_eq(r, e)

-- ErrDigitUEsc
s = [=[
print("\u{}")
]=]
e = [=[
test.lua:1:11: syntax error, expected one or more hexadecimal digits for the UTF-8 code point
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
print("\u{XD}")
]=]
e = [=[
test.lua:1:11: syntax error, expected one or more hexadecimal digits for the UTF-8 code point
]=]

r = parse(s)
assert_eq(r, e)

-- ErrCBraceUEsc
s = [=[
print("\u{0x3D}")
]=]
e = [=[
test.lua:1:12: syntax error, expected '}' after the code point
]=]

r = parse(s)
assert_eq(r, e)

s = [=[
print("\u{FFFF Hi")
]=]
e = [=[
test.lua:1:15: syntax error, expected '}' after the code point
]=]

r = parse(s)
assert_eq(r, e)

-- ErrEscSeq
s = [=[
print("\m")
]=]
e = [=[
test.lua:1:9: syntax error, invalid escape sequence
]=]

r = parse(s)
assert_eq(r, e)

-- ErrCloseLStr
s = [===[
local message = [==[
    *******
    WELCOME
    *******
]=]
]===]
e = [=[
test.lua:6:1: syntax error, unclosed long string
]=]

r = parse(s)
assert_eq(r, e)

print("> testing issues...")

-- issue #12
s = [===[
gl_f_ct = 0

function f()
    if gl_f_ct <= 0 then
        gl_f_ct=1
        return 1000
    end
    return -1000
end

print( f("1st call") > f("2nd call") )
gl_f_ct = 0
print( f("1st call") < f("2nd call") )
]===]
e = [=[
{ `Set{ { `Id "gl_f_ct" }, { `Number "0" } }, `Set{ { `Id "f" }, { `Function{ {  }, { `If{ `Op{ "le", `Id "gl_f_ct", `Number "0" }, { `Set{ { `Id "gl_f_ct" }, { `Number "1" } }, `Return{ `Number "1000" } } }, `Return{ `Op{ "unm", `Number "1000" } } } } } }, `Call{ `Id "print", `Op{ "gt", `Call{ `Id "f", `String "1st call" }, `Call{ `Id "f", `String "2nd call" } } }, `Set{ { `Id "gl_f_ct" }, { `Number "0" } }, `Call{ `Id "print", `Op{ "lt", `Call{ `Id "f", `String "1st call" }, `Call{ `Id "f", `String "2nd call" } } } }
]=]

r = parse(s)
assert_eq(r, e)

-- regression: f(-1)
s = [[f(-1)]]
e = [=[
{ `Call{ `Id "f", `Op{ "unm", `Number "1" } } }
]=]
r = parse(s)
assert_eq(r, e)

summary()
