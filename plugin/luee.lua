if vim.g.loaded_luee ~= nil then
  return
end

_G.reg = setmetatable({}, {
  __call = function(_, key) return vim.fn.getreg(key) end,
  __index = function(_, key) return vim.fn.getreg(key) end,
  __newindex = function(_, key, val) vim.fn.setreg(key, val) end,
})

local function luee_cmd(args)
  local ast, err = require('luee.parser').parse("return " .. args.args, "main.luee", true)
  if ast == nil then
    vim.notify(err --[[@as string]], vim.log.levels.ERROR)
    return
  end
  local transpiled = require('luee.format').tostring(ast)
  if args.bang then
    vim.print('transpiled: ', transpiled, '---')
  end
  local l, e = loadstring(transpiled, "main.luee")
  if l == nil then
    vim.notify(e --[[@as string]], vim.log.levels.ERROR)
    return
  end
  vim.print(l())
end

vim.api.nvim_create_user_command("Luee", luee_cmd, {
  bar = false,
  bang = true,
  nargs = "+",
  complete = function(...) return require("luee.completion").complete(...) end,
})

vim.api.nvim_create_user_command("L", luee_cmd, {
  bar = false,
  bang = true,
  nargs = "+",
  complete = function(...) return require("luee.completion").complete(...) end,
})
