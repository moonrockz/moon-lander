// The driver scenarios on wasm-gc: the virtual-time run and the typed stall
// failure (spec async-runtime, "Virtual-time driver on wasm-gc" and "A
// stalled run is a typed failure").

///|
test "a long wait in a test" {
  let (value, clock) = @driver.run_virtual(() => {
    @runtime.sleep(3_600_000)
    (42, @runtime.now())
  })
  assert_eq(value, 42)
  assert_eq(clock, 3_600_000L)
}

///|
test "the main task fails" {
  let outcome = try {
    @driver.run_virtual(() => raise Boom)
    "no error"
  } catch {
    Boom => "Boom"
    _ => "other"
  }
  assert_eq(outcome, "Boom")
}

///|
test "a wait that nothing ends" {
  let queue : @runtime.Queue[Int32] = @runtime.Queue(kind=Unbounded)
  let outcome = try {
    ignore(@driver.run_virtual(() => queue.get()))
    "value"
  } catch {
    @driver.RunStalled(waiting~) => "stalled \{waiting}"
    _ => "other"
  }
  assert_eq(outcome, "stalled 1")
}

///|
test "a run starts with an empty engine" {
  // The stalled run above leaves a waiting task; a fresh run must not see
  // it, and its clock must start at zero.
  let queue : @runtime.Queue[Int32] = @runtime.Queue(kind=Unbounded)
  let stalled = try {
    ignore(@driver.run_virtual(() => queue.get()))
    false
  } catch {
    _ => true
  }
  assert_true(stalled)
  let clock = @driver.run_virtual(() => @runtime.now())
  assert_eq(clock, 0L)
}
