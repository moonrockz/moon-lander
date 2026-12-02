///|
/// The test program of `mise run check:moonrun-host`. The first argument names
/// the scenario; the other arguments go to the host. The program writes one line
/// for each hook, `ready` when the command waits, and the stop reason and the
/// selected exit code in the completion callback.
///
/// - `wait`: the command waits until a signal stops it. The stop hook of `b`
///   waits 50 ms, so a second signal can arrive during the stop phase.
/// - `complete`: the command waits 10 ms and returns.
/// - `timeout`: the shutdown timeout is 100 ms, the command returns, and the
///   stop hook of `b` waits 10 seconds.
/// - `timeout-wait`: as `timeout`, but the command waits until a signal.
async fn main {
  let args = @env.args()
  let scenario = args.get(1).unwrap_or("wait")
  let host_args = if args.length() > 2 { args[2:].to_owned() } else { [] }
  let host = test_host(scenario, host_args) catch {
    error => abort("the test host builds: \{error}")
  }
  @hosting_moonrun.run(
    host,
    _ => {
      match scenario {
        "complete" => @async.sleep(10)
        "timeout" => ()
        _ => {
          println("ready")
          @async.sleep(60000)
          println("command must be cancelled")
        }
      }
      println("command.end")
    },
    completed=(outcome, code) => {
      println("reason=" + reason_text(outcome.stop_reason()))
      println("code=\{code.to_int()}")
    },
  )
}

///|
fn test_host(
  scenario : String,
  args : Array[String],
) -> @hosting.Host[Unit] raise {
  let slow_stop = scenario.has_prefix("timeout")
  @hosting.builder(@lander_core.AppName::parse("moonrun-host"), args)
  |> @hosting.shutdown_timeout(@lander_core.TimeLimit::millis(100))
  |> @hosting.service("a", start=_ => println("hook=a.start"), stop=_ => {
    println("hook=a.stop")
  })
  |> @hosting.service(
    "b",
    start=_ => {
      // A start hook can wait under the Moonrun driver.
      @async.sleep(5)
      println("hook=b.start")
    },
    stop=_ => {
      println("hook=b.stop.begin")
      @async.sleep(if slow_stop { 10000 } else { 50 })
      println("hook=b.stop.end")
    },
  )
  |> @hosting.build(_ => ())
}

///|
fn reason_text(reason : @hosting.StopReason) -> String {
  match reason {
    Completed => "Completed"
    Requested => "Requested"
    Signal(Interrupt) => "Signal(Interrupt)"
    Signal(Terminate) => "Signal(Terminate)"
    Signal(Quit) => "Signal(Quit)"
    Signal(Unidentified) => "Signal(Unidentified)"
    Embedder => "Embedder"
    StartFailed(_) => "StartFailed"
    Failed(_) => "Failed"
  }
}
