# Provider qualification

Run `mise run check:authorization` from the repository root with the pinned
toolchain. The host needs Moonrun, Node, a native compiler and permission to
bind an ephemeral port on `127.0.0.1`. The task builds a temporary private
module containing the core authorization package and two test consumers.
It removes the module and private build outputs on exit. No accounts, client
registration, browser, Docker daemon or external identity provider are needed.

## What runs

| Target | Client runtime | Isolated provider tests | HTTP scenarios |
| --- | --- | ---: | ---: |
| `wasm` | Moonrun | 8 | 10 |
| `wasm-gc` | Moonrun | 8 | 10 |
| `js` | Node | 8 | 10 |
| `native` | Host executable | 8 | 10 |

Windows ARM64 and Ubuntu 26.04 ARM64 under WSL 2 passed both suites on every
target on 12 December 2026. Counts apply to each host.

The [task](../../scripts/check-authorization.mbtx) requires all four targets.
A failed build, skipped provider tests, an empty result or an unexpected client
outcome fails the task. The full workspace gate and Linux CI run it too.

### HTTP sign-in

One loopback issuer and one ephemeral Ed25519 signing key serve all four
targets in a run. The host gets secure bytes from `@env.rand` for each state,
nonce, PKCE verifier and one-time code. It holds the transaction, follows the
HTTP redirect, posts the form and retrieves public keys from the configured
issuer. It supplies Unix time from `@env.now`. The synthetic transaction and
responses cross a private process boundary. The task captures the client's
output and reports only test outcomes.

The [client](../authorization-client/main.mbt) runs on the target at each
step. `ryota0624/oauth2` 0.2.3 constructs the authorization URL, derives the
S256 challenge, builds the token request and parses the response. The adapter
checks the callback address and state. The issuer independently checks the
verifier and consumes the code once. MoonCred 0.9.0 verifies the ID and access
tokens separately using the issuer's public key, algorithm, token type, issuer,
audience and time. The sign-in adapter also checks the nonce.

The ten scenarios include a successful exchange, mismatched state, mismatched
verifier, five ID-token failures (signature, issuer, client audience, nonce and
expiry) and two access-token failures (API audience and signature). The
successful case checks that Ana first gets `NoCoveringGrant`, then reads Atlas
exactly once with the Reports scope, reader role and matching grant. It also
checks code reuse and separately withholds entropy, the HTTP response and time.
Two workspace tests cover the standard S256 vector and malformed callbacks.

### In-process provider

The original fixture uses typed requests and a clock fixed at 1700000000 Unix
seconds. It covers key rotation and outages, signed JWTs and simulated active
and inactive introspection. Ordinary workspace runs use public vectors. The
eighth isolated test requires fresh host entropy to reach the child.

## Dependency boundary and decision

The private consumer resolves MoonCred 0.9.0, MoonCrypt 0.5.3, MoonBase 0.5.2,
MoonDate 0.2.2, MoonJSON 0.5.2, MoonKnob 0.2.2, MoonZip 0.4.2, MoonSeed 0.2.2
and MoonUCD 0.2.2. The OAuth client brings in `mizchi/x` 0.8.1 and
`moonbitlang/regexp` 0.3.7. The graph resolves `moonbitlang/x` 0.5.10.
The portable authorization package imports only MoonBit core.

Keep production provider selection open. This qualifies the combination of
the OAuth request and response helpers, host transport and MoonCred for this
test flow. The OAuth library's token builder includes a client secret field.
The fixture supplies a public dummy value and relies on PKCE. Never embed a
real client secret in a distributed client. The fixture exercises a fixed
issuer and loopback HTTP. Browser interaction, discovery, TLS and production
key-cache policy remain outside its scope.
