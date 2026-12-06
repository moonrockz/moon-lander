// The embedded host on wasm-gc: work that does not wait needs no driver
// (spec async-runtime, "Work that does not wait needs no driver on
// wasm-gc").

///|
fn embedded_host() -> @hosting.Host[Unit] raise {
  @hosting.builder(@lander_core.AppName::parse("runtime-embedded"), [])
  |> @hosting.error_report((_, _) => ())
  |> @hosting.build(_ => ())
}

///|
test "a task group in the embedded host" {
  let log : Array[String] = []
  let outcome = @hosting.run_embedded(embedded_host(), _ => {
    @runtime.with_task_group(group => {
      group.spawn_bg(() => {
        log.push("a1")
        @runtime.pause()
        log.push("a2")
      })
      group.spawn_bg(() => log.push("b"))
    })
    log.push("command end")
  })
  assert_eq(outcome.exit_code().to_int(), 0)
  assert_true(outcome.stop_reason() is Completed)
  assert_eq(log, ["a1", "b", "a2", "command end"])
}

///|
test "a timer in the embedded host" {
  let outcome = @hosting.run_embedded(embedded_host(), _ => @runtime.sleep(5))
  assert_eq(outcome.exit_code().to_int(), 1)
  assert_true(outcome.stop_reason() is Failed(@hosting.CommandSuspended))
  // The run ended with the typed failure and the program continues.
}

///|
test "the cancellation check outside a task" {
  let seen : Ref[Bool?] = Ref(None)
  let outcome = @hosting.run_embedded(embedded_host(), _ => {
    seen.val = Some(@runtime.is_being_cancelled())
  })
  assert_eq(outcome.exit_code().to_int(), 0)
  assert_eq(seen.val, Some(false))
}
