## MODIFIED Requirements

### Requirement: Pinned stock and public artifact qualification

Release qualification SHALL exercise the stock toolchain of the primary MoonBit
pin, including genuine top-level Moonx and real Node-host completion under the
declared platform contract. After publication, fresh consumers MUST use the
default public registry with no source override. Every released archive
checksum MUST match the actual approved release artifact.

#### Scenario: Platform-specific signal evidence

- **WHEN** host qualification runs on the pinned stock toolchain, `1.0.0-rc1+3c0520448` at this change
- **THEN** POSIX proves original SIGINT/130 and SIGTERM/143, while Windows retains actual Ctrl-C-to-Ctrl-Break delivery, full parent status, graceful and forced cleanup, and opaque finite transport

#### Scenario: Other stock toolchains

- **WHEN** a stock toolchain other than the primary pin, such as `0.10.20+65efd5b93`, is given to the qualification
- **THEN** the qualification refuses it as an unsupported stock toolchain before it builds a consumer

#### Scenario: Local candidate proof

- **WHEN** a candidate is tested through a loopback registry
- **THEN** its evidence is identified as candidate proof and does not count as actual public publication proof

#### Scenario: Fresh public consumers

- **WHEN** the approved release has published
- **THEN** independent cold consumers resolve and execute the public module on the pinned stock toolchain and verify the actual released archive identities
