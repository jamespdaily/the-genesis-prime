//// The wire entry of a decor in a crate, for the decor tests (`opcode.0x4de.decor_entry`): type
//// 0, the plot index 0x7fffffff for no plot, no scale or position, and the rotation of no turn.

import genesis_prime/data/message/decor_entry.{type DecorEntry, DecorEntry}
import genesis_prime/data/message/float32
import genesis_prime/data/message/housing_decor_update.{HousingDecorUpdate}

/// The crate decor `decor_id` of the residence, of HousingDecorInfo `info` in ColorShift
/// `colour`; a purchase names the decor id 0.
pub fn crate_entry(
  realm realm: Int,
  residence_id residence_id: Int,
  decor_id decor_id: Int,
  info info: Int,
  colour colour: Int,
) -> DecorEntry {
  DecorEntry(
    residence_realm: realm,
    residence_id:,
    decor_id:,
    decor_type: 0,
    mannequin_word: 0,
    hook_index: 0,
    second_hook_choice: 0,
    plot_index: 0x7fffffff,
    scale: 0,
    position_x: 0,
    position_y: 0,
    position_z: 0,
    rotation_x: 0,
    rotation_y: 0,
    rotation_z: 0,
    rotation_w: 0x3F800000,
    housing_decor_info_id: info,
    active_prop_unit_id: 0,
    parent_decor_id: 0,
    color_shift_id: colour,
  )
}

/// `entry` stood on the plot as the client writes a placed decor: the decor type, plot 0, the
/// position, no turn and scale 1.
pub fn placed(
  entry entry: DecorEntry,
  decor_type decor_type: Int,
  x x: Float,
  y y: Float,
  z z: Float,
) -> DecorEntry {
  DecorEntry(
    ..entry,
    decor_type:,
    plot_index: 0,
    scale: float32.to_bits(1.0),
    position_x: float32.to_bits(x),
    position_y: float32.to_bits(y),
    position_z: float32.to_bits(z),
  )
}

/// The 0x050B body of one press: `operation` on this one entry, paid without a token.
pub fn update_body(
  operation operation: Int,
  entry entry: DecorEntry,
) -> BitArray {
  let assert Ok(body) =
    housing_decor_update.encode(
      HousingDecorUpdate(operation:, entries: [entry], pay_with_tokens: [0]),
    )
    as "the 0x050B encodes"
  body
}
