///|
test "host command guards access before effects" {
  let f = reports()
  let request = @auth.Request::new(f.read, f.atlas)
  let caller = f.access()
  let mut effects = 0
  for grants in [[], [f.grant(f.atlas, f.read)]] {
    let policy = f.policy(grants[:])
    let host = @hosting.builder(@lander_core.AppName::parse("reports"), [])
      |> @hosting.build(_ => ())
    let result = @hosting.run_embedded(host, _ => {
      policy.decide(caller, request, now=10L).require()
      effects += 1
    })
    assert_eq(result.failures().length(), if grants.is_empty() { 1 } else { 0 })
  }
  assert_eq(effects, 1)
}

///|
test "asynchronous mediator, worker and hub guards" {
  @driver.run_virtual(() => {
    boundaries()
    hub_boundary()
  })
}
