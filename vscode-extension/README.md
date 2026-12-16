# clangd Rerank (preview)

Better clangd completion order from a small model that runs **on your own GPU**.

- **Sorter** reorders the items clangd already produced (it never invents items). In our fresh test set the preselected
  item is right 78% of the time when you have typed nothing yet, against 27% for clangd's own order (fresh test set:
  39 public repositories created after the base model was released).
- **Namer** (optional) adds 1–3 `✦` name suggestions at the top of the normal dropdown when you are declaring a new
  variable, parameter or function. No inline ghost text.

Your code never leaves your machine.

> **Before you install:** this extension is only the editor side. It needs two local model servers that you start
> yourself (an NVIDIA GPU with 4 GB for Sorter, about 12 GB with Namer), on Linux, WSL2 or a remote Linux machine.
> Windows-local is not supported yet. Follow the
> [install guide](https://github.com/Bartimaeus-han/clangd-rerank/blob/main/INSTALL.md) first.
> If the servers are not running, the extension falls back to clangd's own order and stops calling them for a while,
> so completion keeps working.

## How it works

1. When enabled, the extension writes a small launcher script and points `clangd.path` at it (the old value is restored
   when you disable it).
2. The launcher runs a Python proxy (standard library only) between VS Code and clangd.
3. The proxy rewrites only the `sortText` of completion responses: a fast feature ranker picks the top 60, then the
   Sorter server orders them. If the server does not answer within `timeoutMs`, you get the feature-ranker or clangd order.

Requires the [clangd extension](https://marketplace.visualstudio.com/items?itemName=llvm-vs-code-extensions.vscode-clangd).

## Settings

| Setting | Default | Meaning |
|---|---|---|
| `clangdRerank.enabled` | `true` | Turn the proxy on or off (also from the status bar item). |
| `clangdRerank.backend` | `local` | `local` = your Sorter server. `stage2Only` = feature ranker only, no server needed (less accurate). `jev` = hosted TypeSafe API: sends the 40 lines before the cursor and the candidate names to api.typesafe.ai. |
| `clangdRerank.localServerUrl` | `http://127.0.0.1:8009` | Sorter server. |
| `clangdRerank.generateUrl` | empty | Namer server, e.g. `http://127.0.0.1:8010`. Empty = no name suggestions. |
| `clangdRerank.timeoutMs` | `400` | How long to wait for the Sorter server. |

## Commands

- **clangd Rerank: Enable / Disable / Toggle**
- **clangd Rerank: Show proxy log**: timings and top items for each request
- **clangd Rerank: Rewrite launcher and restart clangd**

**Uninstall:** run **clangd Rerank: Disable** first, then remove the extension. Otherwise `clangd.path` keeps pointing
at a launcher that no longer exists.

## Links

- Source, research notes and numbers: <https://github.com/Bartimaeus-han/clangd-rerank>
- Issues: <https://github.com/Bartimaeus-han/clangd-rerank/issues>

MIT License. Sorter base model: Qwen3.5-0.8B-Base (Apache-2.0). Namer: Qwen2.5-Coder-7B (Apache-2.0).
