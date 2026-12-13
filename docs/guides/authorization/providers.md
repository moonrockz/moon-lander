---
title: Integrate an identity provider
summary: Exercise the test issuer and map host verification results to the two provider contracts.
order: 8
---
# Integrate an identity provider

Use this walkthrough to try an adapter before you select a production
provider. The Reports example makes a complete code exchange on a loopback
connection. You need no external account or registered client.

## 1. Prepare the host

Use a Moon-Lander checkout with the [pinned tools](https://github.com/moonrockz/moon-lander#development-setup).
The host must provide secure randomness, HTTP and Unix time. It also needs
permission to bind an ephemeral port on `127.0.0.1`.

| Client target | Test runtime | Host responsibilities |
| --- | --- | --- |
| `wasm` | Moonrun | Supply the transaction, transport and clock |
| `wasm-gc` | Moonrun | Supply the same inputs as Wasm |
| `js` | Node.js | Run the client with the host inputs |
| `native` | Host executable | Build with a C compiler and use the same issuer |

## 2. Run the exchange

From the repository root, run the following task.

```shell
mise run check:authorization
```

Expect **eight isolated provider tests and ten HTTP scenarios per target**.
The task creates a temporary consumer and removes it afterwards.
In the success case, Ana first gets `NoCoveringGrant`. After the host
adds a matching grant, the client reads Atlas exactly once.

## 3. Trace the adapter

Follow the [test client](../../../tests/authorization-client/main.mbt) and
[provider fixture](../../../tests/authorization-provider/README.md).
The example uses `ryota0624/oauth2` 0.2.3 for request construction and
PKCE, and MoonCred 0.9.0 for separate ID and access token verification.

1. Bind a [sign-in provider](api:moonrockz/moon-lander-core/authorization#SignInProvider)
   to one transaction. Check the callback and state before exchanging the code.
   Verify the ID token for the client and check the nonce before returning an identity.
2. Bind an [access provider](api:moonrockz/moon-lander-core/authorization#AccessProvider)
   to the API request. Verify the credential against the configured issuer,
   audience, token type, keys and time. For asynchronous I/O, await the host first.
3. Map verified claims with `Profile::from_verified`. Return `Verified(access)`
   only after verification and mapping succeed. Pass that result to `decide`.

| Host result | Provider result | Checkpoint |
| --- | --- | --- |
| No credential | `Missing` | No protected read |
| Invalid response or wrong audience | `Rejected` | No access evidence |
| Required host capability missing | `Unavailable` | No protected effect |
| Valid API evidence | `Verified(access)` | The grant still determines access |

## 4. Connect the provider to the handler

Import Core authorization as `@auth`. Pass the configured profile and
a single clock reading to the provider and decision function. This
[tested helper](../../../tests/authorization-acceptance/guide_wbtest.mbt)
uses the synchronous contract. A sign-in provider cannot fill this parameter.

```moonbit notest
fn check_read(
  provider : &@auth.AccessProvider,
  profile : @auth.Profile,
  current : @auth.Authority,
  request : @auth.Request,
  now : Int64,
) -> @auth.Decision {
  let caller = provider.verify(profile, now)
  current.decide(caller, request, now~)
}
```

Call `require()` on the result before reading Atlas. Have the provider
return `Unavailable` and confirm that the decision is `Indeterminate`
even when the grant still exists.

## 5. Decide what remains for deployment

The example qualifies a fixed issuer and loopback HTTP. The host owns browser
interaction, TLS, discovery, key rotation and caching. Choose a production
adapter for your deployment. Core has no dependency on either test library.

> [!WARNING]
> The fixture uses a dummy value in a client secret field. Never distribute
> a real client secret in browser or desktop code.

## Next steps

[Map claims to roles](roles.md), [guard the first read](commands.md) or
[diagnose a provider outage](troubleshooting.md).
