---
title: Troubleshooting
summary: Find the cause of a SignalR error from the text that you see.
order: 10
---
# Troubleshooting

Find the text that you see. Turn on the log of the JavaScript client first:

```javascript
.configureLogging(signalR.LogLevel.Debug)
```

## The client does not connect

| You see | Cause | Do this |
| --- | --- | --- |
| `blocked by CORS policy` | The page and the hub have different origins | Use one origin, or skip the negotiation. See [A web page](clients.md#a-web-page) |
| Status 403 for each request of a page | `admit` denies the `Host` or the `Origin`, for example `localhost` in place of `127.0.0.1` | Open the address that `admit` permits. The log has the reason |
| Status 401 | No token, or `authenticate` refused it | Read the reason in the log of the hub. See [Sign-in](sign-in.md) |
| Status 403 | `authorize` refused the user | Check the rule and the claims |
| Status 404 | The path is wrong, or the connection waited too long after `negotiate` | Compare the URL with `EndpointPath`. The client must open the WebSocket within 15 seconds |
| Status 500 on `negotiate` | Your `authenticate` function failed | Its error is in the log of the hub |
| `connection refused` | The server does not run, or it has another port | Look for the "listens on" line |
| `WebSocket failed to connect` behind a proxy | The proxy does not pass on the upgrade | See [TLS and one origin](production.md#tls-and-one-origin) |
| The server does not start, with the address in the error | Another program has the port | On macOS, AirPlay uses port 5000. Take another port |

## A call fails

| You see | Cause |
| --- | --- |
| `Unknown hub method 'SendMessage'` | The hub compares the case too. The contract has `sendMessage` |
| `arguments: expected 2 items, found 1` | The client sent another number of arguments |
| `arguments[0]: expected a string, found an integer` | The first argument has the wrong type |
| `arguments[0]: the value is not valid` | Your parser refused the value |
| `the call is not authorized` | The `policy` of the method said no |
| `An unexpected error occurred invoking '...' on the server.` | The handler raised an error that is not a `HubError`. Set `detailed_errors=true` on your own machine to see it |

## A call works, but nothing arrives

- **Is the client in the group?** A reconnect gives a new connection with no groups. Enter again in
  `onreconnected`.
- **Did you send to `others`?** The caller does not get that message. Use `all()` or `group(room)`.
- **Is the name the same?** A handler for `messageReceived` does not hear `receiveMessage`. The JavaScript
  client writes a warning about a method with no handler. It ignores upper and lower case in the names of
  handlers, but the .NET client does not.
- **Did you register in time?** Call `on` before `start()`.
- **Do two servers run?** Each one knows only its own connections.

## The connection drops

| When | Cause |
| --- | --- |
| After about 30 seconds of quiet | Something between the client and the hub stops the pings, often a proxy with a short timeout |
| After a large message | It was larger than `max_message_size` |
| When the hub sends a lot | The client reads too slowly, and its queue was full. See [Limits](production.md#limits) |

`on_disconnected` gets the cause as a value, for example `TimedOut`, `SlowClient` or
`ProtocolViolation`. Log it.

## Calls wait for each other

The hub runs the calls of one connection one at a time. A long handler holds the next call of that
client. A running stream to the client does not. See [One call at a time](streams.md#one-call-at-a-time).

If a call never ends, look for a circle: the hub waits for the answer of a client, and the client handler
waits for the hub.

## The output of the server is late

On native, `println` into a file or a pipe comes in blocks, so a "Listening" line can arrive much later or at
the end. In a terminal it comes at once. Use a [logger with a sink](../../../pkgs/logging-hosting-async/README.mbt.md)
for a service.
