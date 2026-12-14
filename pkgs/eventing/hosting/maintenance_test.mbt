///|
#derive(Eq, @debug.Debug)
priv struct StreamPrefixCursor {
  stream_a : Int32
  stream_b : Int32
}

///|
async test "maintenance job coalesces concurrent wakes, bounds work per pass, and prevents overlap" {
  let pass1_entered : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let pass1_release : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let pass2_done : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let active = Ref(0)
  let max_active = Ref(0)
  let pass_sizes : Array[Int32] = []
  let total_records = 25
  let job = @eventing_hosting.MaintenanceJob::new(initial_cursor=0, run_pass=ctx => {
    active.val += 1
    if active.val > max_active.val {
      max_active.val = active.val
    }
    let start = ctx.cursor().unwrap_or(0)
    let limit = ctx.budget().to_int()
    if start == 0 {
      pass1_entered.put(())
      pass1_release.get()
    }
    let remaining = total_records - start
    let handled = if remaining > limit { limit } else { remaining }
    let next_pos = start + handled
    pass_sizes.push(handled)
    active.val -= 1
    let count = @eventing_bridge.EventCount::parse(handled) catch {
      _ => @eventing_bridge.EventCount::zero()
    }
    if next_pos < total_records {
      @eventing_hosting.MaintenancePassResult::Pending(
        cursor=Some(next_pos),
        processed=count,
      )
    } else {
      @eventing_hosting.MaintenancePassResult::CaughtUp(
        cursor=Some(next_pos),
        processed=count,
      )
    }
  })
  let options = @eventing_hosting.MaintenanceJobOptions::default()
    .with_work_budget(@eventing_hosting.WorkBudget::parse(10))
    .with_schedule_mode(@eventing_hosting.MaintenanceScheduleMode::SinglePass)
    .with_poll_interval(@lander_core.TimeLimit::seconds(60))
    .with_terminal_failure_mode(
      @eventing_hosting.TerminalFailureMode::StopServiceOnly,
    )
  @eventing_hosting.with_eventing(eventing => {
    let handle = eventing.start_maintenance_job(
      @lander_hosting.ServiceName::parse("bounded-proj"),
      job,
      options~,
      clock=@eventing.Clock::fixed(@eventing.Timestamp::zero()),
      on_pass=status => {
        if status.completed_passes().to_int() == 2 {
          ignore(pass2_done.try_put(()) catch { _ => false })
        }
      },
    )
    pass1_entered.get()
    // Fire two concurrent wakes while pass 1 is active: they coalesce into one follow-up pass.
    handle.wake()
    handle.wake()
    pass1_release.put(())
    pass2_done.get()
    handle.stop()
    assert_eq(max_active.val, 1)
    assert_eq(pass_sizes, [10, 10])
    assert_eq(handle.status().last_cursor(), Some(20))
    assert_eq(handle.status().total_processed().to_int(), 20)
    assert_eq(
      handle.status().state(),
      @eventing_hosting.MaintenanceJobState::Stopped(
        reason=@eventing_hosting.MaintenanceStopReason::GracefulStop,
      ),
    )
  })
}

///|
async test "maintenance jobs keep distinct source cursors, survive sink failure, and halt on divergence" {
  // Job 1: ordered GlobalPosition cursor with transient sink failure on first attempt.
  let first_pos = @eventing.GlobalPosition::first()
  let second_pos = first_pos.next()
  let sink_attempts = Ref(0)
  let ordered_caught_up : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let ordered_job = @eventing_hosting.MaintenanceJob::new(
    initial_cursor=first_pos,
    run_pass=ctx => {
      sink_attempts.val += 1
      if sink_attempts.val == 1 {
        // Sink fails before committing rows and progress -> cursor stays at first().
        return @eventing_hosting.MaintenancePassResult::Failed(
          reason="transient sink commit error",
        )
      }
      assert_eq(ctx.cursor(), Some(first_pos))
      @eventing_hosting.MaintenancePassResult::CaughtUp(
        cursor=Some(second_pos),
        processed=@eventing_bridge.EventCount::parse(3) catch {
          _ => @eventing_bridge.EventCount::zero()
        },
      )
    },
  )

  // Job 2: independent per-stream prefix cursor with divergence detection.
  let prefix_done : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let prefix_pass = Ref(0)
  let prefix_job = @eventing_hosting.MaintenanceJob::new(
    initial_cursor={ stream_a: 1, stream_b: 0, },
    run_pass=ctx => {
      prefix_pass.val += 1
      if prefix_pass.val == 1 {
        let cur = ctx.cursor().unwrap()
        @eventing_hosting.MaintenancePassResult::Pending(
          cursor=Some({
            stream_a: cur.stream_a + 1,
            stream_b: cur.stream_b + 2,
          }),
          processed=@eventing_bridge.EventCount::parse(3) catch {
            _ => @eventing_bridge.EventCount::zero()
          },
        )
      } else {
        // Source detects saved prefix mismatch -> RebuildRequired without advancing cursor.
        @eventing_hosting.MaintenancePassResult::RebuildRequired(
          reason="stream_a prefix diverged",
        )
      }
    },
  )

  let fast_retry = @eventing_bridge.FailurePolicy::RetryForever(
    @eventing_bridge.BackoffPolicy::fixed(@lander_core.TimeLimit::millis(5)),
  )
  @eventing_hosting.with_eventing(eventing => {
    let ordered_handle = eventing.start_maintenance_job(
      @lander_hosting.ServiceName::parse("ordered-proj"),
      ordered_job,
      options=@eventing_hosting.MaintenanceJobOptions::default()
        .with_poll_interval(@lander_core.TimeLimit::seconds(60))
        .with_failure_policy(fast_retry)
        .with_terminal_failure_mode(
          @eventing_hosting.TerminalFailureMode::StopServiceOnly,
        ),
      on_pass=status => {
        if status.last_cursor() == Some(second_pos) {
          ignore(ordered_caught_up.try_put(()) catch { _ => false })
        }
      },
    )
    let prefix_handle = eventing.start_maintenance_job(
      @lander_hosting.ServiceName::parse("prefix-proj"),
      prefix_job,
      options=@eventing_hosting.MaintenanceJobOptions::default()
        .with_poll_interval(@lander_core.TimeLimit::seconds(60))
        .with_terminal_failure_mode(
          @eventing_hosting.TerminalFailureMode::StopServiceOnly,
        ),
      on_pass=status => {
        if status.state()
          is @eventing_hosting.MaintenanceJobState::RebuildRequired(..) {
          ignore(prefix_done.try_put(()) catch { _ => false })
        }
      },
    )
    ordered_caught_up.get()
    prefix_done.get()
    ordered_handle.stop()
    prefix_handle.stop()

    assert_eq(sink_attempts.val, 2)
    assert_eq(ordered_handle.status().last_cursor(), Some(second_pos))
    assert_eq(
      prefix_handle.status().last_cursor(),
      Some({ stream_a: 2, stream_b: 2, }),
    )
    assert_eq(
      prefix_handle.status().state(),
      @eventing_hosting.MaintenanceJobState::RebuildRequired(
        reason="stream_a prefix diverged",
      ),
    )
    assert_true(
      prefix_handle.terminal_error()
      is Some(@eventing_hosting.MaintenanceServiceError::RebuildRequired(..)),
    )
  })
}

///|
async test "archive job enforces eligibility, verification retry, hold recheck, and cancellation safety" {
  // Part 1: Failed verification retains source & cursor; retry succeeds; held item is skipped.
  let evicted_ids : Array[String] = []
  let fail_verify_once = Ref(true)
  let detail_present : Map[String, Bool] = { "s1": true, "s2": true }
  let done_queue : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let policy = @eventing_hosting.ArchivePolicy::new(
    initial_cursor=0,
    select_eligible=ctx => {
      let cur = ctx.cursor().unwrap_or(0)
      if cur >= 2 {
        @eventing_hosting.ArchiveSelection::Candidates(
          items=[],
          next_cursor=Some(cur),
          has_more=false,
        )
      } else {
        @eventing_hosting.ArchiveSelection::Candidates(
          items=["s1", "s2"],
          next_cursor=Some(2),
          has_more=false,
        )
      }
    },
    verify=(id, _now) => {
      if id == "s1" && fail_verify_once.val {
        fail_verify_once.val = false
        @eventing_hosting.ArchiveVerification::Mismatch(
          reason="digest mismatch",
        )
      } else {
        @eventing_hosting.ArchiveVerification::Verified(summary="ok-\{id}")
      }
    },
    check_hold=(id, _summary, _now) => {
      if id == "s2" {
        @eventing_hosting.EvictionDecision::Hold(reason="legal hold")
      } else {
        @eventing_hosting.EvictionDecision::AllowEviction
      }
    },
    evict=(id, _summary) => {
      evicted_ids.push(id)
      detail_present[id] = false
      @eventing_hosting.EvictionOutcome::Evicted
    },
  )
  let fast_retry = @eventing_bridge.FailurePolicy::RetryForever(
    @eventing_bridge.BackoffPolicy::fixed(@lander_core.TimeLimit::millis(5)),
  )
  @eventing_hosting.with_eventing(eventing => {
    let handle = eventing.start_archive_job(
      @lander_hosting.ServiceName::parse("ledger-archive"),
      policy,
      options=@eventing_hosting.MaintenanceJobOptions::default()
        .with_poll_interval(@lander_core.TimeLimit::seconds(60))
        .with_failure_policy(fast_retry)
        .with_terminal_failure_mode(
          @eventing_hosting.TerminalFailureMode::StopServiceOnly,
        ),
      on_pass=(status, _stats) => {
        if status.last_cursor() == Some(2) {
          ignore(done_queue.try_put(()) catch { _ => false })
        }
      },
    )
    done_queue.get()
    handle.stop()
    assert_eq(evicted_ids, ["s1"])
    assert_eq(detail_present.get("s1"), Some(false))
    // Held stream s2 detail stays available.
    assert_eq(detail_present.get("s2"), Some(true))
    assert_eq(handle.stats().evicted().to_int(), 1)
    assert_eq(handle.stats().skipped_held().to_int(), 1)
    assert_eq(handle.stats().verification_failures().to_int(), 1)
    assert_eq(handle.status().last_cursor(), Some(2))
  })

  // Part 2: Host cancellation during verification starts NO eviction and retains prior cursor.
  let verify_entered : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let verify_never_returns : @runtime.Queue[Unit] = @runtime.Queue(
    kind=Unbounded,
  )
  let cancel_evictions = Ref(0)
  let cancel_policy = @eventing_hosting.ArchivePolicy::new(
    initial_cursor=7,
    select_eligible=_ctx => {
      @eventing_hosting.ArchiveSelection::Candidates(
        items=["s-cancel"],
        next_cursor=Some(8),
        has_more=false,
      )
    },
    verify=(_id, _now) => {
      verify_entered.put(())
      verify_never_returns.get()
      @eventing_hosting.ArchiveVerification::Verified(summary="never")
    },
    check_hold=(_, _, _) => @eventing_hosting.EvictionDecision::AllowEviction,
    evict=(_, _) => {
      cancel_evictions.val += 1
      @eventing_hosting.EvictionOutcome::Evicted
    },
  )
  let observed_cursor : Ref[Int32?] = Ref(None)
  @eventing_hosting.with_eventing(eventing => {
    let handle = eventing.start_archive_job(
      @lander_hosting.ServiceName::parse("cancel-archive"),
      cancel_policy,
      options=@eventing_hosting.MaintenanceJobOptions::default()
        .with_poll_interval(@lander_core.TimeLimit::seconds(60))
        .with_terminal_failure_mode(
          @eventing_hosting.TerminalFailureMode::StopServiceOnly,
        ),
    )
    verify_entered.get()
    // Cancel stop via short timeout -> cancels worker during verification.
    ignore(@runtime.with_timeout_opt(10, () => handle.stop()))
    observed_cursor.val = handle.status().last_cursor()
  })
  assert_eq(cancel_evictions.val, 0)
  assert_eq(observed_cursor.val, Some(7))
}

///|
async test "maintenance_service and archive_service integrate with HostBuilder alongside projection_service" {
  let maint_done : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let archive_done : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let maint_handle : Ref[@eventing_hosting.RunningMaintenanceJob[Int32]?] = Ref(
    None,
  )
  let archive_handle : Ref[@eventing_hosting.RunningArchiveJob[Int32]?] = Ref(
    None,
  )
  let outcome = @eventing_hosting.with_eventing(eventing => {
    let builder = @lander_hosting.builder(
        @lander_core.AppName::parse("maint-host"),
        [],
      )
      |> @lander_hosting.with_factory(_ => ())
      |> @lander_hosting.working_dir(@lander_core.AbsolutePath::root())
      |> @lander_hosting.skip_env_source
      |> @lander_hosting.disable_environments
      |> @lander_hosting.disable_standard_flags
      |> @eventing_hosting.maintenance_service(
        eventing,
        "report-index",
        _ctx => {
          @eventing_hosting.MaintenanceJob::new(initial_cursor=0, run_pass=_pctx => {
            @eventing_hosting.MaintenancePassResult::CaughtUp(
              cursor=Some(5),
              processed=@eventing_bridge.EventCount::parse(5) catch {
                _ => @eventing_bridge.EventCount::zero()
              },
            )
          })
        },
        options=@eventing_hosting.MaintenanceJobOptions::default().with_poll_interval(
          @lander_core.TimeLimit::seconds(60),
        ),
        on_pass=status => {
          if status.last_cursor() == Some(5) {
            ignore(maint_done.try_put(()) catch { _ => false })
          }
        },
        started=h => maint_handle.val = Some(h),
      )
      |> @eventing_hosting.archive_service(
        eventing,
        "retention-archive",
        _ctx => {
          @eventing_hosting.ArchivePolicy::new(
            initial_cursor=0,
            select_eligible=_pctx => {
              @eventing_hosting.ArchiveSelection::Candidates(
                items=["rec-1"],
                next_cursor=Some(1),
                has_more=false,
              )
            },
            verify=(id, _) => {
              @eventing_hosting.ArchiveVerification::Verified(summary=id)
            },
            check_hold=(_, _, _) => {
              @eventing_hosting.EvictionDecision::AllowEviction
            },
            evict=(_, _) => @eventing_hosting.EvictionOutcome::Evicted,
          )
        },
        options=@eventing_hosting.MaintenanceJobOptions::default().with_poll_interval(
          @lander_core.TimeLimit::seconds(60),
        ),
        on_pass=(status, _) => {
          if status.last_cursor() == Some(1) {
            ignore(archive_done.try_put(()) catch { _ => false })
          }
        },
        started=h => archive_handle.val = Some(h),
      )
    let host = @lander_hosting.build_ready(builder)
    @lander_hosting.run(host, ctx => {
      maint_done.get()
      archive_done.get()
      ctx.lifetime.stop_application()
    })
  })
  assert_eq(outcome.exit_code(), @lander_hosting.ExitCode::success())
  assert_eq(maint_handle.val.unwrap().status().last_cursor(), Some(5))
  assert_eq(archive_handle.val.unwrap().stats().evicted().to_int(), 1)
}

///|
priv suberror RaisedPassIoError {
  TransientIo
}

///|
async test "archive job rejects oversized selection before verification or cursor commit" {
  let verified_count = Ref(0)
  let evicted_count = Ref(0)
  let failed_once : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let policy = @eventing_hosting.ArchivePolicy::new(
    initial_cursor=3,
    select_eligible=_ctx => {
      // Returns 3 items when budget is 2 -> must be rejected before any work or commit.
      @eventing_hosting.ArchiveSelection::Candidates(
        items=["a", "b", "c"],
        next_cursor=Some(6),
        has_more=false,
      )
    },
    verify=(id, _) => {
      verified_count.val += 1
      @eventing_hosting.ArchiveVerification::Verified(summary=id)
    },
    check_hold=(_, _, _) => @eventing_hosting.EvictionDecision::AllowEviction,
    evict=(_, _) => {
      evicted_count.val += 1
      @eventing_hosting.EvictionOutcome::Evicted
    },
  )
  let stop_after_one = @eventing_bridge.FailurePolicy::StopAfter(
    max_failures=@eventing_bridge.FailureLimit::parse(1),
    backoff=@eventing_bridge.BackoffPolicy::fixed(
      @lander_core.TimeLimit::millis(5),
    ),
  )
  @eventing_hosting.with_eventing(eventing => {
    let handle = eventing.start_archive_job(
      @lander_hosting.ServiceName::parse("oversized-archive"),
      policy,
      options=@eventing_hosting.MaintenanceJobOptions::default()
        .with_work_budget(@eventing_hosting.WorkBudget::parse(2))
        .with_failure_policy(stop_after_one)
        .with_terminal_failure_mode(
          @eventing_hosting.TerminalFailureMode::StopServiceOnly,
        ),
      on_pass=(status, _) => {
        if status.state()
          is @eventing_hosting.MaintenanceJobState::Stopped(
            reason=@eventing_hosting.MaintenanceStopReason::Failed(..),
          ) {
          ignore(failed_once.try_put(()) catch { _ => false })
        }
      },
    )
    failed_once.get()
    handle.stop()
    assert_eq(verified_count.val, 0)
    assert_eq(evicted_count.val, 0)
    assert_eq(handle.status().last_cursor(), Some(3))
    assert_true(
      handle.terminal_error()
      is Some(@eventing_hosting.MaintenanceServiceError::WorkerFailed(..)),
    )
  })
}

///|
async test "raised non-cancellation errors in run_pass route through failure policy and StopHost" {
  let attempts = Ref(0)
  let stop_after_two = @eventing_bridge.FailurePolicy::StopAfter(
    max_failures=@eventing_bridge.FailureLimit::parse(2),
    backoff=@eventing_bridge.BackoffPolicy::fixed(
      @lander_core.TimeLimit::millis(5),
    ),
  )
  let handle_ref : Ref[@eventing_hosting.RunningMaintenanceJob[Int32]?] = Ref(
    None,
  )
  let outcome = @eventing_hosting.with_eventing(eventing => {
    let builder = @lander_hosting.builder(
        @lander_core.AppName::parse("raised-maint"),
        [],
      )
      |> @lander_hosting.with_factory(_ => ())
      |> @lander_hosting.working_dir(@lander_core.AbsolutePath::root())
      |> @lander_hosting.skip_env_source
      |> @lander_hosting.disable_environments
      |> @lander_hosting.disable_standard_flags
      |> @eventing_hosting.maintenance_service(
        eventing,
        "failing-pass",
        _ctx => {
          @eventing_hosting.MaintenanceJob::new(initial_cursor=4, run_pass=_pctx => {
            attempts.val += 1
            raise RaisedPassIoError::TransientIo
          })
        },
        options=@eventing_hosting.MaintenanceJobOptions::default()
          .with_failure_policy(stop_after_two)
          .with_terminal_failure_mode(
            @eventing_hosting.TerminalFailureMode::StopHost,
          ),
        started=h => handle_ref.val = Some(h),
      )
    let host = @lander_hosting.build_ready(builder)
    @lander_hosting.run(host, ctx => {
      let done : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
      ctx.lifetime.on_stopping(() => {
        ignore(done.try_put(()) catch { _ => false })
      })
      if !ctx.stop_requested() {
        done.get()
      }
    })
  })
  assert_eq(attempts.val, 2)
  assert_eq(outcome.exit_code(), @lander_hosting.ExitCode::failure())
  assert_eq(handle_ref.val.unwrap().status().last_cursor(), Some(4))
  assert_true(
    handle_ref.val.unwrap().terminal_error()
    is Some(@eventing_hosting.MaintenanceServiceError::WorkerFailed(..)),
  )
}
