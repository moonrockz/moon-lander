# Save an application credential

Use `moonrockz/moon-lander-core/device` for the credential and store contract.
Import `moonrockz/moon-lander-config/credentials` for the native adapter.
Choose matching published versions of the two modules that include these packages.

## Choose storage

Keep the result in memory unless the user asks to save it. To check availability,
call `contains` with the application key. A missing entry returns `Ok(false)`.
A locked or unavailable service can return an error. Explain the limitation and
offer temporary use. Check the result of each operation even if the check succeeded.

| Host | Store |
| --- | --- |
| Windows | Credential Manager for the current user on this machine |
| macOS | The user's Keychain |
| Linux | Secret Service with libsecret and an unlocked default collection |
| JavaScript, Wasm and Wasm GC | The platform adapter returns `Unavailable`. The host can supply a managed store. |

Use a worker for synchronous operating system calls. The store does not
enumerate credentials. Each operation uses only one application and entry.
Keep each component to 1–96 lower-case ASCII letters, digits, hyphens or
underscores. Generate an opaque entry for each instance, account and generation.
Use distinct application names to prevent collisions between cooperating apps.
An application name does not isolate programs that run as the same OS user.

## Replace and remove

The platform adapter accepts a printable ASCII token up to 2,560 bytes.
For replacement with recovery, save under a fresh key, confirm that save
and switch the application reference before removing the old entry. Keep the
old reference for cleanup if removal fails. Removing an absent entry succeeds.
Removing an entry does not revoke the provider's grant.

The [consumer example](../../../tests/registry-consumers/config/main.mbt)
uses synthetic data and a managed test store. The platform test runs only
when `MOONLANDER_TEST_CREDENTIAL_STORE=1`. It creates two random test entries
and removes them before exit.
