///|
/// The clock of the platform.
pub fn system_clock() -> @signalr.Clock {
  @signalr.Clock::new(now=() => @async.now(), sleep=milliseconds => {
    @async.sleep(milliseconds)
  })
}

///|
/// Run `body`, and cancel it after `limit` milliseconds of `clock`. Gives `None`
/// when the time ended first.
pub async fn[X] within(
  clock : @signalr.Clock,
  limit : Int64,
  body : async () -> X,
) -> X? {
  let result : Ref[X?] = Ref(None)
  @async.with_task_group(group => {
    group.spawn_bg(no_wait=true, () => {
      clock.sleep_until(clock.now() + limit)
      group.return_immediately()
    })
    result.val = Some(body())
    group.return_immediately()
  })
  result.val
}
