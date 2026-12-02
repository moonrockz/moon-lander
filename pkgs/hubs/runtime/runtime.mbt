///|
/// The state of the groups actor: the pure membership and the open connections.
priv struct Registry {
  mut members : @hubs.Membership
  connections : Map[@signalr.ConnectionId, @server.Connection]
}

///|
/// A hub that runs: its handlers, and the actor that owns its connections,
/// groups and users (design HUB-1). `service` connects it to a server.
pub struct HubRuntime {
  priv hub : @hubs.Hub
  priv registry : @actors.ServiceRef[Registry]
}

///|
/// Start the groups actor of `hub` in `scope`. Stop the server before the scope
/// ends.
pub fn HubRuntime::start(
  scope : @actors.Scope,
  hub : @hubs.Hub,
) -> HubRuntime raise @actors.ActorError {
  let registry : Registry = {
    members: @hubs.Membership::empty(),
    connections: Map([]),
  }
  { hub, registry: scope.create(registry), }
}

///|
/// Put a call into the outgoing queue of each connection of `target`. A full
/// queue ends only its own connection.
fn Registry::send(
  self : Registry,
  target : @hubs.Target,
  method_ : @signalr.MethodName,
  arguments : Array[@signalr.HubValue],
) -> Unit {
  for id in self.members.resolve(target) {
    if self.connections.get(id) is Some(connection) {
      connection.send(method_, arguments)
    }
  }
}

///|
/// The operations of a hub context. `uploads` gives the items of the upload
/// streams of one call.
fn HubRuntime::backend(
  self : HubRuntime,
  uploads : async (@signalr.StreamId) -> @signalr.HubValue?,
) -> @hubs.Backend {
  let registry = self.registry
  @hubs.Backend::new(
    send=(target, method_, arguments) => {
      registry.tell(state => state.send(target, method_, arguments))
    },
    invoke=(id, method_, arguments) => {
      // The actor does not wait for the client, so one client never blocks the
      // sends to the others.
      guard registry.ask(state => state.connections.get(id)) is Some(connection) else {
        raise @hubs.ClientCallError::Disconnected(id)
      }
      connection.invoke(method_, arguments) catch {
        @server.ConnectionLost(id) =>
          raise @hubs.ClientCallError::Disconnected(id)
        error => raise error
      }
    },
    join=(id, group) => {
      registry.ask(state => state.members = state.members.join(id, group))
    },
    leave=(id, group) => {
      registry.ask(state => state.members = state.members.leave(id, group))
    },
    read_upload=uploads,
  )
}

///|
/// The clients of the hub, for sends from outside a hub method.
pub fn HubRuntime::clients(self : HubRuntime) -> @hubs.Clients {
  @hubs.Clients::new(self.backend(_ => None))
}

///|
/// The groups of the hub, for changes from outside a hub method.
pub fn HubRuntime::groups(self : HubRuntime) -> @hubs.GroupManager {
  @hubs.GroupManager::new(self.backend(_ => None))
}

///|
/// The number of open connections.
pub async fn HubRuntime::connection_count(self : HubRuntime) -> Int32 {
  self.registry.ask(state => state.members.connection_count())
}

///|
fn HubRuntime::context(
  self : HubRuntime,
  connection : @server.Connection,
  uploads~ : ReadOnlyArray[@signalr.StreamId] = ReadOnlyArray::from_array([]),
) -> @hubs.HubContext {
  @hubs.HubContext::new(
    connection.connection_id(),
    connection.identity(),
    self.backend(stream => connection.read_upload(stream)),
    uploads~,
  )
}

///|
/// Remove a connection that ended from the registry. An ended registry has no
/// connection.
async fn HubRuntime::forget(
  self : HubRuntime,
  connection : @server.Connection,
) -> Unit {
  let id = connection.connection_id()
  self.registry.ask(state => {
    state.members = state.members.disconnect(id)
    state.connections.remove(id)
  }) catch {
    _ => ()
  }
}

///|
/// The service that a `Server` runs for this hub.
pub fn HubRuntime::service(self : HubRuntime) -> @server.HubService {
  @server.HubService::new(
    self.hub.contract(),
    invoke=(connection, call) => {
      self.hub.invoke(self.context(connection, uploads=call.stream_ids), call)
    },
    stream=(connection, call, emit) => {
      self.hub.stream(
        self.context(connection, uploads=call.stream_ids),
        call,
        emit,
      )
    },
    connected=connection => {
      let id = connection.connection_id()
      let user = connection.identity().user_id()
      let accepted = Ref(false)
      // The server runs no disconnect handler for a connection that the connect
      // handler refused or that ended before it completed.
      defer (if !accepted.val {
        @async.protect_from_cancel(() => self.forget(connection))
      })
      self.registry.ask(state => {
        state.members = state.members.connect(id, user)
        state.connections[id] = connection
      })
      self.hub.connected(self.context(connection))
      accepted.val = true
    },
    disconnected=(connection, cause) => {
      // The connection is still in its groups here, as in ASP.NET Core.
      self.hub.disconnected(self.context(connection), cause) catch {
        _ => ()
      }
      self.forget(connection)
    },
  )
}
