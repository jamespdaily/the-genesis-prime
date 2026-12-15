//// The item sweep: a bot grants itself each item the client gives a spell, uses it as the client
//// does (0x943), lists the server's answer, and deletes what the use left.
////
//// ```
//// expectation (raw rows) ─▶ !item ─▶ use (0x943) ─▶ frames, stamped ─▶ answer ─▶ Row ─▶ gate lines
//// ```

import bots/game_client
import bots/item_sweep/answer.{type Answer}
import bots/item_sweep/expect.{type Expected}
import bots/item_sweep/gate
import genesis_prime/data/gap
import genesis_prime/data/message/item_place.{type ItemPlace}
import genesis_prime/data/message/item_use.{type ItemUse}
import genesis_prime/platform/socket/frame.{type Frame}

/// One item's result: the answer to its use, how many items the bag held at most while it was
/// used, and how many it held after the bot deleted what the use left.
pub type Row {
  Row(expected: Expected, answer: Answer, held_peak: Int, held_after: Int)
}

/// The player the sweep uses items for: its connection, its own unit, the unit of the creature
/// its Targeted spells are cast at, how it reads what the server wrote, and how it lets time
/// pass.
pub type Seat {
  Seat(
    game: game_client.Game,
    own_unit: Int,
    creature: Int,
    read: fn(BitArray) -> #(List(Frame), BitArray),
    advance: fn(Int) -> Nil,
  )
}

/// What a sweep did: a row for each item, and the bytes read beyond the last frame.
pub type Sweep {
  Sweep(rows: List(Row), have: BitArray)
}

/// The use the client sends for the item at the place: the item's place, the unit its spell's
/// target mechanic picks (the caster's own unit, the unit the player has targeted, or none for
/// the ground), and the second place the client sends with every use.
pub fn use_message(
  expected expected: Expected,
  place place: ItemPlace,
  own_unit own_unit: Int,
  picked picked: Int,
  client_cast_id client_cast_id: Int,
) -> ItemUse {
  let _ = #(expected, place, own_unit, picked, client_cast_id)
  todo as "the use message"
}

/// Uses each item once, one after the other.
pub fn sweep(
  seat seat: Seat,
  have have: BitArray,
  items items: List(Expected),
) -> Sweep {
  let _ = #(seat, have, items)
  todo as "the sweep"
}

/// The rows as the gate reads them.
pub fn lines(rows rows: List(Row)) -> List(gate.Line) {
  let _ = rows
  todo as "the gate lines"
}

/// The rows as the table a person reads.
pub fn table(rows rows: List(Row)) -> String {
  let _ = rows
  todo as "the table"
}

/// What the sweep leaves unread, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  todo as "the gaps"
}
