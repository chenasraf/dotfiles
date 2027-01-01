return {
  'folke/snacks.nvim',
  lazy = false,
  priority = 1000,
  opts = {
    -- Draws images with the kitty graphics protocol (Ghostty speaks it, tmux passes it
    -- through). fzf-lua's builtin previewer picks it up for image files.
    image = {
      enabled = true,
      -- Keep markdown buffers as plain text while editing them.
      doc = { enabled = false },
    },
  },
}
