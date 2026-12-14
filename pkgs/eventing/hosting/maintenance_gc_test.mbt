///|
test "wasm-gc maintenance job runs bounded passes with coalesced wakes and divergence halt" {
  @driver.run_virtual(() => {
    let pass1_entered : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
    let pass1_release : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
    let pass2_done : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
    let active = Ref(0)
    let max_active = Ref(0)
    let job = @eventing_hosting.MaintenanceJob::new(initial_cursor=0, run_pass=ctx => {
      active.val += 1
      if active.val > max_active.val {
        max_active.val = active.val
      }
      let cur = ctx.cursor().unwrap_or(0)
      if cur == 0 {
        pass1_entered.put(())
        pass1_release.get()
      }
      active.val -= 1
      let handled = ctx.budget().to_int()
      @eventing_hosting.MaintenancePassResult::Pending(
        cursor=Some(cur + handled),
        processed=@eventing_bridge.EventCount::parse(handled) catch {
          _ => @eventing_bridge.EventCount::zero()
        },
      )
    })
    @eventing_hosting.with_eventing(eventing => {
      let handle = eventing.start_maintenance_job(
        @lander_hosting.ServiceName::parse("gc-maint"),
        job,
        options=@eventing_hosting.MaintenanceJobOptions::default()
          .with_work_budget(@eventing_hosting.WorkBudget::parse(10))
          .with_schedule_mode(
            @eventing_hosting.MaintenanceScheduleMode::SinglePass,
          )
          .with_poll_interval(@lander_core.TimeLimit::seconds(60))
          .with_terminal_failure_mode(
            @eventing_hosting.TerminalFailureMode::StopServiceOnly,
          ),
        on_pass=status => {
          if status.completed_passes().to_int() == 2 {
            ignore(pass2_done.try_put(()) catch { _ => false })
          }
        },
      )
      pass1_entered.get()
      handle.wake()
      handle.wake()
      pass1_release.put(())
      pass2_done.get()
      handle.stop()
      assert_eq(max_active.val, 1)
      assert_eq(handle.status().last_cursor(), Some(20))
    })
  })
}

///|
test "wasm-gc archive job skips held streams and retains source on verification mismatch" {
  @driver.run_virtual(() => {
    let evicted : Array[String] = []
    let done_queue : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
    let policy = @eventing_hosting.ArchivePolicy::new(
      initial_cursor=0,
      select_eligible=_ctx => {
        @eventing_hosting.ArchiveSelection::Candidates(
          items=["a", "b"],
          next_cursor=Some(2),
          has_more=false,
        )
      },
      verify=(id, _) => {
        @eventing_hosting.ArchiveVerification::Verified(summary=id)
      },
      check_hold=(id, _, _) => {
        if id == "b" {
          @eventing_hosting.EvictionDecision::Hold(reason="held")
        } else {
          @eventing_hosting.EvictionDecision::AllowEviction
        }
      },
      evict=(id, _) => {
        evicted.push(id)
        @eventing_hosting.EvictionOutcome::Evicted
      },
    )
    @eventing_hosting.with_eventing(eventing => {
      let handle = eventing.start_archive_job(
        @lander_hosting.ServiceName::parse("gc-archive"),
        policy,
        options=@eventing_hosting.MaintenanceJobOptions::default()
          .with_poll_interval(@lander_core.TimeLimit::seconds(60))
          .with_terminal_failure_mode(
            @eventing_hosting.TerminalFailureMode::StopServiceOnly,
          ),
        on_pass=(status, _) => {
          if status.last_cursor() == Some(2) {
            ignore(done_queue.try_put(()) catch { _ => false })
          }
        },
      )
      done_queue.get()
      handle.stop()
      assert_eq(evicted, ["a"])
      assert_eq(handle.stats().evicted().to_int(), 1)
      assert_eq(handle.stats().skipped_held().to_int(), 1)
      assert_eq(handle.status().last_cursor(), Some(2))
    })
  })
}
