///|
/// Repeat the single-tier copy pattern of the original analysis pool.
/// Exclude request construction and process traffic from both measurements.
fn copy_burst(ids : Array[@workers.CallId]) -> Int32 {
  let mut tier : ReadOnlyArray[@workers.CallId] = []
  for id in ids {
    let copy = tier.iter().collect()
    copy.push(id)
    tier = ReadOnlyArray::from_array(copy)
  }
  let mut received = 0
  for id in ids {
    if tier[0] == id {
      received += 1
    }
    tier = ReadOnlyArray::from_array(tier[1:].iter().collect())
  }
  received
}

///|
fn worker_burst(ids : Array[@workers.CallId]) -> Int32 {
  let mut queue = @workers.PriorityCallQueue::empty()
  for id in ids {
    queue = queue.enqueue(id, Batch)
  }
  let mut received = 0
  for id in ids {
    let (next, rest) = queue.dequeue()
    if next is Some(item) && item.call_id == id {
      received += 1
    }
    queue = rest
  }
  received
}

///|
async fn measure_worker_queue() -> Unit {
  for depth in [1, 32, 1024] {
    let ids = Array::makei(depth, i => @workers.CallId((i + 1).to_int64()))
    let bursts = 8192 / depth
    measure("copy queue at depth \{depth}", count=bursts * depth, () => {
      let mut received = 0
      for _ in 0..<bursts {
        received += copy_burst(ids)
      }
      received
    })
    measure("worker queue at depth \{depth}", count=bursts * depth, () => {
      let mut received = 0
      for _ in 0..<bursts {
        received += worker_burst(ids)
      }
      received
    })
  }
}
