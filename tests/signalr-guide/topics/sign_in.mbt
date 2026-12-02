///|
/// `user_of` checks a token, for example the signature of a JWT, and gives the
/// user name and the role.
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

///|
pub let user : @signalr.Codec[@signalr.UserId] = @signalr.string().parse(
  @signalr.UserId::parse,
  user => user.to_string(),
)

///|
pub let whisper : @signalr.HubMethod[(@signalr.UserId, String), Unit] = @signalr.HubMethod::call(
  name("whisper"),
  @signalr.args2(user, @signalr.string()),
  @signalr.unit(),
)

///|
pub let shut_room : @signalr.HubMethod[@signalr.GroupName, Unit] = @signalr.HubMethod::call(
  name("shutRoom"),
  @signalr.args1(room),
  @signalr.unit(),
)

///|
pub let whispered : @signalr.ClientMethod[(@signalr.UserId, String)] = @signalr.ClientMethod::new(
  name("whispered"),
  @signalr.args2(user, @signalr.string()),
)

///|
pub fn secure_hub() -> @hubs.Hub raise {
  let contract = @signalr.HubContract::new(@signalr.HubName::parse("secure"))
    .server(whisper)
    .server(shut_room)
    .client(whispered)
    .client(posted)
  @hubs.bind(contract)
  .on(whisper, (context, arguments) => {
    let (to, text) = arguments
    guard context.user_id() is Some(from) else {
      raise @signalr.HubError("sign in first")
    }
    context.clients().user(to).send(whispered, (from, text))
  })
  .on(
    shut_room,
    (context, room) => {
      context.clients().group(room).send(posted, (room, "this room is closed"))
    },
    policy=identity => identity.has_claim("role", "admin"),
  )
  .build()
}
