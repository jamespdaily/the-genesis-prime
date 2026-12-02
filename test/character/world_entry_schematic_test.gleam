//// The learned crafting recipes at world entry and across a map change. Expected values come
//// from these places.
//// - TradeskillSchematic2 row 374 is in the committed rows; ids 1914 and 3352 print no row of the
////   client's table (`table_rows -- TradeskillSchematic2 1914`), and the client skips such an id in
////   its login list (0x1405e4cd0, `opcode.0x85f`).
//// - A map change inside the stay carries what the stay holds; it asks the map, never the store
////   (`world_entry.rejoining`).

import character/world_entry_support as support
import genesis_prime/character/character
import genesis_prime/character/world_entry.{AskMap, AskStore, Warn}
import genesis_prime/platform/step/step.{ConnectionId}
import genesis_prime/unit/movement/movement
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None}
import gleam/set
import gleam/string
import support/character_tables
import support/place_support
import tools/owned_test

pub fn world_entry_loads_learned_schematics_and_drops_a_stale_id_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let character = support.character(class: 4, faction: 166, level: 3)
  list.each(
    [
      #([], [], [], "a character that learned none enters with none"),
      #([374], [374], [], "an id with a row is kept"),
      #([374, 1914], [374], [1914], "an id whose row is gone is dropped"),
      #(
        [374, 1914, 3352],
        [374],
        [1914, 3352],
        "two ids with no row are dropped and named in one warning",
      ),
    ],
    fn(row) {
      let #(stored, kept, dropped, why) = row
      let #(_, loaded) =
        support.loaded_with_schematics(tables:, character:, schematics: stored)
      let assert world_entry.Join(state:, effects:) = loaded
        as { why <> ": the load joins at once" }
      let warnings =
        list.filter_map(effects, fn(effect) {
          case effect {
            Warn(text:) -> Ok(text)
            AskStore(..) | AskMap(..) | world_entry.Send(..) -> Error(Nil)
          }
        })
      case dropped {
        [] -> {
          assert warnings == [] as { why <> ": no warning" }
          Nil
        }
        _ -> {
          let assert [text] = warnings as { why <> ": one warning" }
          list.each(dropped, fn(id) {
            assert string.contains(text, int.to_string(id))
              as { why <> ": the warning names " <> int.to_string(id) }
          })
        }
      }
      let played =
        support.played_in(joined: support.joined_state(
          state:,
          tables:,
          character:,
          place: support.join_place(),
          now: support.now(),
        ))
      assert played.character.schematics == set.from_list(kept) as why
    },
  )
}

pub fn a_map_change_keeps_the_learned_schematics_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let #(_, played, entered) = support.entering_played(class_id: 4, level: 3)
  let held = set.from_list([374, 1914])
  let #(state, effects) = {
    let assert Ok(rejoining) =
      world_entry.rejoining(
        character: character.State(..played, schematics: held),
        moving: movement.is_moving(state: entered.movement),
        place: place_support.at(
          world_id: 426,
          world_zone_id: 648,
          x: 4098.16015625,
          y: -665.9780883789062,
          z: -5165.10009765625,
        ),
        health: None,
        told: None,
        connection: ConnectionId(1),
        tables:,
        visibility: dict.new(),
        origin: support.origin(),
      )
      as "the character entered once, so the tables hold the rows its unit starts from"
    rejoining
  }
  assert list.any(effects, fn(effect) {
      case effect {
        AskStore(..) -> True
        AskMap(..) | Warn(..) | world_entry.Send(..) -> False
      }
    })
    == False
    as "the stay's own set is carried: the store is not asked again"
  let rejoined =
    support.played_in(joined: support.joined_state(
      state:,
      tables:,
      character: played.loaded,
      place: place_support.at(
        world_id: 426,
        world_zone_id: 648,
        x: 4098.16015625,
        y: -665.9780883789062,
        z: -5165.10009765625,
      ),
      now: support.now(),
    ))
  assert rejoined.character.schematics == held
    as "the next map's entry holds the same set, an id the table lost included until the next load judges it"
}
