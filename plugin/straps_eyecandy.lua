if vim.g.loaded_straps_eyecandy then return end
vim.g.loaded_straps_eyecandy = true

local function command(name, module, desc)
  vim.api.nvim_create_user_command(name, function() require("straps_eyecandy." .. module).open() end, { desc = "straps: " .. desc })
end

command("StrapsHome", "home", "open the home screen")
command("StrapsMenu", "menu", "open the menu")
command("StrapsTour", "tour", "learn the basics by trying them")
vim.api.nvim_create_user_command("StrapsDeck", function()
  if not require("straps_eyecandy").ready() then
    vim.notify("straps: call require('straps_eyecandy').setup() first", vim.log.levels.WARN)
    return
  end
  if not require("straps_eyecandy.config").values.deck then
    vim.notify("straps: the deck is off; set deck = true in setup()", vim.log.levels.INFO)
    return
  end
  require("straps_eyecandy.deck").open()
end, { desc = "straps: open the deck for this session tree" })
