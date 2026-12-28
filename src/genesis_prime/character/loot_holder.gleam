//// The drops of the player's kills that lie for the player, kept in the character's state:
//// each kill's drop is one entry that names the corpse it came from, the loot id the client
//// knows it by and the moment its corpse's time runs out. The rule that keeps them is pure:
//// state and the time in, the new holder, the frames and the timer's move out.

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/loot_item.{type LootItem, LootItem}
import genesis_prime/data/message/loot_notify.{LootNotify}
import genesis_prime/data/message/loot_remove.{LootRemove}
import genesis_prime/data/message/loot_taken.{LootTaken}
import genesis_prime/data/message/unit_create_pinata
import genesis_prime/data/table/id.{type Item2Id, Item2Id}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/shared/deadline_timer.{type DeadlineTimer}
import genesis_prime/shared/unit/pinata_look.{type Look}
import genesis_prime/shared/unit/pinata_unit
import genesis_prime/shared/unit/unit_frame
import genesis_prime/shared/unit/unit_id_range
import gleam/int
import gleam/list
import gleam/option.{type Option, None}

/// The corpse a drop lies at: the unit id of the killed creature, where it lay and when, on
/// the character's monotonic clock, its corpse's time runs out.
pub type Corpse {
  Corpse(unit_id: Int, place: Place, deadline_ms: Int)
}

/// What a drop is, with the id the client reads for it: an item's Item2 row (loot type 0), or
/// cash's CurrencyType (loot type 2, `0x1405fe2f0`; a vacuum takes cash at any range:
/// `CanTakeLoot`, `0x1403a64f0`). The other kinds the client's chooser names have no drop
/// (`creature_drop.gaps`).
pub type LootKind {
  ItemLoot(item2_id: Item2Id)
  CashLoot(currency_type_id: Int)
}

/// A drop: the loot id its pickup unit and its window item are known by, the item and its
/// count, and the corpse it lies at. `can_loot` and `explosion` are the loot record's two flags
/// `CanTakeLoot` reads: it refuses a drop with `can_loot` false or `explosion` true.
pub type Drop {
  Drop(
    loot_id: Int,
    count: Int,
    corpse: Corpse,
    loot_type: LootKind,
    can_loot: Bool,
    explosion: Bool,
  )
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
    let id = case drop.loot_type {
      ItemLoot(item2_id: held) -> held.value
      CashLoot(currency_type_id:) -> currency_type_id
    }
    case id == item2_id.value {
      True -> total + drop.count
      False -> total
    }
  })
}

/// A drop of `count` of the item at `corpse`, put in the holder at `now_ms`: the client is sent
/// the loot notify of the one item, then the pickup unit it names, drawn as `look`, and the timer moves when the
/// drop's corpse ends before the earliest deadline so far. Source: `opcode.0x7f2` (one 0x07F2
/// registers the items under their loot ids, here each drop's own so the spray is one bit per
/// drop), `0x1403a64f0` (the pickup unit must be a pinata whose id the loot manager holds).
pub fn hold(
  holder holder: Holder,
  corpse corpse: Corpse,
  loot_type loot_type: LootKind,
  count count: Int,
  look look: Look,
  now_ms now_ms: Int,
) -> Held {
  let loot_id = unit_id_range.loot_id(counter: holder.given)
  let drop =
    Drop(
      loot_id:,
      count:,
      corpse:,
      loot_type:,
      can_loot: True,
      explosion: False,
    )
  let held =
    Holder(drops: list.append(holder.drops, [drop]), given: holder.given + 1)
  Held(
    holder: held,
    frames: [notify_frame(drop:), pickup_frame(drop:, look:)],
    moves: moved(before: holder, after: held, now_ms:),
  )
}

/// The timer fired at `now_ms`: the drops whose corpse's time has run out are gone, and the
/// client is sent one loot remove for each corpse that ran out and one removal of each pickup
/// unit (0x1405ff100 removes the loot by its owner, 0x14007c340 reads the bit of a removal only
/// for a unit of type 1, so a pinata's removal names the unit and a bit of 0). A holder left
/// with drops has the timer started again for the next deadline.
pub fn due(holder holder: Holder, now_ms now_ms: Int) -> Held {
  let #(gone, kept) =
    list.partition(holder.drops, fn(drop) { drop.corpse.deadline_ms <= now_ms })
  let after = Holder(..holder, drops: kept)
  let owners = list.map(gone, fn(drop) { drop.corpse.unit_id }) |> list.unique
  let removes =
    list.map(owners, fn(owner_unit_id) {
      Frame(
        message_id: loot_remove.message_id,
        body: bit_stream.must(LootRemove(owner_unit_id:), loot_remove.encode),
      )
    })
  let removals =
    list.map(gone, fn(drop) {
      unit_frame.unit_removed_frame(unit_id: drop.loot_id)
    })
  Held(
    holder: after,
    frames: list.append(removes, removals),
    // The timer that fired is not running, so it starts again for what is left.
    moves: deadline_timer.moved(
      before: None,
      after: next_deadline(holder: after),
      now_ms:,
    ),
  )
}

/// The drop the holder holds under the loot id.
pub fn find(holder holder: Holder, loot_id loot_id: Int) -> Result(Drop, Nil) {
  list.find(holder.drops, fn(drop) { drop.loot_id == loot_id })
}

/// The holder without the drop of the loot id (one the player took), and the timer's move for
/// the drops left: the earliest deadline may be the one that left.
pub fn without(
  holder holder: Holder,
  loot_id loot_id: Int,
  now_ms now_ms: Int,
) -> #(Holder, List(DeadlineTimer)) {
  let after =
    Holder(
      ..holder,
      drops: list.filter(holder.drops, fn(drop) { drop.loot_id != loot_id }),
    )
  #(after, moved(before: holder, after:, now_ms:))
}

/// The answer to a take (0x08A5): the corpse the loot lay at, the unit that took it and the item
/// as the loot window held it. The client destroys the pickup unit of the item's loot id
/// (`opcode.0x8a5`).
pub fn taken_frame(
  drop drop: Drop,
  looter_unit_id looter_unit_id: Int,
) -> Frame {
  Frame(
    message_id: loot_taken.message_id,
    body: bit_stream.must(
      LootTaken(
        owner_unit_id: drop.corpse.unit_id,
        looter_unit_id:,
        item: item_of(drop:),
      ),
      loot_taken.encode,
    ),
  )
}

/// The holder with its drops given up without a word, for a stay that ends. The count of loot
/// ids given stays, so an id is not given twice.
pub fn cleared(holder holder: Holder) -> Holder {
  Holder(..holder, drops: [])
}

fn moved(
  before before: Holder,
  after after: Holder,
  now_ms now_ms: Int,
) -> List(DeadlineTimer) {
  deadline_timer.moved(
    before: next_deadline(holder: before),
    after: next_deadline(holder: after),
    now_ms:,
  )
}

/// The loot record the client is told of the drop, in a notify and in the take's answer.
pub fn item_of(drop drop: Drop) -> LootItem {
  LootItem(
    loot_id: drop.loot_id,
    loot_type: case drop.loot_type {
      ItemLoot(..) -> 0
      CashLoot(..) -> 2
    },
    item_id: case drop.loot_type {
      ItemLoot(item2_id:) -> item2_id.value
      CashLoot(currency_type_id:) -> currency_type_id
    },
    amount: drop.count,
    can_loot: flag_word(drop.can_loot),
    requires_roll: 0,
    master_only: 0,
    explosion: flag_word(drop.explosion),
    roll_time_ms: 0,
    circuit_random: 0,
    glyph_random: 0,
    item_quality_id: 0,
    master_list: [],
  )
}

/// The client's one-bit word of a flag.
fn flag_word(flag flag: Bool) -> Int {
  case flag {
    True -> 1
    False -> 0
  }
}

fn notify_frame(drop drop: Drop) -> Frame {
  let item = item_of(drop:)
  Frame(
    message_id: loot_notify.message_id,
    body: bit_stream.must(
      LootNotify(
        owner_unit_id: drop.corpse.unit_id,
        parent_unit_id: 0,
        explosion: 0,
        items: [item],
      ),
      loot_notify.encode,
    ),
  )
}

fn pickup_frame(drop drop: Drop, look look: Look) -> Frame {
  Frame(
    message_id: unit_create_pinata.message_id,
    body: bit_stream.must(
      pinata_unit.create(
        item2_id: case drop.loot_type {
          ItemLoot(item2_id:) -> item2_id
          CashLoot(currency_type_id:) -> Item2Id(currency_type_id)
        },
        count: drop.count,
        loot_id: drop.loot_id,
        place: drop.corpse.place,
        look:,
      ),
      unit_create_pinata.encode,
    ),
  )
}
