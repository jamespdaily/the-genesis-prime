//// What a sitting bot sends to take the loot it kills (`--hunt` with `--loot`): after the
//// first kill it takes one drop with a click's take (0x014F), after the second it vacuums
//// the rest (0x01AD).
////
//// ```
//// the hunt's kills, 0x07F2, 0x0262 of type 18, ─▶ took ─▶ step ─▶ [WalkTo, Take]   after kill 1
//// 0x0355, 0x08A1, 0x08A5, the bot's place                        [Vacuum]          after kill 2
//// ```

/// A place as the client sends and the server tells it: x, y, z.
pub type Place =
  #(Float, Float, Float)

/// One drop of a loot notice (0x07F2), the fields the rule judges.
pub type Item {
  Item(
    loot_id: Int,
    loot_type: Int,
    item_id: Int,
    can_loot: Int,
    explosion: Int,
  )
}

/// What the server told the rule, and what the hunt did.
pub type Heard {
  /// The hunt killed this unit.
  Killed(unit_id: Int)
  /// 0x07F2: the loot of a corpse; `explosion` is the message's own bit.
  Notified(
    owner_unit_id: Int,
    parent_unit_id: Int,
    explosion: Int,
    items: List(Item),
  )
  /// 0x0262 of type 18: a pickup unit, whose unit id is its loot id.
  PickupShown(loot_id: Int, item_id: Int, place: Place)
  /// 0x0355: a pickup unit is gone.
  PickupGone(loot_id: Int)
  /// 0x08A1: the corpse's loot is gone.
  Removed(owner_unit_id: Int)
  /// 0x08A5: a drop was taken.
  Taken(owner_unit_id: Int, looter_unit_id: Int, loot_id: Int, item_id: Int)
  /// 0x0111: an item was added to the bag for this reason.
  ItemAdded(item_id: Int, reason: Int)
  /// The bot stands here.
  Placed(place: Place)
  /// The bot's own unit died.
  OwnDied
}

/// What the rule has the bot send.
pub type Send {
  /// 0x0637 to this place, the pickup's.
  WalkTo(place: Place)
  /// 0x014F with the one-item bit clear.
  Take(owner_unit_id: Int, loot_id: Int)
  /// 0x01AD, which takes the drops of these loot ids, in this order.
  Vacuum(loot_ids: List(Int))
}

/// The range of a click's take, in world units.
pub const take_range = 5.0

/// The range of a vacuum for loot that is not cash, in world units.
pub const vacuum_range = 30.0

/// The loot type of cash.
pub const cash_loot_type = 2

/// How long the rule waits after a kill for the loot's answer, in milliseconds.
pub const window_ms = 10_000

/// What the rule has decided and been told.
pub opaque type Loot {
  Loot(own_unit_id: Int)
}

/// The rule of the bot with this own unit id.
pub fn new(own_unit_id own_unit_id: Int) -> Loot {
  Loot(own_unit_id:)
}

/// The rule after it was told something at `at_ms` since the sitting began.
pub fn took(loot _loot: Loot, heard _heard: Heard, at_ms _at_ms: Int) -> Loot {
  panic as "the loot rule reads what the server told"
}

/// What the rule sends at `at_ms`, and the rule after it.
pub fn step(loot _loot: Loot, at_ms _at_ms: Int) -> #(Loot, List(Send)) {
  panic as "the loot rule steps"
}

/// Whether the hunt waits for the loot of its first kill: the take is not answered and its
/// window has not passed.
pub fn waiting(loot _loot: Loot, at_ms _at_ms: Int) -> Bool {
  panic as "the loot rule says whether the hunt waits"
}
