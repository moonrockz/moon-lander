---
title: Build a chat
summary: Write a hub in MoonBit, start it, and talk to it from a browser and a MoonBit program.
order: 2
---
# Build a chat

You build a chat in five steps. At the end, two browser windows and a MoonBit program
talk to each other.

```text
chat/
  contract/      the methods and their types, shared
  chat-server/   the hub
  web/           the browser page
  chat-client/   the MoonBit client
```

## 1. Make the project

```shell
moon new chat --user acme
cd chat
moon add moonrockz/signalr
moon add moonrockz/moon-lander-core
moon add moonrockz/moon-lander-hosting
moon add moonrockz/moon-lander-hubs
mkdir contract chat-server chat-client web
```

Replace `acme` with your name on mooncakes.io.

## 2. Write the contract

The contract names each method one time, with its types. Clients call `sendMessage`.
The hub calls `receiveMessage` on the clients.

`contract/moon.pkg`:

```text
import {
  "moonrockz/signalr",
}
```

`contract/contract.mbt`:

```moonbit notest
fn name(text : String) -> @signalr.MethodName {
  @signalr.MethodName::parse(text) catch {
    _ => abort("not a method name: \{text}")
  }
}

pub let send_message : @signalr.HubMethod[(String, String), Unit] = @signalr.HubMethod::call(
  name("sendMessage"),
  @signalr.args2(@signalr.string(), @signalr.string()),
  @signalr.unit(),
)

pub let receive_message : @signalr.ClientMethod[(String, String)] = @signalr.ClientMethod::new(
  name("receiveMessage"),
  @signalr.args2(@signalr.string(), @signalr.string()),
)

pub fn contract() -> @signalr.HubContract raise {
  @signalr.HubContract::new(@signalr.HubName::parse("chat"))
  .server(send_message)
  .client(receive_message)
}
```

`args2` says that the method has two arguments, both text. `unit()` says that it has
no result.

## 3. Write the server

`chat-server/moon.pkg`:

```text
import {
  "acme/chat/contract",
  "moonrockz/moon-lander-core" @lander_core,
  "moonrockz/moon-lander-hosting" @hosting,
  "moonrockz/moon-lander-hosting/console" @driver,
  "moonrockz/moon-lander-hubs" @hubs,
  "moonrockz/moon-lander-hubs/hosting" @hubs_hosting,
  "moonrockz/signalr",
  "moonrockz/signalr/server",
  "moonbitlang/core/async",
}

supported_targets = "native"

pkgtype(kind: "executable")
```

`chat-server/main.mbt` starts with the hub. Its one handler gets the typed
arguments and sends them to all clients:

```moonbit notest
fn chat_hub() -> @hubs.Hub raise {
  @hubs.bind(@contract.contract())
  .on(@contract.send_message, (context, message) => {
    context.clients().all().send(@contract.receive_message, message)
  })
  .build()
}
```

Then comes the program. It puts the hub into a host, which stops it cleanly when you
press Ctrl-C:

```moonbit notest
async fn main {
  @hubs_hosting.with_hubs(scope => {
    let host = @hosting.builder(@lander_core.AppName::parse("chat"), [])
      |> @hubs_hosting.hub_service(
        scope,
        "chat-hub",
        @server.BindAddress::parse("127.0.0.1:5080"),
        @server.ServerOptions::new(@signalr.EndpointPath::parse("/chat")),
        chat_hub(),
        started=hub => println("Listening on http://\{hub.address()}/chat"),
      )
      |> @hosting.build(_ => ())
    @driver.run(host, _ => {
      for ;; {
        @async.sleep(60000)
      }
    })
  })
}
```

Start it and leave it open:

```shell
moon run --target native chat-server
```

```text
Listening on http://127.0.0.1:5080/chat
```

## 4. Open it in a browser

Save this as `web/index.html`. It uses the stock `@microsoft/signalr` client.

```html
<!doctype html>
<html lang="en">
  <meta charset="utf-8" />
  <title>Chat</title>
  <form id="form">
    <input id="user" value="ana" aria-label="Name" />
    <input id="text" placeholder="Message" aria-label="Message" />
    <button>Send</button>
  </form>
  <ul id="messages"></ul>
  <script src="https://cdn.jsdelivr.net/npm/@microsoft/signalr@10.0.11/dist/browser/signalr.min.js"></script>
  <script>
    const connection = new signalR.HubConnectionBuilder()
      .withUrl("http://127.0.0.1:5080/chat", {
        skipNegotiation: true,
        transport: signalR.HttpTransportType.WebSockets,
      })
      .withAutomaticReconnect()
      .build();

    connection.on("receiveMessage", (user, text) => {
      const item = document.createElement("li");
      item.textContent = `${user}: ${text}`;
      document.getElementById("messages").append(item);
    });

    document.getElementById("form").addEventListener("submit", async (event) => {
      event.preventDefault();
      const text = document.getElementById("text");
      await connection.invoke("sendMessage", document.getElementById("user").value, text.value);
      text.value = "";
    });

    connection.start().catch((error) => console.error(error));
  </script>
</html>
```

Open the file in two browser windows and send a message. It appears in both.

> [!NOTE]
> `skipNegotiation` is necessary here because the page and the hub have different
> origins. [Connect a client](clients.md#a-web-page) explains the two choices.

## 5. Join from MoonBit

The MoonBit client uses the same contract, so a wrong argument type is a compile error.

`chat-client/moon.pkg`:

```text
import {
  "acme/chat/contract",
  "moonrockz/signalr/client",
  "moonbitlang/core/async",
}

supported_targets = "native+js"

pkgtype(kind: "executable")
```

`chat-client/main.mbt`:

```moonbit notest
async fn main {
  let url = @client.HubUrl::parse("http://127.0.0.1:5080/chat")
  @client.connect(url, connection => {
    connection.on(@contract.receive_message, message => {
      let (user, text) = message
      println("\{user}: \{text}")
    })
    connection.invoke(@contract.send_message, ("moon", "hi from MoonBit"))
    // Stay for a minute to see what the others write.
    @async.sleep(60000)
  })
}
```

Run it in a second terminal:

```shell
moon run --target native chat-client
```

```text
moon: hi from MoonBit
```

The browser windows show the same line. Write in a browser, and the terminal shows it.

## Next

- Give each conversation its own room: [Rooms and users](rooms-and-users.md).
- Take the name from a token and not from a text field: [Sign-in](sign-in.md).
- The full program is in
  [`tests/signalr-guide`](../../../tests/signalr-guide/chat-server/main.mbt).
