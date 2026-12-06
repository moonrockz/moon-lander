///|
/// Take one item from a queue of the contract.
pub fn first(queue : @runtime.Queue[Int32]) -> Int32? raise {
  queue.try_get()
}

///|
/// Give a queue of core async to the contract function. The call compiles
/// only because the contract queue is the core queue on native.
pub fn core_queue_fits() -> Int32? raise {
  let queue : @aqueue.Queue[Int32] = @aqueue.Queue(kind=Unbounded)
  first(queue)
}
