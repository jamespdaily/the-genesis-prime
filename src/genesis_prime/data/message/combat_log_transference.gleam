//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: a combat log entry of type 15: damage that
//// paid health back, the damage as a damage line shows it (the damage without
//// the overkill, its type, the shield part, the absorbed part, the overkill
//// and the glance amount), whether the target was vulnerable, the heals it
//// paid, then the cast data: the caster, the target, the Spell4 and the combat
//// result. Its fields are listed in `schema.toml` with the client's evidence,
//// and the fact file's `0x14009f6b0` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import genesis_prime/data/message/combat_result.{type CombatResult}
import genesis_prime/data/message/damage_type.{type DamageType}
import genesis_prime/data/message/transference_heal.{type TransferenceHeal}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type CombatLogTransference {
  CombatLogTransference(
    damage_amount: Int,
    damage_type: DamageType,
    shield: Int,
    absorption: Int,
    overkill: Int,
    glance_amount: Int,
    /// Open: Is the struck foe in its moment of opportunity when a drain hits
    /// it? The server does not tell the caster.
    /// Safe by `opcode.0x247.transference`: the client's code gives this field
    /// no use the server needs, and that fact shows its value is safe.
    target_vulnerable: Int,
    heals: List(TransferenceHeal),
    caster_unit_id: Int,
    target_unit_id: Int,
    spell4_id: Int,
    combat_result: CombatResult,
  )
}

/// Writes the record's fields to the stream.
pub fn write(
  writer writer: Writer,
  record record: CombatLogTransference,
) -> Writer {
  writer
  |> bit_stream.write_constant("kind", 15, 6)
  |> bit_stream.write_unsigned("damage_amount", record.damage_amount, 32)
  |> bit_stream.write_unsigned(
    "damage_type",
    damage_type.to_value(record.damage_type),
    3,
  )
  |> bit_stream.write_unsigned("shield", record.shield, 32)
  |> bit_stream.write_unsigned("absorption", record.absorption, 32)
  |> bit_stream.write_unsigned("overkill", record.overkill, 32)
  |> bit_stream.write_unsigned("glance_amount", record.glance_amount, 32)
  |> bit_stream.write_unsigned("target_vulnerable", record.target_vulnerable, 1)
  |> bit_stream.write_array("heals", record.heals, 32, transference_heal.write)
  |> bit_stream.write_unsigned("caster_unit_id", record.caster_unit_id, 32)
  |> bit_stream.write_unsigned("target_unit_id", record.target_unit_id, 32)
  |> bit_stream.write_unsigned("spell4_id", record.spell4_id, 18)
  |> bit_stream.write_unsigned(
    "combat_result",
    combat_result.to_value(record.combat_result),
    4,
  )
}

/// Reads the record from the stream, and the stream after it.
pub fn read(
  reader: Reader,
) -> Result(#(CombatLogTransference, Reader), DecodeError) {
  use reader <- result.try(bit_stream.read_constant(reader, "kind", 6, 15))
  use #(damage_amount, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(damage_type, reader) <- result.try(bit_stream.read_unsigned(reader, 3))
  let damage_type = damage_type.from_value(damage_type)
  use #(shield, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(absorption, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(overkill, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(glance_amount, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(target_vulnerable, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    1,
  ))
  use #(heals, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    transference_heal.read,
  ))
  use #(caster_unit_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(target_unit_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(spell4_id, reader) <- result.try(bit_stream.read_unsigned(reader, 18))
  use #(combat_result, reader) <- result.try(bit_stream.read_unsigned(reader, 4))
  let combat_result = combat_result.from_value(combat_result)
  Ok(#(
    CombatLogTransference(
      damage_amount:,
      damage_type:,
      shield:,
      absorption:,
      overkill:,
      glance_amount:,
      target_vulnerable:,
      heals:,
      caster_unit_id:,
      target_unit_id:,
      spell4_id:,
      combat_result:,
    ),
    reader,
  ))
}
