# signalr-payload-codecs Specification

## Purpose

Convert typed MoonBit values to and from the arguments, stream items and results
of SignalR messages. One codec describes a type once and works with each hub
protocol encoding. Decoding is the boundary where raw values become domain types.

Example: a codec for a chat message gives this JSON for a .NET client, with the
property names in camelCase, as System.Text.Json Web defaults write them:

```json
{"userName":"ana","text":"hi","sentAt":"2026-12-01T10:15:00Z","priority":2}
```

## Requirements

### Requirement: Format-neutral payload values

Payloads SHALL pass through a neutral value tree with the cases null, boolean,
64-bit signed integer, 64-bit unsigned integer, double, string, bytes, timestamp,
array and map with unique string keys. Each encoding MUST be able to write every
value of the tree. Each map MUST keep the order in which its keys were added.

#### Scenario: Duplicate key

- **WHEN** a program adds the key `a` two times to one map value
- **THEN** the constructor raises a typed error that names the key `a`

#### Scenario: Map order

- **WHEN** a map value gets the keys `b` and then `a`
- **THEN** the JSON encoding writes `b` before `a`

### Requirement: Codec round trip

A codec for a type SHALL encode a value to the neutral tree and decode the tree to
the value. For each codec that the library provides, decoding the encoded form of a
value MUST give an equal value.

#### Scenario: Round trip of a record

- **WHEN** a record codec encodes a chat message and decodes the result
- **THEN** the decoded message equals the original message

#### Scenario: Round trip of a tuple of arguments

- **WHEN** a codec for two arguments encodes `("ana", 3)` and decodes the result
- **THEN** the result is `("ana", 3)`

### Requirement: Decoding runs smart constructors

A codec for a domain type SHALL build the value only through the smart constructor
of that type. A decode failure MUST be a typed error that holds the path to the
failed value and the error of the smart constructor.

#### Scenario: Invalid user name in an argument

- **WHEN** argument 0 holds the text `""` and its codec uses a user name constructor that rejects empty text
- **THEN** decoding raises an error with the path `arguments[0]` and the user name error

#### Scenario: Valid user name

- **WHEN** argument 0 holds the text `ana`
- **THEN** decoding gives a user name made by its smart constructor

### Requirement: Positional arguments

The arguments of a hub method SHALL be a JSON array in the order of the method
parameters. Decoding MUST fail when the number of arguments differs from the
number of parameters, and the error MUST give both numbers.

#### Scenario: Too few arguments

- **WHEN** a method with two parameters gets one argument
- **THEN** decoding raises an error that gives the numbers 2 and 1

### Requirement: Default .NET payload mapping

The default codecs SHALL match the System.Text.Json Web defaults that ASP.NET Core
SignalR uses: camelCase property names, enums as numbers, bytes as Base64 text in
JSON, and timestamps as ISO 8601 text in JSON. A codec MUST permit another
property name or enum form only through an explicit choice.

#### Scenario: Property name

- **WHEN** the default record codec writes the field `user_name`
- **THEN** the JSON property is `userName`

#### Scenario: Enum value

- **WHEN** the default enum codec writes the second case of an enum
- **THEN** the JSON value is the number 1

#### Scenario: Bytes in JSON

- **WHEN** the bytes codec writes the bytes `0x01 0x02`
- **THEN** the JSON value is the text `AQI=`

#### Scenario: Explicit string enum

- **WHEN** a program selects string names for an enum codec
- **THEN** the codec writes and reads the case names as text

### Requirement: Safe integers for JavaScript clients

The default 64-bit integer codec SHALL reject a value outside the range from
-(2^53 - 1) to 2^53 - 1 when it encodes or decodes. A codec that writes such
integers as text MUST be an explicit choice.

#### Scenario: Largest safe integer

- **WHEN** the default codec encodes 9007199254740991 and then 9007199254740992
- **THEN** the first succeeds, and the second raises an error that names the safe range

#### Scenario: Integer as text

- **WHEN** a program selects the text codec for 64-bit integers and encodes 9007199254740992
- **THEN** the JSON value is the text `"9007199254740992"`

### Requirement: Number decoding is strict

An integer codec SHALL reject a JSON number with a fraction or an exponent that
does not give an integer, and a number outside its range. A codec MUST NOT round a
value.

#### Scenario: Fraction for an integer

- **WHEN** an integer codec decodes `1.5`
- **THEN** it raises an error that names the value and the integer rule

#### Scenario: Integer written with an exponent

- **WHEN** an integer codec decodes `1e2`
- **THEN** it gives 100
