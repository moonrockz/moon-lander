///|
#external
pub type ServiceTable

///|
#external
type Raw

///|
pub struct Plugin { priv raw : Raw }

///|
extern "C" fn open_(t : ServiceTable) -> Raw = "spike_open"

///|
extern "C" fn is_null(r : Raw) -> Bool = "spike_is_null"

///|
#borrow(request)
extern "C" fn call_(p : Raw, op : Int, request : Bytes, n : Int) -> Int = "spike_call"

///|
extern "C" fn take_out(p : Raw) -> Bytes = "spike_take_out"

///|
extern "C" fn take_log(p : Raw) -> Bytes = "spike_take_log"

///|
extern "C" fn take_wake(p : Raw) -> Bool = "spike_take_wake"

///|
extern "C" fn close_(p : Raw) = "spike_close"

///|
pub fn Plugin::open(t : ServiceTable) -> Plugin? {
  let raw = open_(t)
  if is_null(raw) { None } else { Some({ raw, }) }
}

///|
pub fn Plugin::call(self : Plugin, op : Int, request : Bytes) -> (Int, Bytes) {
  let status = call_(self.raw, op, request, request.length())
  (status, take_out(self.raw))
}

///|
pub fn Plugin::take_log(self : Plugin) -> String { @utf8.decode_lossy(take_log(self.raw)) }

///|
pub fn Plugin::take_wake(self : Plugin) -> Bool { take_wake(self.raw) }

///|
pub fn Plugin::close(self : Plugin) -> Unit { close_(self.raw) }
