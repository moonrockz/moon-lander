///|
/// A hub server did not start. The host gives this error as the reason of the
/// failed start.
#derive(Debug)
pub suberror HubStartError {
  /// The service `service` cannot bind `address`.
  BindFailed(
    service~ : @hosting.ServiceName,
    address~ : String,
    detail~ : String,
  )
}

///|
pub extend HubStartError with @debug.Debug::{to_repr}

///|
/// Text for people that describes the fault.
pub fn HubStartError::message(self : HubStartError) -> String {
  let BindFailed(service~, address~, detail~) = self
  "The hub service '\{service}' cannot bind the address \{address}: \{detail}"
}

///|
pub impl Show for HubStartError with fn output(self, logger) {
  logger.write_string(self.message())
}

///|
pub extend HubStartError with Show::{output, to_string}

///|
/// The tasks and the actors of the hub servers of one program. A host has no
/// place for a task that outlives a hook, so the program runs its host inside
/// `with_hubs` (design HUB-3).
pub struct HubScope {
  priv group : @async.TaskGroup
  priv scope : @actors.Scope
}

///|
/// Run `body` with a place for hub servers. When `body` ends, each server that
/// still runs is ended at once; the stop hook of the service did the graceful
/// drain before that.
///
/// A cancellation of the calling task does not reach the servers before `body`
/// ends. The Moonrun driver gives a signal as a cancellation of the root task, and
/// the stop hook needs the running server for the drain.
pub async fn[X] with_hubs(body : async (HubScope) -> X) -> X {
  let result : Ref[X?] = Ref(None)
  let opened : @async.Queue[HubScope] = @async.Queue(kind=Unbounded)
  let finished : @async.Queue[Unit] = @async.Queue(kind=Unbounded)
  @async.with_task_group(outer => {
    outer.spawn_bg(() => {
      @async.protect_from_cancel(() => {
        @actors.scope(scope => {
          @async.with_task_group(group => {
            opened.put({ group, scope, })
            finished.get()
            group.return_immediately()
          })
        })
      })
    })
    defer ignore(finished.try_put(()) catch { _ => false })
    result.val = Some(body(opened.get()))
  })
  result.val.unwrap()
}

///|
/// A hub server that runs in a host.
pub struct HostedHub {
  priv runtime : @hub_runtime.HubRuntime
  priv server : @server.Server
}

///|
/// The bound address. For port 0 it holds the port that the platform chose.
pub fn HostedHub::address(self : HostedHub) -> String {
  self.server.address()
}

///|
/// The clients of the hub, for sends from the command or another service.
pub fn HostedHub::clients(self : HostedHub) -> @hubs.Clients {
  self.runtime.clients()
}

///|
/// The groups of the hub.
pub fn HostedHub::groups(self : HostedHub) -> @hubs.GroupManager {
  self.runtime.groups()
}

///|
/// Write one server event to a logger. The texts hold no token.
fn log_event(
  logger : &@logging.Logger,
  service : @hosting.ServiceName,
  event : @server.ServerEvent,
) -> Unit {
  match event {
    Replied(method_~, target~, status~) =>
      logger.debug("{Service} {Method} {Target} gave {Status}", [
        Json::string(service.to_string()),
        Json::string(method_),
        Json::string(target),
        Json::number(status.to_double()),
      ])
    AcceptFailed(reason) =>
      logger.warn("{Service} cannot accept a connection: {Reason}", [
        Json::string(service.to_string()),
        Json::string(reason),
      ])
    Refused(target~, reason~) =>
      logger.warn("{Service} refused {Target}: {Reason}", [
        Json::string(service.to_string()),
        Json::string(target),
        Json::string(reason),
      ])
  }
}

///|
/// Add a hub server to a host. The start hook binds `address` and starts the
/// server; a bind failure raises `HubStartError` with the service name and the
/// address. When the server fails later, the host stops with the exit code 1. The stop hook runs the
/// graceful drain: it waits for the open calls until `drain_limit`, and for
/// not more than the shutdown timeout of the host. `started` gets the running
/// hub. `logger` gets the replies and the refusals of the server.
pub fn[S] hub_service(
  builder : @hosting.HostBuilder[S],
  hubs : HubScope,
  name : &@hosting.IntoServiceName,
  address : @server.BindAddress,
  options : @server.ServerOptions,
  hub : @hubs.Hub,
  drain_limit~ : @signalr.TimeLimit = @signalr.TimeLimit::default_drain(),
  logger? : &@logging.Logger,
  started~ : (HostedHub) -> Unit = _ => (),
) -> @hosting.HostBuilder[S] raise @hosting.HostError {
  let service = name.into_service_name()
  let options = match logger {
    Some(logger) =>
      options.with_listener(event => log_event(logger, service, event))
    None => options
  }
  let running : Ref[HostedHub?] = Ref(None)
  @hosting.service(
    builder,
    service,
    start=context => {
      let runtime = @hub_runtime.HubRuntime::start(hubs.scope, hub)
      let server = @server.Server::bind(address, options, runtime.service()) catch {
        @server.ServerError::BindFailed(address~, detail~) =>
          raise BindFailed(service~, address~, detail~)
        error => raise error
      }
      let hosted = { runtime, server, }
      running.val = Some(hosted)
      hubs.group.spawn_bg(no_wait=true, () => {
        server.run() catch {
          error =>
            // After the stop hook, the scope cancels the server.
            if running.val is Some(_) {
              if logger is Some(logger) {
                logger.error(
                  "{Service} failed",
                  [Json::string(service.to_string())],
                  error~,
                )
              }
              context.lifetime.stop_application(
                exit_code=@hosting.ExitCode::failure(),
              )
            }
        }
      })
      if logger is Some(logger) {
        logger.info("{Service} listens on {Address}", [
          Json::string(service.to_string()),
          Json::string(server.address()),
        ])
      }
      started(hosted)
    },
    stop=_ => {
      guard running.val is Some(hosted) else { return }
      running.val = None
      let report = hosted.server.stop(drain_limit~)
      if logger is Some(logger) {
        logger.info(
          "{Service} stopped with {Connections} connections and {Cancelled} cancelled calls",
          [
            Json::string(service.to_string()),
            Json::number(report.connections.to_double()),
            Json::number(report.cancelled.to_double()),
          ],
        )
      }
    },
  )
}
