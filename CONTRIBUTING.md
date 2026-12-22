# Contributing to Rust Refactor

From the repository root, run the offline suite with Neovim, a compatible Rust Tree-sitter parser and `rustc` on PATH.

```sh
nvim --headless -u NONE -i NONE -n -c "luafile tests/run.lua"
```

The runner skips user configuration. If your parser lives outside Neovim’s standard runtime or startup packages, set `RUST_REFACTOR_RUNTIME` to the directory containing its `parser` folder. CI builds a separate parser on Linux, macOS and Windows.

- Add editor regressions to `tests/test.lua`. Use the mocked transport for deterministic previews.
- Add transformations to `tests/cases.lua` with a function signature, original body, reviewed replacement and arguments that exercise boundaries. Include inputs such as empty collections and errors.
- Run `stylua --check lua plugin tests` before submitting changes.

## Optional live evaluation

Start Ollama and install the desired model. To run the same suite with live inference, supply the model inside Neovim.

```sh
nvim --headless -u NONE -i NONE -n -c "lua vim.env.RUST_REFACTOR_MODEL='qwen2.5-coder:7b'" -c "luafile tests/run.lua"
```

The benchmark checks model discovery, feedback and 24 refactorings. It compares output with reviewed answers ignoring whitespace. REVIEW and INVALID fail the run so a human can inspect unexpected suggestions. Only checked-in Rust fixtures are compiled and executed. The behavior tests compare return values and panic outcomes on sample inputs. The same examples guide prompt tuning, so scores do not predict accuracy on unfamiliar code.
