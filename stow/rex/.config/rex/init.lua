-- Rex configuration, migrated from tmux (~/.tmux.conf) and Ghostty.
-- Managed with stow from ~/.dotfiles/stow/rex.

-- tmux (prefix ctrl+space)
rex.bind("ctrl+space>r", "client.config.reload")
rex.bind("ctrl+space>ctrl+space", "pane.send_key", { key = "ctrl+space" })
rex.bind("ctrl+space>shift+=", "pane.split", { direction = "down" })
rex.bind("ctrl+space>shift+\\", "pane.split", { direction = "right" })
rex.bind("ctrl+space>h", "pane.focus", { direction = "left" })
rex.bind("ctrl+space>j", "pane.focus", { direction = "down" })
rex.bind("ctrl+space>k", "pane.focus", { direction = "up" })
rex.bind("ctrl+space>l", "pane.focus", { direction = "right" })

-- tmux default bindings (not in ~/.tmux.conf, but part of tmux's default keymap)
-- Windows (Rex tabs)
rex.bind("ctrl+space>c", "client.tab.new")                  -- new-window
rex.bind("ctrl+space>shift+7", "client.tab.close")          -- & kill-window
rex.bind("ctrl+space>n", "client.tab.next")                 -- next-window
rex.bind("ctrl+space>p", "client.tab.previous")             -- previous-window
rex.bind("ctrl+space>,", "client.tab.rename")               -- rename-window
for i = 1, 9 do                                             -- select-window (base-index 1)
  rex.bind("ctrl+space>" .. i, "client.tab.goto", { index = i })
end
-- Panes
rex.bind("ctrl+space>x", "pane.close")                      -- kill-pane
rex.bind("ctrl+space>z", "pane.zoom")                       -- resize-pane -Z
rex.bind("ctrl+space>o", "pane.focus_next")                 -- select-pane -t :.+
rex.bind("ctrl+space>shift+1", "pane.move_to_new_tab")      -- ! break-pane
rex.bind("ctrl+space>shift+[", "pane.move", { direction = "left" })  -- { swap-pane -U
rex.bind("ctrl+space>shift+]", "pane.move", { direction = "right" }) -- } swap-pane -D
rex.bind("ctrl+space>shift+e", "pane.balance")              -- E select-layout -E
for _, d in ipairs({ "left", "down", "up", "right" }) do
  rex.bind("ctrl+space>" .. d, "pane.focus", { direction = d })                     -- select-pane
  rex.bind("ctrl+space>ctrl+" .. d, "pane.resize", { direction = d, amount = 1 })   -- resize-pane 1
  rex.bind("ctrl+space>alt+" .. d, "pane.resize", { direction = d, amount = 5 })    -- resize-pane 5
end
-- Copy mode
rex.bind("ctrl+space>[", "pane.copy_mode.enter")            -- copy-mode
rex.bind("ctrl+space>]", "pane.paste")                      -- paste-buffer
-- Sessions
rex.bind("ctrl+space>shift+4", "session.rename")            -- $ rename-session
rex.bind("ctrl+space>s", "session.switch")                  -- choose-tree -s
rex.bind("ctrl+space>w", "session.switch")                  -- choose-tree -w
rex.bind("ctrl+space>shift+9", "session.previous")          -- ( switch-client -p
rex.bind("ctrl+space>shift+0", "session.next")              -- ) switch-client -n
-- Misc
rex.bind("ctrl+space>shift+;", "client.palette.toggle")     -- : command-prompt
rex.bind("ctrl+space>shift+/", "client.key_hints.show")     -- ? list-keys

-- Seamless pane navigation with nvim (like vim-tmux-navigator).
-- ctrl+h/j/k/l moves between Rex panes directly, without the prefix. When the
-- focused pane runs nvim/vim (or tmux, or fzf), the key is passed through so
-- that program can move between its own splits; nvim calls `rex focus <dir>`
-- itself once it reaches its edge (see nvim/lua/configs/navigator.lua).
local passthrough = {
  vim = true, nvim = true, vi = true, view = true, vimdiff = true, nvimdiff = true,
  gvim = true, tmux = true, fzf = true,
}

local function foreground_wants_key(block_id)
  if not block_id then return false end
  local ok, info = pcall(rex.block.call, "com.superlogical.terminal", "process", { block_id = block_id })
  local fg = ok and info and info.foreground
  if not fg then return false end
  local name = fg.name or ""
  local argv0 = (fg.argv0 or ""):gsub("^.*/", "")
  return passthrough[name] or passthrough[argv0] or false
end

for key, direction in pairs({ h = "left", j = "down", k = "up", l = "right" }) do
  rex.bind("ctrl+" .. key, function(ctx)
    local ok, wants = pcall(foreground_wants_key, ctx.block_id)
    if ok and wants then
      return false -- send ctrl+<key> through to nvim/tmux
    end
    rex.session.focus_direction{ direction = direction }
    return true
  end)
end
