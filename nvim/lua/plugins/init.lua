local function lumen_diff_current_branch_base()
  local function system_output(cmd)
    local output = vim.fn.systemlist(cmd)

    if vim.v.shell_error ~= 0 then
      return nil
    end

    return vim.trim(table.concat(output, "\n"))
  end

  local base_target

  if vim.fn.executable "gh" == 1 then
    local base_ref = system_output { "gh", "pr", "view", "--json", "baseRefName", "--jq", ".baseRefName" }

    if base_ref and base_ref ~= "" then
      base_target = "origin/" .. base_ref
    end
  end

  base_target = base_target or system_output { "git", "symbolic-ref", "--quiet", "--short", "refs/remotes/origin/HEAD" }

  for _, target in ipairs { base_target, "origin/main", "origin/master", "main", "master" } do
    if target and target ~= "" then
      local base = system_output { "git", "merge-base", "HEAD", target }

      if base and base ~= "" then
        Snacks.terminal.open("lumen diff " .. vim.fn.shellescape(base .. "..HEAD"))
        return
      end
    end
  end

  vim.notify("No branch base found for Lumen diff", vim.log.levels.ERROR)
end

return {
  {
    "folke/snacks.nvim",
    keys = {
      {
        "<leader>gg",
        function()
          Snacks.lazygit()
        end,
        desc = "Lazygit",
      },
      {
        "<leader>gd",
        function()
          Snacks.terminal.open "lumen diff"
        end,
        desc = "Lumen Diff",
      },
      {
        "<leader>gc",
        function()
          Snacks.terminal.open "lumen diff HEAD"
        end,
        desc = "Lumen Diff (recent commit)",
      },
      {
        "<leader>gp",
        lumen_diff_current_branch_base,
        desc = "Lumen Diff (current branch)",
      },
      {
        "<A-i>",
        function()
          Snacks.terminal()
        end,
        mode = { "n", "t" },
        desc = "Toggle floating term",
      },
      {
        "<A-h>",
        function()
          Snacks.terminal(vim.o.shell, { win = { position = "bottom" } })
        end,
        mode = { "n", "t" },
        desc = "Toggle horizontal term",
      },
      {
        "<A-v>",
        function()
          Snacks.terminal(vim.o.shell, { win = { position = "right" } })
        end,
        mode = { "n", "t" },
        desc = "Toggle vertical term",
      },
    },
    opts = { lazygit = { enabled = true }, terminal = { enabled = true } },
  },

  {
    "pwntester/octo.nvim",
    cmd = "Octo",
    opts = {
      picker = "telescope",
      enable_builtin = true,
    },
    keys = {
      {
        "<leader>oi",
        "<CMD>Octo issue list<CR>",
        desc = "List GitHub Issues",
      },
      {
        "<leader>op",
        "<CMD>Octo pr list<CR>",
        desc = "List GitHub PullRequests",
      },
      {
        "<leader>od",
        "<CMD>Octo discussion list<CR>",
        desc = "List GitHub Discussions",
      },
      {
        "<leader>on",
        "<CMD>Octo notification list<CR>",
        desc = "List GitHub Notifications",
      },
      {
        "<leader>os",
        function()
          require("octo.utils").create_base_search_command { include_current_repo = true }
        end,
        desc = "Search GitHub",
      },
    },
    dependencies = {
      "nvim-lua/plenary.nvim",
      "nvim-telescope/telescope.nvim",
      "nvim-tree/nvim-web-devicons",
    },
  },

  {
    "dmtrKovalenko/fff",
    build = vim.uv.fs_stat "/etc/NIXOS" and "nix run .#release" or function()
      require("fff.download").download_or_build_binary()
    end,
    lazy = false, -- the plugin lazy-initialises itself
    opts = {
      prompt_vim_mode = true, -- <Esc> -> normal mode (j/k), second <Esc> closes
    },
    keys = {
      {
        "<leader>ff",
        function()
          require("fff").find_files()
        end,
        desc = "Find files",
      },
      {
        "<leader>fw",
        function()
          require("fff").live_grep()
        end,
        desc = "Live grep",
      },
      {
        "<leader>fW",
        function()
          require("fff").live_grep_under_cursor()
        end,
        mode = { "n", "x" },
        desc = "Grep word / selection",
      },
    },
  },

  {
    "sindrets/diffview.nvim",
    opts = {
      default_args = {
        DiffviewOpen = { "--imply-local" },
      },
    },
    cmd = "DiffviewOpen",
  },
}
