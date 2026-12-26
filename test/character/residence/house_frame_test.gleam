//// A prop's report beside a house, at the character's rule: on plot 0 the client measures a
//// decor from the foundation prop of the standing plug's own map, so the report is judged in
//// that plug's frame. Expected values come from these places.
//// - `plug.foundation_prop`: the prop's place for each listed plug, read from the client's map
////   files; every one turns a quarter about y (x' = z, z' = -x) but those of 530 and 534, which
////   do not turn. Only plug 531 was seen on a real client.
//// - HousingDecorInfo 49 is a chair, which the server stands.

import character/world_entry_support as support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_rule.{type Out, type Rules, ToUnit}
import genesis_prime/data/message/float32
import genesis_prime/data/message/housing_decor_asked
import genesis_prime/data/message/housing_decor_prop_report.{
  HousingDecorPropReport,
}
import genesis_prime/data/table/id.{HousingDecorInfoId}
import genesis_prime/map/message as map_message
import genesis_prime/platform/store/store.{
  DecorPosition, FreeDecor, HeldDecor, HousedResidence, Placement,
}
import genesis_prime/unit/message as unit_message
import gleam/int
import gleam/list
import gleam/option.{Some}
import support/character_rule_driver_support as driver
import support/decor_entry_support
import support/decor_rule_support
import tools/owned_test

const residence_id = 9

const realm = 1

const decor_id = 1_099_511_627_776

/// Where each listed plug's foundation prop stands, and whether it turns.
const origins = [
  #(80, 1470.762, -715.271, 1438.971, True),
  #(83, 1471.342, -715.081, 1443.496, True),
  #(86, 1470.219, -715.081, 1441.809, True),
  #(291, 1469.281, -715.084, 1431.482, True),
  #(292, 1469.977, -714.198, 1442.105, True),
  #(293, 1471.324, -714.195, 1440.941, True),
  #(294, 1471.26, -714.413, 1440.607, True),
  #(295, 1468.502, -715.43, 1444.227, True),
  #(296, 1471.502, -715.164, 1442.586, True),
  #(297, 1472.301, -715.075, 1442.957, True),
  #(298, 1469.631, -714.008, 1439.547, True),
  #(299, 1471.965, -714.127, 1440.242, True),
  #(367, 1480.25, -715.389, 1439.844, True),
  #(530, 1471.943, -716.265, 1440.0, False),
  #(534, 1471.945, -705.321, 1438.375, False),
  #(543, 1471.994, -715.634, 1440.01, True),
  #(554, 1471.879, -714.709, 1440.141, True),
  #(557, 1480.25, -715.389, 1439.844, True),
]

/// The plugs whose decor is stored away from the middle, so a frame turned wrongly misses.
const away = [295, 367, 530, 534]

/// A chair placed on plot 0 at (x, 0.5, z), and a character on its own plot under this plug.
fn on_house(plug plug: Int, x x: Float, z z: Float) -> #(State, Rules) {
  let #(_, rules) = driver.a_medic_at(level: 3)
  let chair =
    HeldDecor(
      decor_id:,
      housing_decor_info_id: HousingDecorInfoId(49),
      color_shift_id: 0,
      placed: Some(
        Placement(
          ..decor_rule_support.placement(
            placed_type: FreeDecor,
            x: 0.0,
            y: 0.0,
          ),
          position: DecorPosition(x:, y: 0.5, z:),
        ),
      ),
    )
  let #(_, entered, _) =
    support.entry_holding_decor(
      tables: rules.tables,
      character: support.character(class: 4, faction: 166, level: 3),
      place: support.skyplot_place(),
      residence: Some(HousedResidence(
        residence_id:,
        housing_property_info_id: 35,
        house_plug_item_id: plug,
      )),
      decor: [chair],
      realm_id: realm,
    )
  #(entered, rules)
}

/// Whether the map is asked to stand the prop for a report at this place.
fn stands(
  state state: State,
  rules rules: Rules,
  x x: Float,
  y y: Float,
  z z: Float,
) -> Bool {
  let #(_, outs) =
    decor_rule_support.asks(
      state:,
      rules:,
      asked: housing_decor_asked.HousingDecorPropReport(
        HousingDecorPropReport(
          ..decor_entry_support.prop_report(
            realm:,
            residence_id:,
            decor_id:,
            info: 49,
            state: 0,
          ),
          position_x: float32.to_bits(x),
          position_y: float32.to_bits(y),
          position_z: float32.to_bits(z),
        ),
      ),
      place: support.skyplot_place(),
    )
  list.any(outs, fn(out: Out) {
    case out {
      ToUnit(unit_message.TellMap(told: map_message.StandProp(..), ..)) -> True
      _ -> False
    }
  })
}

pub fn a_prop_report_is_judged_in_the_standing_houses_frame_test() {
  use <- owned_test.run(60_000)
  list.each(origins, fn(row) {
    let #(plug, origin_x, origin_y, origin_z, turned) = row
    let #(x, z) = case list.contains(away, plug) {
      True -> #(20.0, -15.0)
      False -> #(1.0, 2.0)
    }
    let #(state, rules) = on_house(plug:, x:, z:)
    let #(at_x, at_z) = case turned {
      True -> #(origin_x +. z, origin_z -. x)
      False -> #(origin_x +. x, origin_z +. z)
    }
    assert stands(state:, rules:, x: at_x, y: origin_y +. 0.5, z: at_z)
      as { "plug " <> int.to_string(plug) <> " at its own frame" }
  })
  // The plain frame of the plot is refused where the house's frame is more than 5 units off it.
  let #(state, rules) = on_house(plug: 534, x: 20.0, z: -15.0)
  assert !stands(state:, rules:, x: 1457.0, y: -714.5, z: 1420.0)
}
