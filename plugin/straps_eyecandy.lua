if vim.g.loaded_straps_eyecandy then return end
vim.g.loaded_straps_eyecandy = true

local function command(name, module, desc)
  vim.api.nvim_create_user_command(name, function() require("straps_eyecandy." .. module).open() end, { desc = "straps: " .. desc })
end

command("StrapsHome", "home", "open the home screen")
command("StrapsMenu", "menu", "open the menu")
command("StrapsTour", "tour", "learn the basics by trying them")
