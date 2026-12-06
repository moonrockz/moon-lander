// This file binds the two compiler async intrinsics of the kernel. Only this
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
