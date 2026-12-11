//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0262 (unit_create_pinata), server to client: creates a unit of
//// type 18, a loot pinata: the Creature2 id, which is 0 or a row the client
//// has (else the client refuses the create), the item id and count of the loot
//// it stands for and the loot type, whose table row names the unit (the
//// creature's own name only when that row is missing), then the values of a
//// player's create as a static object's (the stats; the movement commands;
//// both factions; the world object the unit claims; the display info). Its
//// fields are listed in `schema.toml` with the client's evidence, and the fact
//// file's `0x140096540` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/unit_create_tail.{type UnitCreateTail}
import gleam/result

/// The message's number.
pub const message_id = 0x0262

/// The body of message 0x0262, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type UnitCreatePinata {
  UnitCreatePinata(
    unit_id: Int,
    /// Open: Which Creature2 id should a pickup unit carry: the killed
    /// creature's, or 0? The client fails the create for a non-zero id it has
    /// no creature row for (0x140456960, after its type switch:
    /// FindCreatureInfo then the 'unknown creatureId' error and 0x80004005) and
    /// skips the lookup for 0; with a row it takes the creature for the unit
    /// (SetUnitCreature: the creature's name only when the loot type's row
    /// names none, and its properties with their defaults); what else a real id
    /// changes for a pickup unit was not traced, and the server sends 0.
    creature_id: Int,
    item_id: Int,
    /// Open: What does the client do with the pinata's count? The reader keeps
    /// it at the record's 0x10 and InitUnitFromCreate's case for type 18 does
    /// not read it (0x140096540).
    item_count: Int,
    loot_type: Int,
    /// Open: What do a display info, an outfit info and two factions of 0 do
    /// for a pickup unit? The client applies the message's display info
    /// (SetUnitDisplayInfo 0x14047c210), outfit info (SetUnitOutfitInfo
    /// 0x14047c320), faction and base faction (SetUnitFaction,
    /// SetUnitBaseFaction) to every unit type (0x140456960); 0 sets no display
    /// info and no outfit info, but what a pickup unit then shows and what a
    /// faction of 0 does for it were not traced; the server sends 0 for all
    /// four.
    tail: UnitCreateTail,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: UnitCreatePinata) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("unit_id", message.unit_id, 32)
  |> bit_stream.write_constant("unit_type", 18, 6)
  |> bit_stream.write_unsigned("creature_id", message.creature_id, 18)
  |> bit_stream.write_unsigned("item_id", message.item_id, 32)
  |> bit_stream.write_unsigned("item_count", message.item_count, 32)
  |> bit_stream.write_unsigned("loot_type", message.loot_type, 4)
  |> unit_create_tail.write(message.tail)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(UnitCreatePinata, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(unit_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use reader <- result.try(bit_stream.read_constant(reader, "unit_type", 6, 18))
  use #(creature_id, reader) <- result.try(bit_stream.read_unsigned(reader, 18))
  use #(item_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(item_count, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(loot_type, reader) <- result.try(bit_stream.read_unsigned(reader, 4))
  use #(tail, reader) <- result.try(unit_create_tail.read(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(UnitCreatePinata(
    unit_id:,
    creature_id:,
    item_id:,
    item_count:,
    loot_type:,
    tail:,
  ))
}
