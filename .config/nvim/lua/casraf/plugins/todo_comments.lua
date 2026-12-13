
return {
  "folke/todo-comments.nvim",
  config = function()
    local comments = require("todo-comments")
    comments.setup({
      highlight = {
            pattern = [[.*<(KEYWORDS)\s*]],
      },
      search = {
        pattern = [[\b(KEYWORDS)\b]]
      }
    })

    -- The highlight pattern doesn't require a ":" after the keyword, so a keyword can end the
    -- line, and the "wide" style's one-column padding then lands past it ("Invalid 'end_col'").
    -- Non-strict extmarks are clamped to the line instead of erroring.
    local ns = require("todo-comments.config").ns
    local set_extmark = vim.api.nvim_buf_set_extmark
    vim.api.nvim_buf_set_extmark = function(buf, id, line, col, opts)
      if id == ns and opts then
        opts.strict = false
      end
      return set_extmark(buf, id, line, col, opts)
    end

    vim.keymap.set("n", "]t", function()
      comments.jump_next()
    end, { desc = "Next todo comment" })

    vim.keymap.set("n", "[t", function()
      comments.jump_prev()
    end, { desc = "Previous todo comment" })

    vim.keymap.set("n", "<leader>tD", function()
      vim.cmd(":TodoTelescope")
    end, { desc = "All Todos" })

    vim.keymap.set("n", "<leader>td", function()
      vim.cmd(":TodoTrouble")
    end, { desc = "Toggle todo pane" })
  end,
}
