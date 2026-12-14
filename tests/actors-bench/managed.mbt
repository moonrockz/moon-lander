///|
/// All callers submit one burst.
const BURST : Int32 = 96

///|
/// A uniform burst measures dispatch costs. In the skewed burst every eighth
/// job simulates slow I/O. Slow jobs share a remainder under fixed modulo
/// placement. Distinct keys let the elastic pool redistribute those jobs.
priv enum Workload {
  Uniform
  Skewed
}

///|
/// Time the entire scope including startup, submission, replies and shutdown.
/// Keep the workload identical for each policy. No child process or cache
/// participates in the measurement.
async fn measure_dispatch(
  name : String,
  sizing : @workers.PoolSizing,
  dispatch : @workers.DispatchPolicy[Int32],
  workload : Workload,
) -> Unit {
  let limits = @workers.QueueLimits(pending=BURST, waiters=16)
  let mut best = 0.0
  let mut report = ""
  for round in 0..<ROUNDS {
    let invoked = Array::make(BURST, 0)
    let waits : Array[Int64] = []
    let mut sessions = 0
    let mut replies = 0
    let mut checksum = 0
    let start = @bench.monotonic_clock_start()
    @aio.with_task_group(group => {
      let pool : @workers.ManagedPool[Int32, Int32] = @workers.ManagedPool::start(
        launch=task => group.spawn_bg(task, no_wait=true),
        sizing~,
        dispatch~,
        limits~,
        observe=event => if event is Dispatched(_, wait) { waits.push(wait) },
        driver=_ => {
          sessions += 1
          let done = @aio.Cond()
          let mut exited = false
          let finish = fn() {
            exited = true
            done.broadcast()
          }
          Ok(
            @workers.Session(
              initialize=() => Ok(()),
              invoke=(_, index) => {
                invoked[index] += 1
                if workload is Skewed && index % 8 == 0 {
                  @aio.sleep(3)
                } else {
                  @aio.pause()
                }
                Ok(index + 1)
              },
              close=finish,
              kill=finish,
              wait_exit=() => {
                while !exited {
                  done.wait()
                }
                0
              },
            ),
          )
        },
      )
      defer @aio.protect_from_cancel(() => pool.shutdown())
      let calls = Array::makei(BURST, index => {
        group.spawn(() => pool.call(Batch, index))
      })
      for index, call in calls {
        let value = call.wait()
        guard value == index + 1 else { abort("reply for wrong caller") }
        replies += 1
        checksum += value
      }
    })
    let elapsed = @bench.monotonic_clock_end(start)
    let mut work = 0
    for count in invoked {
      guard count == 1 else { abort("work lost or replayed") }
      work += count
    }
    guard waits.length() == BURST &&
      replies == BURST &&
      checksum == BURST * (BURST + 1) / 2 else {
      abort("incomplete burst")
    }
    if round == 0 || elapsed < best {
      best = elapsed
      waits.sort()
      let p95 = waits[(BURST * 95 + 99) / 100 - 1]
      report = "\{p95} ms p95 queue wait, sessions \{sessions}, \{work} invocations, \{replies} replies, checksum \{checksum}"
    }
  }
  println("\{name}: \{best.to_int()} us/burst, \{report}")
}

///|
async fn measure_managed_pools() -> Unit {
  let low = @workers.PoolSize(1)
  let high = @workers.PoolSize(4)
  let policy = @workers.ElasticPolicy(
    minimum=low,
    maximum=high,
    threshold=@lander_core.TimeLimit::millis(1),
    cooldown=@lander_core.TimeLimit::millis(1),
    idle=@lander_core.TimeLimit::millis(1000),
  )
  let keyed : @workers.DispatchPolicy[Int32] = Keyed(n => n.to_uint64(), (a, b) => {
    a == b
  })
  for workload in [Uniform, Skewed] {
    match workload {
      Uniform => println("Managed pools, one scheduler pause per job")
      Skewed => println("Managed pools, every eighth job waits 3 ms")
    }
    measure_dispatch("fixed 1 keyed", Fixed(low), keyed, workload)
    measure_dispatch("fixed 4 keyed", Fixed(high), keyed, workload)
    measure_dispatch("elastic 1-4 keyed", Elastic(policy), keyed, workload)
    measure_dispatch(
      "fixed 4 FirstAvailable",
      Fixed(high),
      FirstAvailable,
      workload,
    )
    measure_dispatch(
      "elastic 1-4 FirstAvailable",
      Elastic(policy),
      FirstAvailable,
      workload,
    )
  }
}
