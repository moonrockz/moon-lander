///|
/// Build a middleware that gives the next step the shared core `limit`.
/// A slow step is cancelled and raises a timeout error with that valid limit
/// and no request values. A step that ends in time gives its reply or error
/// unchanged. A limit can end only a step that waits. wasm-gc has no event
/// loop, so a step cannot wait there and always gives its reply or error.
pub fn[C, Req, Res] timeout(
  limit : @lander_core.TimeLimit,
) -> Middleware[C, Req, Res] {
  middleware((next, ctx, req) => within(limit, () => next(ctx, req)))
}

///|
/// Run `step` on the event loop, and cancel it when `limit` ends first.
#cfg(any(target="native", target="js", target="wasm"))
async fn[Res] within(
  limit : @lander_core.TimeLimit,
  step : async () -> Res,
) -> Res {
  @aio.with_timeout(
    limit.to_millis(),
    step,
    error=@mediator.MediatorError::timed_out(limit),
  )
}

///|
/// Run `step` to its end. wasm-gc has no event loop and no timer. A step that
/// does not wait ends before a timer can end it on every target, so this gives
/// the same result as the event-loop targets give for that step.
#cfg(target="wasm-gc")
async fn[Res] within(
  _limit : @lander_core.TimeLimit,
  step : async () -> Res,
) -> Res {
  step()
}
