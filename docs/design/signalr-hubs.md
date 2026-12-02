---
title: SignalR hubs
summary: How a Moon-Lander hub talks to browsers, .NET and MoonBit programs in real time.
order: 2
---
# SignalR hubs

A hub is a place where a server and its clients call each other. A browser calls
`post` on the hub, and the hub calls `posted` on the other browsers in the same
room. Moon-Lander speaks the protocol of ASP.NET Core SignalR, so the clients are
the stock ones: `@microsoft/signalr`, the .NET client, and the MoonBit client. It
also works the other way: a MoonBit program can call an ASP.NET Core hub.

Moon-Lander is not affiliated with Microsoft.

## One message, start to finish

Ana and Bob are in `room1`. Ana posts "hi" from a browser, and Bob has a .NET
program open.

```mermaid
sequenceDiagram
  participant Ana as Ana (browser)
  participant Session as Session of Ana
  participant Hub as Hub handler
  participant Groups as Groups actor
  participant Bob as Bob (.NET)
  Ana->>Session: post("room1", "hi")
  Session->>Hub: typed arguments
  Hub->>Groups: OthersInGroup(room1, Ana)
  Groups->>Bob: posted("ana", "hi")
  Hub-->>Session: no result
  Session-->>Ana: Completion
```

1. The **session** owns the WebSocket of Ana. It reads the message, checks the
   protocol rules and puts the call behind the earlier calls of Ana. The calls of
   one connection run one at a time, in order.
2. The **binding** decodes the arguments with the codecs of the contract. A wrong
   argument never reaches the handler: Ana gets an error that names the argument.
3. The **handler** is your code. It sends to a target, which is a plain value.
4. The **groups actor** knows who is in `room1`. It puts the call into the queue of
   each connection except the one of Ana.
5. The queue of Bob has a limit. If Bob stops reading, his connection ends, and the
   others get their messages.

## The layers

| Layer | Module | What it knows |
| --- | --- | --- |
| Hosting | `moon-lander-hubs/hosting` | Start, stop and drain inside a host |
| Runtime | `moon-lander-hubs/runtime` | Connections, groups and users |
| Handlers | `moon-lander-hubs` | Your contract, your handlers, targets |
| Server and client | `signalr/server`, `signalr/client` | HTTP, WebSocket, timers, tokens |
| Protocol | `signalr` | Messages, codecs and the protocol rules, with no I/O |

The two lower layers are one standalone module. It imports no Moon-Lander module,
so a program can use the client or the server alone. The protocol layer is a pure
value: one input gives the next state and a list of outputs. Its tests run on
wasm, wasm-gc, js and native with no socket and no clock.

## What works with what

Each row is a client, and each column is a server. `mise run check:signalr` runs
the same 18 scenarios on each supported pair with the real programs.

| | Moon-Lander native | Moon-Lander wasm | ASP.NET Core 10 | ASP.NET Core 11 |
| --- | --- | --- | --- | --- |
| Moon-Lander native | yes | yes | yes | yes |
| Moon-Lander js (Node.js, Bun) | yes | yes | yes | yes |
| .NET 10 client | yes | yes | | |
| .NET 11 client | yes | yes | | |
| `@microsoft/signalr` 10 and 11 | yes | yes | | |

The MoonBit js client also runs in a browser. The wasm server runs under Moonrun
with a policy that permits only its bind address.

Two scenarios do not run on each pair, because the partner has no support for them:

| Scenario | Needs |
| --- | --- |
| Cancel a call with one result | .NET 11; `@microsoft/signalr` has no call for it |
| A Close message when the server stops | A Moon-Lander server; ASP.NET Core only ends the WebSocket |

Not supported: MessagePack, Server-Sent Events, long polling, stateful reconnect
and scale-out across server instances.

## Stop and restart

When the host stops, the hub refuses new calls and waits for the open ones until a
time limit. Each client then gets a Close message that permits a reconnect, so a
stock client with automatic reconnect comes back when the new server is up. A
reconnect is a new connection: it must join its groups again.

## Start here

- [The hubs guide](../../pkgs/hubs/README.mbt.md): a chat hub, unit tests with a
  recorder, and the targets.
- [The hosting guide](../../pkgs/hubs/hosting/README.mbt.md): a hub in a host,
  authentication and policies.
- [The client guide](../../pkgs/signalr/client/README.mbt.md): connect, call and
  stream from native, a browser, Node.js or Bun.
- [The protocol guide](../../pkgs/signalr/README.mbt.md): codecs, messages and the
  standalone server.

> [!IMPORTANT]
> A browser sends its access token in the URL of the WebSocket. Use tokens with a
> short life, use TLS, and remove the query value from the logs of a proxy. The
> hub server never writes a token.
