///|
test "a builder with one service builds a Host[Unit]" {
  let host : @hosting.Host[Unit] = @hosting.builder(
      @lander_core.AppName::parse("acme"),
      ["build"],
    )
    |> @hosting.service(@hosting.ServiceName::parse("db"), start=_ => (), stop=_ => {
      ()
    })
    |> @hosting.build(_ => ())
  ignore(host)
}

///|
test "the factory fixes the services type" {
  let host : @hosting.Host[Array[String]] = @hosting.builder(
      @lander_core.AppName::parse("acme"),
      [],
    )
    |> @hosting.service(@hosting.ServiceName::parse("log"), stop=ctx => {
      ctx.services.push("flushed")
    })
    |> @hosting.build(_ => [])
  ignore(host)
}

///|
test "a second service with the same name is a fault" {
  let db = @hosting.ServiceName::parse("db")
  let builder : @hosting.HostBuilder[Unit] = @hosting.builder(
      @lander_core.AppName::parse("acme"),
      [],
    )
    |> @hosting.service(db)
  let result : Result[@hosting.HostBuilder[Unit], @hosting.HostError] = Ok(
    builder |> @hosting.service(db),
  ) catch {
    err => Err(err)
  }
  guard result is Err(@hosting.DuplicateService(name~, existing~) as err) else {
    fail("expected DuplicateService")
  }
  @expect.expect(name).to_equal(db)
  @expect.expect(existing).to_equal(db)
  @expect.expect(err.message()).to_equal(
    "The host already has a service named \"db\"",
  )
}

///|
test "service names that differ only in letter case are duplicates" {
  let builder : @hosting.HostBuilder[Unit] = @hosting.builder(
      @lander_core.AppName::parse("acme"),
      [],
    )
    |> @hosting.service(@hosting.ServiceName::parse("Données"))
  for text in ["données", "DONNÉES"] {
    let name = @hosting.ServiceName::parse(text)
    let result : Result[@hosting.HostBuilder[Unit], @hosting.HostError] = Ok(
      builder |> @hosting.service(name),
    ) catch {
      err => Err(err)
    }
    guard result is Err(@hosting.DuplicateService(name=got, existing~) as err) else {
      fail("expected DuplicateService for \{text}")
    }
    @expect.expect(got).to_equal(name)
    @expect.expect(existing.to_string()).to_equal("Données")
    @expect.expect(err.message()).to_equal(
      "The host already has a service named \"Données\"; \{text.escape()} differs from it only in letter case",
    )
  }
  ignore(builder |> @hosting.service(@hosting.ServiceName::parse("donnees")))
}

///|
test "case pairs that are not symmetric are duplicates" {
  for
    pair in [
      ("ΟΔΟΣ", "οδος"),
      ("\u{00B5}s", "\u{03BC}s"),
      ("\u{017F}vc", "svc"),
      ("Straße", "STRASSE"),
    ] {
    let (first, second) = pair
    let builder : @hosting.HostBuilder[Unit] = @hosting.builder(
        @lander_core.AppName::parse("acme"),
        [],
      )
      |> @hosting.service(@hosting.ServiceName::parse(first))
    let result : Result[@hosting.HostBuilder[Unit], @hosting.HostError] = Ok(
      builder |> @hosting.service(@hosting.ServiceName::parse(second)),
    ) catch {
      err => Err(err)
    }
    guard result is Err(@hosting.DuplicateService(..)) else {
      fail("expected DuplicateService for \{first} and \{second}")
    }
  }
}

///|
test "service takes a String and parses it at the step" {
  let builder : @hosting.HostBuilder[Unit] = "acme"
    |> @lander_core.AppName::parse
    |> @hosting.builder([])
    |> @hosting.service("db")
    |> @hosting.service(@hosting.ServiceName::parse("cache"))
  let bad : Result[@hosting.HostBuilder[Unit], @hosting.HostError] = Ok(
    builder |> @hosting.service("my db"),
  ) catch {
    err => Err(err)
  }
  guard bad is Err(@hosting.InvalidServiceName(text~, ..)) else {
    fail("expected InvalidServiceName")
  }
  @expect.expect(text).to_equal("my db")
  let dup : Result[@hosting.HostBuilder[Unit], @hosting.HostError] = Ok(
    builder |> @hosting.service("DB"),
  ) catch {
    err => Err(err)
  }
  guard dup is Err(@hosting.DuplicateService(name~, existing~)) else {
    fail("expected DuplicateService")
  }
  @expect.expect(name.to_string()).to_equal("DB")
  @expect.expect(existing.to_string()).to_equal("db")
}

///|
test "StandardFlags is immutable and omits only the requested flag" {
  let all = @hosting.StandardFlags::all()
  assert_true(all.contains(Environment))
  assert_true(all.contains(Config))
  assert_true(all.contains(Isolated))
  assert_true(all.contains(Project))
  assert_eq(all.options().length(), 3)
  assert_eq(all.flags().length(), 1)

  let no_env = all.without(Environment)
  assert_false(no_env.contains(Environment))
  assert_true(all.contains(Environment))
  assert_eq(no_env.options().length(), 2)
  assert_eq(no_env.flags().length(), 1)

  let no_iso = all.without(Isolated)
  assert_false(no_iso.contains(Isolated))
  assert_eq(no_iso.options().length(), 3)
  assert_eq(no_iso.flags().length(), 0)

  let none = @hosting.StandardFlags::none()
  assert_false(none.contains(Environment))
  assert_false(none.contains(Config))
  assert_false(none.contains(Isolated))
  assert_false(none.contains(Project))
  assert_eq(none.options().length(), 0)
  assert_eq(none.flags().length(), 0)
}

///|
test "HostError formats UnknownFormat and MissingServicesFactory messages" {
  let unknown = @hosting.HostError::UnknownFormat(name="xml", available=[
    "TOML", "YAML",
  ])
  assert_true(unknown.message().contains("xml"))
  assert_true(unknown.message().contains("TOML, YAML"))
  let missing = @hosting.HostError::MissingServicesFactory
  assert_true(missing.message().contains("services factory"))
}
