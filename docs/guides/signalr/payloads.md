---
title: Payloads
summary: Send your own types through a hub, and know the JSON that each client gets.
order: 6
---
# Payloads

A codec says how a MoonBit type looks on the wire. You already used `string()` and `int()`. This
guide builds one for a record.

## A record

```moonbit notest
pub(all) struct Message {
  user_name : String
  text : String
  mood : Mood
  sent_at : @signalr.Timestamp
  reply_to : Int32?
}
```

Give `record5` the function that builds the record, and one `field` for each property. Each
`field` has the name, the codec and the function that reads the property:

```moonbit notest
pub let message : @signalr.Codec[Message] = @signalr.record5(
  (user_name, text, mood, sent_at, reply_to) => {
    user_name,
    text,
    mood,
    sent_at,
    reply_to,
  },
  @signalr.field("user_name", @signalr.string(), m => m.user_name),
  @signalr.field("text", @signalr.string(), m => m.text),
  @signalr.field("mood", mood, m => m.mood),
  @signalr.field("sent_at", @signalr.timestamp(), m => m.sent_at),
  @signalr.field("reply_to", @signalr.option(@signalr.int()), m => m.reply_to),
)
```

Use it as any other codec:

```moonbit notest
pub let receive : @signalr.ClientMethod[Message] = @signalr.ClientMethod::new(
  name("receive"),
  @signalr.args1(message),
)
```

The browser gets this object:

```json
{
  "userName": "ana",
  "text": "hi",
  "mood": 1,
  "sentAt": "2026-12-02T10:15:00Z",
  "replyTo": null
}
```

`user_name` became `userName`, because ASP.NET Core does the same. A C# record with the
properties `UserName`, `Text`, `Mood`, `SentAt` and `ReplyTo` reads it with no attributes. Give
`property="..."` to `field` for another name.

## Enums are numbers

By default an enum is its position in the list, as in ASP.NET Core:

```moonbit notest
pub let mood : @signalr.Codec[Mood] = @signalr.enumeration([Calm, Happy, Angry])
```

> [!WARNING]
> Add a new case at the end of the list. In the middle, it changes the numbers of the cases
> after it, and old clients read the wrong case.

For text, name each case:

```moonbit notest
pub let mood_text : @signalr.Codec[Mood] = @signalr.enum_names(
  @signalr.EnumMapping::new([(Calm, "calm"), (Happy, "happy"), (Angry, "angry")]) catch {
    _ => abort("two moods have the same text")
  },
)
```

A .NET client then needs a `JsonStringEnumConverter`.

## Types and their JSON

| MoonBit | Codec | JSON |
| --- | --- | --- |
| `String` | `string()` | text |
| `Bool` | `bool()` | `true` or `false` |
| `Int32` | `int()` | number |
| `Double` | `double()` | number |
| `Int64` | `int64()` | number, up to 2^53 - 1 |
| `Int64`, full range | `int64_as_text()` | text |
| `Bytes` | `bytes()` | Base64 text |
| `Timestamp` | `timestamp()` | ISO 8601 text in UTC |
| `T?` | `option(...)` | the value or `null` |
| `Array[T]` | `array(...)` | array |

`int64()` raises an error above 2^53 - 1, because JavaScript would round the number and say
nothing. Use `int64_as_text()` for database IDs that can be larger.

## Check values at the door

`parse` runs your own constructor while the hub reads the message. Here a room name must be a
valid `GroupName`:

```moonbit notest
pub let room : @signalr.Codec[@signalr.GroupName] = @signalr.string().parse(
  @signalr.GroupName::parse,
  room => room.to_string(),
)
```

When a client sends an empty name, the handler does not run. The client gets an error that names
the argument, and the connection stays open:

```text
Failed to invoke 'post': arguments[0]: the value is not valid
```

## Change a contract later

A client ignores properties that it does not know, and so does the hub. These changes keep old
clients alive:

- Add a method.
- Add a record property with `option(...)`.

Another number of arguments breaks them. Take one record as the only argument when you expect a
method to grow.
