///|
/// Local benchmark of the receive shapes of the add-typed-actors design
/// (RECV-1). Run it only through `mise run bench:actors`. It is not a test, and
/// `mise run check`, CI and the release workflow never run it.
///
/// The pinned compiler rejects async benchmarks in `moon bench` ("async
/// benchmark is currently not supported"), so this program times each shape
/// with the monotonic clock of `moonbitlang/core/bench` and prints nanoseconds
/// for each message. Use the numbers for ratios only.

///|
/// The number of messages of each shape.
const MESSAGES : Int32 = 200000

///|
/// The number of scheduler round trips of the last shape.
const PAUSES : Int32 = 1000

///|
/// The number of rounds of each shape. The report gives the fastest round.
const ROUNDS : Int32 = 5

///|
/// A loop that carries its state forward with `bind`.
fn sum_forward(left : Int32, total : Int32) -> @actors.Receive[Int32, Int32] {
  if left == 0 {
    @actors.done(total)
  } else {
    @actors.receive().bind(value => sum_forward(left - 1, total + value))
  }
}

///|
/// A loop that builds its result after the recursive step.
fn sum_back(left : Int32) -> @actors.Receive[Int32, Int32] {
  if left == 0 {
    @actors.done(0)
  } else {
    @actors.receive().bind(value => sum_back(left - 1).map(rest => rest + value))
  }
}

///|
/// Run `shape` `ROUNDS` times and print the fastest round in nanoseconds for
/// each message.
async fn measure(
  name : String,
  shape : async () -> Int32,
  count~ : Int32 = MESSAGES,
) -> Unit {
  let mut best = 0.0
  for round in 0..<ROUNDS {
    let start = @bench.monotonic_clock_start()
    let result = shape()
    let elapsed = @bench.monotonic_clock_end(start)
    guard result == count else {
      abort("\{name} gave \{result}, expected \{count}")
    }
    if round == 0 || elapsed < best {
      best = elapsed
    }
  }
  // The clock gives microseconds.
  let nanoseconds = best * 1000.0 / count.to_double()
  println("\{name}: \{nanoseconds.to_int()} ns/message")
}

///|
/// A subscriber that counts events and admits each one at once.
fn counting_subject(count : Ref[Int32]) -> @actors.Subject[@actors.ActorEvent] {
  @actors.Subject::new(
    send=_ => {
      count.val += 1
      Admitted
    },
    try_send=_ => {
      count.val += 1
      Accepted
    },
  )
}

///|
/// Send each message to one actor and wait for its sum, in a scope with the
/// channel `events`, if any, and with one counting subscriber if `subscribe`.
async fn end_to_end(
  messages : Array[Int32],
  events : @actors.RuntimeEvents?,
  subscribe~ : Bool = false,
) -> Int32 {
  @actors.scope(events?, scope => {
    if subscribe && events is Some(events) {
      ignore(events.subscribe(scope, counting_subject(Ref(0))))
    }
    let replies : @aio.Queue[Int32] = @aio.Queue(kind=Unbounded)
    let actor = scope.start(0, mailbox=Unbounded, (total, value : Int32?) => {
      match value {
        Some(value) => Continue(total + value)
        None => {
          replies.put(total)
          Stop
        }
      }
    })
    for value in messages {
      actor.send(Some(value))
    }
    actor.send(None)
    replies.get()
  })
}

///|
/// `try_send` each message to a closed actor, with a JSON payload policy, in
/// a scope with the channel `events`, if any. Give the number of rejections.
async fn rejected(
  messages : Array[Int32],
  events : @actors.RuntimeEvents?,
  subscribe~ : Bool = false,
) -> Int32 {
  @actors.scope(events?, scope => {
    if subscribe && events is Some(events) {
      ignore(events.subscribe(scope, counting_subject(Ref(0))))
    }
    let actor = scope.start(
      (),
      (_, _ : Int32) => Continue(()),
      payload=@actors.PayloadPolicy::json(),
    )
    ignore(actor.close())
    let mut count = 0
    for value in messages {
      if actor.try_send(value) is Closed {
        count += 1
      }
    }
    count
  })
}

///|
async fn main {
  measure_worker_queue()
  measure_managed_pools()
  measure_coordination()
  let messages = Array::make(MESSAGES, 1)
  let handler : async (Int32, Int32) -> @actors.Next[Int32] = (total, value) => {
    @actors.Continue(total + value)
  }
  measure("plain async handler call", () => {
    let mut total = 0
    for value in messages {
      guard handler(total, value) is Continue(next) else { break }
      total = next
    }
    total
  })
  measure("receive_loop as one repeat node", () => {
    let summing = @actors.receive_loop(0, handler)
    @actors.run_test(summing, messages, at_end=Close).result().unwrap_or(-1)
  })
  measure("start actor end to end", () => end_to_end(messages, None))
  // The add-actor-runtime-events design compares the same actor with and
  // without a runtime event channel.
  measure("start actor end to end, channel with no subscriber", () => {
    end_to_end(messages, Some(@actors.RuntimeEvents::new()))
  })
  measure("start actor end to end, channel with one subscriber", () => {
    let events = @actors.RuntimeEvents::new()
    end_to_end(messages, Some(events), subscribe=true)
  })
  measure("rejected try_send, no channel", () => rejected(messages, None))
  measure("rejected try_send, channel with no subscriber", () => {
    rejected(messages, Some(@actors.RuntimeEvents::new()))
  })
  measure("rejected try_send, channel with one subscriber and a payload", () => {
    rejected(messages, Some(@actors.RuntimeEvents::new()), subscribe=true)
  })
  measure("state loop written with bind", () => {
    sum_forward(MESSAGES, 0) |> @actors.run_messages(messages) |> Option::unwrap
  })
  measure("loop that builds its result on the way back", () => {
    sum_back(MESSAGES) |> @actors.run_messages(messages) |> Option::unwrap
  })
  // A round trip is slow, above all on js, so this shape takes fewer rounds.
  measure("one scheduler round trip (@aio.pause)", count=PAUSES, () => {
    for _ in 0..<PAUSES {
      @aio.pause()
    }
    PAUSES
  })
}
