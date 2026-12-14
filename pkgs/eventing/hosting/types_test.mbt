///|
priv suberror SecretBuildError {
  LeakAttempt(String)
}

///|
test "ProjectionServiceOptions defaults and immutable builders" {
  let defaults = @eventing_hosting.ProjectionServiceOptions::default()
  assert_eq(defaults.poll_interval(), @lander_core.TimeLimit::seconds(1))
  assert_eq(defaults.startup_mode(), @eventing_hosting.StartupMode::Background)
  assert_eq(defaults.catch_up_mode(), @eventing_hosting.CatchUpMode::DrainAll)
  assert_eq(
    defaults.failure_policy(),
    @eventing_bridge.FailurePolicy::RetryForever(
      @eventing_bridge.BackoffPolicy::default(),
    ),
  )
  assert_eq(
    defaults.codec_failure_policy(),
    @eventing_hosting.CodecFailurePolicy::StopImmediately,
  )
  assert_eq(
    defaults.terminal_failure_mode(),
    @eventing_hosting.TerminalFailureMode::StopHost,
  )
  let custom_backoff = @eventing_bridge.BackoffPolicy::fixed(
    @lander_core.TimeLimit::millis(50),
  )
  let custom_policy = @eventing_bridge.FailurePolicy::StopAfter(
    max_failures=@eventing_bridge.FailureLimit::parse(3),
    backoff=custom_backoff,
  )
  let custom = defaults
    .with_poll_interval(@lander_core.TimeLimit::millis(250))
    .with_startup_mode(@eventing_hosting.StartupMode::CatchUpBeforeReady)
    .with_catch_up_mode(@eventing_hosting.CatchUpMode::SingleBatch)
    .with_failure_policy(custom_policy)
    .with_codec_failure_policy(
      @eventing_hosting.CodecFailurePolicy::FollowFailurePolicy,
    )
    .with_terminal_failure_mode(
      @eventing_hosting.TerminalFailureMode::StopServiceOnly,
    )
  // Original defaults remain untouched.
  assert_eq(defaults.poll_interval(), @lander_core.TimeLimit::seconds(1))
  assert_eq(defaults.startup_mode(), @eventing_hosting.StartupMode::Background)
  assert_eq(defaults.catch_up_mode(), @eventing_hosting.CatchUpMode::DrainAll)
  assert_eq(
    defaults.codec_failure_policy(),
    @eventing_hosting.CodecFailurePolicy::StopImmediately,
  )
  assert_eq(
    defaults.terminal_failure_mode(),
    @eventing_hosting.TerminalFailureMode::StopHost,
  )
  // Built options reflect every override.
  assert_eq(custom.poll_interval(), @lander_core.TimeLimit::millis(250))
  assert_eq(
    custom.startup_mode(),
    @eventing_hosting.StartupMode::CatchUpBeforeReady,
  )
  assert_eq(custom.catch_up_mode(), @eventing_hosting.CatchUpMode::SingleBatch)
  assert_eq(custom.failure_policy(), custom_policy)
  assert_eq(
    custom.codec_failure_policy(),
    @eventing_hosting.CodecFailurePolicy::FollowFailurePolicy,
  )
  assert_eq(
    custom.terminal_failure_mode(),
    @eventing_hosting.TerminalFailureMode::StopServiceOnly,
  )
}

///|
test "ProjectionServiceError messages omit untrusted causes and raw reasons" {
  let service = @lander_hosting.ServiceName::parse("order-summary")
  let projection = @eventing.ProjectionName("order-summary-proj")
  let secret = "sk-live-secret-token-999"
  let build_err = @eventing_hosting.ProjectionServiceError::BuildFailed(
    service~,
    cause=SecretBuildError::LeakAttempt(secret),
  )
  assert_true(build_err.message().contains("order-summary"))
  assert_false(build_err.message().contains(secret))
  assert_eq(build_err.to_string(), build_err.message())
  let startup_err = @eventing_hosting.ProjectionServiceError::StartupFailed(
    service~,
    projection~,
    error=@eventing.EventStoreError::StorageError(reason=secret),
  )
  assert_true(startup_err.message().contains("order-summary"))
  assert_true(startup_err.message().contains("order-summary-proj"))
  assert_false(startup_err.message().contains(secret))
  assert_eq(startup_err.to_string(), startup_err.message())
  let worker_err = @eventing_hosting.ProjectionServiceError::WorkerFailed(
    service~,
    projection~,
    error=@eventing.EventStoreError::CodecError(
      @eventing.CodecError::MalformedPayload(
        event_type=@eventing.EventType("OrderPlaced"),
        reason=secret,
      ),
    ),
  )
  assert_true(worker_err.message().contains("order-summary"))
  assert_true(worker_err.message().contains("order-summary-proj"))
  assert_true(worker_err.message().contains("OrderPlaced"))
  assert_false(worker_err.message().contains(secret))
  assert_eq(worker_err.to_string(), worker_err.message())
}

///|
test "runtime_clock produces non-negative timestamp on every target" {
  let clock = @eventing_hosting.runtime_clock()
  assert_true(clock.now().epoch_millis() >= 0L)
}

///|
test "WorkBudget rejects zero and negative limits before any job starts" {
  assert_eq(@eventing_hosting.WorkBudget::parse(1).to_int(), 1)
  assert_eq(@eventing_hosting.WorkBudget::default().to_int(), 64)

  let zero : Result[
    @eventing_hosting.WorkBudget,
    @eventing_hosting.MaintenanceConfigError,
  ] = Ok(@eventing_hosting.WorkBudget::parse(0)) catch { err => Err(err) }
  assert_true(
    zero
    is Err(
      @eventing_hosting.MaintenanceConfigError::NonPositiveWorkBudget(value=0),
    ),
  )

  let neg : Result[
    @eventing_hosting.WorkBudget,
    @eventing_hosting.MaintenanceConfigError,
  ] = Ok(@eventing_hosting.WorkBudget::parse(-5)) catch { err => Err(err) }
  assert_true(
    neg
    is Err(
      @eventing_hosting.MaintenanceConfigError::NonPositiveWorkBudget(value=-5),
    ),
  )
}

///|
test "MaintenanceJobOptions builders are immutable and preserve defaults" {
  let defaults = @eventing_hosting.MaintenanceJobOptions::default()
  let budget = @eventing_hosting.WorkBudget::parse(10)
  let custom = defaults
    .with_poll_interval(@lander_core.TimeLimit::millis(500))
    .with_work_budget(budget)
    .with_schedule_mode(@eventing_hosting.MaintenanceScheduleMode::SinglePass)
    .with_terminal_failure_mode(
      @eventing_hosting.TerminalFailureMode::StopServiceOnly,
    )
    .with_run_on_start(false)

  assert_eq(defaults.poll_interval(), @lander_core.TimeLimit::seconds(1))
  assert_eq(defaults.work_budget().to_int(), 64)
  assert_eq(
    defaults.schedule_mode(),
    @eventing_hosting.MaintenanceScheduleMode::DrainPending,
  )
  assert_eq(
    defaults.terminal_failure_mode(),
    @eventing_hosting.TerminalFailureMode::StopHost,
  )
  assert_true(defaults.run_on_start())

  assert_eq(custom.poll_interval(), @lander_core.TimeLimit::millis(500))
  assert_eq(custom.work_budget(), budget)
  assert_eq(
    custom.schedule_mode(),
    @eventing_hosting.MaintenanceScheduleMode::SinglePass,
  )
  assert_eq(
    custom.terminal_failure_mode(),
    @eventing_hosting.TerminalFailureMode::StopServiceOnly,
  )
  assert_false(custom.run_on_start())
}

///|
test "MaintenanceServiceError messages omit untrusted causes and raw reasons" {
  let service = @lander_hosting.ServiceName::parse("ledger-maintenance")
  let secret = "sk-maintenance-secret"
  let err = @eventing_hosting.MaintenanceServiceError::BuildFailed(
    service~,
    cause=SecretBuildError::LeakAttempt(secret),
  )
  assert_true(err.message().contains("ledger-maintenance"))
  assert_false(err.message().contains(secret))
  let worker_err = @eventing_hosting.MaintenanceServiceError::WorkerFailed(
    service~,
    reason=secret,
  )
  assert_true(worker_err.message().contains("ledger-maintenance"))
  assert_false(worker_err.message().contains(secret))
  let rebuild_err = @eventing_hosting.MaintenanceServiceError::RebuildRequired(
    service~,
    reason=secret,
  )
  assert_true(rebuild_err.message().contains("ledger-maintenance"))
  assert_false(rebuild_err.message().contains(secret))
}
