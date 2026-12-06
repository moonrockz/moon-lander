// The core harness: each scenario runs as an async test on the event loop of
// `moonbitlang/core/async`.

///|
async test "tasks overlap" {
  assert_eq(tasks_overlap(), ["a1", "b1", "a2", "b2"])
}
