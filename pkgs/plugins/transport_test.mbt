///|
test "each transport fault names its cause" {
  let faults : Array[@plugins.TransportFault] = [
    Trapped("unreachable code"),
    LimitReached(@lander_core.TimeLimit::millis(100)),
    MemoryLimitReached,
    Denied(function="http_request"),
    Lost("exit code 3"),
  ]
  inspect(
    faults.map(fault => fault.message()).join("\n"),
    content=(
      #|the plugin trapped: unreachable code
      #|the call did not end in 100ms
      #|the plugin needed more memory than its limit
      #|the plugin called the host function http_request, which the application does not permit
      #|the connection to the plugin is lost: exit code 3
    ),
  )
}
