///|
/// Local comparison of sequential execution vs bounded scatter-gather fan-out
/// across simulated independent jobs. Run only through `mise run bench:actors`.
async fn measure_coordination() -> Unit {
  let branches : Array[@coordination.Branch[Int32]] = Array::makei(16, i => {
    id: @coordination.BranchId::parse("job-\{i}"),
    payload: i,
  })
  let ro = ReadOnlyArray::from_array(branches)
  let seq_start = @bench.monotonic_clock_start()
  let mut seq_sum = 0
  for b in ro {
    @aio.sleep(1)
    seq_sum += b.payload
  }
  let seq_ms = (@bench.monotonic_clock_end(seq_start) / 1000.0).to_int()

  let par_start = @bench.monotonic_clock_start()
  let report = @coordination.scatter_gather(
    ro,
    policy=All,
    limit=@coordination.FanOutLimit::from_int(4),
    invoke=async fn(_, value, _) -> Result[Int32, String] noraise {
      @aio.sleep(1)
      Ok(value)
    },
  )
  let par_ms = (@bench.monotonic_clock_end(par_start) / 1000.0).to_int()
  let mut par_sum = 0
  for pair in report.succeeded() {
    par_sum += pair.1
  }
  guard seq_sum == par_sum && report.is_satisfied() else {
    abort("coordination benchmark checksum mismatch")
  }
  println(
    "coordination scatter-gather (16 jobs, limit 4): sequential \{seq_ms} ms vs parallel \{par_ms} ms",
  )
}
