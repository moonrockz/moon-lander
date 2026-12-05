///|
/// The tasks of the plugins of one program. A host has no place for a task that
/// outlives a hook, so the program runs its host inside `with_plugins` (design
/// HOST-1).
pub struct PluginScope {
  priv group : @async.TaskGroup
}

///|
/// Run `body` with a place for plugins. When `body` ends, each plugin that still
/// runs is released at once; the stop hook of the service called its `stop` before
/// that.
///
/// A cancellation of the calling task does not reach the plugins before `body`
/// ends. The Moonrun driver gives a signal as a cancellation of the root task, and
/// the stop hook needs the running plugin.
pub async fn[X] with_plugins(body : async (PluginScope) -> X) -> X {
  let result : Ref[X?] = Ref(None)
  let opened : @async.Queue[PluginScope] = @async.Queue(kind=Unbounded)
  let finished : @async.Queue[Unit] = @async.Queue(kind=Unbounded)
  @async.with_task_group(outer => {
    outer.spawn_bg(() => {
      @async.protect_from_cancel(() => {
        @async.with_task_group(group => {
          opened.put({ group, })
          finished.get()
          group.return_immediately()
        })
      })
    })
    defer ignore(finished.try_put(()) catch { _ => false })
    result.val = Some(body(opened.get()))
  })
  result.val.unwrap()
}

///|
/// A plugin that runs in a host.
pub struct RunningPlugin {
  priv driver : Driver
}

///|
/// What the plugin says about itself.
pub fn RunningPlugin::description(self : RunningPlugin) -> @plugins.Description {
  self.driver.session.description()
}

///|
/// Whether the host can end a call of this plugin at the call limit.
pub fn RunningPlugin::enforcement(self : RunningPlugin) -> @plugins.Enforcement {
  self.driver.enforcement
}

///|
/// Send an event and wait for its reply. The plugin gets the events in the order of
/// the `send` calls. It raises a `@plugins.SendError` when there is no reply. When
/// the calling task is cancelled before the plugin gets the event, the plugin never
/// gets it.
pub async fn RunningPlugin::send(
  self : RunningPlugin,
  event : @plugins.EventName,
  payload : Bytes,
) -> Bytes {
  let driver = self.driver
  let (session, ticket) = driver.session.send(now(), event, payload)
  let reply : @async.Queue[Result[Bytes, @plugins.SendError]] = @async.Queue(
    kind=Unbounded,
  )
  driver.senders[ticket] = reply
  defer {
    driver.senders.remove(ticket)
    driver.session = driver.session.withdraw(ticket)
  }
  driver.take(session, [])
  match reply.get() {
    Ok(bytes) => bytes
    Err(error) => raise error
  }
}

///|
/// The default time limit of one call.
fn default_call_limit() -> @lander_core.TimeLimit {
  @lander_core.TimeLimit::seconds(5) catch {
    _ => abort("5 seconds is a valid time limit")
  }
}

///|
fn stop_reason(reason : @hosting.StopReason?) -> @plugins.StopReason {
  match reason {
    Some(Completed) => Completed
    Some(Requested) | None => Requested
    Some(Signal(_)) => Signal
    Some(Embedder) => Embedder
    Some(StartFailed(_)) => StartFailed
    Some(Failed(_)) => Failed
  }
}

///|
/// The plugin of a service between its start hook and its stop hook.
priv struct Hosted {
  driver : Driver
  task : @async.Task[Unit]
}

///|
/// Add a plugin to a host as the hosted service `name`.
///
/// The start hook makes the settings bytes with `settings`, connects to the plugin
/// and calls `describe` and `start`. It completes when `start` succeeds, and
/// then `started` gets the running plugin. A failure raises
/// `PluginServiceError`, and the plugin is released.
///
/// When the plugin fails later, the host stops with the exit code 1. The stop hook
/// waits for the call in progress, calls `stop` with the stop reason and releases
/// the plugin. It raises `PluginServiceError` when the plugin failed.
///
/// `call_limit` is the time limit of each call, 5 seconds by default.
/// `RunningPlugin::enforcement` tells if the host can end a call at the limit.
/// `logger` gets the entries of the plugin, the late calls and the failure, with the
/// service name.
pub fn[S] plugin_service(
  builder : @hosting.HostBuilder[S],
  plugins : PluginScope,
  name : &@hosting.IntoServiceName,
  plugin : &@plugins.Plugin,
  settings~ : async (@hosting.Context[S]) -> Bytes = _ => b"",
  call_limit~ : @lander_core.TimeLimit = default_call_limit(),
  logger~ : &@logging.Logger = @logging.null_logger(),
  started~ : (RunningPlugin) -> Unit = _ => (),
) -> @hosting.HostBuilder[S] raise @hosting.HostError {
  let service = name.into_service_name()
  let log = @plugins.PluginLog::new((level, text) => {
    logger.write(level, "{Service}: {Text}", [
      Json::string(service.to_string()),
      Json::string(text),
    ])
  })
  let hosted : Ref[Hosted?] = Ref(None)
  @hosting.service(
    builder,
    service,
    start=context => {
      let settings = settings(context) catch {
        error if @async.is_being_cancelled() => raise error
        @hosting.StopRequested => raise @hosting.StopRequested
        error => raise SettingsFailed(service~, error~)
      }
      // The task puts one result: the driver, or the error after the release.
      let outcome : @async.Queue[Result[Driver, PluginServiceError]] = @async.Queue(
        kind=Unbounded,
      )
      let task = plugins.group.spawn(no_wait=true, allow_failure=true, () => {
        let running : Ref[Driver?] = Ref(None)
        let refused : Ref[@plugins.PluginFailure?] = Ref(None)
        // Each sender gets an error also when this task is cancelled.
        defer (if running.val is Some(driver) {
          let (session, actions) = driver.session.released()
          driver.take(session, actions)
        })
        let connection = try {
          plugin.connect(log, call_limit, transport => {
            match launch(transport, service, logger, call_limit, settings) {
              Refused(failure) => refused.val = Some(failure)
              Started(session) => {
                let driver = {
                  service,
                  logger,
                  enforcement: transport.enforcement(),
                  wake: transport.wake_flag(),
                  stop_host: () => {
                    context.lifetime.stop_application(
                      exit_code=@hosting.ExitCode::failure(),
                    )
                  },
                  changed: @async.Queue(kind=Blocking(1)),
                  senders: Map([]),
                  session,
                }
                running.val = Some(driver)
                outcome.put(Ok(driver))
                driver.run(transport)
              }
            }
          })
          None
        } catch {
          error if @async.is_being_cancelled() => raise error
          error => Some(error)
        }
        // The plugin is released now.
        match (running.val, refused.val) {
          (Some(driver), _) => driver.disconnected(connection)
          (None, Some(failure)) =>
            outcome.put(Err(StartFailed(service~, failure~)))
          (None, None) => {
            let error = connection.unwrap_or(
              Failure::Failure("the plugin gave no transport"),
            )
            outcome.put(Err(ConnectFailed(service~, error~)))
          }
        }
      })
      errdefer {
        // The services before this one stop only after the release.
        task.cancel()
        @async.protect_from_cancel(() => task.wait() catch { _ => () })
      }
      let driver = match outcome.get() {
        Ok(driver) => driver
        Err(error) => raise error
      }
      hosted.val = Some({ driver, task, })
      let description = driver.session.description()
      logger.info("{Service} runs the plugin {Plugin} {Version}", [
        Json::string(service.to_string()),
        Json::string(description.name().to_string()),
        Json::string(description.version().to_string()),
      ])
      started({ driver, })
    },
    stop=context => {
      guard hosted.val is Some({ driver, task, }) else { return }
      hosted.val = None
      // At the end of the shutdown timeout the hook is cancelled, and then the
      // plugin is released without an answer.
      defer task.cancel()
      let (session, actions) = driver.session.stop(
        stop_reason(context.lifetime.stop_reason()),
      )
      driver.take(session, actions)
      task.wait()
      if driver.session.end() is Some(Failed(failure)) {
        raise RunFailed(service~, failure~)
      }
    },
  )
}
