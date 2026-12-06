// This file binds the compiler async intrinsics of the kernel. Only this
// package, `pkgs/hosting/run.embedded.mbt` and the frozen Moonx runtime may
// bind one outside a test file (design add-runtime-scheduler, KRN-3).
// `mise run validate` applies that rule.

///|
/// Suspend the current task and give its wake-up function to `register`.
async fn[T] suspend_with(
  register : ((T) -> Unit) -> Unit,
) -> T noraise + nocancel = "%async.suspend"

///|
/// Run `work` as a coroutine on the stack of the caller, up to its first
/// suspension.
fn run_async(work : async () -> Unit noraise) -> Unit = "%async.run"

///|
/// Raise the cancellation signal of the compiler. It propagates like an
/// error and triggers `defer` steps, but it is not an `Error`.
async fn[X] raise_cancellation_signal() -> X noraise = "%async.raise_cancellation_signal"

///|
/// Run `step`; when the cancellation signal ends it, run `handler` and give
/// its value.
async fn[X] capture_cancellation_signal(
  step : async () -> X,
  handler~ : async () -> X nocancel,
) -> X nocancel = "%async.capture_cancellation"

///|
/// Send the cancellation signal from the current task. The kernel never
/// sends it on its own: an engine decides when a task is cancelled.
pub async fn[X] cancel_signal() -> X noraise {
  raise_cancellation_signal()
}

///|
/// Run `step`; when the cancellation signal ends it, run `handler` instead
/// and give its value.
pub async fn[X] capture_cancel(
  step : async () -> X,
  handler~ : async () -> X nocancel,
) -> X nocancel {
  capture_cancellation_signal(step, handler~)
}
