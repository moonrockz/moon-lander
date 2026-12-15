# Proposal

## Why

A command can ask a user to approve access on a second device. Each host must currently implement polling and decide how to keep a credential. The configuration resolver can read a secret but cannot manage its lifetime.

## What Changes

- Add a portable client for device authorization. Give hosts a typed prompt, a bounded polling schedule and a terminal result.
- Let an application use a credential temporarily or explicitly save it in a store. Support a managed store and a narrow native adapter for Windows Credential Manager, macOS Keychain and Linux Secret Service.

## Capabilities

### New Capabilities

- `device-authorization` covers device grants and the lifetime of application credentials.

### Modified Capabilities

None.

## Tracking

See lander-qz6 and [Mission Control #125](https://github.com/moonrockz/mission-control/issues/125).

## Impact

Add portable types to `moonrockz/moon-lander-core` and native support to `moonrockz/moon-lander-config`. The host supplies transport, time and user interaction. Application accounts, provider-specific identity mapping, permissions, token refresh and configuration file resolution are outside this change.
