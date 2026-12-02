///|
/// A step that the Moonrun driver runs after the host run and its failure
/// reports, before the process ends. It gets the exit code that the driver
/// selected and gives the exit code to use. The driver runs it one time,
/// protected from cancellation, also after a configuration or start failure, a
/// shutdown timeout and a signal stop. When it raises, a selected code 0
/// becomes 1 and any other code stays. It has the same type as the
/// `Finalizer` of the console driver.
pub type Finalizer = async (@hosting.ExitCode) -> @hosting.ExitCode

///|
/// Report one returned host outcome after failure reports and finalization,
/// before the process ends. The driver runs it one time, protected from
/// cancellation. When it raises, a selected code 0 becomes 1 and any other code
/// stays. It has the same type as the `Completion` of the console driver.
pub type Completion = async (@hosting.RunOutcome, @hosting.ExitCode) -> Unit

///|
/// How the driver ends the process after the run.
priv enum Termination {
  /// End the process with this exit code through WASI `proc_exit`.
  Exit(@hosting.ExitCode)
  /// Return from `main`. The runtime then ends the process by the signal that
  /// cancelled the event loop.
  BySignal
}

///|
/// True after a signal cancelled the event loop. On wasm, `moonbitlang/core/async`
/// gives a signal only as the cancellation of the root task, so the driver
/// reads the cancellation state of its own task, outside a protected block.
fn signalled() -> Bool {
  @async.is_being_cancelled()
}

///|
/// Run `step` protected from cancellation and give its code. When it raises, a
/// selected code 0 becomes 1 and any other code stays.
async fn run_protected(
  selected : @hosting.ExitCode,
  step : async () -> @hosting.ExitCode,
) -> @hosting.ExitCode {
  @async.protect_from_cancel(() => {
    step() catch {
      _ =>
        if selected == @hosting.ExitCode::success() {
          @hosting.ExitCode::failure()
        } else {
          selected
        }
    }
  })
}

///|
/// The code of a signal stop, or `code` when no signal arrived.
fn with_late_signal(code : @hosting.ExitCode) -> @hosting.ExitCode {
  if signalled() {
    @hosting.SignalKind::Unidentified.exit_code()
  } else {
    code
  }
}

///|
/// Run the host, its finalizer and its completion callback, and give how the
/// process ends. It does not end the process, so a test can run it.
async fn[S] drive(
  host : @hosting.Host[S],
  command : @hosting.Hook[S],
  finalize : Finalizer?,
  completed : Completion?,
) -> Termination {
  let outcome = @hosting.run(host, command, cancellation=AsUnidentifiedSignal)
  let selected = with_late_signal(outcome.exit_code())
  let finalized = match finalize {
    Some(step) =>
      with_late_signal(run_protected(selected, () => step(selected)))
    None => selected
  }
  let code = match completed {
    Some(report) =>
      with_late_signal(
        run_protected(finalized, () => {
          report(outcome, finalized)
          finalized
        }),
      )
    None => finalized
  }
  if signalled() {
    BySignal
  } else {
    Exit(code)
  }
}

///|
/// Run the host on wasm under Moonrun or `moonx`, on the `moonbitlang/core/async`
/// event loop, then end the process. Use it in `async fn main`. Hooks and the
/// command run in the same order and with the same failure, stop-reason and
/// exit-code rules as `@hosting.run`, and they can wait. The driver applies the
/// shutdown timeout of the host. A help or version request writes the text one
/// time and ends the process with code 0.
///
/// The driver makes SIGINT and SIGTERM cancellation signals of the event loop.
/// The first signal is a stop request with the reason `Signal(Unidentified)`:
/// the command task is cancelled, and every started service gets its stop
/// hooks within the shutdown timeout. These are interim limits, until a pinned
/// MoonBit release has a public signal observer (moonbitlang/async#706,
/// moonbitlang/core#5041):
///
/// - The stop reason does not name the signal.
/// - A later signal does not stop the process at once and skips no stop hook.
/// - After a signal stop, `run` returns, and the runtime ends the process by
///   the last signal that arrived. A shell shows the status 130 or 143.
///
/// After a run with no signal, the driver ends the process with the exit code
/// through `@env.exit` (WASI `proc_exit`). `finalize` and `completed` run as in
/// the console driver, protected from cancellation; see `Finalizer` and
/// `Completion`. A signal stop gives them the exit code 1.
///
/// Select this driver explicitly. The embedded driver `@hosting.run_embedded`
/// stays the default on wasm, because a wasm module that contains this driver
/// imports the Moonrun runtime and cannot load in other WebAssembly runtimes.
pub async fn[S] run(
  host : @hosting.Host[S],
  command : @hosting.Hook[S],
  finalize? : Finalizer,
  completed? : Completion,
) -> Unit {
  @signal.set_global_cancellation_signals([SIGINT, SIGTERM])
  match drive(host, command, finalize, completed) {
    Exit(code) => @env.exit(code.to_int())
    BySignal => ()
  }
}
