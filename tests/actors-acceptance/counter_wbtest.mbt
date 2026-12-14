// The async-test harness of the counter scenarios. It runs on the
// event loop of `moonbitlang/core/async`; the kernel harness runs the same
// scenarios on wasm-gc.

///|
async test "Counter with default settings: the reply is one" {
  counter_counter_with_default_settings_the_reply_is_one()
}

///|
async test "Concurrent producers: the second handler starts after the first ends" {
  counter_concurrent_producers_the_second_handler_starts_after_the_first_ends()
}

///|
async test "Independent actors: one actor waits while another processes" {
  counter_independent_actors_one_actor_waits_while_another_processes()
}

///|
async test "Finite actor: join gives the total and the actor accepts no more" {
  counter_finite_actor_join_gives_the_total_and_the_actor_accepts_no_more()
}

///|
async test "routing selects one actor and observes its exact lifetime" {
  worker_routes()
}

///|
async test "slot supervisors isolate a failed call and seal shutdown" {
  worker_sessions()
}

///|
async test "a deadline kills just the blocked keyed session" {
  worker_deadline()
}

///|
async test "managed pool keeps a cancelled session busy and prioritizes the shared queue" {
  managed_first_available()
}

///|
async test "managed pool bounds producers and shuts down at capacity" {
  managed_admission()
}

///|
async test "managed pool charges each waiting read and isolates keys and priorities" {
  managed_coalescing()
}

///|
async test "managed pool distinguishes execution expiry and worker failure without replay" {
  managed_restart()
}

///|
async test "managed pool prunes orphaned reads and excludes active calls from coalescing" {
  managed_cancelled_reads()
}

///|
async test "managed pool excludes a request expiring at dispatch" {
  managed_at_dispatch()
}

///|
async test "scaling pool fences an active key and preserves priority through handoff" {
  scaling_handoff()
}

///|
async test "scaling pool avoids growth for a single hot key" {
  scaling_hot_key()
}

///|
async test "scaling pool retains the original membership after failed startup" {
  scaling_rollback()
}

///|
async test "scaling pool retires idle capacity before reusing the slot" {
  scaling_retirement()
}

///|
async test "scaling pool cancels startup and settles waiting work at shutdown" {
  scaling_shutdown()
}

///|
async test "managed pool transfers admission capacity and keeps equal requests separate by default" {
  managed_resume()
}

///|
async test "managed pool rejects expired work after a slow handshake" {
  managed_slow_start()
}

///|
async test "managed pool keeps a shared invocation alive until the last recipient leaves" {
  managed_shared_deadline()
}

///|
async test "a blocked first handshake allows independent keyed growth" {
  scaling_cold_contention()
}

///|
async test "managed pool retires when the final live reader expires" {
  managed_last_expiry()
}

///|
async test "managed pool does not retry a temporary worker startup" {
  managed_temporary_start()
}

///|
async test "managed pool applies restart budget to unexpected idle exits" {
  managed_idle_exit_budget()
}
