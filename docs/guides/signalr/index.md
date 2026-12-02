---
title: SignalR guides
summary: Pick the SignalR guide for your task, from a first chat to a server in production.
order: 1
---
# SignalR guides

With a hub, your server and its clients call each other while they are connected. A
browser sends a chat message, and the server shows it in every other browser at once.
Nobody polls.

Moon-Lander speaks the protocol of ASP.NET Core SignalR. You write the hub in
MoonBit, and the stock clients for JavaScript and .NET connect to it.

```mermaid
flowchart LR
  Ana[Browser of Ana] -->|sendMessage| Hub[Your hub]
  Hub -->|receiveMessage| Bob[Program of Bob]
```

## Start here

[Build a chat](quickstart.md) takes about ten minutes. You write a hub, start it and
talk to it from a browser and from a MoonBit program.

## Then pick your task

| I want to | Guide |
| --- | --- |
| Connect from a web page, Node.js, .NET or MoonBit | [Connect a client](clients.md) |
| Send to a room, to one user or to everyone | [Rooms and users](rooms-and-users.md) |
| Send many values in one call, in each direction | [Streams](streams.md) |
| Send my own types, not only text and numbers | [Payloads](payloads.md) |
| Know who calls, and refuse some calls | [Sign-in](sign-in.md) |
| Test a hub with no network | [Test a hub](testing.md) |
| Put the hub behind TLS, set limits, restart it | [Production](production.md) |
| Find out why it does not work | [Troubleshooting](troubleshooting.md) |

Do you know ASP.NET Core SignalR already? Read
[Coming from ASP.NET Core](from-aspnet-core.md) after the quickstart.

## Four words

| Word | Meaning |
| --- | --- |
| Hub | The server side: a name, an address and the methods that clients call |
| Contract | The list of methods in both directions, with their types. Server and MoonBit client share it |
| Connection | One open WebSocket. A person with two tabs has two connections |
| Group | A named set of connections, for example a chat room |

## What you need

- MoonBit 1.0.0-rc1 or later.
- For a server: the native target, or wasm under Moonrun.
- For a MoonBit client: the native target, or js in a browser, Node.js or Bun.

> [!NOTE]
> The SignalR modules came after Moon-Lander 0.12.0. If `moon add` does not find
> them, the registry has no release with them yet.

For the inside of a hub, read [How SignalR hubs work](../../design/signalr-hubs.md).
Moon-Lander is not affiliated with Microsoft.
