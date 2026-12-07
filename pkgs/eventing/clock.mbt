///|
/// Adapt a caller-supplied epoch-millisecond function into an `@eventing.Clock`.
///
/// Negative readings clamp to `@eventing.Timestamp::zero()` instead of raising
/// or aborting.
pub fn clock_from_epoch_millis(now_millis : () -> Int64) -> @eventing.Clock {
  @eventing.Clock(fn() {
    let millis = now_millis()
    if millis <= 0L {
      @eventing.Timestamp::zero()
    } else {
      @eventing.Timestamp(millis) catch {
        _ => @eventing.Timestamp::zero()
      }
    }
  })
}
