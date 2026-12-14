///|
test "apply_maintenance_pass advances cursor only on CaughtUp or Pending" {
  let service = @lander_hosting.ServiceName::parse("proj-job")
  let initial = MaintenanceJobStatus::initial(service, Some(10))
  let opts = MaintenanceJobOptions::default().with_schedule_mode(
    MaintenanceScheduleMode::SinglePass,
  )

  // Failed pass retains prior cursor and backs off.
  let failed_step = apply_maintenance_pass(
    initial,
    MaintenancePassResult::Failed(reason="sink error"),
    opts,
    None,
    false,
  )
  guard failed_step is BackOff(status=failed_status, ..) else {
    fail("expected BackOff")
  }
  assert_eq(failed_status.last_cursor(), Some(10))
  assert_eq(failed_status.last_error(), Some("sink error"))

  // Divergence halts without advancing past cursor 10.
  let div_step = apply_maintenance_pass(
    failed_status,
    MaintenancePassResult::RebuildRequired(reason="prefix mismatch"),
    opts,
    None,
    true,
  )
  guard div_step is HaltRebuild(status=div_status, reason="prefix mismatch") else {
    fail("expected HaltRebuild")
  }
  assert_eq(div_status.last_cursor(), Some(10))
  assert_eq(
    div_status.state(),
    MaintenanceJobState::RebuildRequired(reason="prefix mismatch"),
  )

  // Pending with wake_pending in SinglePass triggers immediate follow-up.
  let pending_step = apply_maintenance_pass(
    initial,
    MaintenancePassResult::Pending(
      cursor=Some(20),
      processed=saturating_event_count(10),
    ),
    opts,
    None,
    true,
  )
  guard pending_step
    is WaitForNext(status=pending_status, run_immediately=true, ..) else {
    fail("expected WaitForNext(run_immediately=true)")
  }
  assert_eq(pending_status.last_cursor(), Some(20))
  assert_eq(pending_status.total_processed().to_int(), 10)
  assert_eq(pending_status.completed_passes().to_int(), 1)
}
