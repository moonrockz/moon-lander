///|
pub let countdown : @signalr.HubMethod[Int32, Int32] = @signalr.HubMethod::stream(
  name("countdown"),
  @signalr.args1(@signalr.int()),
  @signalr.int(),
)

///|
/// The client sends the numbers as an upload stream, so they are not in `args0`.
pub let average : @signalr.HubMethod[Unit, Double] = @signalr.HubMethod::call(
  name("average"),
  @signalr.args0(),
  @signalr.double(),
)

///|
pub fn stream_hub() -> @hubs.Hub raise {
  let contract = @signalr.HubContract::new(@signalr.HubName::parse("numbers"))
    .server(countdown)
    .server(average)
  @hubs.bind(contract)
  .on_stream(countdown, (_, from, emit) => {
    for n = from; n > 0; n = n - 1 {
      emit(n)
      @async.sleep(1000)
    }
  })
  .on(average, (context, _) => {
    guard context.uploads() is [numbers] else {
      raise @signalr.HubError("send one stream of numbers")
    }
    let mut sum = 0.0
    let mut count = 0
    while context.read_upload(numbers, @signalr.double()) is Some(number) {
      sum += number
      count += 1
    }
    guard count > 0 else { raise @signalr.HubError("send at least one number") }
    sum / count.to_double()
  })
  .build()
}
