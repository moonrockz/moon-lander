---
title: Coming from ASP.NET Core
summary: The Moon-Lander names for the SignalR ideas that you know, and what is different.
order: 11
---
# Coming from ASP.NET Core

The protocol is the same, so your clients do not change. The server code looks different, because MoonBit has
no classes and no reflection: you list the methods and their types in a contract.

```csharp
public class ChatHub : Hub
{
    public Task SendMessage(string user, string message) =>
        Clients.All.SendAsync("ReceiveMessage", user, message);
}
```

```moonbit notest
fn chat_hub() -> @hubs.Hub raise {
  @hubs.bind(@contract.contract())
  .on(@contract.send_message, (context, message) => {
    context.clients().all().send(@contract.receive_message, message)
  })
  .build()
}
```

## Names

| ASP.NET Core | Moon-Lander |
| --- | --- |
| `class ChatHub : Hub` | `@hubs.bind(contract).on(...).build()` |
| `Hub<IChatClient>` | `ClientMethod` values in the contract |
| `Clients.All`, `Clients.Others` | `clients().all()`, `clients().others()` |
| `Clients.OthersInGroup(name)` | `clients().others_in_group(name)` |
| `Clients.User(id)` | `clients().user(id)` |
| `Clients.Caller.InvokeAsync<T>(...)` | `clients().caller().invoke(client_call, ...)` |
| `Groups.AddToGroupAsync(...)` | `groups().add(...)` |
| `Context.ConnectionId`, `Context.UserIdentifier` | `connection_id()`, `user_id()` |
| `OnConnectedAsync`, `OnDisconnectedAsync` | `on_connected`, `on_disconnected` |
| `HubException` | `HubError` |
| `IAsyncEnumerable<T>` result | `on_stream` and `emit` |
| `IAsyncEnumerable<T>` parameter | `uploads()` and `read_upload` |
| `[Authorize(Policy = "...")]` | `policy=identity => ...` in `on` |
| `IHubContext<ChatHub>` | `HostedHub`, from the `started` function |
| `app.MapHub<ChatHub>("/chat")` | `hub_service(..., ServerOptions::new(EndpointPath::parse("/chat")), ...)` |

## What is different

| Topic | ASP.NET Core | Moon-Lander |
| --- | --- | --- |
| Hub method names in a call | Any case | The case of the contract |
| Hub state | A new hub object for each call | One set of handlers. Keep state in your own values |
| CORS and TLS | In the same server | In a proxy in front |
| Static files and other paths | Middleware and endpoints | One `fallback` function in `ServerOptions` |
| Close message when the server stops | No, the WebSocket ends | Yes, with permission to reconnect |

## What is not there

MessagePack, Server-Sent Events, long polling, stateful reconnect, and a backplane such as Redis or the Azure
SignalR Service. A client that can use only long polling cannot connect.

## Move a client

1. Make the method names in the contract equal to the names that your clients use, with the same case.
   `sendMessage` is only the custom of these guides; `SendMessage` is as good.
2. Keep the JSON. The codecs use the defaults of ASP.NET Core: camelCase properties and enums as numbers. See
   [Payloads](payloads.md).
3. Point the client at the new URL.

`mise run check:signalr` in the repository runs the .NET 10 and 11 clients and `@microsoft/signalr` 10 and 11
against a Moon-Lander hub, and the MoonBit client against ASP.NET Core 10 and 11.
