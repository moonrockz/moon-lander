///|
/// The counter protocol of the actors README.
enum Counter {
  Increment
  Read(@actors.Reply[Int32])
}

///|
/// One source on four targets: the counter runs on the runtime contract.
async fn demo() -> Unit {
  let count = @lander_runtime.with_timeout_opt(5000, () => {
    @actors.scope(scope => {
      let counter = scope.start(0, (state, message) => {
        match message {
          Increment => @actors.Continue(state + 1)
          Read(reply) => {
            ignore(reply.send(state))
            @actors.Continue(state)
          }
        }
      })
      counter.send(Increment)
      counter.ask(reply => Read(reply))
    })
  })
  guard count is Some(1) else { abort("the counter gave a wrong count") }
}
