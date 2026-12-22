# Rust Refactor

**Local, reviewable Rust refactoring for Neovim.** Select code, inspect a side-by-side diff, and ask for revisions before changing your buffer. Rust Refactor uses Tree-sitter to find the function and Ollama to generate a suggestion.

```diff
 fn prefix_sum(values: &[i32], n: usize) -> i32 {
-    let mut sum = 0;
-    for i in 0..n {
-        sum += values[i];
-    }
-    sum
+    values[..n].iter().sum()
 }
```

The slice keeps the original upper bound. If you prefer a different approach, press **`f`** in the preview and try *Use fold and keep the bounds check.*

[Install](#install) · [First rewrite](#first-rewrite) · [Keybindings](#keybindings) · [Configuration](#configuration) · [Troubleshooting](#troubleshooting)

## Install

### 1. Prepare Neovim and Ollama

| Requirement | How to check |
| --- | --- |
| [Neovim](https://neovim.io/) 0.9.4 or newer | Run `:version` in Neovim. |
| Rust Tree-sitter parser | If your parser manager provides `:TSInstall`, run `:TSInstall rust`. Otherwise install the Rust parser through your distribution or parser manager. |
| [curl](https://curl.se/) executable | `:echo executable('curl')` should print `1`. |
| [Ollama](https://ollama.com/download) with structured JSON output | Start the app or run `ollama serve` if the service is stopped. |

Download the default model once from a terminal.

```sh
ollama pull qwen2.5-coder:7b
```

For a smaller download and lower memory use, pull `qwen2.5-coder:3b` instead and select it with `:RustRefactorModel`. You do not need both models. No API key, Python environment, Rust compiler or plugin build step is required to use Rust Refactor.

### 2. Install the plugin

Choose **one** method. Both accept an extracted ZIP or a Git checkout. Look for the folder containing `lua/`, `plugin/` and `doc/`.

#### Native Neovim package

This works without a plugin manager. In Neovim, run the following command to create and print your local package directory.

```vim
:lua local p = vim.fn.stdpath('data') .. '/site/pack/local/start'; vim.fn.mkdir(p, 'p'); print(p)
```

Copy the plugin folder into the printed directory and name it `rust-refactor.nvim`. Restart Neovim. The resulting layout should look like this.

```text
start/
└── rust-refactor.nvim/
    ├── doc/
    ├── lua/
    └── plugin/
```

To index the help file after a manual installation, run this once.

```vim
:lua vim.api.nvim_cmd({cmd='helptags', args={vim.fn.stdpath('data') .. '/site/pack/local/start/rust-refactor.nvim/doc'}}, {})
```

#### lazy.nvim

Place the plugin folder at `~/rust-refactor.nvim`, or adjust `dir` to its location. Add this entry to your plugin list.

```lua
{
  dir = vim.fn.expand("~/rust-refactor.nvim"),
  main = "rust_refactor",
  opts = {},
}
```

Other plugin managers can load the same directory as a local plugin. Rust Refactor needs no setup call for the defaults.

### 3. Verify the installation

Restart Neovim and run **`:checkhealth rust_refactor`**. It checks the Neovim version, parser, curl, local Ollama service and selected model. Open `:help rust-refactor` for an in-editor reference.

The plugin uses Neovim paths and passes arguments directly to curl. It requires no shell scripts, symlinks or particular plugin manager. The local suite has been run on Linux with Neovim 0.9.4 and 0.13.0. The [CI workflow](.github/workflows/test.yml) also targets macOS and Windows.

## First rewrite

1. Open a Rust file and place your cursor inside a function.
2. Run `:RustRefactor` or visually select a loop with `V` and press `<leader>ri`.
3. Review the original on the left and the suggestion on the right. Press `f` to ask for a revision.
4. Press `y` to apply the proposal or `n` to dismiss it. The file stays unsaved. A single `u` in the source buffer undoes the edit.

**Scope matters.** By default, a selection guides the model, which can also remove related code such as an accumulator elsewhere in the same function body. Use `<leader>rs` to restrict edits to the selected bytes. Both modes send the enclosing function as context and preserve its signature. Select characters or lines inside one function body. Block selections are unsupported.

## Keybindings

`<leader>` is your configured Neovim leader. The Neovim default is backslash. With a Space leader, `<leader>ri` means Space, then r, then i. Existing Rust-buffer mappings take priority.

| Mode | Keys | Action |
| --- | --- | --- |
| Visual | `<leader>ri` | Focus on the selection with the configured scope |
| Visual | `<leader>rs` | Restrict edits to the selection |
| Normal | `<leader>rf` | Refactor the current function |
| Normal | `<leader>rm` | Pick an installed local model for this session |
| Preview | `Tab` · `[c` · `]c` | Switch panes or jump between changes |
| Preview | `f` | Give feedback and request a revision |
| Preview | `r` | Regenerate with more variation |
| Preview | `y` | Accept the displayed suggestion |
| Preview | `n` · `q` · `Esc` | Close both panes without applying |

Commands include `:RustRefactor` with an optional line range, `:RustRefactorModel` and `:RustRefactorCancel`. A new request supersedes the previous request. Feedback stays with the current rewrite. The current preview remains open while a revision is pending.

## Configuration

These are the defaults. For a native package, put the call in `init.lua` before opening a Rust file. For lazy.nvim, put the same settings in the plugin's `opts` table.

```lua
require("rust_refactor").setup({
  model = "qwen2.5-coder:7b",
  port = 11434,        -- Ollama on 127.0.0.1
  timeout = 90000,     -- milliseconds
  scope = "function",  -- "selection" restricts visual rewrites by default
  keymaps = true,      -- false disables default source-buffer mappings
})
```

To use your own mappings, set `keymaps = false` and bind a command or the visual selection handler.

```lua
vim.keymap.set("n", "<leader>cf", "<cmd>RustRefactor<CR>")
vim.keymap.set("x", "<leader>cs", ":<C-u>lua require('rust_refactor').run('strict')<CR>")
```

## Privacy and limitations

Rust Refactor contacts Ollama on loopback with curl proxies disabled. It sends the enclosing function, selection, relevant examples and any current revision feedback. Use a locally installed model and a local Ollama server you trust. Rust Refactor does not persist feedback or train the model.

The plugin rejects stale suggestions, syntax errors detected by Tree-sitter and edits outside the allowed range. It limits the combined code and feedback to 7,500 bytes. It does not type-check suggestions or guarantee equivalent behavior. Check ownership, error handling and side effects before accepting, then run your project’s tests.

## Troubleshooting

| Symptom | What to try |
| --- | --- |
| Unknown command | Check `:echo globpath(&rtp, 'plugin/rust_refactor.lua')` for a missing or double-nested plugin folder. |
| No mappings | Check `:set filetype?` for `rust` and `:verbose xmap <leader>ri` for conflicts. |
| Rust parser unavailable | Install or update the Rust parser for your Neovim version and restart. |
| Ollama unreachable or model missing | Run `ollama list`, check the port and choose a model with `:RustRefactorModel`. |
| Model times out | Increase `timeout` or try the 3B model. |
| Suggestion rejected | Check `:messages`. Retry from a valid function and avoid editing the buffer during generation. |

## Development

See [CONTRIBUTING.md](CONTRIBUTING.md) for offline tests, live model evaluation and adding new refactoring examples.

[MIT license](LICENSE)
