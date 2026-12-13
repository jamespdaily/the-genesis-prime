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
//// - The faction and the level of `--faction` and `--level`: the client's
////   CharacterCreation table names the factions a character is made in (Faction2 166 and
////   167, with 164 and 186 rows of its 350; 165 is their parent and has none), and its
////   GameFormula row 145 gives the highest level, 50, whose XpPerLevel row, like each
////   level's from 1, is in the table (201 rows).
//// - The creature of `--hunt`: the fixture's Creature2 rows hold 4064 with 0x4000 in its
////   `uiFlags` (the client refuses a player's target at it) and 4148 without; no row has the
////   id 99999999 (`target_join_test`).

import bots/sitting_bot/seat_rule.{
  NoSuchCreature, NoSuchFaction, NoSuchLevel, NoSuchWorld, NoSuchZone,
  NotATarget, OutsideTheBox, Place,
}
import genesis_prime/character/chat/dev_command.{AxisX, AxisY, AxisZ}
import genesis_prime/data/table/character_creation
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/xp_per_level
import gleam/int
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

pub fn a_faction_or_level_the_tables_do_not_allow_is_refused_test() -> Nil {
  use <- owned_test.run(300_000)
  let tables = fixture_tables.shared()
  // The fixture's tables hold the client's CharacterCreation rows of both factions and
  // its XpPerLevel rows 1 to 201, and GameFormula row 145 gives 50.
  let factions = [
    #(166, Ok(Nil), "the Dominion has CharacterCreation rows"),
    #(167, Ok(Nil), "the Exiles have CharacterCreation rows"),
    #(
      165,
      Error(NoSuchFaction(faction_id: 165)),
      "Faction2 165 is the parent of both, and no CharacterCreation row names it",
    ),
    #(0, Error(NoSuchFaction(faction_id: 0)), "no row names faction 0"),
    #(
      -1,
      Error(NoSuchFaction(faction_id: -1)),
      "no row names a negative faction",
    ),
    #(168, Error(NoSuchFaction(faction_id: 168)), "no row names faction 168"),
  ]
  list.each(factions, fn(row) {
    let #(faction_id, expected, reason) = row
    assert seat_rule.check_faction(tables:, faction_id:) == expected as reason
  })
  let levels = [
    #(1, Ok(Nil), "the lowest level"),
    #(10, Ok(Nil), "a level in between"),
    #(50, Ok(Nil), "the highest level, GameFormula 145's dataint0"),
    #(0, Error(NoSuchLevel(level: 0)), "below the lowest level"),
    #(
      51,
      Error(NoSuchLevel(level: 51)),
      "above the highest level, though XpPerLevel has a row 51",
    ),
    #(-1, Error(NoSuchLevel(level: -1)), "a negative level"),
  ]
  list.each(levels, fn(row) {
    let #(level, expected, reason) = row
    assert seat_rule.check_level(tables:, level:) == expected as reason
  })
  // The check reads the tables: take every CharacterCreation row of faction 166 away and
  // 166 is refused while 167 is not; take the XpPerLevel row of level 7 away and level 7
  // is refused while 6 is not.
  let dominion_rows =
    list.filter_map(character_creation.all(tables), fn(row) {
      case row.faction_id == 166 {
        True -> Ok(row.id)
        False -> Error(Nil)
      }
    })
  let assert Ok(edited) =
    store.edit(
      tables:,
      with: [
        store.remove_rows(character_creation.entry(), ids: dominion_rows),
        store.remove_rows(xp_per_level.entry(), ids: [7]),
      ],
      requirements: [],
      derivations: [],
    )
    as "the rows were removed"
  assert seat_rule.check_faction(tables: edited, faction_id: 166)
    == Error(NoSuchFaction(faction_id: 166))
    as "a faction with no CharacterCreation row is refused"
  assert seat_rule.check_faction(tables: edited, faction_id: 167) == Ok(Nil)
    as "the other faction is still allowed"
  assert seat_rule.check_level(tables: edited, level: 7)
    == Error(NoSuchLevel(level: 7))
    as "a level with no XpPerLevel row is refused"
  assert seat_rule.check_level(tables: edited, level: 6) == Ok(Nil)
    as "the level before it is still allowed"
  // The rows above run on the fixture; these read the client's own files (CI has none).
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let rows = character_creation.all(tables)
  assert list.length(rows) == 350
    && list.count(rows, fn(row) { row.faction_id == 166 }) == 164
    && list.count(rows, fn(row) { row.faction_id == 167 }) == 186
    && list.count(rows, fn(row) {
      row.faction_id != 166 && row.faction_id != 167
    })
    == 0
    as "the client's CharacterCreation rows name 166 164 times and 167 186 times, of 350"
  assert list.length(xp_per_level.all(tables)) == 201
    as "the client's XpPerLevel table has 201 rows"
  list.each(factions, fn(row) {
    let #(faction_id, expected, reason) = row
    assert seat_rule.check_faction(tables:, faction_id:) == expected as reason
  })
  list.each(levels, fn(row) {
    let #(level, expected, reason) = row
    assert seat_rule.check_level(tables:, level:) == expected as reason
  })
  int.range(from: 1, to: 51, with: Nil, run: fn(_, level) {
    assert seat_rule.check_level(tables:, level:) == Ok(Nil)
      as "every level from 1 to 50 is allowed"
  })
}

pub fn a_hunt_is_refused_for_a_creature_the_client_would_not_target_or_that_has_no_row_test() -> Nil {
  use <- owned_test.run(300_000)
  let tables = fixture_tables.shared()
  let creatures = [
    #(4064, Error(NotATarget(creature_id: 4064)), "its uiFlags have bit 0x4000"),
    #(4148, Ok(Nil), "its uiFlags have no bit 0x4000"),
    #(
      99_999_999,
      Error(NoSuchCreature(creature_id: 99_999_999)),
      "no Creature2 row has the id",
    ),
  ]
  list.each(creatures, fn(row) {
    let #(creature_id, expected, reason) = row
    assert seat_rule.check_creature(tables:, creature_id:) == expected as reason
  })
  list.each([4064, 99_999_999], fn(creature_id) {
    let assert Error(refusal) = seat_rule.check_creature(tables:, creature_id:)
    assert seat_rule.describe(refusal:) != ""
      as "each refusal has a sentence that says why"
  })
}
