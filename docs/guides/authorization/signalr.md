---
title: Protect a SignalR hub
summary: Authorize a connection, check the decoded project and stop a stream when access expires.
order: 10
---
# Protect a SignalR hub

A client can stay connected longer than its access token remains valid.
The Reports hub checks admission, then checks the project again for each
protected read. Start with the existing [SignalR sign-in guide](../signalr/sign-in.md).

## 1. Check admission

Bind each connection to its verified access on the server. Use the connection
identity to retrieve that evidence. Keep a caller's access separate from
every other connection.

| Check | Place | Result in the admission test |
| --- | --- | --- |
| Credential missing or invalid | `authenticate` | 401 |
| Valid identity, no grant or authority unavailable | `authorize` | 403 |
| Valid identity and covering grant | Negotiation | 200 |

The [native admission test](../../../tests/authorization-acceptance/admission_wbtest.mbt)
uses one known caller. Its `authorize` callback checks identity and access.

```moonbit notest
authorize=person => {
  person == identity && current.decide(caller, request, now=10L).allowed()
},
```

## 2. Check the decoded project

A hub method policy can require a signed-in user. The handler sees the
decoded project and can check that specific resource. In the
[hub example](../../../tests/authorization-acceptance/hub_wbtest.mbt),
the fixture fixes the tenant and resource kind on the server.

```moonbit notest
fn protect(project : String) -> String raise {
  let target = { ..f.atlas, id: @auth.ResourceId::parse(project), }
  let d = policy.decide(caller, @auth.Request::new(f.read, target), now~)
  guard d.allowed() else { raise @signalr.HubError("forbidden") }
  reads += 1
  "report"
}
```

A call for a sibling project fails before `reads` increases. The caller
gets a generic error. Keep detailed reasons in the application audit log.

## 3. Recheck each stream item

The test uses two attempts to emit a report. Each calls the same guard.

```moonbit notest
.on_stream(
  stream,
  (_, project, emit) => {
    for _ in 0..<2 {
      emit(protect(project))
    }
  },
  policy=identity => identity.user_id() is Some(_),
)
```

Start at second 19 and advance to expiry at second 20 after the first
item. The client receives one item. The second read never runs.

> [!WARNING]
> The fixture controls the clock and policy. In a live stream, reload
> current authority and read the clock for each protected operation.
> If a read awaits I/O, check again before sending its result.

## Next steps

[Handle stream completion](../signalr/streams.md) or
[trace a refusal](troubleshooting.md).
