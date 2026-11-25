-- usage: source this script in neovim

package.loaded["luee.completion"] = nil
local complete = require("luee.completion").complete

---@param cmd string the command string to complete. Use "@@" to represent cursor position
local function test_complete(cmd)
  local cur_start, cur_end = string.find(cmd, "@@")
  local lead = cmd:sub(1, cur_start - 1)
  local cmd_real = lead .. cmd:sub(cur_end + 1)
  return complete(lead, cmd_real, cur_start)
end

_G.LUEE_TEST = {
  abc = 1,
  ["abc.def"] = 2,
  ["a word"] = { x = 1 },
}

local function assert_eq(a, b)
  if not vim.deep_equal(a, b) then
    print("line", debug.getinfo(2, "l").currentline, "Failed assertion!")
    print("left:  " .. vim.inspect(a))
    print("right: " .. vim.inspect(b))
    print()
  end
end

-- simple global variable
assert_eq(test_complete("LUEE_TES@@"), { "LUEE_TEST" })

-- simple table path
assert_eq(test_complete("LUEE_TEST.@@"), {
  "LUEE_TEST.abc",
  "LUEE_TEST.'abc.def'",
  "LUEE_TEST.'a word'",
})

assert_eq(test_complete("LUEE_TEST.'a @@"), {
  "LUEE_TEST.'a word'"
})

assert_eq(test_complete("LUEE_TEST.'a word'.@@"), {
  "LUEE_TEST.'a word'.x"
})

print('finished completion tests')
