///|
/// Build a middleware that gives the next step the shared core `limit`.
/// A slow step is cancelled and raises a timeout error with that valid limit
/// and no request values. A step that ends in time gives its reply or error
/// unchanged. A limit can end only a step that waits. On wasm-gc the limit
/// follows the clock of the engine, which a driver supplies.
pub fn[C, Req, Res] timeout(
  limit : @lander_core.TimeLimit,
) -> Middleware[C, Req, Res] {
  middleware((next, ctx, req) => within(limit, () => next(ctx, req)))
}

///|
/// Run `step` as a task of the runtime, and cancel it when `limit` ends
/// first.
async fn[Res] within(
  limit : @lander_core.TimeLimit,
  step : async () -> Res,
) -> Res {
  @runtime.with_timeout(
    limit.to_millis(),
    step,
    error=@mediator.MediatorError::timed_out(limit),
  )
}
