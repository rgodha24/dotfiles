require "nvchad.mappings"

-- add yours here

local map = vim.keymap.set

map("n", ";", ":", { desc = "CMD enter command mode", nowait = true })

map("n", "<C-c>", function()
  require("utils").copy_current_buffer()
end, { desc = "Copy buffer to AI chat" })

map("n", "<leader>fm", function()
  require("conform").format()
end, { desc = "formatting" })

map("n", "<leader>sv", ":vsplit<CR>", { desc = "split vertically" })
map("n", "<leader>sh", ":split<CR>", { desc = "split horizontally" })

map("v", ">", ">gv", { desc = "indent" })

-- LSP (nvchad v2.5 defaults only map gD/gd/<leader>D/<leader>ra/<leader>w*, so
-- restore the rest of the old lspconfig block here)
map("n", "K", function()
  vim.lsp.buf.hover { border = "single", max_height = 25 }
end, { desc = "LSP hover" })

map("n", "gi", vim.lsp.buf.implementation, { desc = "LSP implementation" })
map("n", "gr", vim.lsp.buf.references, { desc = "LSP references" })

map("n", "<leader>ls", vim.lsp.buf.signature_help, { desc = "LSP signature help" })

map({ "n", "x" }, "<leader>ca", vim.lsp.buf.code_action, { desc = "LSP code action" })

map("n", "<leader>lf", function()
  vim.diagnostic.open_float { border = "rounded" }
end, { desc = "LSP floating diagnostic" })

map("n", "[d", function()
  vim.diagnostic.jump { count = -1, float = { border = "rounded" } }
end, { desc = "LSP goto prev diagnostic" })

map("n", "]d", function()
  vim.diagnostic.jump { count = 1, float = { border = "rounded" } }
end, { desc = "LSP goto next diagnostic" })

map("n", "<leader>q", vim.diagnostic.setloclist, { desc = "LSP diagnostic setloclist" })
