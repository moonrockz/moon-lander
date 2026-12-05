///|
async test "a native host ends a call at the call limit, and the plugin fails" {
  let limit = @lander_core.TimeLimit::millis(100)
  let log = []
  let sent : Ref[Error?] = Ref(None)
  let enforcement : Ref[@plugins.Enforcement?] = Ref(None)
  let started = @async.now()
  let outcome = run_host(faults(), log, call_limit=limit, plugin => {
    enforcement.val = Some(plugin.enforcement())
    sent.val = Some(send_error(plugin, "fault.loop"))
    @async.sleep(10_000)
  })
  let elapsed = @async.now() - started
  assert_eq(enforcement.val, Some(Enforced))
  assert_true(
    sent.val
    is Some(
      @plugins.SendError::PluginFailed(
        NoResponse(operation=Some(Handle), fault=LimitReached(reached)),
      ),
    ) &&
    reached == limit,
  )
  assert_true(elapsed < 5_000L, msg="the call ended after \{elapsed} ms")
  assert_eq(outcome.exit_code(), @hosting.ExitCode::failure())
  assert_eq(log, ["start store", "start web", "stop web", "stop store"])
}
