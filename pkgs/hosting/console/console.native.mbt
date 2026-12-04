///|
extern "C" fn stub_install() -> Int32 = "moonlander_console_install"

///|
extern "C" fn stub_signal_kind() -> Int32 = "moonlander_console_signal_kind"

///|
extern "C" fn libc_exit(code : Int32) = "exit"

///|
/// Turn off the signal handling of the `moonbitlang/core/async` runtime, then
/// install the handlers of the C stub.
fn install() -> Unit raise ConsoleError {
  @signal.set_global_cancellation_signals([])
  guard stub_install() == 0 else { raise SignalHandlersUnavailable }
}

///|
/// One read of the value that the signal handler sets.
fn signal_kind() -> @hosting.SignalKind? {
  kind_of_code(stub_signal_kind())
}

///|
/// Run the host as a console program, then end the process with the exit code
/// of the run, through libc `exit`, which writes the buffered standard output.
/// It does not return after the run.
///
/// The driver handles SIGINT, SIGTERM and SIGQUIT on Linux and macOS, and
/// `CTRL_C_EVENT`, `CTRL_CLOSE_EVENT` and `CTRL_BREAK_EVENT` on Windows. The
/// first signal is a graceful stop with the reason `Signal(kind)`: the command
/// task is cancelled and all stop hooks run. A cancellation check sees the
/// signal at once, also in code that never suspends. A second signal ends the
/// process at once with its own exit code (130, 143 or 131), and no later hook
/// or event runs. The handlers are global, so run only one console host in a
/// process.
///
/// `finalize` runs after the run and its failure reports, before libc `exit`.
/// See `Finalizer`.
/// Optional `completed` reports the actual outcome and selected code once after
/// finalization, including a clean stop before all hooks and the command. It
/// runs protected from cancellation. See `Completion` for failure precedence
/// and the application's output/time-budget contract.
///
/// With `signals`, the enclosing owner installs OS handlers and owns second-
/// signal escalation. The driver installs no handlers and retains the first
/// probe value through finalization. The reader must be cheap and non-raising.
///
/// It raises `SignalHandlersUnavailable` before it reads configuration or runs a
/// hook when the handlers cannot be installed.
pub async fn[S] run(
  host : @hosting.Host[S],
  command : @hosting.Hook[S],
  finalize? : Finalizer,
  signals? : @hosting.SignalProbe,
  completed? : Completion,
) -> Unit {
  let read = match signals {
    Some(probe) => {
      @signal.set_global_cancellation_signals([])
      external_signal_reader(probe)
    }
    None => {
      install()
      signal_kind
    }
  }
  let outcome = @hosting.run(
    host,
    command,
    signals=@hosting.SignalProbe::new(read),
  )
  let selected = selected_exit_code(outcome, read())
  let finalized = finish(selected, finalize, read)
  libc_exit(report_completion(outcome, finalized, completed, read).to_int())
}

///|
/// Run a host builder as a console program with a post-config async setup step
/// that returns an optional finalizer. Signal handling, exit-code precedence,
/// finalization and completion reporting match `run`.
pub async fn[S] run_with_setup(
  builder : @hosting.HostBuilder[S],
  command : @hosting.Hook[S],
  setup : async (
    @hosting.BuildContext,
    async (() -> S raise, @hosting.ReportWriter?) -> @hosting.RunOutcome,
  ) -> (@hosting.RunOutcome, Finalizer),
  signals? : @hosting.SignalProbe,
  completed? : Completion,
) -> Unit {
  let read = match signals {
    Some(probe) => {
      @signal.set_global_cancellation_signals([])
      external_signal_reader(probe)
    }
    None => {
      install()
      signal_kind
    }
  }
  let (outcome, finalize) = @hosting.run_with_setup(
    builder,
    command,
    setup,
    signals=@hosting.SignalProbe::new(read),
  )
  let selected = selected_exit_code(outcome, read())
  let finalized = finish(selected, finalize, read)
  libc_exit(report_completion(outcome, finalized, completed, read).to_int())
}
