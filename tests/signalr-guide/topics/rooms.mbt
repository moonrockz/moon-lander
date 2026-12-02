///|
pub let room : @signalr.Codec[@signalr.GroupName] = @signalr.string().parse(
  @signalr.GroupName::parse,
  room => room.to_string(),
)

///|
pub let enter_room : @signalr.HubMethod[@signalr.GroupName, Unit] = @signalr.HubMethod::call(
  name("enterRoom"),
  @signalr.args1(room),
  @signalr.unit(),
)

///|
pub let leave_room : @signalr.HubMethod[@signalr.GroupName, Unit] = @signalr.HubMethod::call(
  name("leaveRoom"),
  @signalr.args1(room),
  @signalr.unit(),
)

///|
pub let post : @signalr.HubMethod[(@signalr.GroupName, String), Unit] = @signalr.HubMethod::call(
  name("post"),
  @signalr.args2(room, @signalr.string()),
  @signalr.unit(),
)

///|
pub let posted : @signalr.ClientMethod[(@signalr.GroupName, String)] = @signalr.ClientMethod::new(
  name("posted"),
  @signalr.args2(room, @signalr.string()),
)

///|
pub let confirm : @signalr.ClientCall[String, Bool] = @signalr.ClientCall::new(
  name("confirm"),
  @signalr.args1(@signalr.string()),
  @signalr.bool(),
)

///|
pub fn room_hub() -> @hubs.Hub raise {
  let contract = @signalr.HubContract::new(@signalr.HubName::parse("rooms"))
    .server(enter_room)
    .server(leave_room)
    .server(post)
    .client(posted)
    .client_call(confirm)
  @hubs.bind(contract)
  .on(enter_room, (context, room) => {
    context.groups().add(context.connection_id(), room)
  })
  .on(leave_room, (context, room) => {
    guard context.clients().caller().invoke(confirm, "Leave \{room}?") else {
      raise @signalr.HubError("you stayed")
    }
    context.groups().remove(context.connection_id(), room)
  })
  .on(post, (context, message) => {
    let (room, _) = message
    context.clients().others_in_group(room).send(posted, message)
  })
  .build()
}

///|
/// Post to a room from outside a handler, for example from a timer.
pub async fn announce(hub : @hubs_hosting.HostedHub, text : String) -> Unit {
  let lobby = @signalr.GroupName::parse("lobby")
  hub.clients().group(lobby).send(posted, (lobby, text))
}
