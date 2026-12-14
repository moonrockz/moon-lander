///|
test "sync mediator decider step pipeline runs on wasm-gc" {
  scenario_sync_mediator_pipeline()
}

///|
test "cross-package mediator, actors, and EventingScope projection run under run_virtual on wasm-gc" {
  @driver.run_virtual(() => scenario_mediator_actor_and_hosted_projection())
}

///|
test "EntityManager two-stream lifecycle, idle retirement, and reopen run under run_virtual on wasm-gc" {
  @driver.run_virtual(() => scenario_entity_manager_lifecycle())
}

///|
test "Maintenance and archive jobs enforce budgets, holds, and clean shutdown under run_virtual on wasm-gc" {
  @driver.run_virtual(() => scenario_maintenance_and_archive_jobs())
}
