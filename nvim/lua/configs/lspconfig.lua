require("nvchad.configs.lspconfig").defaults()

-- read :h vim.lsp.config for changing options of lsp servers

local servers = {
  "html",
  "cssls",
  "ts_ls",
  "rust_analyzer",
  "tailwindcss",
  "pyright",
  "ruff",
}

vim.lsp.enable(servers)

vim.lsp.config("astro", {
  init_options = {
    typescript = {
      tsdk = vim.fs.normalize "~/.nix-profile/lib/node_modules/typescript/lib",
    },
  },
})

vim.lsp.enable "astro"
