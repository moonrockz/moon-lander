///|
/// The hub URL: `globalThis.SIGNALR_HUB` in a browser page, else the first
/// program argument in Node.js and Bun.
extern "js" fn hub_url() -> String =
  #|() => globalThis.SIGNALR_HUB ?? globalThis.process?.argv[2]

///|
/// The access token: `globalThis.SIGNALR_TOKEN` in a browser page, else the
/// second program argument, or an empty text for none.
extern "js" fn token_text() -> String =
  #|() => globalThis.SIGNALR_TOKEN ?? globalThis.process?.argv[3] ?? ""

///|
/// Write the result for the test host and as a console line.
extern "js" fn report(text : String) -> Unit =
  #|(text) => { globalThis.SIGNALR_RESULT = text; console.log(text); }

///|
/// One program source for a browser, Node.js and Bun (openspec add-signalr-hubs,
/// task 4.4). It calls the hub `calc` of `tests/signalr-calc-server` and
/// writes `ok` with the results, or `failed` with the error.
async fn main {
  let add : @signalr.HubMethod[(Int32, Int32), Int32] = @signalr.HubMethod::call(
    @signalr.MethodName::parse("add"),
    @signalr.args2(@signalr.int(), @signalr.int()),
    @signalr.int(),
  )
  let counter : @signalr.HubMethod[Int32, Int32] = @signalr.HubMethod::stream(
    @signalr.MethodName::parse("counter"),
    @signalr.args1(@signalr.int()),
    @signalr.int(),
  )
  let token = token_text()
  let options = if token.is_empty() {
    @client.ClientOptions::new()
  } else {
    @client.ClientOptions::new(access_token=() => {
      Some(@signalr.AccessToken::parse(token))
    })
  }
  @client.connect(@client.HubUrl::parse(hub_url()), options~, connection => {
    let sum = connection.invoke(add, (2, 3))
    let items = []
    connection.stream(counter, 3, item => items.push(item))
    report(
      "ok sum=\{sum} items=[\{items.map(item => item.to_string()).join(", ")}]",
    )
  }) catch {
    @client.ClientError::TransportFailed(text) =>
      report("failed transport: \{text}")
    error => report("failed \{error}")
  }
}
