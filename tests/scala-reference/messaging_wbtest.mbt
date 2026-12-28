///|
priv enum CounterMessage {
  Add(Int32)
  Read(@actors.Reply[Int32])
}

///|
fn update_counter(n : Int32, msg : CounterMessage) -> @actors.Next[Int32] {
  match msg {
    Add(delta) => Continue(n + delta)
    Read(reply) => {
      ignore(reply.send(n))
      Continue(n)
    }
  }
}

///|
/// MoonSpec 0.13 binds synchronous callbacks. Collect the steps per case,
/// then await every operation and assertion before emitting its observation.
struct MessagingWorld {
  plans : Map[String, Array[async () -> Unit]]
  steps : Array[async () -> Unit]
  trace : Array[String]
  mut expiry : @lander.TimeLimit?
  mut calls : Int32
  mut response : String?
  mut rejection : String?
  deliveries : Array[Int32]
  mut failures : Array[Int32]
  mut values : Array[Int32]
  mut ended : Bool
  mut shipped : Bool
  mut stopped : Bool
}

///|
fn csv(values : Array[Int32]) -> String {
  values.map(n => n.to_string()).join(",")
}

///|
fn MessagingWorld::record_failure(
  self : MessagingWorld,
  error : Error,
) -> Unit raise {
  guard error is @mediator.PublishFailed(handlers=3, failures~) else {
    raise error
  }
  self.failures = failures.to_array().map(f => f.position)
}

///|
async fn MessagingWorld::publish(
  self : MessagingWorld,
  concurrent : Bool,
) -> Unit {
  let entered : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let ready : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let topic : @mediator_async.Topic[Unit, Unit] = @mediator_async.topic((_, _) => {
      self.deliveries.push(1)
      if concurrent {
        entered.put(())
        ready.get()
      }
      raise @mediator.MediatorError::rejected("one")
    })
    .add((_, _) => self.deliveries.push(2))
    .add((_, _) => {
      self.deliveries.push(3)
      if concurrent {
        entered.get()
        ready.put(())
      }
      raise @mediator.MediatorError::rejected("three")
    })
  try {
    if concurrent {
      topic.publish_concurrent((), ())
    } else {
      topic.publish((), ())
    }
  } catch {
    error => self.record_failure(error)
  } noraise {
    _ => fail("expected publish failure")
  }
}

///|
async fn gathered() -> Array[Int32] {
  let ready = @runtime.Cond()
  let mut released = false
  let branches : ReadOnlyArray[@coordination.Branch[Int32]] = ReadOnlyArray::from_array([
      { id: @coordination.BranchId::parse("left"), payload: 10, },
      { id: @coordination.BranchId::parse("right"), payload: 20, },
    ],
  )
  let report = @coordination.scatter_gather(
    branches,
    policy=All,
    limit=@coordination.FanOutLimit::from_int(2),
    invoke=async fn(_, n, _) -> Result[Int32, String] noraise {
      if n == 10 {
        while !released {
          ready.wait()
        }
      } else {
        released = true
        ready.broadcast()
      }
      Ok(n)
    },
  )
  assert_true(report.is_satisfied())
  report.succeeded().iter().map(pair => pair.1).collect()
}

///|
impl @moonspec.World for MessagingWorld with fn configure(self, setup) {
  setup.before_test_case(ctx => {
    let ids = ctx.scenario().tags.filter(tag => tag.has_prefix("@case."))
    assert_eq(ids.length(), 1)
    assert_false(self.plans.contains(ids[0]))
    self.plans[ids[0]] = self.steps
  })
  setup.when1("two middleware layers wrap a request in context {string}", (
    context : String,
  ) => {
    self.steps.push(() => {
      let sender : @mediator.Sender[String, Unit, String] = @mediator.sender((
          ctx,
          _,
        ) => {
          self.trace.push(ctx + ":handler")
          "ok"
        })
        .use_(
          @mediator.middleware((next, ctx, q) => {
            self.trace.push(ctx + ":outer")
            let reply = next(ctx, q)
            self.trace.push(ctx + ":outer-end")
            reply + "O"
          }),
        )
        .use_(
          @mediator.middleware((next, ctx, q) => {
            self.trace.push(ctx + ":inner")
            let reply = next(ctx, q)
            self.trace.push(ctx + ":inner-end")
            reply + "I"
          }),
        )
      self.response = Some(sender.send(context, ()))
    })
  })
  setup.then2("the contextual trace is {string} and the reply is {string}", (
    trace : String,
    reply : String,
  ) => {
    self.steps.push(() => {
      assert_eq(self.trace.join(","), trace)
      assert_eq(self.response, Some(reply))
    })
  })
  setup.when0("immediate subscribers one and three reject a private event", () => {
    self.steps.push(() => self.immediate())
  })
  setup.then2(
    "middleware recovers once after deliveries {string} with redacted failure positions {string}",
    (seen : String, positions : String) => {
      self.steps.push(() => {
        assert_eq(self.calls, 1)
        assert_eq(csv(self.deliveries), seen)
        assert_eq(csv(self.failures), positions)
      })
    },
  )
  setup.when1("only the first subscriber has a {int} millisecond deadline", (
    ms : Int32,
  ) => {
    let limit = @lander.TimeLimit::millis(ms)
    self.steps.push(() => self.local_limit(limit))
  })
  setup.then3(
    "deliveries are {string} with a single timeout at position {int} after {int} milliseconds",
    (seen : String, position : Int32, ms : Int32) => {
      let expected = @lander.TimeLimit::millis(ms)
      self.steps.push(() => {
        assert_eq(csv(self.deliveries), seen)
        assert_eq(self.failures, [position])
        assert_eq(self.expiry, Some(expected))
      })
    },
  )
  setup.when1("a blocked send has a {int} millisecond deadline", (ms : Int32) => {
    let limit = @lander.TimeLimit::millis(ms)
    self.steps.push(() => self.dispatch_exit(Deadline(limit)))
  })
  setup.then2("the call times out at {int} milliseconds with trace {string}", (
    ms : Int32,
    trace : String,
  ) => {
    let expected = @lander.TimeLimit::millis(ms)
    self.steps.push(() => {
      assert_eq(self.expiry, Some(expected))
      assert_eq(self.trace.join(","), trace)
    })
  })
  setup.when0("the caller cancels a send after handler entry", () => {
    self.steps.push(() => self.dispatch_exit(CancelSend))
  })
  setup.when0(
    "the first subscriber fails and the caller cancels while the second waits",
    () => self.steps.push(() => self.dispatch_exit(CancelPublish)),
  )
  setup.then1("cancellation escapes with trace {string}", (trace : String) => {
    self.steps.push(() => assert_eq(self.trace.join(","), trace))
  })
  setup.when2("the greeting sender greets {string} with prefix {string}", (
    name : String,
    prefix : String,
  ) => {
    self.steps.push(() => {
      let sender : @mediator.Sender[String, String, String] = @mediator.sender((
        ctx,
        input,
      ) => {
        self.calls += 1
        ctx + " " + input
      }).use_(
        @mediator.middleware((next, ctx, input) => next(ctx, input) + "!"),
      )
      self.response = Some(sender.send(prefix, name))
    })
  })
  setup.then2("the transformed response is {string} after {int} handler call", (
    value : String,
    calls : Int32,
  ) => {
    self.steps.push(() => {
      assert_eq(self.response, Some(value))
      assert_eq(self.calls, calls)
    })
  })
  setup.when0("middleware rejects the greeting", () => {
    self.steps.push(() => {
      let sender : @mediator.Sender[Unit, Unit, Unit] = @mediator.sender((_, _) => {
        self.calls += 1
      }).use_(
        @mediator.before((_, _) => {
          raise @mediator.MediatorError::rejected("closed")
        }),
      )
      sender.send((), ()) catch {
        @mediator.Rejected(reason~) => self.rejection = Some(reason)
        error => raise error
      }
    })
  })
  setup.then2("the rejection reason is {string} after {int} handler calls", (
    reason : String,
    calls : Int32,
  ) => {
    self.steps.push(() => {
      assert_eq(self.rejection, Some(reason))
      assert_eq(self.calls, calls)
    })
  })
  setup.when0("subscribers one and three fail during ordered publication", () => {
    self.steps.push(() => self.publish(false))
  })
  setup.when0(
    "subscriber one waits for failing subscriber three before failing",
    () => self.steps.push(() => self.publish(true)),
  )
  setup.then2(
    "deliveries in order are {string} and failure positions are {string}",
    (seen : String, positions : String) => {
      self.steps.push(() => {
        assert_eq(csv(self.deliveries), seen)
        assert_eq(csv(self.failures), positions)
      })
    },
  )
  setup.then2(
    "sorted deliveries are {string} and failure positions are {string}",
    (seen : String, positions : String) => {
      self.steps.push(() => {
        self.deliveries.sort()
        assert_eq(csv(self.deliveries), seen)
        assert_eq(csv(self.failures), positions)
      })
    },
  )
  setup.when2("a counter starts at {int} and receives an addition of {int}", (
    start : Int32,
    n : Int32,
  ) => {
    self.steps.push(() => {
      self.values = @actors.scope(scope => {
        let actor = scope.start(start, (n, msg) => update_counter(n, msg))
        actor.send(Add(n))
        [actor.ask(reply => Read(reply))]
      })
    })
  })
  setup.then1("the counter replies with {int}", (n : Int32) => {
    self.steps.push(() => assert_eq(self.values, [n]))
  })
  setup.when0("an observed actor stops on its first message", () => {
    self.steps.push(() => {
      let events = @actors.RuntimeEvents::new()
      let probe : @runtime.Queue[@actors.ActorEvent] = @runtime.Queue(
        kind=Unbounded,
      )
      @actors.scope(events~, scope => {
        ignore(events.subscribe(scope, @actors.Subject::from_queue(probe)))
        let actor = scope.start((), (_, _ : Unit) => Stop)
        actor.send(())
        guard probe.get() is Started(first) else { fail("expected start") }
        guard probe.get() is Ended(last, Completed) else {
          fail("expected completed end")
        }
        self.ended = first == actor.address() && last == first
      })
    })
  })
  setup.then0("its start precedes a completed end at the same address", () => {
    self.steps.push(() => assert_true(self.ended))
  })
  setup.when0(
    "two branches return ten and twenty with the first waiting for the second",
    () => self.steps.push(() => self.values = gathered()),
  )
  setup.then1("gathered values in submission order are {string}", (
    expected : String,
  ) => self.steps.push(() => assert_eq(csv(self.values), expected)))
  setup.when2(
    "five messages are scheduled with doubling delays from {int} to {int} milliseconds",
    (start : Int32, cap : Int32) => {
      self.steps.push(() => {
        self.values = @schedules.Schedule::exponential(
            first=@lander.TimeLimit::millis(start),
            maximum=@lander.TimeLimit::millis(cap),
          )
          .up_to(@schedules.MessageCount::from_int(5))
          .delays()
          .take(6)
          .map(d => d.to_millis())
          .collect()
      })
    },
  )
  setup.then1("the scheduled delays in milliseconds are {string}", (
    expected : String,
  ) => self.steps.push(() => assert_eq(csv(self.values), expected)))
  setup.when2(
    "three reads are routed in rotation across counters starting at {int} and {int}",
    (a : Int32, b : Int32) => {
      self.steps.push(() => {
        self.values = @actors.scope(scope => {
          let left = scope.start(a, (n, msg) => update_counter(n, msg))
          let right = scope.start(b, (n, msg) => update_counter(n, msg))
          let router = @workers.Router(
            ReadOnlyArray::from_array([left.to_ref(), right.to_ref()]),
          )
          [
            for _ in 0..<3 => router.ask(reply => Read(reply))
          ]
        })
      })
    },
  )
  setup.then1("the routed replies are {string}", (expected : String) => {
    self.steps.push(() => assert_eq(csv(self.values), expected))
  })
  setup.when2(
    "four retry delays grow by a factor of 3 from {int} to {int} milliseconds",
    (start : Int32, cap : Int32) => {
      self.steps.push(() => {
        let policy = @eventing_bridge.BackoffPolicy::new(
          initial_delay=@lander.TimeLimit::millis(start),
          max_delay=@lander.TimeLimit::millis(cap),
          multiplier=3,
        )
        self.values = [
          for i in 1..<=4 => {
            policy
            .delay_for_attempt(@eventing_bridge.AttemptCount::parse(i))
            .to_millis()
          }
        ]
      })
    },
  )
  setup.then1("the retry delays in milliseconds are {string}", (
    expected : String,
  ) => self.steps.push(() => assert_eq(csv(self.values), expected)))
  setup.when0(
    "a buyer places a correlated order for seven items and wakes fulfillment",
    () => self.steps.push(() => self.ship()),
  )
  setup.then0(
    "the shipment contains seven items and the order event identifies its cause",
    () => self.steps.push(() => assert_true(self.shipped)),
  )
  setup.then0("the host drains the projection with its checkpoint saved", () => {
    self.steps.push(() => assert_true(self.stopped))
  })
}

///|
async test "portable messaging cases" {
  let plans = Map([])
  let result = @moonspec.run(
    () => MessagingWorld::{
      plans,
      steps: [],
      calls: 0,
      trace: [],
      expiry: None,
      response: None,
      rejection: None,
      deliveries: [],
      failures: [],
      values: [],
      ended: false,
      shipped: false,
      stopped: false,
    },
    @moonspec.RunOptions::RunOptions([
      @moonspec.FeatureSource::File("scala-reference/messaging.feature"),
    ]),
  )
  assert_eq(result.parse_errors.length(), 0)
  assert_true(result.summary.total_scenarios > 0)
  for feature in result.features {
    for scenario in feature.scenarios {
      assert_true(scenario.tags.contains("@tck"))
      let ids = scenario.tags.filter(tag => tag.has_prefix("@case."))
      assert_eq(ids.length(), 1)
      guard scenario.status is Passed else {
        fail("\{ids[0]} failed: \{scenario.scenario_name}")
      }
      guard plans.get(ids[0]) is Some(steps) else { fail("missing plan") }
      assert_eq(steps.length(), scenario.steps.length())
      assert_true(steps.length() >= 2)
      @async.with_timeout(10000, () => {
        for step in steps {
          step()
        }
      }) catch {
        error => fail("\{ids[0]}: \{error}")
      }
      println("\{ids[0]}\t\{scenario.scenario_name}")
    }
  }
}

///|
async fn MessagingWorld::ship(self : MessagingWorld) -> Unit {
  let clock = @eventing_hosting.runtime_clock()
  let orders = @eventing_mem.InMemoryEventStore(clock~)
  let shipments = @eventing_mem.InMemoryEventStore(clock~)
  let checkpoints = @eventing_mem.InMemoryCheckpointStore()
  let projection = @eventing.ProjectionName("fulfillment")
  let shipment = @eventing.StreamId("shipment-99")
  let order = @eventing.StreamId("order-99")
  let ready : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let handle : Ref[@eventing_hosting.RunningProjection?] = Ref(None)
  let outcome = @eventing_hosting.with_eventing(eventing => {
    @actors.scope(scope => {
      let actor = @eventing_actors.DeciderActor::spawn(
        scope,
        stream_id=shipment,
        store=shipments,
        decider=@orders.fulfillment_decider(),
        codec=@orders.fulfillment_codec(),
        id_generator=@orders.sequential_ids("ship"),
      )
      let builder = @hosting.builder(@lander.AppName::parse("shop"), [])
        |> @hosting.with_factory(_ => ())
        |> @hosting.working_dir(@lander.AbsolutePath::root())
        |> @hosting.skip_env_source
        |> @hosting.disable_environments
        |> @hosting.disable_standard_flags
        |> @eventing_hosting.reactor_service(
          eventing,
          "shipper",
          projection_name=projection,
          store=orders,
          checkpoints~,
          codec=@orders.order_codec(),
          reactor=@orders.fulfillment_reactor(),
          dispatch=(_, cmd, metadata) => {
            let _ = actor.execute(cmd, metadata~) catch {
              err =>
                raise @eventing.EventStoreError::StorageError(reason="\{err}")
            }
          },
          options=@eventing_hosting.ProjectionServiceOptions::default().with_startup_mode(
            CatchUpBeforeReady,
          ),
          observer=@eventing_bridge.EventingObserver::new(event => {
            if event is BatchProcessed(events_processed~, ..) &&
              events_processed.to_int() == 1 {
              ignore(ready.try_put(()) catch { _ => false })
            }
          }),
          started=value => handle.val = Some(value),
        )
      @hosting.run(@hosting.build_ready(builder), ctx => {
        let runner = @eventing.DeciderRunner(
          store=orders,
          decider=@orders.order_decider(),
          codec=@orders.order_codec(),
          id_generator=@orders.sequential_ids("order"),
        )
        let sender = @eventing_mediator.decider_sender(runner)
        let correlation = @eventing.CorrelationId("buyer-99")
        let res = sender.send(
          (),
          @eventing_mediator.StreamCommand::new(
            stream_id=order,
            command=@orders.PlaceOrder(7),
            metadata=@eventing.EventMetadata(correlation_id=correlation),
          ),
        )
        guard res is Accepted(events~, ..) else {
          fail("expected accepted order")
        }
        assert_eq(events.length(), 1)
        handle.val.unwrap().wake()
        ready.get()
        let rows = shipments.read_stream_sync(shipment)
        assert_eq(rows.length(), 1)
        let placed = orders.read_stream_sync(order)
        assert_eq(placed.length(), 1)
        self.shipped = actor.state() == @orders.Scheduled(7) &&
          rows[0].metadata().correlation_id() == Some(correlation) &&
          rows[0].metadata().causation_id().map(id => id.as_string()) ==
          Some(placed[0].event_id().as_string())
        ctx.lifetime.stop_application()
      })
    })
  })
  assert_eq(outcome.exit_code(), @hosting.ExitCode::success())
  assert_eq(outcome.failures().length(), 0)
  self.stopped = checkpoints.load_sync(projection) ==
    Some(@eventing.GlobalPosition::first()) &&
    handle.val.unwrap().status().state() is Stopped(reason=GracefulStop)
}
