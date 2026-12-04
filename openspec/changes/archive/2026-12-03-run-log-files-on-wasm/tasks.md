# Tasks: Run the log files on wasm and end their ownership with the process

## 1. The runtime on wasm with a lock of the operating system

Bead: lander-4us.50

- [x] 1.1 Build `pkgs/logging-hosting-async/runtime` for wasm, and let an import on wasm-gc fail with a target diagnostic. Verify with the tests of the package on native, wasm and js, and with the isolated consumers of `mise run check:logging-sinks`.
- [x] 1.2 Make the ownership of a file set a value that `FileIo` gives, with a lock of the operating system on native and wasm, and with the marker file on js. Verify with real files that a file without a lock does not stop a writer, and that a second writer fails while the first one is active.
- [x] 1.3 Kill a process that writes a log, and start a new writer. Verify each pair of native and wasm in `tests/logging-sinks-acceptance`, through `mise run check:logging-sinks`.
- [x] 1.4 Describe the targets and the ownership in the README files and AGENTS.md. Verify with `mise run format`, `mise run check` and `mise exec -- openspec validate --all --strict`.
