///|
async test "a js host does not enforce the call limit, and says so" {
  let enforcement : Ref[@plugins.Enforcement?] = Ref(None)
  ignore(
    run_host(faults(), [], plugin => {
      enforcement.val = Some(plugin.enforcement())
    }),
  )
  assert_eq(enforcement.val, Some(NotEnforced))
}
