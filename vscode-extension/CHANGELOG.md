# Changelog

## 0.4.0
- The proxy stops calling a model server for 20 s after two failures in a row (`RERANK_BACKOFF`). Completion no longer
  slows down when the servers are not running; it falls back to the feature-ranker / clangd order.
- Marketplace packaging: icon, English README, this changelog, preview flag.
- Sorter is still v5. An experimental v6 (also trained on keyword answers such as `int` / `return`, short names and
  fully typed names) is described in the repository's research notes; the proxy can serve it with `RERANK_SNIPPET_KEY=1`.

## 0.3.0
- Sorter v5: tells `std::string` from `std::pmr::string` and other same-name variants.
- Namer served by llama.cpp (about 0.1 s per request).

## 0.2.0
- First public release (Sorter v4, Namer).
