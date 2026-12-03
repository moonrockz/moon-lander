# Tasks: Serve pages from the hub server

Status: approved by the owner on 2026-12-03. Epic `lander-gvq`.

## 1. Admission check and fallback

Bead: lander-gvq.1

- [x] 1.1 Add `HttpRequest`, `HttpReply`, `HttpReplyError` and `Admission` (HTTP-1); verify each reply rule with values on each side of its limit, and a request value with no socket
- [x] 1.2 Add `admit` before routing and `fallback` for the other paths (ROUTE-1, ROUTE-2); verify each scenario of the five new requirements with real sockets on native and wasm, and that the tests for a server with neither option still pass
- [x] 1.3 Update the SignalR guides and the README of `moonrockz/signalr`; verify that `mise run validate:guides` accepts the new code blocks and that the tests of the guide code pass on native and wasm
- [x] 1.4 Run `mise run format`, `mise run lint`, `mise run validate`, `mise run test` and `mise exec -- openspec validate --all --strict`; verify that they pass locally, and that the pull request passes the required check `ci-ok`, which also runs the SignalR compatibility suite

## Workflow follow-up

- The pull request of the change archives it. After the merge, close the beads with the PR and the merge SHA, and sync.
- The owner approved the release of the next minor version on 2026-12-03. It publishes only through `release.yml`.
