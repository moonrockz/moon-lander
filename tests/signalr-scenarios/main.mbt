///|
/// What a partner must have to run a scenario.
priv enum Needs {
  /// Each supported partner.
  Baseline
  /// A partner of .NET 11 or later: a cancel of a call with one result. The
  /// clients of `@microsoft/signalr` have no call for it.
  DotNet11
  /// A Moon-Lander server. ASP.NET Core sends no Close message when it stops.
  MoonLanderServer
}

///|
/// One scenario of the compatibility list. Each client driver has code for each
/// ID, and fails for an ID that it does not know.
priv struct Scenario {
  id : String
  needs : Needs
}

///|
/// The compatibility list (signalr-compatibility, "One scenario list"). The last
/// scenario stops the server, so it stays last.
let scenarios : Array[Scenario] = [
  { id: "invoke", needs: Baseline, },
  { id: "send", needs: Baseline, },
  { id: "server-stream", needs: Baseline, },
  { id: "upload-stream", needs: Baseline, },
  { id: "stream-cancel", needs: Baseline, },
  { id: "regular-cancel", needs: DotNet11, },
  { id: "others", needs: Baseline, },
  { id: "group", needs: Baseline, },
  { id: "others-in-group", needs: Baseline, },
  { id: "user", needs: Baseline, },
  { id: "client-result", needs: Baseline, },
  { id: "payload-round-trip", needs: Baseline, },
  { id: "payload-from-server", needs: Baseline, },
  { id: "invalid-arguments", needs: Baseline, },
  { id: "unknown-method", needs: Baseline, },
  { id: "keep-alive-timeout", needs: Baseline, },
  { id: "close-reconnect", needs: Baseline, },
  { id: "server-stop", needs: MoonLanderServer, },
]

///|
/// Write the list as JSON for `scripts/check-signalr.mbtx`.
fn main {
  println(
    Json::array(
      scenarios.map(scenario => {
        Json::object(
          Map([
            ("id", Json::string(scenario.id)),
            (
              "lowestDotNet",
              Json::number(if scenario.needs is DotNet11 { 11 } else { 10 }),
            ),
            (
              "moonLanderServer",
              Json::boolean(scenario.needs is MoonLanderServer),
            ),
          ]),
        )
      }),
    ).stringify(),
  )
}
