---
title: Streams
summary: Send many values in one call, from the hub to a client or from a client to the hub.
order: 5
---
# Streams

Use a stream when one call gives many values over time, for example progress, prices or
the rows of a large report. The client sees each value when it arrives.

| Direction | Hub side | JavaScript side |
| --- | --- | --- |
| Hub to client | `on_stream` and `emit` | `connection.stream(...)` |
| Client to hub | `context.read_upload` | `signalR.Subject` |

## From the hub to a client

Declare the method with `HubMethod::stream`. The last codec is the type of one item.

```moonbit notest
pub let countdown : @signalr.HubMethod[Int32, Int32] = @signalr.HubMethod::stream(
  name("countdown"),
  @signalr.args1(@signalr.int()),
  @signalr.int(),
)
```

The handler gets a function `emit`. Each call sends one item, and the stream ends when the
handler returns:

```moonbit notest
  .on_stream(countdown, (_, from, emit) => {
    for n = from; n > 0; n = n - 1 {
      emit(n)
      @async.sleep(1000)
    }
  })
```

In JavaScript:

```javascript
const subscription = connection.stream("countdown", 5).subscribe({
  next: (n) => console.log(n),
  complete: () => console.log("done"),
  error: (error) => console.error(error),
});

// To stop early:
subscription.dispose();
```

In .NET:

```csharp
await foreach (var n in connection.StreamAsync<int>("countdown", 5))
{
    Console.WriteLine(n);
}
```

In MoonBit:

```moonbit notest
  connection.stream(countdown, 5, n => println("\{n}..."))
```

When the client stops early or disconnects, the hub cancels your handler. Put cleanup in a
`defer` block, which then runs also.

`emit` waits when the client reads slowly. You do not need your own buffer.

## From a client to the hub

The client sends a stream next to the normal arguments. So `average`, which takes only a
stream of numbers, has no arguments in the contract:

```moonbit notest
pub let average : @signalr.HubMethod[Unit, Double] = @signalr.HubMethod::call(
  name("average"),
  @signalr.args0(),
  @signalr.double(),
)
```

The handler reads until it gets `None`, which is the end of the stream:

```moonbit notest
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
```

In JavaScript:

```javascript
const numbers = new signalR.Subject();
const result = connection.invoke("average", numbers);
for (const n of [1, 2, 6]) numbers.next(n);
numbers.complete();
console.log(await result); // 3
```

In .NET, pass an `IAsyncEnumerable<double>` or a `ChannelReader<double>` as the argument. In
MoonBit:

```moonbit notest
  let numbers = @client.Upload::new(@signalr.double(), send => {
    for number in [1.0, 2.0, 6.0] {
      send(number)
    }
  })
  let result = connection.invoke(average, (), uploads=[numbers])
```

## One call at a time

The hub runs the calls of one connection in order, one at a time. A stream is different in one
direction:

| Running call | The next call of the same client |
| --- | --- |
| A normal call, or one that reads an upload, such as `average` | Waits until it ends |
| A stream to the client, such as `countdown` | Starts at once |

So a page can show a `countdown` and call other methods. If calls must also run while a long upload
runs, set `parallel_calls` in [`ServerOptions`](production.md#limits), or open a second connection.

## Large data

One message has a limit of 32 KiB by default. Send a large file in parts as an upload
stream, or use a normal HTTP upload and send only its address through the hub.
