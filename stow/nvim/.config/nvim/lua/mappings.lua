require("nvchad.mappings")

-- add yours here

local map = vim.keymap.set

map(
  "n",
  "<leader>fg",
  ":lua require('telescope').extensions.live_grep_args.live_grep_args()<CR>",
  { desc = "telescope live grep with args" }
)
map("n", "<leader>rr", ":Telescope resume<CR>", { desc = "Telescope Resume previous picker" })

map("n", ";", ":", { desc = "CMD enter command mode" })
map("i", "jk", "<ESC>")

map("n", "<leader>gg", "<cmd>Neogit<cr>", { desc = "Git Neogit Open" })
map("n", "<leader>gc", "<cmd>Neogit commit<cr>", { desc = "Git Neogit Commit" })
map("n", "<leader>gp", "<cmd>Neogit push<cr>", { desc = "Git Neogit Push" })

map("n", "<leader>dd", vim.diagnostic.setloclist, { desc = "LSP diagnostic loclist" })

-- Window navigation that crosses into tmux / Rex panes at nvim's edge
local nav = require("configs.navigator")
for key, desc in pairs({ h = "Window Left", j = "Window Down", k = "Window Up", l = "Window Right" }) do
  map({ "n", "t" }, "<C-" .. key .. ">", function()
    nav.navigate(key)
  end, { desc = desc })
end

map("n", "<leader>ti", function()
  vim.lsp.inlay_hint.enable(not vim.lsp.inlay_hint.is_enabled())
end, { desc = "Toggle inlay hints" })

vim.keymap.del("n", "<leader>h")

require("configs.dap").keymap()
require("configs.diagnostics").keymap()
-- map({ "n", "i", "v" }, "<C-s>", "<cmd> w <cr>")
