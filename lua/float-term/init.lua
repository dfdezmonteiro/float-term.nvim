local M = {}

local config = {
  width = 0.8,
  height = 0.8,
  border = "rounded",
  title = " Terminal ",
  title_pos = "center",
  keymap = "<leader>tt",
  winblend = 0,

  -- 1. Fondo transparente configurable
  transparent = false,

  mode = "float", -- "float" | "horizontal" | "vertical"
  horizontal_size = 15,
  vertical_size = 80,

  terminal_keymaps = {
    exit_insert = "jk",
    exit_insert_alt = "<Esc>",
    close = "q",
    left = "<C-h>",
    down = "<C-j>",
    up = "<C-k>",
    right = "<C-l>",
  },

  persist = true,
  clear_on_open = false,

  -- 3. Nombre original + alias más claro
  insert_on_open = true,
  start_in_insert = nil,

  highlights = {
    normal = "NormalFloat",
    border = "FloatBorder",
    title = "FloatTitle",
  },
}

local state = {
  buf = nil,
  win = nil,
  job_id = nil,
  buffer_keymaps_set = false,
}

local function hl_to_hex(value)
  if not value then
    return nil
  end

  return string.format("#%06x", value)
end

local function get_hl(name)
  local ok, hl = pcall(vim.api.nvim_get_hl, 0, {
    name = name,
    link = false,
  })

  if not ok then
    return {}
  end

  return hl or {}
end

local function setup_highlights()
  local normal_source = get_hl(config.highlights.normal)
  local border_source = get_hl(config.highlights.border)
  local title_source = get_hl(config.highlights.title)
  local normal_fallback = get_hl("Normal")

  local normal_fg = hl_to_hex(normal_source.fg) or hl_to_hex(normal_fallback.fg)
  local normal_bg = hl_to_hex(normal_source.bg) or hl_to_hex(normal_fallback.bg)

  local border_fg = hl_to_hex(border_source.fg) or normal_fg
  local border_bg = hl_to_hex(border_source.bg) or normal_bg

  local title_fg = hl_to_hex(title_source.fg) or border_fg
  local title_bg = hl_to_hex(title_source.bg) or border_bg

  if config.transparent then
    normal_bg = "NONE"
    border_bg = "NONE"
    title_bg = "NONE"
  end

  vim.api.nvim_set_hl(0, "FloatTermNormal", {
    fg = normal_fg,
    bg = normal_bg,
  })

  vim.api.nvim_set_hl(0, "FloatTermBorder", {
    fg = border_fg,
    bg = border_bg,
  })

  vim.api.nvim_set_hl(0, "FloatTermTitle", {
    fg = title_fg,
    bg = title_bg,
    bold = title_source.bold or false,
    italic = title_source.italic or false,
  })
end

local function terminal_job_is_running()
  if not state.job_id then
    return false
  end

  local ok, result = pcall(vim.fn.jobwait, { state.job_id }, 0)

  if not ok or not result or not result[1] then
    return false
  end

  return result[1] == -1
end

local function wipe_terminal_state()
  if state.win and vim.api.nvim_win_is_valid(state.win) then
    pcall(vim.api.nvim_win_close, state.win, true)
  end

  if state.buf and vim.api.nvim_buf_is_valid(state.buf) then
    pcall(vim.api.nvim_buf_delete, state.buf, {
      force = true,
    })
  end

  state.buf = nil
  state.win = nil
  state.job_id = nil
  state.buffer_keymaps_set = false
end

local function reset_dead_terminal()
  if not state.buf or not vim.api.nvim_buf_is_valid(state.buf) then
    state.buf = nil
    state.win = nil
    state.job_id = nil
    state.buffer_keymaps_set = false
    return
  end

  if state.job_id and not terminal_job_is_running() then
    wipe_terminal_state()
  end
end

local function apply_window_style()
  if not state.win or not vim.api.nvim_win_is_valid(state.win) then
    return
  end

  vim.api.nvim_set_option_value(
    "winhighlight",
    table.concat({
      "Normal:FloatTermNormal",
      "NormalFloat:FloatTermNormal",
      "FloatBorder:FloatTermBorder",
      "FloatTitle:FloatTermTitle",
    }, ","),
    {
      win = state.win,
    }
  )

  vim.api.nvim_set_option_value("winblend", config.winblend, {
    win = state.win,
  })
end

local function create_float_opts()
  local width = math.floor(vim.o.columns * config.width)
  local height = math.floor((vim.o.lines - vim.o.cmdheight) * config.height)

  return {
    relative = "editor",
    width = width,
    height = height,
    row = math.floor((vim.o.lines - height) / 2),
    col = math.floor((vim.o.columns - width) / 2),
    style = "minimal",
    border = config.border,
    title = config.title,
    title_pos = config.title_pos,
  }
end

local function ensure_buffer()
  if state.buf and vim.api.nvim_buf_is_valid(state.buf) then
    return
  end

  state.buf = vim.api.nvim_create_buf(false, true)
  state.buffer_keymaps_set = false

  vim.api.nvim_set_option_value("bufhidden", "hide", {
    buf = state.buf,
  })
end

local function open_float_window()
  ensure_buffer()

  state.win = vim.api.nvim_open_win(state.buf, true, create_float_opts())
  apply_window_style()
end

local function open_horizontal_window()
  ensure_buffer()

  local size = tonumber(config.horizontal_size) or 15

  vim.cmd("botright " .. size .. "split")
  state.win = vim.api.nvim_get_current_win()

  vim.api.nvim_win_set_buf(state.win, state.buf)
end

local function open_vertical_window()
  ensure_buffer()

  local size = tonumber(config.vertical_size) or 80

  vim.cmd("botright " .. size .. "vsplit")
  state.win = vim.api.nvim_get_current_win()

  vim.api.nvim_win_set_buf(state.win, state.buf)
end

local function open_window(mode)
  mode = mode or config.mode

  if mode == "horizontal" then
    open_horizontal_window()
  elseif mode == "vertical" then
    open_vertical_window()
  else
    open_float_window()
  end
end

local function start_terminal()
  if not state.buf or not vim.api.nvim_buf_is_valid(state.buf) then
    return
  end

  if not state.win or not vim.api.nvim_win_is_valid(state.win) then
    return
  end

  vim.api.nvim_set_current_win(state.win)
  vim.api.nvim_win_set_buf(state.win, state.buf)

  state.job_id = vim.fn.termopen(vim.o.shell, {
    on_exit = function()
      vim.schedule(function()
        wipe_terminal_state()
      end)
    end,
  })
end

local function ensure_terminal()
  if terminal_job_is_running() then
    return
  end

  start_terminal()
end

local function clear_terminal()
  if not config.clear_on_open then
    return
  end

  if not state.job_id or not terminal_job_is_running() then
    return
  end

  local shell = vim.o.shell:lower()

  if shell:match("cmd") or shell:match("powershell") or shell:match("pwsh") then
    vim.api.nvim_chan_send(state.job_id, "cls\n")
  else
    vim.api.nvim_chan_send(state.job_id, "clear\n")
  end
end

local function set_buffer_keymaps()
  if config.terminal_keymaps == false then
    return
  end

  if state.buffer_keymaps_set then
    return
  end

  local maps = config.terminal_keymaps

  if not maps.close then
    return
  end

  if not state.buf or not vim.api.nvim_buf_is_valid(state.buf) then
    return
  end

  vim.keymap.set("n", maps.close, function()
    M.close()
  end, {
    buffer = state.buf,
    noremap = true,
    silent = true,
    desc = "FloatTerm: hide terminal window",
  })

  state.buffer_keymaps_set = true
end

function M.open(opts)
  opts = opts or {}

  setup_highlights()
  reset_dead_terminal()

  open_window(opts.mode)
  set_buffer_keymaps()
  ensure_terminal()
  clear_terminal()

  local should_start_insert = config.start_in_insert
  if should_start_insert == nil then
    should_start_insert = config.insert_on_open
  end

  if should_start_insert then
    vim.cmd("startinsert")
  end
end

function M.close()
  if state.win and vim.api.nvim_win_is_valid(state.win) then
    vim.api.nvim_win_close(state.win, true)
  end

  state.win = nil

  if not config.persist and state.buf and vim.api.nvim_buf_is_valid(state.buf) then
    pcall(vim.api.nvim_buf_delete, state.buf, {
      force = true,
    })

    state.buf = nil
    state.job_id = nil
    state.buffer_keymaps_set = false
  end
end

-- 6. Matar explícitamente la sesión del terminal
function M.kill()
  wipe_terminal_state()
end

function M.toggle(opts)
  if state.win and vim.api.nvim_win_is_valid(state.win) then
    M.close()
  else
    M.open(opts)
  end
end

local function setup_terminal_keymaps()
  if config.terminal_keymaps == false then
    return
  end

  local maps = config.terminal_keymaps

  if maps.exit_insert then
    vim.keymap.set("t", maps.exit_insert, [[<C-\><C-n>]], {
      noremap = true,
      silent = true,
      desc = "FloatTerm: exit terminal mode",
    })
  end

  if maps.exit_insert_alt then
    vim.keymap.set("t", maps.exit_insert_alt, [[<C-\><C-n>]], {
      noremap = true,
      silent = true,
      desc = "FloatTerm: exit terminal mode",
    })
  end

  if maps.left then
    vim.keymap.set("t", maps.left, [[<C-\><C-n><C-w>h]], {
      noremap = true,
      silent = true,
      desc = "FloatTerm: window left",
    })
  end

  if maps.down then
    vim.keymap.set("t", maps.down, [[<C-\><C-n><C-w>j]], {
      noremap = true,
      silent = true,
      desc = "FloatTerm: window down",
    })
  end

  if maps.up then
    vim.keymap.set("t", maps.up, [[<C-\><C-n><C-w>k]], {
      noremap = true,
      silent = true,
      desc = "FloatTerm: window up",
    })
  end

  if maps.right then
    vim.keymap.set("t", maps.right, [[<C-\><C-n><C-w>l]], {
      noremap = true,
      silent = true,
      desc = "FloatTerm: window right",
    })
  end
end

local function setup_commands()
  vim.api.nvim_create_user_command("FloatTerm", function()
    M.toggle()
  end, {
    force = true,
    desc = "FloatTerm: toggle terminal",
  })

  vim.api.nvim_create_user_command("FloatTermOpen", function()
    M.open()
  end, {
    force = true,
    desc = "FloatTerm: open terminal",
  })

  vim.api.nvim_create_user_command("FloatTermClose", function()
    M.close()
  end, {
    force = true,
    desc = "FloatTerm: close terminal window",
  })

  vim.api.nvim_create_user_command("FloatTermKill", function()
    M.kill()
  end, {
    force = true,
    desc = "FloatTerm: kill terminal session",
  })

  vim.api.nvim_create_user_command("FloatTermToggle", function()
    M.toggle()
  end, {
    force = true,
    desc = "FloatTerm: toggle terminal",
  })

  vim.api.nvim_create_user_command("FloatTermFloat", function()
    M.toggle({
      mode = "float",
    })
  end, {
    force = true,
    desc = "FloatTerm: toggle floating terminal",
  })

  vim.api.nvim_create_user_command("FloatTermHorizontal", function()
    M.toggle({
      mode = "horizontal",
    })
  end, {
    force = true,
    desc = "FloatTerm: toggle horizontal terminal",
  })

  vim.api.nvim_create_user_command("FloatTermVertical", function()
    M.toggle({
      mode = "vertical",
    })
  end, {
    force = true,
    desc = "FloatTerm: toggle vertical terminal",
  })
end

function M.setup(opts)
  config = vim.tbl_deep_extend("force", config, opts or {})

  setup_highlights()

  if config.keymap then
    vim.keymap.set("n", config.keymap, function()
      M.toggle()
    end, {
      desc = "FloatTerm: toggle terminal",
    })
  end

  setup_terminal_keymaps()
  setup_commands()

  vim.api.nvim_create_autocmd("ColorScheme", {
    group = vim.api.nvim_create_augroup("FloatTermColors", {
      clear = true,
    }),
    callback = function()
      setup_highlights()
      apply_window_style()
    end,
  })
end

return M
