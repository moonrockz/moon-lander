///|
fn chat_hub() -> @hubs.Hub raise {
  @hubs.bind(@contract.contract())
  .on(@contract.send_message, (context, message) => {
    context.clients().all().send(@contract.receive_message, message)
  })
  .build()
}

///|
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
