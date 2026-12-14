///|
test "ServiceName::parse checks empty, length, first letter and allowed characters" {
  let ok = @workers.ServiceName::parse("analysis.v2_main-1")
  assert_eq(ok.to_string(), "analysis.v2_main-1")
  let max_ok = @workers.ServiceName::parse("a" + "b".repeat(127))
  assert_eq(max_ok.to_string().length(), 128)

  assert_true(
    (Ok(@workers.ServiceName::parse("")) catch { err => Err(err) })
    is Err(@workers.InvalidServiceName(input="", rule=Empty)),
  )
  let too_long = "a" + "b".repeat(128)
  assert_true(
    (Ok(@workers.ServiceName::parse(too_long)) catch { err => Err(err) })
    is Err(@workers.InvalidServiceName(input~, rule=TooLong)) &&
    input == too_long,
  )
  assert_true(
    (Ok(@workers.ServiceName::parse("9analysis")) catch { err => Err(err) })
    is Err(
      @workers.InvalidServiceName(input="9analysis", rule=FirstNotLetter('9')),
    ),
  )
  assert_true(
    (Ok(@workers.ServiceName::parse("bad/name")) catch { err => Err(err) })
    is Err(
      @workers.InvalidServiceName(input="bad/name", rule=InvalidCharacter('/')),
    ),
  )
}

///|
test "ServiceDirectory::lookup rejects unknown service names" {
  let empty : ReadOnlyArray[
    (@workers.ServiceName, @workers.ManagedPool[Int32, Int32]),
  ] = ReadOnlyArray::from_array([])
  let directory = @workers.ServiceDirectory::new(empty)
  let missing = @workers.ServiceName::parse("indexing")
  assert_eq(directory.services(), [])
  let found : Result[@workers.ManagedPool[Int32, Int32], @workers.ServiceError] = Ok(
    directory.lookup(missing),
  ) catch {
    err => Err(err)
  }
  assert_true(found is Err(UnknownService(name)) && name == missing)
}
