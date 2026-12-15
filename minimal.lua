vim.opt.runtimepath:prepend(vim.fn.stdpath("data") .. "/lazy/diffview.nvim")
vim.opt.loadplugins = true
vim.opt.number = true
vim.opt.mouse = "a"
vim.opt.termguicolors = true
vim.opt.diffopt:append({ "algorithm:histogram", "indent-heuristic" })
require("diffview").setup({ use_icons = false })
