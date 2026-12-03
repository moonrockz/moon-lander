# Proposal

## Why

A browser blocks the `negotiate` request of a stock SignalR client when the page
comes from another origin. The hub server owns its port and replies
`404 Not Found` to each path that is not of the hub, so a program cannot serve its
page from the origin of the hub. The only solution is a proxy in front. That is
correct for a public site, but a local tool cannot ask its user to install a proxy.

Example: the command `mission-control web` opens `http://127.0.0.1:3080/` in a
browser. The page comes from the same program as the hub at `/hub`. While it runs,
the user opens another site. A script of that site must not be able to use the hub.

The second half has no solution now. A WebSocket has no CORS check, and the server
does not show the `Origin` and `Host` headers to the program.

## What Changes

- `ServerOptions` gets the option `fallback`, a function that answers each request
  for a path that is not of the hub.
- `ServerOptions` gets the option `admit`, a check that sees each request first, for
  the hub and for other paths, and permits or denies it.
- New types in `moonrockz/signalr/server`: `HttpRequest`, `HttpReply`,
  `HttpReplyError` and `Admission`.
- A client that does not send its request body, or does not read a reply, loses its
  connection after the handshake timeout. Before, such a client could hold a place of
  the connection limit, and a large page makes that easier.
- A server with neither option behaves as before in all other ways. No existing type
  gets a new case.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `signalr-server`: "Endpoint path" permits a fallback for other paths. Five
  new requirements: "Fallback for other paths", "Reply of the fallback", "Failure and
  drain of the fallback", "Slow HTTP clients" and "Request admission".

## Tracking

The owner approved the change and its release on 2026-12-03. Epic `lander-gvq`.

## Impact

- `pkgs/signalr/server`: one new file, the options and the request handler.
- The SignalR guides and the README of `moonrockz/signalr`.
- `moon-lander-hubs/hosting` needs no change: it passes `ServerOptions` through.
- The change is additive, so the next release is a minor version.

## Out of scope

- TLS and CORS headers in the server.
- A router, static files from a directory, templates or middleware.
- Request bodies and streamed reply bodies for the fallback.
- A built-in rule for `Host` and `Origin`. A program writes its rule in `admit`.
