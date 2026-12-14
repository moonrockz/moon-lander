///|
/// Parse a stable slot ID in the range from zero to max_pool_size minus one.
pub fn Slot::from_int(index : Int32) -> Slot raise ElasticPolicyError {
  if index < 0 || index >= max_pool_size {
    raise InvalidSlot(index)
  }
  { index, }
}

///|
/// A nonempty set of distinct logical slots at one instant.
pub struct Membership {
  priv slots : ReadOnlyArray[Slot]
}

///|
/// Make a snapshot from the slot IDs. A slot ID may occur only once.
pub fn Membership::Membership(
  slots : ReadOnlyArray[Slot],
) -> Membership raise ElasticPolicyError {
  if slots.is_empty() {
    raise EmptyMembership
  }
  let mut seen = 0UL
  for slot in slots {
    let bit = 1UL << slot.index
    if (seen & bit) != 0UL {
      raise DuplicateSlot(slot)
    }
    seen = seen | bit
  }
  { slots, }
}

///|
/// Logical slots in the order in which they were supplied.
pub fn Membership::slots(self : Membership) -> ReadOnlyArray[Slot] {
  self.slots
}

///|
/// Select the slot with the highest score. The lowest slot ID wins a tie.
/// The result is independent of the order of the slots.
pub fn Membership::select(self : Membership, hash : UInt64) -> Slot {
  select_member(hash, self.slots[0], self.slots[1:])
}

///|
/// Stable unsigned rendezvous score. Use the same key hash across all
/// producers. Only the logical slot ID contributes to the slot part.
pub fn rendezvous_score(hash : UInt64, slot : Slot) -> UInt64 {
  let x = hash ^ ((slot.index + 1).to_uint64() * 0x9e3779b97f4a7c15UL)
  let x = (x ^ (x >> 30)) * 0xbf58476d1ce4e5b9UL
  let x = (x ^ (x >> 27)) * 0x94d049bb133111ebUL
  x ^ (x >> 31)
}

///|
fn higher_rank(
  score : UInt64,
  candidate : Slot,
  best : UInt64,
  owner : Slot,
) -> Bool {
  score > best || (score == best && candidate.index < owner.index)
}

///|
fn select_member(hash : UInt64, first : Slot, rest : ArrayView[Slot]) -> Slot {
  let mut owner = first
  let mut best = rendezvous_score(hash, first)
  for slot in rest {
    let score = rendezvous_score(hash, slot)
    if higher_rank(score, slot, best, owner) {
      best = score
      owner = slot
    }
  }
  owner
}

///|
/// The winner before the addition outranks every other current slot.
/// Only the candidate can displace that winner.
fn candidate_wins(hash : UInt64, candidate : Slot, owner : Slot) -> Bool {
  higher_rank(
    rendezvous_score(hash, candidate),
    candidate,
    rendezvous_score(hash, owner),
    owner,
  )
}

///|
/// Both keys currently belong to the same slot. Growth can help only when
/// the candidate wins exactly one of the keys. Equal hashes cannot separate.
fn ElasticPolicy::separates(
  self : ElasticPolicy,
  candidate~ : Slot,
  owner~ : Slot,
  waiting_hash~ : UInt64,
  other_hash~ : UInt64,
) -> Bool {
  self.minimum != self.maximum &&
  candidate_wins(waiting_hash, candidate, owner) !=
  candidate_wins(other_hash, candidate, owner)
}
