---
title: Production
summary: Put a hub behind TLS, set its limits, log it, and restart it without losing clients.
order: 9
---
# Production

| Task | Do this |
| --- | --- |
| Encrypt the traffic | Put a proxy with TLS in front. The hub server has no TLS |
| Let a web page connect | Serve the page and the hub from one origin, through the proxy or [from the hub server](clients.md#serve-the-page-from-the-hub-server) |
| Keep tokens secret | Remove `access_token` from the log of the proxy |
| Survive a restart | Use clients with automatic reconnect, and enter the rooms again |
| Run more than one server | Not supported: a server knows only its own connections |

## TLS and one origin

This [Caddy](https://caddyserver.com) file gives the site a certificate, serves the page from
`/srv/chat`, and sends `/chat` to the hub. The log has no tokens.

```text
chat.example.com {
  root * /srv/chat

  @hub path /chat /chat/*
  reverse_proxy @hub 127.0.0.1:5080

  file_server

  log {
    format filter {
      request>uri query {
        replace access_token REDACTED
        replace id REDACTED
      }
    }
  }
}
```

With another proxy, do the same four things: pass on the WebSocket upgrade, keep the path, do not end a
quiet connection in less than 30 seconds, and filter the log. A quiet client and the hub each send a
ping every 15 seconds.

Bind the hub to `127.0.0.1`, so only the proxy can reach it.

## Limits

The defaults are those of ASP.NET Core where it has the same limit. Change only what you measured.

```moonbit notest
pub fn production_options() -> @server.ServerOptions raise {
  @server.ServerOptions::new(
    @signalr.EndpointPath::parse("/chat"),
    max_connections=@signalr.CountLimit::of(5000),
    max_message_size=@signalr.SizeLimit::bytes(65536),
    outgoing_messages=@signalr.CountLimit::of(256),
  )
}
```

| Option | Default | What happens at the limit |
| --- | --- | --- |
| `max_connections` | 1000 | New clients wait until one leaves |
| `max_message_size` | 32 KiB | The hub closes the connection that sent more |
| `max_message_depth` | 64 levels | The hub closes the connection that sent deeper JSON |
| `outgoing_messages` | 128 | The hub closes a client that reads too slowly. The others get their messages |
| `parallel_calls` | 1 | The next call of that connection waits. A running stream to the client does not count |
| `client_timeout` | 30 s | The hub closes a client that sent nothing, not even a ping |

Each connection uses one file descriptor. Set the limit of the system (`ulimit -n`) above
`max_connections`.

## Logs and errors

Give `hub_service` a `logger`. It gets the start, the stop, each reply with its status, and each
refused request with the reason. The log hides the bearer token and the query values `access_token` and
`id`. It hides nothing else, so give a secret in the URL of a page one of these names, and put no cookie
in a reason of `admit`.

```moonbit notest
  builder
  |> @hosting.shutdown_timeout(@lander_core.TimeLimit::seconds(30))
  |> @hubs_hosting.hub_service(
    scope,
    "chat-hub",
    @server.BindAddress::parse("127.0.0.1:5080"),
    production_options(),
    hub,
    drain_limit=@signalr.TimeLimit::seconds(20),
    logger=PrintLogger::{ },
  )
```

`PrintLogger` is a type that prints each event. See the [logging guide](../../../pkgs/logging/README.mbt.md)
to write one or to use files.

A client sees only the text of a `HubError`. Each other error of a handler becomes `An unexpected error
occurred invoking '...' on the server.`, so a database error does not leak. `detailed_errors=true` sends
the real text. Use it only on your own machine.

## Restart

```mermaid
sequenceDiagram
  participant System
  participant Hub
  participant Client
  System->>Hub: SIGTERM
  Hub->>Hub: finish open calls
  Hub->>Client: Close, reconnect is allowed
  System->>Hub: start the new version
  Client->>Hub: connect, enter the rooms
```

During the stop, the hub refuses new calls. It waits `drain_limit` for the open calls, 5 seconds by default, and then it cancels them. The host
gives the full stop 30 seconds by default, so keep `drain_limit` below `shutdown_timeout`.

The MoonBit client does not reconnect by itself. Call `connect` again in a loop, with a pause
between the tries.

## Run it on wasm

The same server also runs as wasm under Moonrun, in a sandbox that may open one port and nothing else.
Change two things in `chat-server/moon.pkg`: import `moonrockz/moon-lander-hosting/moonrun` as `@driver`
in place of `.../console`, and set `supported_targets = "wasm"`.

`policy.json`:

```json
{ "net": { "bind": ["127.0.0.1:5080"] } }
```

```shell
moon build --target wasm chat-server
moonrun --policy policy.json _build/wasm/debug/build/acme/chat/chat-server/chat-server.wasm
```

Moonrun policies are experimental. The [Moonrun guide](../../../pkgs/hosting/moonrun/README.mbt.md) has
the limits of signals there.
