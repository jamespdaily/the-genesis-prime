//// The drops of the player's kills that lie for the player, kept in the character's state:
//// each kill's drop is one entry that names the corpse it came from, the loot id the client
//// knows it by and the moment its corpse's time runs out. The rule that keeps them is pure:
//// state and the time in, the new holder, the frames and the timer's move out.

import genesis_prime/data/table/id.{type Item2Id}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/deadline_timer.{type DeadlineTimer}
import gleam/int
import gleam/list
import gleam/option.{type Option}

/// The corpse a drop lies at: the unit id of the killed creature, where it lay and when, on
/// the character's monotonic clock, its corpse's time runs out.
pub type Corpse {
  Corpse(unit_id: Int, place: Place, deadline_ms: Int)
}

/// A drop: the loot id its pickup unit and its window item are known by, the item and its
/// count, and the corpse it lies at.
pub type Drop {
  Drop(loot_id: Int, item2_id: Item2Id, count: Int, corpse: Corpse)
}

/// What the holder has: the drops, and the count of loot ids given so far.
pub type Holder {
  Holder(drops: List(Drop), given: Int)
}

/// What the holder wrote and what its timer must do after a change.
pub type Held {
  Held(holder: Holder, frames: List(Frame), moves: List(DeadlineTimer))
}

/// A holder with nothing.
pub fn empty() -> Holder {
  Holder(drops: [], given: 0)
}

/// The earliest moment a drop's corpse runs out, none for an empty holder.
pub fn next_deadline(holder holder: Holder) -> Option(Int) {
  list.map(holder.drops, fn(drop) { drop.corpse.deadline_ms })
  |> list.reduce(int.min)
  |> option.from_result
}

/// How many of the item the holder holds.
pub fn count_of(holder holder: Holder, item2_id item2_id: Item2Id) -> Int {
  list.fold(holder.drops, 0, fn(total, drop) {
    case drop.item2_id == item2_id {
      True -> total + drop.count
      False -> total
    }
  })
}

/// A drop of `count` of the item at `corpse`, put in the holder at `now_ms`.
pub fn hold(
  holder _holder: Holder,
  corpse _corpse: Corpse,
  item2_id _item2_id: Item2Id,
  count _count: Int,
  now_ms _now_ms: Int,
) -> Held {
  panic as "stub: the holder's hold is not built yet"
}

/// The timer fired at `now_ms`: the drops whose corpse's time has run out are gone.
pub fn due(holder _holder: Holder, now_ms _now_ms: Int) -> Held {
  panic as "stub: the holder's due is not built yet"
}

/// The holder with its drops given up without a word, for a stay that ends.
pub fn cleared(holder _holder: Holder) -> Holder {
  panic as "stub: the holder's clear is not built yet"
}
