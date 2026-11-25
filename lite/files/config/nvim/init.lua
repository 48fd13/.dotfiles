-- dotfiles-lite Neovim config: no plugins, same leader keys as the full
-- config. Plugin features are replaced with built-ins:
--   fzf-lua  -> :find with fuzzy matching over `rg --files`, :grep with rg
--   neo-tree -> netrw
--   harpoon  -> a small file list per directory
--   gitsigns/diffview -> git output in a scratch tab

local D = vim.env.DOTFILES_LITE or vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
local state = D .. "/state/nvim"
vim.fn.mkdir(state .. "/swap", "p")

-- Keep the server's own config and plugins out, and state inside the bundle.
for _, dir in ipairs({ vim.fn.stdpath("config"), vim.fn.stdpath("data") .. "/site" }) do
  for _, p in ipairs({ dir, dir .. "/after" }) do
    vim.opt.rtp:remove(p)
    vim.opt.packpath:remove(p)
  end
end
-- The bundled Neovim is static and cannot load tree-sitter parsers. Built-in
-- ftplugins (lua, markdown, help) call treesitter.start; fall back to regex
-- syntax highlighting instead of an error.
local ts_start = vim.treesitter.start
vim.treesitter.start = function(...)
  pcall(ts_start, ...)
end

-- The wrapper pointed XDG dirs into the bundle; once startup is done, give
-- programs started from Neovim (:!, :terminal, git) the original values back.
-- Restoring earlier makes Neovim create ~/.local/share/nvim during startup.
vim.api.nvim_create_autocmd("VimEnter", {
  once = true,
  callback = function()
    if not vim.env.DOTFILES_LITE_XDG then
      return
    end
    local names = { "XDG_DATA_HOME", "XDG_STATE_HOME", "XDG_CACHE_HOME" }
    local i = 0
    for value in (vim.env.DOTFILES_LITE_XDG .. "|"):gmatch("(.-)|") do
      i = i + 1
      if names[i] then
        vim.env[names[i]] = value ~= "unset" and value or nil
      end
    end
    vim.env.DOTFILES_LITE_XDG = nil
  end,
})

vim.o.shadafile = state .. "/shada"
vim.o.directory = state .. "/swap//"

vim.g.mapleader = " "
vim.g.maplocalleader = " "

-- Options (same as config/options.lua)
vim.opt.nu = true
vim.opt.relativenumber = true
vim.opt.tabstop = 4
vim.opt.softtabstop = 4
vim.opt.shiftwidth = 4
vim.opt.expandtab = true
vim.opt.smartindent = true
vim.opt.hlsearch = false
vim.opt.incsearch = true
vim.opt.ignorecase = true
vim.opt.termguicolors = true
vim.opt.scrolloff = 8
vim.o.autoread = true

-- Clipboard over SSH: yanks go to your local clipboard through OSC 52
-- (tmux forwards it). Paste uses Neovim's own register, so the terminal is
-- never asked for its clipboard.
local ok_osc52, osc52 = pcall(require, "vim.ui.clipboard.osc52")
if ok_osc52 then
  local function paste()
    return { vim.fn.split(vim.fn.getreg(""), "\n"), vim.fn.getregtype("") }
  end
  vim.g.clipboard = {
    name = "osc52-copy",
    copy = { ["+"] = osc52.copy("+"), ["*"] = osc52.copy("*") },
    paste = { ["+"] = paste, ["*"] = paste },
  }
  vim.opt.clipboard = "unnamedplus"
end

local map = vim.keymap.set

-- Files and search ----------------------------------------------------------

local file_cache
function _G.DotfilesLiteFind(arg, _)
  if not file_cache then
    if vim.fn.executable("rg") == 1 then
      file_cache = vim.fn.systemlist({ "rg", "--files", "--hidden", "--glob", "!.git" })
    elseif vim.fn.executable("find") == 1 then
      file_cache = vim.fn.systemlist({ "find", ".", "-type", "f", "-not", "-path", "*/.git/*" })
    else
      file_cache = {}
    end
  end
  if arg == "" then
    return file_cache
  end
  return vim.fn.matchfuzzy(file_cache, arg)
end
vim.o.findfunc = "v:lua.DotfilesLiteFind"
vim.opt.wildoptions:append("fuzzy")
vim.o.wildmode = "noselect:lastused,full"

vim.api.nvim_create_autocmd("CmdlineEnter", {
  pattern = ":",
  callback = function()
    file_cache = nil
  end,
})
-- Show matches while typing :find or :b, like a picker.
if vim.fn.exists("*wildtrigger") == 1 then
  vim.api.nvim_create_autocmd("CmdlineChanged", {
    pattern = ":",
    callback = function()
      local line = vim.fn.getcmdline()
      if line:match("^%s*fin?d?%s") or line:match("^%s*b%s") then
        vim.fn.wildtrigger()
      end
    end,
  })
end

if vim.fn.executable("rg") == 1 then
  vim.o.grepprg = "rg --vimgrep --smart-case --hidden --glob !.git"
  vim.o.grepformat = "%f:%l:%c:%m"
end

local function live_grep()
  local pattern = vim.fn.input("Grep: ")
  if pattern == "" then
    return
  end
  vim.cmd("silent grep! " .. vim.fn.shellescape(pattern))
  vim.cmd("copen")
end

map("n", "<leader>ff", ":find ", { desc = "Find files" })
map("n", "<leader>fg", live_grep, { desc = "Grep (rg) into quickfix" })
map("n", "<leader>fb", ":b ", { desc = "Find buffers" })
map("n", "<leader>fr", "<cmd>browse oldfiles<cr>", { desc = "Recent files" })

-- Buffers and windows (same as config/keymaps.lua) --------------------------

map("n", "<leader>bb", ":b ", { desc = "Buffers" })
map("n", "<leader>bd", "<cmd>bdelete<cr>", { desc = "Delete buffer" })
map("n", "<leader>bn", "<cmd>bnext<cr>", { desc = "Next buffer" })
map("n", "<leader>bp", "<cmd>bprevious<cr>", { desc = "Previous buffer" })
map("n", "<leader>wh", "<C-w>h", { desc = "Window left" })
map("n", "<leader>wj", "<C-w>j", { desc = "Window down" })
map("n", "<leader>wk", "<C-w>k", { desc = "Window up" })
map("n", "<leader>wl", "<C-w>l", { desc = "Window right" })
map("n", "<leader>ws", "<cmd>split<cr>", { desc = "Split window" })
map("n", "<leader>wv", "<cmd>vsplit<cr>", { desc = "Vertical split" })

-- Explorer: netrw instead of Neo-tree ---------------------------------------

vim.g.netrw_banner = 0
vim.g.netrw_liststyle = 3
vim.g.netrw_winsize = 25
map("n", "<leader>e", "<cmd>Lexplore<cr>", { desc = "Explorer" })
map("n", "<leader>E", "<cmd>Lexplore %:p:h<cr>", { desc = "Explorer at current file" })
map("n", "<leader>pv", vim.cmd.Ex, { desc = "Project view (netrw)" })

-- Diagnostics and LSP (only active if a language server is set up) ----------

map("n", "[d", function() vim.diagnostic.jump({ count = -1, float = true }) end, { desc = "Previous diagnostic" })
map("n", "]d", function() vim.diagnostic.jump({ count = 1, float = true }) end, { desc = "Next diagnostic" })
map("n", "<leader>cd", vim.diagnostic.open_float, { desc = "Line diagnostics" })
map("n", "<leader>q", vim.diagnostic.setloclist, { desc = "Diagnostics quickfix" })

vim.api.nvim_create_autocmd("LspAttach", {
  callback = function(event)
    local opts = { buffer = event.buf }
    map("n", "gd", vim.lsp.buf.definition, opts)
    map("n", "gr", vim.lsp.buf.references, opts)
    map("n", "K", vim.lsp.buf.hover, opts)
    map("n", "<leader>rn", vim.lsp.buf.rename, opts)
    map("n", "<leader>cr", vim.lsp.buf.rename, opts)
    map("n", "<leader>ca", vim.lsp.buf.code_action, opts)
  end,
})

-- Git: output in a read-only scratch tab ------------------------------------

local function git_scratch(args, filetype)
  local out = vim.fn.systemlist(vim.list_extend({ "git", "--no-pager" }, args))
  vim.cmd("tabnew")
  vim.api.nvim_buf_set_lines(0, 0, -1, false, out)
  vim.bo.buftype = "nofile"
  vim.bo.bufhidden = "wipe"
  vim.bo.modifiable = false
  vim.bo.filetype = filetype or "git"
  map("n", "q", "<cmd>tabclose<cr>", { buffer = true })
end

local function current_file()
  return vim.fn.expand("%:p")
end

map("n", "<leader>gs", function() git_scratch({ "status", "-sb" }) end, { desc = "Git status" })
map("n", "<leader>gc", function() git_scratch({ "log", "--oneline", "--graph", "--decorate", "-50" }) end, { desc = "Git commits" })
map("n", "<leader>gf", ":find ", { desc = "Git files" })
map("n", "<leader>gd", function() git_scratch({ "diff" }, "diff") end, { desc = "Diff (working tree)" })
map("n", "<leader>gh", function() git_scratch({ "log", "-p", "--follow", "--", current_file() }) end, { desc = "File history" })
map("n", "<leader>gb", function()
  local line = vim.fn.line(".")
  local out = vim.fn.systemlist({ "git", "blame", "-L", line .. "," .. line, "--", current_file() })
  vim.notify(table.concat(out, "\n"))
end, { desc = "Blame line" })

-- Harpoon-like file list, kept per working directory ------------------------

local marks_file = state .. "/marks.json"
local all_marks = {}
do
  local ok, lines = pcall(vim.fn.readfile, marks_file)
  if ok and lines[1] then
    local ok_json, data = pcall(vim.json.decode, table.concat(lines, "\n"))
    if ok_json and type(data) == "table" then
      all_marks = data
    end
  end
end

local function marks()
  local cwd = vim.fn.getcwd()
  all_marks[cwd] = all_marks[cwd] or {}
  return all_marks[cwd]
end

local function save_marks()
  vim.fn.writefile({ vim.json.encode(all_marks) }, marks_file)
end

local function open_mark(i)
  local file = marks()[i]
  if file then
    vim.cmd.edit(vim.fn.fnameescape(file))
  end
end

local function step_mark(delta)
  local list = marks()
  if #list == 0 then
    return
  end
  local index = 0
  for i, file in ipairs(list) do
    if file == current_file() then
      index = i
    end
  end
  open_mark((index - 1 + delta) % #list + 1)
end

map("n", "<leader>ha", function()
  local file = current_file()
  if file ~= "" and not vim.tbl_contains(marks(), file) then
    table.insert(marks(), file)
    save_marks()
  end
  vim.notify("Marked " .. vim.fn.fnamemodify(file, ":~:."))
end, { desc = "Mark file" })
map("n", "<leader>hh", function()
  vim.ui.select(marks(), {
    prompt = "Marked files",
    format_item = function(file) return vim.fn.fnamemodify(file, ":~:.") end,
  }, function(choice)
    if choice then
      vim.cmd.edit(vim.fn.fnameescape(choice))
    end
  end)
end, { desc = "Marked files" })
map("n", "<leader>hc", function()
  all_marks[vim.fn.getcwd()] = nil
  save_marks()
end, { desc = "Clear marks" })
map("n", "<leader>hp", function() step_mark(-1) end, { desc = "Previous mark" })
map("n", "<leader>hn", function() step_mark(1) end, { desc = "Next mark" })
for i = 1, 4 do
  map("n", "<leader>" .. i, function() open_mark(i) end, { desc = "Mark " .. i })
end

-- Autocommands ---------------------------------------------------------------

vim.api.nvim_create_autocmd({ "FocusGained", "BufEnter", "CursorHold", "CursorHoldI" }, {
  command = "if mode() != 'c' | checktime | endif",
})

-- Markdown: gf follows a [text](path) link anywhere on the line
-- (same as config/markdown_links.lua).
local function follow_markdown_link()
  local line = vim.api.nvim_get_current_line()
  local col = vim.fn.col(".")
  local best, best_dist
  for open_paren, path, close_paren in line:gmatch("()%[.-%]%((.-)%)()") do
    if col >= open_paren and col <= close_paren then
      best = path
      break
    end
    local dist = math.min(math.abs(col - open_paren), math.abs(col - close_paren))
    if not best_dist or dist < best_dist then
      best, best_dist = path, dist
    end
  end
  if not best then
    vim.cmd("normal! gf")
    return
  end
  local path = best:match("^(%S+)") or best
  local file_part = path:match("^([^#]+)") or path
  if file_part:match("^https?://") then
    vim.ui.open(path)
    return
  end
  local target = vim.fn.simplify(vim.fn.expand("%:p:h") .. "/" .. file_part)
  if vim.fn.filereadable(target) == 1 then
    vim.cmd.edit(vim.fn.fnameescape(target))
  else
    vim.notify("File not found: " .. target, vim.log.levels.WARN)
  end
end

vim.api.nvim_create_autocmd("FileType", {
  pattern = "markdown",
  callback = function(args)
    map("n", "gf", follow_markdown_link, { buffer = args.buf, desc = "Follow markdown link" })
  end,
})
