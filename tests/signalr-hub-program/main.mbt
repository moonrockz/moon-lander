///|
/// The hub server of the SignalR compatibility suite (openspec add-signalr-hubs,
/// group 7), with the console driver on native and the Moonrun driver on wasm.
/// The C# program `tests/signalr-dotnet/Hub` has the same hub.
///
/// The first argument is the address of the hub `/scenarios`. The second is the
/// address of a second server of the same hub with a client timeout of 3 seconds
/// and no Ping in the first minute. The access token of a request is the user ID.
async fn main {
  let args = @env.args()
  guard args.length() == 3 else {
    println("usage: signalr-hub-program <address> <short timeout address>")
    @env.exit(2)
  }
  @hubs_hosting.with_hubs(hubs => {
    let seen : Map[String, Unit] = Map([])
    let lifetime : Ref[@hosting.Lifetime?] = Ref(None)
    let stop = () => {
      if lifetime.val is Some(lifetime) {
        lifetime.stop_application()
      }
    }
    let host = @hosting.builder(@lander_core.AppName::parse("signalr-hub"), [])
      |> @hubs_hosting.hub_service(
        hubs,
        "scenarios",
        @server.BindAddress::parse(args[1]),
        options(
          @signalr.TimeLimit::default_client_timeout(),
          @signalr.TimeLimit::default_keep_alive(),
        ),
        scenario_hub(seen, stop),
      )
      |> @hubs_hosting.hub_service(
        hubs,
        "short-timeout",
        @server.BindAddress::parse(args[2]),
        options(@signalr.TimeLimit::seconds(3), @signalr.TimeLimit::seconds(60)),
        scenario_hub(seen, stop),
      )
      |> @hosting.build(_ => ())
    @driver.run(host, context => {
      lifetime.val = Some(context.lifetime)
      for ;; {
        @async.sleep(60000)
      }
    })
  })
}

///|
fn options(
  client_timeout : @signalr.TimeLimit,
  keep_alive : @signalr.TimeLimit,
) -> @server.ServerOptions raise {
  @server.ServerOptions::new(
    @signalr.EndpointPath::parse("/scenarios"),
    client_timeout~,
    keep_alive~,
    authenticate=credentials => {
      match credentials.token {
        Some(token) =>
          @signalr.Identity::user(
            @signalr.UserId::parse(token.expose()) catch {
              _ => raise @signalr.AuthRejected("not a user ID")
            },
          )
        None => @signalr.Identity::anonymous()
      }
    },
  )
}

///|
fn scenario_hub(seen : Map[String, Unit], stop : () -> Unit) -> @hubs.Hub raise {
  let room = (text : String) => @signalr.GroupName::parse(text)
  @hubs.bind(@contract.contract())
  .on(@contract.add, (_, numbers) => numbers.0 + numbers.1)
  .on(@contract.log, (_, text) => seen[text] = ())
  .on(@contract.was_seen, (_, text) => seen.contains(text))
  .on_stream(@contract.counter, (_, count, emit) => {
    for n in 1..<=count {
      emit(n)
    }
  })
  .on(@contract.sum, (context, first) => {
    let mut total = first
    while context.read_upload(context.uploads()[0], @signalr.int())
          is Some(item) {
      total += item
    }
    total
  })
  .on_stream(@contract.endless, (_, text, emit) => {
    defer {
      seen[text] = ()
    }
    for n = 1; ; n = n + 1 {
      emit(n)
      @async.sleep(10)
    }
  })
  .on(@contract.slow, (_, text) => {
    defer {
      seen[text] = ()
    }
    @async.sleep(60000)
  })
  .on(@contract.join, (context, name) => {
    context.groups().add(context.connection_id(), room(name))
  })
  .on(@contract.to_others, (context, text) => {
    context.clients().others().send(@contract.note, text)
  })
  .on(@contract.to_group, (context, arguments) => {
    context.clients().group(room(arguments.0)).send(@contract.note, arguments.1)
  })
  .on(@contract.to_others_in_group, (context, arguments) => {
    context
    .clients()
    .others_in_group(room(arguments.0))
    .send(@contract.note, arguments.1)
  })
  .on(@contract.to_user, (context, arguments) => {
    context
    .clients()
    .user(@signalr.UserId::parse(arguments.0))
    .send(@contract.note, arguments.1)
  })
  .on(@contract.ask, (context, _) => {
    context.clients().caller().invoke(@contract.confirm, ())
  })
  .on(@contract.echo, (_, sample) => sample)
  .on(@contract.send_sample, (context, sample) => {
    context.clients().caller().send(@contract.receive_sample, sample)
  })
  .on(@contract.shutdown, (_, _) => stop())
  .build()
}
