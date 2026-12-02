///|
/// Parse JSON text. Duplicate keys in an object are an error.
fn parse_json(text : StringView) -> Json raise ProtocolError {
  @json.parse(text, reject_duplicate_keys=true, preserve_number_repr=true) catch {
    err => raise InvalidJson(detail=err.to_string())
  }
}

///|
/// True when `text` is an integer literal: an optional `-` and digits only.
fn is_integer_literal(text : StringView) -> Bool {
  let digits = if text.has_prefix("-") { text[1:] } else { text }
  !digits.is_empty() && digits.iter().all(is_ascii_digit)
}

///|
/// The payload value of a JSON value. An integer literal gives `Int`, or `UInt`
/// above the range of `Int64`. Another number gives `Double`. A JSON string
/// stays a string: a codec reads Base64 bytes and timestamps from it.
pub fn HubValue::from_json(json : Json) -> HubValue raise ProtocolError {
  match json {
    Null => Null
    True => Bool(true)
    False => Bool(false)
    Number(value, repr~) => number_value(value, repr)
    String(text) => String(text)
    Array(items) => {
      let values = []
      for item in items {
        values.push(HubValue::from_json(item))
      }
      HubValue::array(values)
    }
    Object(map) => {
      let entries = []
      for key, value in map {
        entries.push((key, HubValue::from_json(value)))
      }
      // The parser rejects duplicate keys, so the map has unique keys.
      Map(
        HubMap::new(entries) catch {
          _ => raise InvalidJson(detail="duplicate key")
        },
      )
    }
  }
}

///|
fn number_value(value : Double, repr : String?) -> HubValue raise ProtocolError {
  let text = repr.unwrap_or(value.to_string())
  if is_integer_literal(text) {
    let negative = text.has_prefix("-")
    let digits = if negative { text[1:].to_owned() } else { text }
    let mut magnitude = 0UL
    let mut fits = true
    for char in digits {
      let digit = (char.to_int() - '0'.to_int()).to_uint64()
      if magnitude > (18446744073709551615UL - digit) / 10UL {
        fits = false
        break
      }
      magnitude = magnitude * 10UL + digit
    }
    if fits && !negative && magnitude > 9223372036854775807UL {
      return UInt(magnitude)
    }
    if fits && !negative {
      return Int(magnitude.reinterpret_as_int64())
    }
    if fits && magnitude <= 9223372036854775808UL {
      return Int(-(magnitude - 1UL).reinterpret_as_int64() - 1L)
    }
  }
  Double(
    FiniteDouble::parse(value) catch {
      _ => raise NumberOutOfRange(text~)
    },
  )
}

///|
/// The JSON value of a payload value: integers with their exact digits, bytes as
/// Base64 text with padding, and timestamps as ISO 8601 text in UTC.
pub fn HubValue::to_json(self : HubValue) -> Json {
  match self {
    Null => Json::null()
    Bool(flag) => Json::boolean(flag)
    Int(number) => Json::number(number.to_double(), repr=number.to_string())
    UInt(number) => Json::number(number.to_double(), repr=number.to_string())
    Double(number) => Json::number(number.value())
    String(text) => Json::string(text)
    Bytes(data) => Json::string(@base64.encode(data))
    Timestamp(instant) => Json::string(instant.to_string())
    Array(items) =>
      Json::array(items.iter().map(item => item.to_json()).collect())
    Map(map) => {
      let object : Map[String, Json] = Map([])
      for entry in map.iter() {
        object[entry.0] = entry.1.to_json()
      }
      Json::object(object)
    }
  }
}

///|
/// Read a payload value from JSON text.
pub fn HubValue::parse_json(text : StringView) -> HubValue raise ProtocolError {
  HubValue::from_json(parse_json(text))
}

///|
/// The compact JSON text of a payload value.
pub fn HubValue::to_json_text(self : HubValue) -> String {
  self.to_json().stringify()
}
