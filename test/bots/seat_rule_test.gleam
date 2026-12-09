//// The place a sitting bot is told to stand at (`bots/sitting_bot/seat_rule`):
//// which places the client's tables hold and which they do not. Expected values
//// come from these places.
//// - The client's World and WorldZone tables: a row for each id the Map of the
////   step names (the tables' ids are in the Map; no row has id 0).
//// - The client's box for a unit's position (0x1405b5070), which `!go` enforces
////   (`dev_command.gleam`): x and z to 32768, y to 2048, either sign, the edge itself
////   accepted.
//// - `!go` orders its refusals world first, then zone, then position
////   (`dev_command.check_place`).

import bots/sitting_bot/seat_rule.{NoSuchWorld, NoSuchZone, OutsideTheBox, Place}
import genesis_prime/character/chat/dev_command.{AxisX, AxisY, AxisZ}
import gleam/list
import gleam/result
import support/client_tables
import support/fixture_tables
import tools/owned_test
import unitest

/// The Map's places of the live sitting list, one text each as `--place` takes it.
const the_maps_places = [
  "870,1237,-7652.99,-990.88,5.76", "870,1237,-7674.06,-990.61,15.35",
  "870,1237,-7653,-990.9,5.8", "870,1217,-7835.5,-947.84,-320.55",
  "870,1226,-7389,-957.72,-1250.83", "426,647,4112.27,-688.93,-5264.23",
  "426,646,3961.34,-708.35,-5356.96", "426,595,4339.03,-751.65,-5678.93",
  "426,597,5056,-713.39,-5786", "22,1231,-2745.5,-920.54,-1383.91",
  "22,327,-2409.84,-776.08,-3504.8", "22,1339,-5161.76,-1222.56,382.63",
  "22,327,-2599.57,-784.63,-3506.34", "22,2195,-3181.67,-912.97,-670.68",
  "22,2194,-2929.05,-896.59,-784.13", "22,1530,-5484.91,-954.1,-1141.76",
  "51,1000,4602.95,-847.11,-2331.67", "51,1088,4551.18,-857.86,-2250.73",
  "51,2545,3680.12,-838.33,-2000.42", "1061,2085,2678.13,-1010.47,-329.51",
  "1061,1841,1506.87,-961.59,4054.62",
]

pub fn a_place_the_tables_hold_is_accepted_and_one_they_do_not_is_refused_test() -> Nil {
  use <- owned_test.run(300_000)
  let tables = fixture_tables.shared()
  // World 22 and zones 1100, 1217 and 327 are rows of the fixture tables; world 99999,
  // zone 999999 and every id below 1 are not.
  let at = fn(world_id, world_zone_id, x, y, z) {
    Place(world_id:, world_zone_id:, x:, y:, z:)
  }
  let rows = [
    #(
      at(22, 1100, 0.0, 0.0, 0.0),
      Ok(Nil),
      "a world and a zone the tables hold",
    ),
    #(
      at(99_999, 1100, 0.0, 0.0, 0.0),
      Error(NoSuchWorld(world_id: 99_999)),
      "no World row has 99999",
    ),
    #(
      at(22, 999_999, 0.0, 0.0, 0.0),
      Error(NoSuchZone(world_zone_id: 999_999)),
      "the world is a row and no WorldZone row has 999999",
    ),
    #(
      at(99_999, 999_999, 0.0, 0.0, 0.0),
      Error(NoSuchWorld(world_id: 99_999)),
      "both absent: the world is named first, as `!go` orders it",
    ),
    #(
      at(0, 1100, 0.0, 0.0, 0.0),
      Error(NoSuchWorld(world_id: 0)),
      "no World row has id 0",
    ),
    #(
      at(22, 0, 0.0, 0.0, 0.0),
      Error(NoSuchZone(world_zone_id: 0)),
      "no WorldZone row has id 0",
    ),
    #(
      at(-1, 1100, 0.0, 0.0, 0.0),
      Error(NoSuchWorld(world_id: -1)),
      "a negative world id has no row",
    ),
    #(
      at(22, -1, 0.0, 0.0, 0.0),
      Error(NoSuchZone(world_zone_id: -1)),
      "a negative zone id has no row",
    ),
    #(
      at(99_999, 1100, 40_000.0, 0.0, 0.0),
      Error(NoSuchWorld(world_id: 99_999)),
      "an absent world is named before a position outside the box",
    ),
    #(
      at(22, 999_999, 40_000.0, 0.0, 0.0),
      Error(NoSuchZone(world_zone_id: 999_999)),
      "an absent zone is named before a position outside the box",
    ),
    #(
      at(22, 1217, 0.0, 0.0, 0.0),
      Ok(Nil),
      "no table ties a zone to a world, so any zone the tables hold is accepted in any world they hold (a stated gap)",
    ),
    #(at(22, 1100, 32_768.0, 0.0, 0.0), Ok(Nil), "x on the edge, plus"),
    #(at(22, 1100, -32_768.0, 0.0, 0.0), Ok(Nil), "x on the edge, minus"),
    #(
      at(22, 1100, 32_768.5, 0.0, 0.0),
      Error(OutsideTheBox(axis: AxisX, coordinate: 32_768.5)),
      "x just over, plus",
    ),
    #(
      at(22, 1100, -32_768.5, 0.0, 0.0),
      Error(OutsideTheBox(axis: AxisX, coordinate: -32_768.5)),
      "x just over, minus",
    ),
    #(at(22, 1100, 0.0, 2048.0, 0.0), Ok(Nil), "y on the edge, plus"),
    #(at(22, 1100, 0.0, -2048.0, 0.0), Ok(Nil), "y on the edge, minus"),
    #(
      at(22, 1100, 0.0, 2048.5, 0.0),
      Error(OutsideTheBox(axis: AxisY, coordinate: 2048.5)),
      "y just over, plus: its box is 2048, not 32768",
    ),
    #(
      at(22, 1100, 0.0, -2048.5, 0.0),
      Error(OutsideTheBox(axis: AxisY, coordinate: -2048.5)),
      "y just over, minus",
    ),
    #(at(22, 1100, 0.0, 0.0, 32_768.0), Ok(Nil), "z on the edge, plus"),
    #(at(22, 1100, 0.0, 0.0, -32_768.0), Ok(Nil), "z on the edge, minus"),
    #(
      at(22, 1100, 0.0, 0.0, 32_768.5),
      Error(OutsideTheBox(axis: AxisZ, coordinate: 32_768.5)),
      "z just over, plus",
    ),
    #(
      at(22, 1100, 0.0, 0.0, -32_768.5),
      Error(OutsideTheBox(axis: AxisZ, coordinate: -32_768.5)),
      "z just over, minus",
    ),
    #(
      at(22, 1100, 40_000.0, 5000.0, 40_000.0),
      Error(OutsideTheBox(axis: AxisX, coordinate: 40_000.0)),
      "with all three outside, the first axis in the order x, y, z is named",
    ),
    #(
      at(22, 1100, 0.0, 5000.0, 40_000.0),
      Error(OutsideTheBox(axis: AxisY, coordinate: 5000.0)),
      "with y and z outside, y is named",
    ),
  ]
  list.each(rows, fn(row) {
    let #(place, expected, reason) = row
    assert seat_rule.check(tables:, place:) == expected as reason
  })
  // The rows above run without the client's files; these need them (CI has none).
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  list.each(the_maps_places, fn(text) {
    let checked =
      seat_rule.read_place(text)
      |> result.replace_error("the text is no place")
      |> result.try(fn(place) {
        seat_rule.check(tables:, place:)
        |> result.map_error(fn(refusal) { seat_rule.describe(refusal:) })
      })
    assert checked == Ok(Nil) as { "the Map's place " <> text <> " is held" }
  })
}
