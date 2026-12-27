//// The wire entry of a decor, for the decor tests (`opcode.0x4de.decor_entry`): in the crate,
//// type 0, the plot index 0x7fffffff for no plot, no scale or position, and the rotation of no
//// turn; placed, type 4, 6 or 8. And the prop report a client sends by itself (`opcode.0x4e6`).

import genesis_prime/data/message/decor_entry.{type DecorEntry, DecorEntry}
import genesis_prime/data/message/float32
import genesis_prime/data/message/housing_decor_prop_report.{
  type HousingDecorPropReport, HousingDecorPropReport,
}
import genesis_prime/data/message/housing_decor_update.{HousingDecorUpdate}
import genesis_prime/platform/store/store.{
  type HeldDecor, FreeDecor, LandscapeDecor, MannequinDecor,
}
import gleam/option.{None, Some}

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

/// The entry that names `held` as it stands: its id, info id and colour and, placed, its type,
/// position and link.
pub fn held_entry(
  realm realm: Int,
  residence_id residence_id: Int,
  held held: HeldDecor,
) -> DecorEntry {
  let named =
    crate_entry(
      realm:,
      residence_id:,
      decor_id: held.decor_id,
      info: held.housing_decor_info_id.value,
      colour: held.color_shift_id,
    )
  case held.placed {
    None -> named
    Some(placement) -> {
      let decor_type = case placement.placed_type {
        FreeDecor -> 4
        LandscapeDecor -> 6
        MannequinDecor -> 8
      }
      let stood =
        placed(
          entry: named,
          decor_type:,
          x: placement.position.x,
          y: placement.position.y,
          z: placement.position.z,
        )
      DecorEntry(
        ..stood,
        mannequin_word: placement.mannequin_word,
        parent_decor_id: option.unwrap(placement.parent_decor_id, 0),
      )
    }
  }
}

/// A 0x04E6 of this id, info id and state, with no position and no turn.
pub fn prop_report(
  realm realm: Int,
  residence_id residence_id: Int,
  decor_id decor_id: Int,
  info info: Int,
  state state: Int,
) -> HousingDecorPropReport {
  HousingDecorPropReport(
    residence_realm: realm,
    residence_id:,
    decor_id:,
    housing_decor_info_id: info,
    state:,
    position_x: 0,
    position_y: 0,
    position_z: 0,
    rotation_x: 0,
    rotation_y: 0,
    rotation_z: 0,
    rotation_w: 0x3F800000,
  )
}

/// Where a real client reported the prop of a chair (HousingDecorInfo 49) stored at x 10, y 0.5,
/// z 20 on plot 0.
pub const chair_at = #(
  1491.9940185546875,
  -715.3342895507812,
  1429.9998779296875,
)

/// The 0x04E6 the client sent for that chair's prop, at `chair_at` with its turn.
pub fn chair_report(
  realm realm: Int,
  residence_id residence_id: Int,
  decor_id decor_id: Int,
  state state: Int,
) -> HousingDecorPropReport {
  HousingDecorPropReport(
    ..prop_report(realm:, residence_id:, decor_id:, info: 49, state:),
    position_x: float32.to_bits(chair_at.0),
    position_y: float32.to_bits(chair_at.1),
    position_z: float32.to_bits(chair_at.2),
    rotation_y: float32.to_bits(0.7071065902709961),
    rotation_w: float32.to_bits(0.70710688829422),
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
