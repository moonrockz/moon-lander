///|
/// Async mediator middleware that maps `@eventing.CommandOutcome::Rejected` to
/// `@lander_mediator.MediatorError::Rejected` via `format_rejection`, while
/// leaving `Accepted` and `NoOp` outcomes unchanged.
///
/// The formatted reason should contain no raw command payloads or secrets.
pub fn[Ctx, Req, S, E, R] reject_on_domain_rejection(
  format_rejection : (R) -> String,
) -> @mediator_async.Middleware[Ctx, Req, @eventing.CommandOutcome[S, E, R]] {
  @mediator_async.middleware((next, ctx, req) => {
    let outcome = next(ctx, req)
    match outcome {
      Rejected(rejection~) =>
        raise @lander_mediator.MediatorError::rejected(
          format_rejection(rejection),
        )
      Accepted(..) | NoOp(..) => outcome
    }
  })
}

///|
/// Synchronous mediator middleware that maps `@eventing.CommandOutcome::Rejected`
/// to `@lander_mediator.MediatorError::Rejected` via `format_rejection`, while
/// leaving `Accepted` and `NoOp` outcomes unchanged.
///
/// The formatted reason should contain no raw command payloads or secrets.
pub fn[Ctx, Req, S, E, R] reject_on_domain_rejection_sync(
  format_rejection : (R) -> String,
) -> @lander_mediator.Middleware[Ctx, Req, @eventing.CommandOutcome[S, E, R]] {
  @lander_mediator.middleware((next, ctx, req) => {
    let outcome = next(ctx, req)
    match outcome {
      Rejected(rejection~) =>
        raise @lander_mediator.MediatorError::rejected(
          format_rejection(rejection),
        )
      Accepted(..) | NoOp(..) => outcome
    }
  })
}
