local map = vim.keymap.set

return {
  {
    "https://github.com/ibhagwan/fzf-lua.git",
    dependencies = { "https://github.com/nvim-tree/nvim-web-devicons.git" },
    config = function()
      local fzf = require("fzf-lua")

      fzf.setup({
        defaults = { file_icons = false, git_icons = false },
        keymap = {
          fzf = {
            ["ctrl-j"] = "down",
            ["ctrl-k"] = "up",
          },
        },
        files = {
          fd_opts = table.concat({
            "--color=never",
            "--type f",
            "--hidden",
            "--follow",
            "--exclude .git",
            "--exclude .obsidian",
            "--exclude node_modules",
            "--exclude .cache",
            "--exclude dist",
            "--exclude build",
          }, " "),
        },
        grep = {
          rg_opts = table.concat({
            "--column",
            "--line-number",
            "--no-heading",
            "--color=always",
            "--smart-case",
            "--hidden",
            "--glob=!**/.git/**",
            "--glob=!**/.obsidian/**",
            "--glob=!**/node_modules/**",
            "--glob=!**/.cache/**",
            "--glob=!**/dist/**",
            "--glob=!**/build/**",
            "-e",
          }, " "),
        },
      })

      map("n", "<leader>ff", fzf.files, { desc = "Find files" })
      map("n", "<leader>fg", fzf.live_grep, { desc = "Live grep" })
      -- Folders: the files picker run over `fd --type d`. Enter reveals the
      -- folder in Neo-tree; ctrl-g makes it the working directory.
      local function folder_of(selected, opts)
        local entry = require("fzf-lua.path").entry_to_file(selected[1], opts)
        return vim.fn.fnamemodify(entry.path, ":p")
      end
      local function find_folders()
        fzf.files({
          prompt = "Folders> ",
          cmd = "fd --color=never --type d --hidden --follow --exclude .git --exclude .obsidian --exclude node_modules --exclude .cache --exclude dist --exclude build",
          previewer = false,
          preview = "ls -Ap {}",
          actions = {
            ["enter"] = function(selected, opts)
              vim.cmd("Neotree reveal dir=" .. vim.fn.fnameescape(folder_of(selected, opts)))
            end,
            ["ctrl-g"] = function(selected, opts)
              vim.cmd.cd(vim.fn.fnameescape(folder_of(selected, opts)))
              vim.notify("cwd: " .. vim.fn.getcwd())
            end,
          },
        })
      end

      map("n", "<leader>fd", find_folders, { desc = "Find folders" })
      map("n", "<leader>fz", fzf.zoxide, { desc = "Frequent folders (zoxide)" })
      map("n", "<leader>fb", fzf.buffers, { desc = "Find buffers" })
      map("n", "<leader>fr", fzf.oldfiles, { desc = "Recent files" })
      map("n", "<leader>bb", fzf.buffers, { desc = "Buffers" })
      map("n", "<leader>gc", fzf.git_commits, { desc = "Git commits" })
      map("n", "<leader>gf", fzf.git_files, { desc = "Git files" })
      map("n", "<leader>gs", fzf.git_status, { desc = "Git status" })
    end,
  },
}
