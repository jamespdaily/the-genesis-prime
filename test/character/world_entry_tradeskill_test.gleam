//// The tradeskills a character knows at world entry and across a map change. Expected values
//// come from these places.
//// - The store's answer to the load holds the rows in tradeskill order (`CharacterLoaded` in
////   `genesis_prime/platform/store/store`); the character's state holds the same list, so the
////   quest turn-in's rule reads what the store holds.
//// - The client keeps every id its list message holds, before any table lookup (`0x1405e4cd0`),
////   so an id no Tradeskill or TradeskillTier row names stays in the list: the id 99 here is
////   named by neither (`table_rows -- Tradeskill 99`).
//// - A map change inside the stay carries what the stay holds; it asks the map, never the store
////   (`world_entry.rejoining`).

import character/world_entry_support as support
import genesis_prime/character/character
import genesis_prime/character/world_entry.{AskMap, AskStore, Warn}
import genesis_prime/platform/step/step.{ConnectionId}
import genesis_prime/platform/store/store.{HeldTradeskill}
import genesis_prime/unit/movement/movement
import gleam/dict
import gleam/list
import gleam/option.{None}
import shared/item/item_charge_support as support_items
import support/character_tables
import support/place_support
import tools/owned_test

/// The tradeskills the store holds in this test, in the store's order, one of them an id no row
/// names and one of them not active.
fn stored() -> List(store.HeldTradeskill) {
  [
    HeldTradeskill(tradeskill_id: 1, experience: 0, active: True),
    HeldTradeskill(tradeskill_id: 12, experience: 4_294_967_295, active: False),
    HeldTradeskill(tradeskill_id: 99, experience: 7, active: True),
  ]
}

pub fn world_entry_hands_the_stored_tradeskills_to_the_character_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let character = support.character(class: 4, faction: 166, level: 3)
  let joined = fn(state) {
    support.played_in(joined: support.joined_state(
      state:,
      tables:,
      character:,
      place: support.join_place(),
      now: support.now(),
    ))
  }
  list.each(
    [
      #([], "a character that holds none enters with none"),
      #(stored(), "the stored list is kept whole, in the store's order"),
    ],
    fn(row) {
      let #(held, why) = row
      let #(_, loaded) =
        support.loaded_with_tradeskills(
          tables:,
          character:,
          unset: [],
          quests: [],
          tradeskills: held,
        )
      let assert world_entry.Join(state:, ..) = loaded
        as { why <> ": the load joins at once" }
      assert joined(state).character.tradeskills == held as why
    },
  )
  // The charges path (an item with no charges recorded asks the store to fill them first)
  // carries the same list to the join.
  let #(_, loaded) =
    support.loaded_with_tradeskills(
      tables:,
      character:,
      unset: [
        support_items.unset(
          guid: 9001,
          item2: 1039,
          location: 1,
          bag_index: 0,
          count: 1,
        ),
      ],
      quests: [],
      tradeskills: stored(),
    )
  let assert world_entry.Fill(state: filling, ..) = loaded
    as "an item with no charges recorded asks the store to fill them"
  let assert Ok(world_entry.Join(state:, ..)) =
    support.answered(
      state: filling,
      answer: store.ChargesFilled(answer: store.ItemsSaved),
      tables:,
    )
    as "the saved fill leads to the join"
  assert joined(state).character.tradeskills == stored()
    as "the charges path joins with the list the store held"
}

pub fn a_map_change_keeps_the_tradeskills_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let #(_, played, entered) = support.entering_played(class_id: 4, level: 3)
  // Runecrafting, which a level-up gave just before the change.
  let owed = [
    store.HeldTradeskill(tradeskill_id: 22, experience: 0, active: True),
  ]
  let place =
    place_support.at(
      world_id: 426,
      world_zone_id: 648,
      x: 4098.16015625,
      y: -665.9780883789062,
      z: -5165.10009765625,
    )
  let #(state, effects) = {
    let assert Ok(rejoining) =
      world_entry.rejoining(
        character: character.State(
          ..played,
          tradeskills: stored(),
          hobbies_owed: owed,
        ),
        moving: movement.is_moving(state: entered.movement),
        place:,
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
        AskMap(..)
        | world_entry.AskCopy(..)
        | world_entry.AskHome(..)
        | Warn(..)
        | world_entry.Send(..) -> False
      }
    })
    == False
    as "the stay's own list is carried: the store is not asked again"
  let rejoined =
    support.played_in(joined: support.joined_state(
      state:,
      tables:,
      character: played.loaded,
      place:,
      now: support.now(),
    ))
  assert rejoined.character.tradeskills == stored()
    as "the next map's entry holds the same list, the id no row names included"
  assert rejoined.character.hobbies_owed == owed
    as "a hobby not asked for yet is still owed"
}
