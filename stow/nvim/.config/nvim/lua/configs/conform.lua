-- Use the inherited PATH, keeping Mason as the last resort.
local function find_formatter(name)
  return function()
    local mason = vim.fs.joinpath(vim.fn.stdpath("data"), "mason", "bin", name)
    local mason_real = vim.uv.fs_realpath(mason)
    for _, entry in ipairs(vim.split(vim.env.PATH or "", ":", { plain = true })) do
      local candidate = vim.fs.joinpath(entry == "" and "." or entry, name)
      if vim.fn.executable(candidate) == 1 then
        local resolved = vim.uv.fs_realpath(candidate)
        if not mason_real or resolved ~= mason_real then
          return candidate
        end
      end
    end

    return vim.fn.executable(mason) == 1 and mason or name
  end
end

local options = {
  -- Formatters should only be added if the language's LSP does not format.
  formatters_by_ft = {
    markdown = { "mdformat" },
    -- A first party LSP formatter is being considered: https://github.com/godotengine/godot-proposals/issues/3630
    gdscript = {
      "gdformat",
      format_on_save = {
        timeout_ms = 5000,
        lsp_fallback = true,
      },
    },
  },

  formatters = {
    mdformat = { command = find_formatter("mdformat") },
    gdformat = { command = find_formatter("gdformat") },
  },

  format_on_save = {
    timeout_ms = 2000,
    lsp_format = "fallback",
  },
}

return options
