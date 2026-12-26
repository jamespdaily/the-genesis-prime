//// The wire entry of a decor in a crate, for the decor tests (`opcode.0x4de.decor_entry`): type
//// 0, the plot index 0x7fffffff for no plot, no scale or position, and the rotation of no turn.

import genesis_prime/data/message/decor_entry.{type DecorEntry, DecorEntry}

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
