///|
/// The plugin of one hosted service while it runs. The session holds the rules, and
/// the driver task makes the calls. All other code only changes the session and
/// wakes that task, so the plugin gets one call at a time.
priv struct Driver {
  service : @hosting.ServiceName
  logger : &@logging.Logger
  enforcement : @plugins.Enforcement
  /// The wake requests of the plugin from its own threads, when it can make them.
  wake : @plugins.WakeFlag?
  stop_host : () -> Unit
  /// Tells the driver task that the session changed. It has one place, because the
  /// task reads the complete session after each item. `try_put` does nothing when an
  /// item already waits.
  changed : @async.Queue[Unit]
  /// The senders that wait for a reply.
  senders : Map[
    @plugins.Ticket,
    @async.Queue[Result[Bytes, @plugins.SendError]],
  ]
  mut session : @plugins.Session
}

///|
fn now() -> @plugins.Instant {
  @plugins.Instant::millis(@async.now())
}

///|
/// Take the new session, perform its actions and wake the driver task.
fn Driver::take(
  self : Driver,
  session : @plugins.Session,
  actions : Array[@plugins.Action],
) -> Unit {
  self.session = session
  for action in actions {
    match action {
      Answer(ticket, reply) => self.reply(ticket, Ok(reply))
      Refuse(ticket, error) => self.reply(ticket, Err(error))
      Warn(late) => log_late(self.logger, self.service, late)
      Fail(failure) => {
        self.logger.error("{Service} failed: {Reason}", [
          Json::string(self.service.to_string()),
          Json::string(failure.message()),
        ])
        (self.stop_host)()
      }
    }
  }
  ignore(self.changed.try_put(()) catch { _ => false })
}

///|
fn Driver::reply(
  self : Driver,
  ticket : @plugins.Ticket,
  reply : Result[Bytes, @plugins.SendError],
) -> Unit {
  // A cancelled sender is not in the map.
  if self.senders.get(ticket) is Some(sender) {
    ignore(sender.try_put(reply) catch { _ => false })
  }
}

///|
/// How often the driver takes the wake flag while no call runs. A plugin gets its
/// tick within 100 ms of a request.
let wake_poll : Int64 = 50

///|
/// The time in milliseconds that the driver waits for a change, or `None` for no time
/// limit. `until_due` is the time to the next call of the session, and `has_wake` tells
/// whether the transport has a wake flag; then the wait is at most `wake_poll`.
fn wait_time(until_due : Int64?, has_wake : Bool) -> Int64? {
  match (until_due, has_wake) {
    (None, false) => None
    (None, true) => Some(wake_poll)
    (Some(until_due), false) => Some(until_due)
    (Some(until_due), true) => Some(until_due.min(wake_poll))
  }
}

///|
/// Take the wake flag, and give the session a tick when the plugin asked for one.
fn Driver::take_wake(self : Driver) -> Unit {
  if self.wake is Some(flag) && flag.take() {
    self.session = self.session.wake(now())
  }
}

///|
/// Make the calls of the session until it ends.
async fn Driver::run(self : Driver, transport : &@plugins.Transport) -> Unit {
  while self.session.end() is None {
    self.take_wake()
    let (session, call) = self.session.next_call(now())
    self.session = session
    if call is Some(request) {
      let (session, actions) = match make_call(transport, request) {
        Answered(response) => self.session.answered(now(), response)
        Broken(fault) => self.session.broken(fault)
      }
      self.take(session, actions)
      continue
    }
    // The wait ends at the due time, at a change, or at the next look at the wake
    // flag. The queue only says that something changed, so a lost item has no
    // effect: the loop reads the session again.
    let until_due = self.session
      .next_time()
      .map(due => due.to_millis() - now().to_millis())
    match wait_time(until_due, self.wake is Some(_)) {
      None => self.changed.get()
      Some(wait) =>
        if wait > 0 {
          ignore(
            @async.with_timeout_opt(wait.to_int(), () => self.changed.get()),
          )
        }
    }
  }
}

///|
/// The connection ended with `error`, or normally. This is a failure of the plugin
/// when the session did not end before.
fn Driver::disconnected(self : Driver, error : Error?) -> Unit {
  let reason = match error {
    Some(error) => error.to_string()
    None => "the plugin closed the connection"
  }
  if self.session.end() is None {
    let (session, actions) = self.session.broken(Lost(reason))
    self.take(session, actions)
  } else if error is Some(_) {
    self.logger.warn("{Service} did not release its plugin: {Reason}", [
      Json::string(self.service.to_string()),
      Json::string(reason),
    ])
  }
}

///|
/// The end of one call.
priv enum CallEnd {
  Answered(@plugins.Response)
  Broken(@plugins.TransportFault)
}

///|
/// Make one call. An error of the transport becomes a fault, but a cancellation of
/// the task stays a cancellation.
async fn make_call(
  transport : &@plugins.Transport,
  request : @plugins.Request,
) -> CallEnd {
  Answered(transport.call(request.operation(), request.encode())) catch {
    error if @async.is_being_cancelled() => raise error
    @plugins.TransportFault::Trapped(text) => Broken(Trapped(text))
    @plugins.TransportFault::LimitReached(limit) => Broken(LimitReached(limit))
    @plugins.TransportFault::MemoryLimitReached => Broken(MemoryLimitReached)
    @plugins.TransportFault::Denied(function~) => Broken(Denied(function~))
    @plugins.TransportFault::Lost(reason) => Broken(Lost(reason))
    error => Broken(Lost(error.to_string()))
  }
}

///|
/// The end of the start of a plugin.
priv enum LaunchEnd {
  Started(@plugins.Session)
  Refused(@plugins.PluginFailure)
}

///|
/// Call `describe` and `start`.
async fn launch(
  transport : &@plugins.Transport,
  service : @hosting.ServiceName,
  logger : &@logging.Logger,
  limit : @lander_core.TimeLimit,
  settings : Bytes,
) -> LaunchEnd {
  let warn = (late : @plugins.LateCall?) => {
    if late is Some(late) {
      log_late(logger, service, late)
    }
  }
  let (first, describe) = @plugins.Launch::new(
    now(),
    { limit, enforcement: transport.enforcement(), },
    settings,
  )
  let mut launch = first
  let mut request = describe
  while true {
    let response = match make_call(transport, request) {
      Answered(response) => response
      Broken(fault) => return Refused(launch.broken(fault))
    }
    match launch.answered(now(), response) {
      Call(next, next_request, late) => {
        warn(late)
        launch = next
        request = next_request
      }
      Started(session, late) => {
        warn(late)
        return Started(session)
      }
      Refused(failure, late) => {
        warn(late)
        return Refused(failure)
      }
    }
  } nobreak {
    abort("the loop has no other end")
  }
}

///|
fn log_late(
  logger : &@logging.Logger,
  service : @hosting.ServiceName,
  late : @plugins.LateCall,
) -> Unit {
  logger.warn(
    "{Service} needed {Elapsed} ms for the plugin operation {Operation}, and its limit of {Limit} ms cannot be enforced",
    [
      Json::string(service.to_string()),
      Json::number(late.elapsed.to_millis().to_double()),
      Json::string(late.operation.to_string()),
      Json::number(late.limit.to_millis().to_double()),
    ],
  )
}
