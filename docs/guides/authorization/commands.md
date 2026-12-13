---
title: Protect commands and requests
summary: Apply the same resource check to a host command, a UI action and a CLI request.
order: 9
---
# Protect commands and requests

A button and a CLI command both open an Atlas report. Give them the
same operation and trusted resource lookup, then guard the handler that
actually reads the report. Hiding a button leaves the command path open.

## 1. Resolve the request

Start with [verified API access](providers.md). Resolve the supplied project
ID in the caller's tenant. Choose the entitlement in the handler. The
[Reports fixture](../../../tests/authorization-acceptance/policy_wbtest.mbt)
supplies the caller and the resolved project for this command.

```moonbit notest
let f = reports()
let request = @auth.Request::new(f.read, f.atlas)
let caller = f.access()
let mut effects = 0
```

## 2. Guard the host command

If the API also [requires a scope](roles.md), pass `scopes=[f.scope]`
when you build the request. The [command test](../../../tests/authorization-acceptance/loop_wbtest.mbt)
varies only the grants. The counter represents the read.

```moonbit notest
for grants in [[], [f.grant(f.atlas, f.read)]] {
  let policy = f.policy(grants[:])
  let host = @hosting.builder(@lander_core.AppName::parse("reports"), [])
    |> @hosting.build(_ => ())
  let result = @hosting.run(host, _ => {
    policy.decide(caller, request, now=10L).require()
    effects += 1
  })
  assert_eq(result.failures().length(), if grants.is_empty() { 1 } else { 0 })
}
assert_eq(effects, 1)
```

With no grant, the host records a failure and the counter stays at zero.
With the Atlas grant, the counter increases once. For an embedded host,
put the same check in the [`run_embedded` callback](../../../tests/authorization-acceptance/embedded_wbtest.mbt).

> [!IMPORTANT]
> Replace the test time `10L` with current Unix seconds in your handler.
> The host starts services before it calls the command. If a startup hook
> reads protected data, guard that read separately.

## 3. Guard the mediator sender

If both paths use a mediator, install a `before` hook. Here `raw` is the
sender that owns the handler. `current` and `caller` are the authority
and caller for this operation.

```moonbit notest
let ui = raw.use_(
  @mediator.before((_, r) => current.decide(caller, r, now=10L).require()),
)
```

For asynchronous requests, use the [async sender](../../../tests/authorization-acceptance/worker_wbtest.mbt).
Await the caller and policy lookup before you decide. Pass only the guarded
senders to the UI and CLI. Keep the underlying sender private.

## 4. Verify both entry points

1. With the grant, send the request once through each path. Expect two reads.
2. Remove the grant and use the new policy for both paths.
3. Repeat both sends. Expect `Forbidden(NoCoveringGrant)` and no further reads.

During rollback, keep the operation disabled until another guard covers it.

## Next steps

[Protect a SignalR hub](signalr.md) or
[recheck a queued command](workers.md).
