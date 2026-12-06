///|
/// The portable public composition surface, compiled on all four targets.
pub fn make_sender() -> @mediator_async.Sender[Unit, Int32, Int32] {
  @mediator_async.sender((_, request) => request + 1)
  .use_(@mediator_async.before((_, _) => ()))
  .use_(@mediator_async.after((_, _, _) => ()))
  .use_(@mediator_async.finally_((_, _) => ()))
}

///|
/// The topic operations of the public surface, compiled on all four targets.
pub async fn publish_twice(topic : @mediator_async.Topic[Unit, Int32]) -> Unit {
  let all = topic.add((_, _) => ()).use_(@mediator_async.before((_, _) => ()))
  all.publish((), 1)
  all.publish_concurrent((), 1)
}
