# Tasks

## 1. Obtain a temporary credential

Bead: lander-qz6.1

- [x] 1.1 Add challenge parsing, the grant state machine and a fake exchange. Test a full grant through a public consumer with no persistent write.
- [x] 1.2 Verify time bounds, overflow, repeated slow down, stale replies, cancellation, refusal and redaction with generated transition tests on all four targets. Test 5999 ms plus five seconds, expiry at the next due time, a replacement grant with the same poll number and duplicate replies. Add a tested example.

## 2. Store an application credential by explicit request

Bead: lander-qz6.2

- [x] 2.1 Add a managed store contract with scoped keys and safe outcomes. Test two applications, replacement, non-mutating availability, absence, locked stores and failed writes after a successful check with a fake store.
- [x] 2.2 Add the approved native boundary for Windows Credential Manager, macOS Keychain and Linux Secret Service. Select the store suite in each OS job including macOS. Require a nonzero count of successful isolated synthetic round trips on each OS and separately test unavailable hosts. Document platform requirements and cleanup.

## 3. Exercise a consumer

Bead: lander-qz6.3

- [x] 3.1 Verify temporary use, opt-in reuse, replacement and removal from a separate consumer. Check the package interfaces and installation instructions.

## Workflow follow-up

- Archive the change with the last delivery. Record the merge and separately approved package release before a downstream pin.
