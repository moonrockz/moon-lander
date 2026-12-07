///|
/// 2026-10-27T14:23:07.024Z.
fn sample_time() -> @formatting.LogTimestamp {
  @formatting.LogTimestamp::from_epoch_millis(1793110987024L) catch {
    _ => abort("a valid sample time")
  }
}

///|
/// The target of the file set `acme` in `/logs`.
fn files_target() -> @sinks.SinkTarget {
  let logs = @sinks.LogDirectory::from_absolute(
    @lander_core.AbsolutePath::parse("/logs"),
  ) catch {
    _ => abort("a valid directory")
  }
  let acme = @rolling.LogFileStem::parse("acme") catch {
    _ => abort("a valid stem")
  }
  @sinks.FileSink::new(logs, acme).target()
}

///|
/// A test output: it keeps each payload and captured level, can wait before
/// each write until it is released, and can fail from a given write on.
priv struct Recorder {
  target : @sinks.SinkTarget
  written : Array[String]
  levels : Array[@logging.Level]
  mut stalled : Bool
  released : @lander_runtime.Cond
  mut fail_from : Int32
  mut writes : Int32
  mut closes : Int32
}

///|
fn Recorder::new(target : @sinks.SinkTarget) -> Recorder {
  {
    target,
    written: [],
    levels: [],
    stalled: false,
    released: @lander_runtime.Cond(),
    fail_from: -1,
    writes: 0,
    closes: 0,
  }
}

///|
fn Recorder::release(self : Recorder) -> Unit {
  self.stalled = false
  self.released.broadcast()
}

///|
fn Recorder::sink(
  self : Recorder,
  minimum~ : @logging.Level = Trace,
  filter? : @logging.FilterRules,
  use_session_filter~ : Bool = false,
) -> Destination {
  let sink_filter : @sinks.SinkFilter = if use_session_filter {
    Inherit
  } else {
    match filter {
      Some(rules) => Rules(rules)
      None => Rules(@logging.FilterRules::from_level(minimum))
    }
  }
  Destination::new(
    self.target,
    record => "\{record.timestamp()} \{record.message()}\n",
    async fn(record, text) {
      while self.stalled {
        self.released.wait()
        // A cancelled writer stops here, as a production adapter does.
        if @lander_runtime.is_being_cancelled() {
          fail("cancelled")
        }
      }
      self.writes += 1
      if self.fail_from >= 0 && self.writes > self.fail_from {
        return Some(@sinks.SinkFailure::new(Write, self.target, "disk full"))
      }
      self.levels.push(record.level())
      self.written.push(text)
      None
    },
    filter=sink_filter,
    close=fn() {
      self.closes += 1
      []
    },
  )
}

///|
fn settings(
  event_limit~ : Int32 = 1024,
  byte_limit~ : Int64 = 8L * 1024L * 1024L,
  record_limit~ : Int64 = 1024L * 1024L,
  drain_millis~ : Int32 = 5000,
  filter_switch? : @logging.FilterSwitch,
) -> @sinks.SessionSettings raise {
  @sinks.SessionSettings::new(
    filter_switch?,
    event_limit=@sinks.QueueEventLimit::count(event_limit),
    byte_limit=@sinks.QueueByteLimit::bytes(byte_limit),
    record_limit=@sinks.RecordByteLimit::bytes(record_limit),
    drain_limit=@lander_core.TimeLimit::millis(drain_millis),
  )
}

///|
async fn[X] with_test_session(
  settings : @sinks.SessionSettings,
  sinks : Array[Destination],
  body : async (Session) -> X,
  observer? : (@sinks.SinkFailure) -> Unit,
) -> X {
  with_outputs(settings, sinks, body, clock=sample_time, observer?)
}

///|
fn info(
  logger : &@logging.Logger,
  template : String,
  args : Array[Json],
) -> Unit {
  logger.info(template, args)
}

///|
suberror LoudError {
  Loud(SessionLogger)
}

///|
impl Show for LoudError with fn output(self, logger) {
  let Loud(session_logger) = self
  info(session_logger, "from show", [])
  logger.write_string("loud")
}

///|
async fn case_custom_destination_receives_record_and_text() -> Unit {
  let seen : Array[(@logging.Level, String, Array[(String, Json)])] = []
  let target : @sinks.SinkTarget = Custom(
    @sinks.CustomSinkName::parse("devtools"),
  )
  let dest = Destination::new(
    target,
    record => "\{record.timestamp()} \{record.message()}",
    fn(record, text) {
      seen.push((record.level(), text, record.properties()))
      None
    },
  )
  let report = with_outputs(
    @sinks.SessionSettings::new(),
    [dest],
    clock=sample_time,
    session => {
      let logger : &@logging.Logger = session.logger()
      logger.info("Loaded {Count} widgets", [4])
      logger.warn("Slow render", [])
      session.close()
    },
  )
  assert_eq(seen, [
    (Information, "2026-10-27T14:23:07.024Z Loaded 4 widgets", [("Count", 4)]),
    (Warning, "2026-10-27T14:23:07.024Z Slow render", []),
  ])
  assert_eq(report.accepted(), 2L)
  assert_eq(report.destinations()[0].target(), target)
  assert_eq(report.destinations()[0].written(), 2L)
  assert_false(report.delivery_failed())
}

///|
async fn case_accepted_events_reach_destinations_in_order() -> Unit {
  let console = Recorder::new(Console(StandardError))
  let file = Recorder::new(files_target())
  let report = with_test_session(settings(), [console.sink(), file.sink()], session => {
    let logger = session.logger()
    info(logger, "Loaded {Count} files", [3])
    info(logger, "Done", [])
    session.close()
  })
  let expected = [
    "2026-10-27T14:23:07.024Z Loaded 3 files\n", "2026-10-27T14:23:07.024Z Done\n",
  ]
  assert_eq(console.written, expected)
  assert_eq(file.written, expected)
  assert_eq(console.levels, [Information, Information])
  assert_eq(report.accepted(), 2L)
  assert_eq(report.destinations().map(d => d.written()), [2L, 2L])
  assert_false(report.delivery_failed())
  assert_eq(console.closes, 1)
}

///|
async fn case_destination_minimum_levels() -> Unit {
  let console = Recorder::new(Console(StandardError))
  let file = Recorder::new(files_target())
  ignore(
    with_test_session(
      settings(),
      [console.sink(minimum=Warning), file.sink(minimum=Debug)],
      session => {
        let logger : &@logging.Logger = session.logger()
        logger.trace("trace", [])
        logger.debug("debug", [])
        logger.warn("warn", [])
        assert_false(logger.enabled(Trace))
        assert_true(logger.enabled(Debug))
        session.close()
      },
    ),
  )
  assert_eq(console.written.length(), 1)
  assert_eq(file.written.length(), 2)
}

///|
async fn case_stalled_writer_bounds_queue_by_count() -> Unit {
  let output = Recorder::new(Console(StandardError))
  output.stalled = true
  let report = with_test_session(settings(event_limit=3), [output.sink()], session => {
    let logger = session.logger()
    for i in 0..<10 {
      info(logger, "event {N}", [Json(i)])
    }
    let status = session.status()
    assert_eq(status.accepted(), 3L)
    assert_eq(status.dropped().queue_full(), 7L)
    assert_true(logger.enabled(Information))
    output.release()
    session.close()
  })
  assert_eq(
    output.written.map(line => line.split(" ").last().unwrap().to_owned()),
    ["0\n", "1\n", "2\n"],
  )
  assert_eq(report.dropped().queue_full(), 7L)
  assert_eq(report.dropped().total(), 7L)
}

///|
async fn case_byte_limit_counts_every_destination_and_in_flight() -> Unit {
  let first = Recorder::new(Console(StandardError))
  let second = Recorder::new(files_target())
  first.stalled = true
  // Each payload is "2026-10-27T14:23:07.024Z abcd\n": 30 bytes, so one record
  // is 60 bytes for two destinations.
  let report = with_test_session(
    settings(byte_limit=150L, record_limit=150L),
    [first.sink(), second.sink()],
    session => {
      let logger = session.logger()
      for _ in 0..<5 {
        info(logger, "abcd", [])
      }
      // The writer took the first record, but it is still counted.
      @lander_runtime.sleep(10)
      info(logger, "abcd", [])
      first.release()
      session.close()
    },
  )
  assert_eq(report.accepted(), 2L)
  assert_eq(report.dropped().queue_full(), 4L)
}

///|
async fn case_oversized_record_counted_without_eviction() -> Unit {
  let output = Recorder::new(Console(StandardError))
  let report = with_test_session(
    settings(record_limit=40L, byte_limit=1000L),
    [output.sink()],
    session => {
      let logger = session.logger()
      info(logger, "short", [])
      info(logger, "a message that is longer than the record limit", [])
      info(logger, "tail", [])
      session.close()
    },
  )
  assert_eq(report.dropped().oversized(), 1L)
  assert_eq(report.accepted(), 2L)
  assert_eq(output.written.length(), 2)
}

///|
async fn case_failed_destination_stops_and_others_continue() -> Unit {
  let console = Recorder::new(Console(StandardError))
  let custom = Recorder::new(Custom(@sinks.CustomSinkName::parse("telemetry")))
  custom.fail_from = 1
  let observed = []
  let report = with_test_session(
    settings(),
    [console.sink(), custom.sink()],
    session => {
      let logger = session.logger()
      for i in 0..<4 {
        info(logger, "event {N}", [Json(i)])
      }
      session.close()
    },
    observer=failure => observed.push(failure.operation()),
  )
  assert_eq(console.written.length(), 4)
  assert_eq(custom.written.length(), 1)
  assert_eq(custom.writes, 2)
  let destinations = report.destinations()
  assert_eq(destinations[1].written(), 1L)
  assert_eq(destinations[1].undelivered(), 3L)
  assert_true(destinations[1].failure() is Some(_))
  assert_true(report.delivery_failed())
  assert_eq(observed, [Write])
  assert_eq(report.failure_messages(), [
    "logging: write failed for custom telemetry: disk full",
  ])
}

///|
async fn case_log_call_from_observer_is_reentrant() -> Unit {
  let output = Recorder::new(Console(StandardError))
  output.fail_from = 0
  let healthy = Recorder::new(files_target())
  let calls = []
  let logger_ref : Ref[SessionLogger?] = { val: None, }
  let report = with_test_session(
    settings(),
    [output.sink(), healthy.sink()],
    session => {
      logger_ref.val = Some(session.logger())
      info(session.logger(), "first", [])
      ignore(session.drain())
      session.close()
    },
    observer=failure => {
      calls.push(failure.operation())
      if logger_ref.val is Some(logger) {
        info(logger, "from the observer", [])
      }
    },
  )
  assert_eq(calls, [Write])
  assert_eq(report.dropped().reentrant(), 1L)
  assert_eq(report.accepted(), 1L)
}

///|
async fn case_log_call_from_error_show_is_reentrant() -> Unit {
  let output = Recorder::new(Console(StandardError))
  let report = with_test_session(settings(), [output.sink()], session => {
    let logger : &@logging.Logger = session.logger()
    logger.error("failed", [], error=Loud(session.logger()))
    session.close()
  })
  assert_eq(report.dropped().reentrant(), 1L)
  assert_eq(report.accepted(), 1L)
}

///|
async fn case_close_idempotent_and_late_event_closed() -> Unit {
  let output = Recorder::new(Console(StandardError))
  let logger_ref : Ref[SessionLogger?] = { val: None, }
  let (first, second) = with_test_session(settings(), [output.sink()], session => {
    logger_ref.val = Some(session.logger())
    info(session.logger(), "before", [])
    let first = session.close()
    let second = session.close()
    (first, second)
  })
  assert_eq(first, second)
  assert_eq(output.closes, 1)
  guard logger_ref.val is Some(logger) else { fail("no logger") }
  let as_trait : &@logging.Logger = logger
  assert_false(as_trait.enabled(Critical))
  logger.log(
    {
      let memory = @logging.MemoryLogger::new()
      (memory : &@logging.Logger).info("late", [])
      memory.events()[0]
    },
  )
  assert_eq(first.dropped().closed(), 0L)
  assert_eq(logger.core.snapshot().dropped().closed(), 1L)
}

///|
async fn case_cancelling_hosted_close_drains_once() -> Unit {
  let output = Recorder::new(Console(StandardError))
  output.stalled = true
  let report = with_test_session(settings(), [output.sink()], session => {
    info(session.logger(), "accepted before close", [])
    @lander_runtime.with_task_group(group => {
      let hosted_close = group.spawn(() => session.close())
      while !session.status().closed() {
        @lander_runtime.pause()
      }
      hosted_close.cancel()
      let final_close = group.spawn(() => session.close())
      output.release()
      let report = final_close.wait()
      assert_true(report.closed())
      assert_eq(report.destinations()[0].written(), 1L)
    })
    session.close()
  })
  assert_false(report.delivery_failed())
  assert_eq(output.closes, 1)
  assert_eq(output.written.length(), 1)
}

///|
async fn case_drain_waits_for_barrier_while_producers_continue() -> Unit {
  let output = Recorder::new(Console(StandardError))
  let report = with_test_session(settings(), [output.sink()], session => {
    let logger = session.logger()
    for i in 0..<5 {
      info(logger, "early {N}", [Json(i)])
    }
    @lander_runtime.with_task_group(group => {
      group.spawn_bg(() => {
        for i in 0..<200 {
          info(logger, "late {N}", [Json(i)])
          @lander_runtime.pause()
        }
      })
      assert_true(session.drain())
      assert_true(output.written.length() >= 5)
      assert_true(output.written[4].contains("early 4"))
    })
    session.close()
  })
  assert_eq(report.accepted(), 205L)
}

///|
async fn case_drain_timeout_ends_close_and_counts_undelivered() -> Unit {
  let output = Recorder::new(Console(StandardError))
  output.stalled = true
  let report = with_test_session(settings(drain_millis=50), [output.sink()], session => {
    let logger = session.logger()
    for _ in 0..<3 {
      info(logger, "stuck", [])
    }
    session.close()
  })
  assert_true(report.drain_timed_out())
  assert_true(report.delivery_failed())
  assert_eq(report.destinations()[0].undelivered(), 3L)
  assert_eq(output.closes, 1)
}

///|
async fn case_with_outputs_closes_when_body_raises() -> Unit {
  let output = Recorder::new(Console(StandardError))
  let result : Result[Unit, Error] = Ok(
    with_test_session(settings(), [output.sink()], session => {
      info(session.logger(), "before the failure", [])
      fail("body failed")
    }),
  ) catch {
    error => Err(error)
  }
  assert_true(result is Err(_))
  assert_eq(output.written.length(), 1)
  assert_eq(output.closes, 1)
}

///|
async fn case_drain_after_timeout_returns_false() -> Unit {
  let output = Recorder::new(Console(StandardError))
  output.stalled = true
  let drained = with_test_session(settings(drain_millis=50), [output.sink()], session => {
    info(session.logger(), "stuck", [])
    ignore(session.close())
    @lander_runtime.with_timeout_opt(1000, () => session.drain())
  })
  assert_eq(drained, Some(false))
}

///|
async fn case_timeout_at_second_destination_counts_front_once() -> Unit {
  let first = Recorder::new(Console(StandardError))
  let second = Recorder::new(files_target())
  second.stalled = true
  let report = with_test_session(
    settings(drain_millis=50),
    [first.sink(), second.sink()],
    session => {
      let logger = session.logger()
      info(logger, "one", [])
      info(logger, "two", [])
      session.close()
    },
  )
  let destinations = report.destinations()
  assert_eq(destinations[0].written(), 1L)
  assert_eq(destinations[0].undelivered(), 1L)
  assert_eq(destinations[1].written(), 0L)
  assert_eq(destinations[1].undelivered(), 2L)
  assert_eq(destinations[0].failure(), None)
  assert_eq(destinations[1].failure(), None)
  assert_eq(second.closes, 1)
}

///|
async fn case_per_sink_filter_rules_route_categories() -> Unit {
  let console = Recorder::new(Console(StandardError))
  let file = Recorder::new(files_target())
  let console_rules = @logging.FilterRules::from_level(Warning)
  let file_rules = @logging.FilterRules::from_level(Information).with_rule(
    @logging.CategoryPrefix::parse("morphir.build"),
    AtLeast(Debug),
  )
  let report = with_test_session(
    settings(),
    [console.sink(filter=console_rules), file.sink(filter=file_rules)],
    session => {
      let root = session.logger()
      assert_true(root.enabled_for(Some("morphir.build"), Debug))
      assert_false(root.enabled_for(Some("morphir.http"), Debug))
      let build = @logging.with_category(root, "morphir.build")
      let http = @logging.with_category(root, "morphir.http")
      http.debug("ignored", [])
      build.debug("build debug", [])
      build.error("build error", [])
      session.close()
    },
  )
  assert_eq(console.written, ["2026-10-27T14:23:07.024Z build error\n"])
  assert_eq(file.written, [
    "2026-10-27T14:23:07.024Z build debug\n", "2026-10-27T14:23:07.024Z build error\n",
  ])
  assert_eq(report.accepted(), 2L)
}

///|
async fn case_live_filter_switch_updates_active_session() -> Unit {
  let switch = @logging.FilterSwitch::new(
    initial=@logging.FilterRules::from_level(Warning),
  )
  let output = Recorder::new(Console(StandardError))
  let report = with_test_session(
    settings(filter_switch=switch),
    [output.sink(use_session_filter=true)],
    session => {
      let build = @logging.with_category(session.logger(), "morphir.build")
      build.debug("before switch", [])
      switch.set(
        @logging.FilterRules::from_level(Warning).with_rule(
          @logging.CategoryPrefix::parse("morphir.build"),
          AtLeast(Debug),
        ),
      )
      build.debug("after switch", [])
      session.close()
    },
  )
  assert_eq(output.written, ["2026-10-27T14:23:07.024Z after switch\n"])
  assert_eq(report.accepted(), 1L)
  assert_eq(output.closes, 1)
}

///|
async fn case_filter_switch_mutation_during_clock_capture() -> Unit {
  let switch = @logging.FilterSwitch::new(
    initial=@logging.FilterRules::from_level(Information),
  )
  let output = Recorder::new(Console(StandardError))
  let report = with_outputs(
    settings(filter_switch=switch),
    [output.sink(use_session_filter=true)],
    clock=() => {
      switch.set(@logging.FilterRules::off())
      sample_time()
    },
    session => {
      (session.logger() : &@logging.Logger).info("captured before flip", [])
      session.close()
    },
  )
  assert_eq(report.accepted(), 1L)
  assert_eq(output.written, ["2026-10-27T14:23:07.024Z captured before flip\n"])
  assert_eq(report.destinations()[0].written(), 1L)
}
