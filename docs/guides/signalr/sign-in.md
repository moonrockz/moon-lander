---
title: Sign-in
summary: Read a token, give each connection a user, and refuse the calls that a user may not make.
order: 7
---
# Sign-in

Without sign-in, each connection is anonymous. With it, the hub knows the user of each call, and
`clients().user(...)` works.

```mermaid
sequenceDiagram
  participant App as Your login page
  participant Client
  participant Hub
  Client->>App: name and password
  App-->>Client: token
  Client->>Hub: connect with the token
  Hub-->>Client: connected as ana, or 401
```

The hub has no login page. Your application gives the token, and the hub checks it.

## Check the token

Give `ServerOptions` an `authenticate` function. It returns an `Identity`, or it raises
`AuthRejected`, and the client gets the status 401.

```moonbit notest
pub fn secure_options(
  user_of : async (String) -> (String, String)?,
) -> @server.ServerOptions raise {
  @server.ServerOptions::new(@signalr.EndpointPath::parse("/chat"), authenticate=credentials => {
    guard credentials.token is Some(token) else {
      raise @signalr.AuthRejected("no token")
    }
    guard user_of(token.expose()) is Some((user, role)) else {
      raise @signalr.AuthRejected("unknown token")
    }
    @signalr.Identity::user(@signalr.UserId::parse(user), claims=[
      ("role", role),
    ])
  })
}
```

`user_of` is yours. It checks the signature and the end date of a JWT, or it reads a session table,
and gives the user name and the role. The reason text of `AuthRejected` goes to your log, not to the
client.

To let anonymous people in, return `Identity::anonymous()` when there is no token.

## Send the token

| Client | Code |
| --- | --- |
| JavaScript | `.withUrl("/chat", { accessTokenFactory: () => token })` |
| .NET | `.WithUrl(url, options => options.AccessTokenProvider = () => Task.FromResult<string?>(token))` |
| MoonBit | `ClientOptions::new(access_token=...)`, as below |

```moonbit notest
  let options = @client.ClientOptions::new(access_token=() => {
    Some(@signalr.AccessToken::parse(token))
  })
  let url = @client.HubUrl::parse("http://127.0.0.1:5080/chat")
  @client.connect(url, options~, connection => {
```

Each client calls its function again for a new connection, so return a fresh token there.

> [!WARNING]
> A browser cannot put a header on a WebSocket. The JavaScript client sends the token in the URL,
> as `access_token`. Use TLS, use tokens with a short life, and keep that value out of the log of
> your proxy. The [production guide](production.md#tls-and-one-origin) shows how.

## Use the user

The codec `user` reads the receiver as a `UserId`, so a name that is not valid never reaches the
handler:

```moonbit notest
pub let user : @signalr.Codec[@signalr.UserId] = @signalr.string().parse(
  @signalr.UserId::parse,
  user => user.to_string(),
)

pub let whisper : @signalr.HubMethod[(@signalr.UserId, String), Unit] = @signalr.HubMethod::call(
  name("whisper"),
  @signalr.args2(user, @signalr.string()),
  @signalr.unit(),
)
```

```moonbit notest
  .on(whisper, (context, arguments) => {
    let (to, text) = arguments
    guard context.user_id() is Some(from) else {
      raise @signalr.HubError("sign in first")
    }
    context.clients().user(to).send(whispered, (from, text))
  })
```

Take the sender from `context.user_id()` and never from an argument. A client can write any name
into an argument.

## Refuse a call

A method can have a `policy`. It looks at the identity and says yes or no:

```moonbit notest
  .on(
    shut_room,
    (context, room) => {
      context.clients().group(room).send(posted, (room, "this room is closed"))
    },
    policy=identity => identity.has_claim("role", "admin"),
  )
```

When the policy says no, the handler does not run, the caller gets an error and the connection stays
open:

```text
Failed to invoke 'shutRoom' because the call is not authorized
```

For a rule about the whole hub, give `authorize` to `ServerOptions`. A refused client gets the status
403 and no connection.

| Check | Place | Client gets |
| --- | --- | --- |
| Does the request come from my site? | `admit`, see [A web page](clients.md#serve-the-page-from-the-hub-server) | 403 |
| Is the token good? | `authenticate` | 401 |
| May this user use the hub? | `authorize` | 403 |
| May this user call this method? | `policy` in `on` | An error for that call |
| May this user enter this room? | Your handler, with `raise HubError("...")` | Your text |

## A token that expires

The hub checks the token when a client connects. A connection that is open stays open after the token
expires. When you must end it at once, keep the connections short or check the user in your handlers.

## Next steps

[Protect a SignalR hub](../authorization/signalr.md) shows how to check
the project after decoding a call and stop a stream when access expires.
