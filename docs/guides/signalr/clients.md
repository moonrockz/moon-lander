---
title: Connect a client
summary: Connect a web page, Node.js, .NET or MoonBit to a hub, and come back after a lost connection.
order: 3
---
# Connect a client

Each example connects to the hub of the [quickstart](quickstart.md) at
`http://127.0.0.1:5080/chat`, listens for `receiveMessage` and calls `sendMessage`.

| Client | Package | Reconnects by itself |
| --- | --- | --- |
| Web page, Node.js, Bun | `@microsoft/signalr` 10 or 11 | yes, with `withAutomaticReconnect()` |
| .NET 10 and 11 | `Microsoft.AspNetCore.SignalR.Client` | yes, with `WithAutomaticReconnect()` |
| MoonBit on native and js | `moonrockz/signalr/client` | no, you write the loop |

Write method names with the same case as the contract. For the hub, `sendMessage` and `SendMessage` are
two names.

## A web page

A stock client first sends a `negotiate` request, and then it opens a WebSocket. A
browser blocks that request when the page comes from another origin, because the hub
server sends no CORS headers. You have three choices.

| Choice | When |
| --- | --- |
| Serve the page from the hub server | A local tool or a small site. See [Serve the page from the hub server](#serve-the-page-from-the-hub-server) |
| Serve the page and the hub from one origin, through a proxy | A public site. The [production guide](production.md#tls-and-one-origin) has the proxy file |
| Skip the negotiation | Development, or a page on another origin |

With one origin, the URL is a path and you need no options:

```javascript
const connection = new signalR.HubConnectionBuilder()
  .withUrl("/chat")
  .withAutomaticReconnect()
  .build();
```

To skip the negotiation, also select the WebSocket transport:

```javascript
const connection = new signalR.HubConnectionBuilder()
  .withUrl("http://127.0.0.1:5080/chat", {
    skipNegotiation: true,
    transport: signalR.HttpTransportType.WebSockets,
  })
  .withAutomaticReconnect()
  .build();
```

> [!WARNING]
> A WebSocket has no CORS check, so a page on any origin can open one to your hub. If
> the hub is not public, demand a token, as in [Sign-in](sign-in.md), or refuse the other
> origins, as in the next section.

### Serve the page from the hub server

This needs Moon-Lander 0.14.0 or later.

`fallback` answers each request for a path that is not of the hub, so one server gives the page
and the hub one origin. `admit` sees each request first. Here it stops the scripts of other sites
from the use of the hub.

```moonbit notest
pub fn same_site(request : @server.HttpRequest) -> @server.Admission {
  match (request.header("Host"), request.header("Origin")) {
    (Some("127.0.0.1:5080"), None | Some("http://127.0.0.1:5080")) => Admit
    _ => Deny("the request is from another site")
  }
}

pub fn site(request : @server.HttpRequest) -> @server.HttpReply raise {
  match (request.method_(), request.path()) {
    (Get | Head, "/") =>
      @server.HttpReply::new(
        200,
        headers=[("Content-Type", "text/html; charset=utf-8")],
        body=@utf8.encode(page),
      )
    _ => @server.HttpReply::not_found()
  }
}

pub fn site_options() -> @server.ServerOptions raise {
  @server.ServerOptions::new(
    @signalr.EndpointPath::parse("/chat"),
    admit=same_site,
    fallback=request => site(request),
  )
}
```

`page` is a text with the HTML. A request that `admit` denies gets the status 403, also for a
WebSocket. The check of `Host` stops a site that points its own name at your machine.

Another site can still link to your page, because a browser sends no `Origin` for a link. So let a `GET`
request only read, and never change something.

The fallback gets no request body, and it gives the full reply at once. It is not a web framework:
use it for the files of a page, and send the data through the hub.

## Node.js and Bun

```shell
npm install @microsoft/signalr
```

```javascript
import * as signalR from "@microsoft/signalr";

const connection = new signalR.HubConnectionBuilder()
  .withUrl("http://127.0.0.1:5080/chat")
  .withAutomaticReconnect()
  .build();

connection.on("receiveMessage", (user, text) => console.log(`${user}: ${text}`));

await connection.start();
await connection.invoke("sendMessage", "node", "hi from Node.js");
```

## .NET

```shell
dotnet add package Microsoft.AspNetCore.SignalR.Client
```

```csharp
using Microsoft.AspNetCore.SignalR.Client;

var connection = new HubConnectionBuilder()
    .WithUrl("http://127.0.0.1:5080/chat")
    .WithAutomaticReconnect()
    .Build();

connection.On<string, string>("receiveMessage", (user, text) =>
    Console.WriteLine($"{user}: {text}"));

await connection.StartAsync();
await connection.InvokeAsync("sendMessage", "dotnet", "hi from .NET");
```

## MoonBit

The [quickstart](quickstart.md#5-join-from-moonbit) has the full program. `connect` runs
your function and closes the connection when it returns. Register the handlers at the
start of the function, before the first wait.

The same client also talks to an ASP.NET Core hub. Write a contract with the method names
of that hub, which usually start with a capital letter. The
[client reference](../../../pkgs/signalr/client/README.mbt.md) has all options.

## `invoke` or `send`

| Call | Waits for | Use it when |
| --- | --- | --- |
| `invoke` | The result or the error of the handler | You must know that it worked |
| `send` | Only the write to the socket | You can lose the message, for example "ana types" |

## After a reconnect

A reconnect is a new connection with a new ID and no groups. Enter the rooms again:

```javascript
connection.onreconnected(() => connection.invoke("enterRoom", "lobby"));
```

`withAutomaticReconnect()` tries after 0, 2, 10 and 30 seconds, and then it stops. Give your
own list to try for longer: `withAutomaticReconnect([0, 2000, 10000, 30000, 60000])`. It does
not retry the first `start()`.
