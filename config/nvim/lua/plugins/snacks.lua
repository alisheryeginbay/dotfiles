return {
  {
    'folke/snacks.nvim',
    priority = 1000,
    lazy = false,
    keys = {
      {
        '<leader>n',
        function()
          Snacks.explorer()
        end,
        desc = 'Toggle file explorer',
      },
      {
        '<leader>.',
        function()
          Snacks.scratch()
        end,
        desc = 'Toggle scratch buffer',
      },
      {
        '<leader>S',
        function()
          Snacks.scratch.select()
        end,
        desc = 'Select scratch buffer',
      },
      {
        '<leader>z',
        function()
          -- Passed here, not in opts, so it replaces the default toggles.
          Snacks.zen({ toggles = {} })
        end,
        desc = 'Toggle zen mode',
      },
      {
        '<leader>Z',
        function()
          Snacks.zen.zoom()
        end,
        desc = 'Toggle zoom',
      },
    },
    opts = {
      image = {
        enabled = true,
        -- show images in a float on cursor hover, not inline in the buffer
        doc = { inline = false, float = true },
      },
      -- Sidebar file tree; oil handles directory buffers instead.
      explorer = { enabled = true, replace_netrw = false },
      -- Persistent per-cwd scratch buffers in a float.
      scratch = { enabled = true },
      -- Centered narrow window only; zoom just maximizes.
      zen = {
        enabled = true,
        -- Keep statusline and tabline as they are.
        show = { statusline = true, tabline = true },
        win = {
          width = 80,
          -- Opaque backdrop in the Normal bg instead of a see-through black tint.
          backdrop = { transparent = false, blend = 99 },
        },
      },
      picker = {
        sources = {
          -- show dotfiles and gitignored files
          explorer = { hidden = true, ignored = true },
        },
      },
    },
  },
}
