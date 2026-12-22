-- Seamless split navigation across nvim, tmux and Rex.
--   * Inside tmux: defer to vim-tmux-navigator (unchanged behaviour).
--   * Inside Rex (no tmux): move between nvim windows, and when already at the
--     edge, ask Rex to focus the neighbouring pane via `rex focus <dir>`.
--   * Anywhere else: plain window movement.
local M = {}

local dirs = {
  h = { tmux = "TmuxNavigateLeft", rex = "left" },
  j = { tmux = "TmuxNavigateDown", rex = "down" },
  k = { tmux = "TmuxNavigateUp", rex = "up" },
  l = { tmux = "TmuxNavigateRight", rex = "right" },
}

function M.navigate(key)
  local d = dirs[key]
  if vim.env.TMUX and vim.env.TMUX ~= "" then
    vim.cmd(d.tmux)
    return
  end

  local before = vim.api.nvim_get_current_win()
  vim.cmd("wincmd " .. key)
  if vim.api.nvim_get_current_win() ~= before then
    return
  end

  if vim.env.REX_BLOCK and vim.env.REX_BLOCK ~= "" and vim.fn.executable("rex") == 1 then
    vim.system({ "rex", "focus", d.rex }, { text = true }, function(res)
      if res.code ~= 0 then
        vim.schedule(function()
          vim.notify("rex focus " .. d.rex .. " failed: " .. (res.stderr or ""), vim.log.levels.WARN)
        end)
      end
    end)
  end
end

return M
