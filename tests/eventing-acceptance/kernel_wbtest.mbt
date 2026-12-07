///|
test "sync mediator decider step pipeline runs on wasm-gc" {
  scenario_sync_mediator_pipeline()
}

///|
test "cross-package mediator, actors, and EventingScope projection run under run_virtual on wasm-gc" {
  @driver.run_virtual(() => scenario_mediator_actor_and_hosted_projection())
}
