///|
/// Result of selecting eligible archive candidates for one bounded pass.
#derive(Eq, @debug.Debug)
pub(all) enum ArchiveSelection[P, Id] {
  /// Candidate identifiers selected within the pass budget, optional cursor to
  /// commit once all candidates are verified and processed, and whether more
  /// eligible items remain.
  Candidates(items~ : ReadOnlyArray[Id], next_cursor~ : P?, has_more~ : Bool)
  /// Selection failed; retryable without advancing durable progress.
  Failed(reason~ : String)
  /// The source detected divergence and requires a rebuild before archiving.
  RebuildRequired(reason~ : String)
}

///|
/// Outcome of verifying a single archive candidate before any removal.
#derive(Eq, @debug.Debug)
pub(all) enum ArchiveVerification[Summary] {
  /// Verification succeeded with `summary`, which is passed to hold recheck
  /// and eviction.
  Verified(summary~ : Summary)
  /// Verification detected a comparison mismatch; source stays intact and item
  /// is retained for retry.
  Mismatch(reason~ : String)
  /// Verification encountered a transient or I/O failure; source stays intact.
  Failed(reason~ : String)
}

///|
/// Decision returned by a caller's hold recheck immediately before eviction.
#derive(Eq, @debug.Debug)
pub(all) enum EvictionDecision {
  /// No hold applies; eviction may proceed.
  AllowEviction
  /// A hold prevents eviction; skip removal and leave source detail intact.
  Hold(reason~ : String)
}

///|
pub extend EvictionDecision with Eq::{equal, not_equal}

///|
pub extend EvictionDecision with @debug.Debug::{to_repr}

///|
/// Outcome of executing eviction for one verified, unheld archive item.
#derive(Eq, @debug.Debug)
pub(all) enum EvictionOutcome {
  /// Eviction completed cleanly.
  Evicted
  /// Eviction failed; cursor does not advance and item is retained for retry.
  Failed(reason~ : String)
}

///|
pub extend EvictionOutcome with Eq::{equal, not_equal}

///|
pub extend EvictionOutcome with @debug.Debug::{to_repr}

///|
/// Cumulative archive counters observed across passes of an archive job.
#derive(Eq, @debug.Debug)
pub struct ArchiveStats {
  priv evicted : @eventing_bridge.EventCount
  priv skipped_held : @eventing_bridge.EventCount
  priv verification_failures : @eventing_bridge.EventCount
  priv eviction_failures : @eventing_bridge.EventCount
}

///|
pub extend ArchiveStats with Eq::{equal, not_equal}

///|
pub extend ArchiveStats with @debug.Debug::{to_repr}

///|
/// Return zeroed `ArchiveStats`.
pub fn ArchiveStats::zero() -> ArchiveStats {
  {
    evicted: @eventing_bridge.EventCount::zero(),
    skipped_held: @eventing_bridge.EventCount::zero(),
    verification_failures: @eventing_bridge.EventCount::zero(),
    eviction_failures: @eventing_bridge.EventCount::zero(),
  }
}

///|
/// Return the cumulative count of evicted items.
pub fn ArchiveStats::evicted(
  self : ArchiveStats,
) -> @eventing_bridge.EventCount {
  self.evicted
}

///|
/// Return the cumulative count of items skipped because a hold applied.
pub fn ArchiveStats::skipped_held(
  self : ArchiveStats,
) -> @eventing_bridge.EventCount {
  self.skipped_held
}

///|
/// Return the cumulative count of verification mismatches or failures.
pub fn ArchiveStats::verification_failures(
  self : ArchiveStats,
) -> @eventing_bridge.EventCount {
  self.verification_failures
}

///|
/// Return the cumulative count of eviction failures.
pub fn ArchiveStats::eviction_failures(
  self : ArchiveStats,
) -> @eventing_bridge.EventCount {
  self.eviction_failures
}

///|
/// Caller-defined archive policy combining eligibility selection, verification,
/// removal-boundary hold recheck, eviction, and optional durable cursor commit.
///
/// The hosting bridge stays free of storage, Git, SQLite, or retention rules:
/// applications supply all four policy callbacks.
pub struct ArchivePolicy[P, Id, Summary] {
  priv initial_cursor : P?
  priv select_eligible : async (MaintenancePassContext[P]) -> ArchiveSelection[
    P,
    Id,
  ]
  priv verify : async (Id, @eventing.Timestamp) -> ArchiveVerification[Summary]
  priv check_hold : async (Id, Summary, @eventing.Timestamp) -> EvictionDecision
  priv evict : async (Id, Summary) -> EvictionOutcome
  priv commit_cursor : async (P) -> Result[Unit, String]
}

///|
/// Construct an `ArchivePolicy` with caller-supplied `select_eligible`,
/// `verify`, `check_hold`, `evict`, and optional `initial_cursor` and
/// `commit_cursor`.
pub fn[P, Id, Summary] ArchivePolicy::new(
  initial_cursor? : P,
  select_eligible~ : async (MaintenancePassContext[P]) -> ArchiveSelection[
    P,
    Id,
  ],
  verify~ : async (Id, @eventing.Timestamp) -> ArchiveVerification[Summary],
  check_hold~ : async (Id, Summary, @eventing.Timestamp) -> EvictionDecision,
  evict~ : async (Id, Summary) -> EvictionOutcome,
  commit_cursor~ : async (P) -> Result[Unit, String] = _ => Ok(()),
) -> ArchivePolicy[P, Id, Summary] {
  { initial_cursor, select_eligible, verify, check_hold, evict, commit_cursor, }
}

///|
/// Handle to a running hosted archive job exposing both maintenance status and
/// cumulative `ArchiveStats`.
pub struct RunningArchiveJob[P] {
  priv inner : RunningMaintenanceJob[P]
  priv stats_ref : Ref[ArchiveStats]
}

///|
/// Return the hosted `ServiceName` of this archive job.
pub fn[P] RunningArchiveJob::service_name(
  self : RunningArchiveJob[P],
) -> @lander_hosting.ServiceName {
  self.inner.service_name()
}

///|
/// Return the current immutable `MaintenanceJobStatus[P]` snapshot.
pub fn[P] RunningArchiveJob::status(
  self : RunningArchiveJob[P],
) -> MaintenanceJobStatus[P] {
  self.inner.status()
}

///|
/// Return the cumulative `ArchiveStats` snapshot.
pub fn[P] RunningArchiveJob::stats(self : RunningArchiveJob[P]) -> ArchiveStats {
  self.stats_ref.val
}

///|
/// Return the terminal `MaintenanceServiceError` that ended this archive job,
/// if any.
pub fn[P] RunningArchiveJob::terminal_error(
  self : RunningArchiveJob[P],
) -> MaintenanceServiceError? {
  self.inner.terminal_error()
}

///|
/// Request an immediate archive pass without blocking; wakes coalesce while a
/// pass is active.
pub fn[P] RunningArchiveJob::wake(self : RunningArchiveJob[P]) -> Unit {
  self.inner.wake()
}

///|
/// Stop scheduling new archive passes and join or cancel any active pass.
pub async fn[P] RunningArchiveJob::stop(self : RunningArchiveJob[P]) -> Unit {
  self.inner.stop()
}

///|
/// Build a `MaintenanceJob[P]` and shared `ArchiveStats` cell enforcing
/// verification before hold recheck, hold recheck before eviction, cancellation
/// safety, and cursor commitment only after all batch items succeed or are
/// cleanly skipped under hold.
pub fn[P, Id, Summary] archive_maintenance_job(
  policy : ArchivePolicy[P, Id, Summary],
) -> (MaintenanceJob[P], () -> ArchiveStats) {
  let stats_ref : Ref[ArchiveStats] = Ref(ArchiveStats::zero())
  let one = saturating_event_count(1)
  let job : MaintenanceJob[P] = {
    initial_cursor: policy.initial_cursor,
    run_pass: async fn(ctx) {
      let selection = (policy.select_eligible)(ctx)
      if @runtime.is_being_cancelled() {
        return MaintenancePassResult::Failed(reason="archive pass cancelled")
      }
      match selection {
        ArchiveSelection::Failed(reason~) =>
          MaintenancePassResult::Failed(reason~)
        ArchiveSelection::RebuildRequired(reason~) =>
          MaintenancePassResult::RebuildRequired(reason~)
        ArchiveSelection::Candidates(items~, next_cursor~, has_more~) => {
          let limit = ctx.budget().to_int()
          if items.length() > limit {
            return MaintenancePassResult::Failed(
              reason="archive selection exceeded work budget",
            )
          }
          let mut processed = @eventing_bridge.EventCount::zero()
          for index in 0..<items.length() {
            if @runtime.is_being_cancelled() {
              return MaintenancePassResult::Failed(
                reason="archive pass cancelled before verification",
              )
            }
            let item = items[index]
            let verification = (policy.verify)(item, ctx.now())
            // Cancellation during verification MUST start no eviction and
            // MUST retain the prior committed cursor.
            if @runtime.is_being_cancelled() {
              return MaintenancePassResult::Failed(
                reason="archive pass cancelled during verification",
              )
            }
            match verification {
              ArchiveVerification::Mismatch(reason~)
              | ArchiveVerification::Failed(reason~) => {
                stats_ref.val = {
                  ..stats_ref.val,
                  verification_failures: saturating_add_event_count(
                    stats_ref.val.verification_failures,
                    one,
                  ),
                }
                return MaintenancePassResult::Failed(reason~)
              }
              ArchiveVerification::Verified(summary~) => {
                let hold = (policy.check_hold)(item, summary, ctx.now())
                if @runtime.is_being_cancelled() {
                  return MaintenancePassResult::Failed(
                    reason="archive pass cancelled during hold check",
                  )
                }
                match hold {
                  EvictionDecision::Hold(_) => {
                    stats_ref.val = {
                      ..stats_ref.val,
                      skipped_held: saturating_add_event_count(
                        stats_ref.val.skipped_held,
                        one,
                      ),
                    }
                    processed = saturating_add_event_count(processed, one)
                  }
                  EvictionDecision::AllowEviction =>
                    match (policy.evict)(item, summary) {
                      EvictionOutcome::Evicted => {
                        stats_ref.val = {
                          ..stats_ref.val,
                          evicted: saturating_add_event_count(
                            stats_ref.val.evicted,
                            one,
                          ),
                        }
                        processed = saturating_add_event_count(processed, one)
                      }
                      EvictionOutcome::Failed(reason~) => {
                        stats_ref.val = {
                          ..stats_ref.val,
                          eviction_failures: saturating_add_event_count(
                            stats_ref.val.eviction_failures,
                            one,
                          ),
                        }
                        return MaintenancePassResult::Failed(reason~)
                      }
                    }
                }
              }
            }
          }
          if @runtime.is_being_cancelled() {
            return MaintenancePassResult::Failed(
              reason="archive pass cancelled before commit",
            )
          }
          if next_cursor is Some(cursor) {
            match (policy.commit_cursor)(cursor) {
              Ok(_) => ()
              Err(reason) => return MaintenancePassResult::Failed(reason~)
            }
          }
          if has_more {
            MaintenancePassResult::Pending(cursor=next_cursor, processed~)
          } else {
            MaintenancePassResult::CaughtUp(cursor=next_cursor, processed~)
          }
        }
      }
    },
  }
  (job, () => stats_ref.val)
}

///|
/// Start a hosted archive job inside `self`.
pub fn[P, Id, Summary] EventingScope::start_archive_job(
  self : EventingScope,
  service : @lander_hosting.ServiceName,
  policy : ArchivePolicy[P, Id, Summary],
  options~ : MaintenanceJobOptions = MaintenanceJobOptions::default(),
  clock~ : @eventing.Clock = runtime_clock(),
  on_pass~ : (MaintenanceJobStatus[P], ArchiveStats) -> Unit = (_, _) => (),
  on_stop_host? : () -> Unit,
) -> RunningArchiveJob[P] {
  let stats_ref : Ref[ArchiveStats] = Ref(ArchiveStats::zero())
  let (job, read_stats) = archive_maintenance_job(policy)
  let inner = self.start_maintenance_job(
    service,
    job,
    options~,
    clock~,
    on_pass=status => {
      let current = read_stats()
      stats_ref.val = current
      on_pass(status, current)
    },
    on_stop_host?,
  )
  { inner, stats_ref, }
}

///|
/// Register a hosted archive maintenance service on `builder`.
pub fn[S, P, Id, Summary] archive_service(
  builder : @lander_hosting.HostBuilder[S],
  eventing : EventingScope,
  name : &@lander_hosting.IntoServiceName,
  build : async (@lander_hosting.Context[S]) -> ArchivePolicy[P, Id, Summary],
  options~ : MaintenanceJobOptions = MaintenanceJobOptions::default(),
  clock~ : @eventing.Clock = runtime_clock(),
  on_pass~ : (MaintenanceJobStatus[P], ArchiveStats) -> Unit = (_, _) => (),
  started~ : (RunningArchiveJob[P]) -> Unit = _ => (),
) -> @lander_hosting.HostBuilder[S] raise @lander_hosting.HostError {
  let service = name.into_service_name()
  let running : Ref[RunningArchiveJob[P]?] = Ref(None)
  @lander_hosting.service(
    builder,
    service,
    start=context => {
      let policy = build(context) catch {
        error if @runtime.is_being_cancelled() => raise error
        @lander_hosting.StopRequested => raise @lander_hosting.StopRequested
        cause => raise MaintenanceServiceError::BuildFailed(service~, cause~)
      }
      let handle = eventing.start_archive_job(
        service,
        policy,
        options~,
        clock~,
        on_pass~,
        on_stop_host=() => {
          context.lifetime.stop_application(
            exit_code=@lander_hosting.ExitCode::failure(),
          )
        },
      )
      running.val = Some(handle)
      started(handle)
    },
    stop=_ => {
      guard running.val is Some(handle) else { return }
      running.val = None
      handle.stop()
      if options.terminal_failure_mode() is TerminalFailureMode::StopHost &&
        handle.terminal_error() is Some(error) {
        raise error
      }
    },
  )
}
