///|
/// The counter protocol of the composed program.
enum Counter {
  Increment
  Read(@actors.Reply[Int32])
}

///|
/// A concurrent publish whose first handler waits, then an actor that
/// waits before its reply, in one blocking run.
fn main raise {
  let log : Array[String] = []
  let count = @driver.run_blocking(() => {
    let topic = @mediator_async.topic((_ : Unit, _ : Int32) => {
      log.push("one start")
      @runtime.sleep(5)
      log.push("one end")
    }).add((_, _) => log.push("two"))
    topic.publish_concurrent((), 1)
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
      @runtime.sleep(5)
      counter.ask(reply => Read(reply))
    })
  })
  guard count == 1 else { panic() }
  guard log == ["one start", "two", "one end"] else { panic() }
  println("✅ mediator and actors ran under the blocking driver")
}
