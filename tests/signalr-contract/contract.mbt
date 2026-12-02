///|
/// The contract of the compatibility hub (openspec add-signalr-hubs, group 7). The
/// C# hub in `tests/signalr-dotnet` has the same methods. The names are valid,
/// so a parse failure is a fault of this file.
fn name(text : String) -> @signalr.MethodName {
  @signalr.MethodName::parse(text) catch {
    _ => abort("not a method name: \{text}")
  }
}

///|
#derive(Eq, Debug)
pub(all) enum Priority {
  Low
  Normal
  High
}

///|
pub extend Priority with Eq::{equal, not_equal}

///|
pub extend Priority with @debug.Debug::{to_repr}

///|
pub impl Show for Priority with fn output(self, logger) {
  logger.write_string(@debug.to_string(self))
}

///|
/// One value with each payload type of the compatibility list.
#derive(Eq, Debug)
pub(all) struct Sample {
  user_name : String
  priority : Priority
  data : Bytes
  sent_at : @signalr.Timestamp
  total : Int64
  grid : Array[Array[Int32]]
}

///|
pub extend Sample with Eq::{equal, not_equal}

///|
pub extend Sample with @debug.Debug::{to_repr}

///|
let sample : @signalr.Codec[Sample] = @signalr.record6(
  (user_name, priority, data, sent_at, total, grid) => {
    user_name,
    priority,
    data,
    sent_at,
    total,
    grid,
  },
  @signalr.field("user_name", @signalr.string(), s => s.user_name),
  @signalr.field("priority", @signalr.enumeration([Low, Normal, High]), s => {
    s.priority
  }),
  @signalr.field("data", @signalr.bytes(), s => s.data),
  @signalr.field("sent_at", @signalr.timestamp(), s => s.sent_at),
  @signalr.field("total", @signalr.int64(), s => s.total),
  @signalr.field("grid", @signalr.array(@signalr.array(@signalr.int())), s => {
    s.grid
  }),
)

///|
/// A hub method with text arguments and no result.
fn text_method(text : String) -> @signalr.HubMethod[String, Unit] {
  @signalr.HubMethod::call(
    name(text),
    @signalr.args1(@signalr.string()),
    @signalr.unit(),
  )
}

///|
fn two_texts(text : String) -> @signalr.HubMethod[(String, String), Unit] {
  @signalr.HubMethod::call(
    name(text),
    @signalr.args2(@signalr.string(), @signalr.string()),
    @signalr.unit(),
  )
}

///|
/// Adds two numbers.
pub let add : @signalr.HubMethod[(Int32, Int32), Int32] = @signalr.HubMethod::call(
  name("add"),
  @signalr.args2(@signalr.int(), @signalr.int()),
  @signalr.int(),
)

///|
/// Keeps a text. `was_seen` tells if the hub has it.
pub let log : @signalr.HubMethod[String, Unit] = text_method("log")

///|
/// True when `log`, a cancelled stream or a cancelled call gave this text.
pub let was_seen : @signalr.HubMethod[String, Bool] = @signalr.HubMethod::call(
  name("wasSeen"),
  @signalr.args1(@signalr.string()),
  @signalr.bool(),
)

///|
/// Sends the numbers from 1 to the argument.
pub let counter : @signalr.HubMethod[Int32, Int32] = @signalr.HubMethod::stream(
  name("counter"),
  @signalr.args1(@signalr.int()),
  @signalr.int(),
)

///|
/// Adds the items of one upload stream to the argument.
pub let sum : @signalr.HubMethod[Int32, Int32] = @signalr.HubMethod::call(
  name("sum"),
  @signalr.args1(@signalr.int()),
  @signalr.int(),
)

///|
/// Sends numbers until it is cancelled, and then keeps the text.
pub let endless : @signalr.HubMethod[String, Int32] = @signalr.HubMethod::stream(
  name("endless"),
  @signalr.args1(@signalr.string()),
  @signalr.int(),
)

///|
/// Waits until it is cancelled, and then keeps the text.
pub let slow : @signalr.HubMethod[String, Unit] = text_method("slow")

///|
pub let join : @signalr.HubMethod[String, Unit] = text_method("join")

///|
pub let to_others : @signalr.HubMethod[String, Unit] = text_method("toOthers")

///|
pub let to_group : @signalr.HubMethod[(String, String), Unit] = two_texts(
  "toGroup",
)

///|
pub let to_others_in_group : @signalr.HubMethod[(String, String), Unit] = two_texts(
  "toOthersInGroup",
)

///|
pub let to_user : @signalr.HubMethod[(String, String), Unit] = two_texts(
  "toUser",
)

///|
/// Asks the caller to `confirm` and gives the answer.
pub let ask : @signalr.HubMethod[Unit, Bool] = @signalr.HubMethod::call(
  name("ask"),
  @signalr.args0(),
  @signalr.bool(),
)

///|
/// Gives its argument back.
pub let echo : @signalr.HubMethod[Sample, Sample] = @signalr.HubMethod::call(
  name("echo"),
  @signalr.args1(sample),
  sample,
)

///|
/// Sends its argument to the caller with `receive_sample`.
pub let send_sample : @signalr.HubMethod[Sample, Unit] = @signalr.HubMethod::call(
  name("sendSample"),
  @signalr.args1(sample),
  @signalr.unit(),
)

///|
/// Stops the server program in a graceful way.
pub let shutdown : @signalr.HubMethod[Unit, Unit] = @signalr.HubMethod::call(
  name("shutdown"),
  @signalr.args0(),
  @signalr.unit(),
)

///|
pub let note : @signalr.ClientMethod[String] = @signalr.ClientMethod::new(
  name("note"),
  @signalr.args1(@signalr.string()),
)

///|
pub let receive_sample : @signalr.ClientMethod[Sample] = @signalr.ClientMethod::new(
  name("receiveSample"),
  @signalr.args1(sample),
)

///|
pub let confirm : @signalr.ClientCall[Unit, Bool] = @signalr.ClientCall::new(
  name("confirm"),
  @signalr.args0(),
  @signalr.bool(),
)

///|
/// The contract of the hub.
pub fn contract() -> @signalr.HubContract raise {
  @signalr.HubContract::new(@signalr.HubName::parse("scenarios"))
  .server(add)
  .server(log)
  .server(was_seen)
  .server(counter)
  .server(sum)
  .server(endless)
  .server(slow)
  .server(join)
  .server(to_others)
  .server(to_group)
  .server(to_others_in_group)
  .server(to_user)
  .server(ask)
  .server(echo)
  .server(send_sample)
  .server(shutdown)
  .client(note)
  .client(receive_sample)
  .client_call(confirm)
}
