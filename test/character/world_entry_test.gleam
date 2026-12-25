//// The rule that takes a character into a world (`genesis_prime/character/world_entry`):
//// how a rejoin after a departures terminal's move takes the player's health and
//// readiness, and where a saved departure enters. Expected values come from these
//// places.
//// - `opcode.0x637`, 0x1403b6de0: the join's 0xAD removes every unit and its control,
////   so a rejoin's client keeps moving the old one until it arrives (`InWorldLoading`).
//// - The client's WorldLocation2 rows 42074 (world 426, zone 648) and 41641 (world
////   990, zone 1417): the landings of the Northern Wilds and Everstar Grove terminals,
////   whose choice objectives are QuestObjective 21328 and 21329 of Quest2 10528.

import character/world_entry_support
import genesis_prime/character/account_currency
import genesis_prime/character/character
import genesis_prime/character/item/currency
import genesis_prime/character/world_entry
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message as map_message
import genesis_prime/platform/step/step.{ConnectionId}
import genesis_prime/platform/store/store.{
  type Character, type QuestRow, Character, HeldAccountCurrency,
}
import genesis_prime/shared/item/buyback
import genesis_prime/unit/life/player_life
import genesis_prime/unit/movement/movement
import genesis_prime/unit/readiness
import genesis_prime/unit/state as unit_state
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import shared/item/item_expiry_support
import support/character_tables
import support/place_support
import support/quest_support
import tools/owned_test

/// The place the map is asked to take the character at, the one Join among the
/// effects.
fn asked_place(effects effects: List(world_entry.Effect)) -> Place {
  let assert [world_entry.AskMap(message: map_message, ..)] = effects
    as "a join asks the map once"
  let assert map_message.Join(place:, ..) = map_message as "the ask is a join"
  place
}

/// The character of the tests, saved in the tutorial world's start place.
fn tutorial_character() -> Character {
  world_entry_support.character(class: 2, faction: 166, level: 1)
}

/// A Bon Voyage log (Quest2 10528: the talk 21326, travel 21327, the Northern Wilds
/// choice 21328, the Everstar Grove choice 21329) with these objective indexes done.
fn bon_voyage(done done_mask: Int, progress progress: List(Int)) -> QuestRow {
  quest_support.active(
    quest_id: 10_528,
    state: 2,
    placeholder: 0,
    tracked: False,
    done_mask:,
    progress:,
  )
}

/// Where the store's answer for the character, saved at `place` with this quest row,
/// has the map take it.
fn entry_place(character character: Character, quest quest: QuestRow) -> Place {
  let #(_, loaded) =
    world_entry_support.loaded_holding(
      tables: character_tables.shared(),
      character:,
      items: [],
      saved_experience: None,
      quests: [quest],
    )
  let assert world_entry.Join(effects:, ..) = loaded
    as "the character is taken into the world"
  asked_place(effects:)
}

pub fn a_departure_rejoin_keeps_the_players_health_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let character = tutorial_character()
  let #(_, played, entered) =
    world_entry_support.entry_played(tables:, character:)
  let full = player_life.health(life: entered.life)
  let landing =
    place_support.at(
      world_id: 426,
      world_zone_id: 648,
      x: 4098.16015625,
      y: -665.9780883789062,
      z: -5165.10009765625,
    )
  let rejoin = fn(health) {
    let assert Ok(#(state, effects)) =
      world_entry.rejoining(
        character: played,
        moving: movement.is_moving(state: entered.movement),
        place: landing,
        health:,
        told: None,
        connection: ConnectionId(1),
        tables:,
        visibility: dict.new(),
        origin: world_entry_support.origin(),
      )
      as "the character entered this world once, so the tables hold the rows its unit starts from"
    let world_entry_support.Played(unit: rejoined, ..) =
      world_entry_support.played_in(world_entry_support.joined_state(
        state:,
        tables:,
        character:,
        place: landing,
        now: world_entry_support.now(),
      ))
    #(rejoined, effects)
  }
  let #(hurt, effects) = rejoin(Some(1))
  assert player_life.health(life: hurt.life) == 1
    as "a rejoin given a health of 1 enters with 1: the unit's health stays across a departure"
  assert player_life.health(life: hurt.life) < full
    as "1 is below the full health a play enters with"
  let #(whole, _) = rejoin(None)
  assert player_life.health(life: whole.life) == full
    as "a rejoin given none enters with the full health, as the Holocrypt's join does"
  place_support.assert_place(
    place: asked_place(effects:),
    world: 426,
    zone: 648,
    x: 4098.16015625,
    y: -665.9780883789062,
    z: -5165.10009765625,
    reason: "the map of the landing's world is asked to take the player at the landing",
  )
}

pub fn a_rejoin_keeps_what_the_player_holds_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let character = tutorial_character()
  let bag_item =
    item_expiry_support.held(
      guid: 900,
      item2: 20_791,
      location: 1,
      bag_index: 0,
      count: 5,
      expires_at_unix_ms: None,
    )
  let #(_, played, entered) =
    world_entry_support.entry_at_played(
      tables:,
      character:,
      items: list.append(world_entry_support.novice_items(character:), [
        bag_item,
      ]),
      quests: [
        quest_support.active(
          quest_id: 10_528,
          state: 2,
          placeholder: 0,
          tracked: False,
          done_mask: 1,
          progress: [1, 0, 0, 0, 0],
        ),
      ],
      now: world_entry_support.now(),
    )
  let sold =
    buyback.Buyback(next_id: 4, entries: [
      buyback.BuybackEntry(
        buyback_id: 3,
        item2_id: Item2Id(20_791),
        item_guid: 31,
        quantity: 2,
        words: store.plain_words,
        currency_type_id: 1,
        amount: 77,
      ),
    ])
  let played =
    character.State(
      ..played,
      experience: 2860,
      buyback: sold,
      completing: [10_528],
      currencies: currency.with_amount(
        currencies: played.currencies,
        currency_type_id: 1,
        total: 5000,
      ),
    )
  let landing =
    place_support.at(
      world_id: 870,
      world_zone_id: 1227,
      x: -7700.0,
      y: -941.0,
      z: -659.0,
    )
  let assert Ok(#(state, effects)) =
    world_entry.rejoining(
      character: played,
      moving: movement.is_moving(state: entered.movement),
      place: landing,
      health: Some(1),
      told: None,
      connection: ConnectionId(1),
      tables:,
      visibility: dict.new(),
      origin: world_entry_support.origin(),
    )
    as "the character entered this world once, so the tables hold the rows its unit starts from"
  let world_entry_support.Played(character: rejoined, ..) =
    world_entry_support.played_in(world_entry_support.joined_state(
      state:,
      tables:,
      character:,
      place: landing,
      now: world_entry_support.now(),
    ))
  assert list.contains(rejoined.items, bag_item)
    && rejoined.items == played.items
    as "the held items, bag and worn, are the stay's own"
  assert rejoined.buyback == sold
    as "the Buyback list is the stay's own: the client keeps its tab across a world change"
  assert rejoined.completing == [10_528]
    as "a quest waiting for the server to complete it is still waiting"
  assert currency.credits(currencies: rejoined.currencies) == 5000
    as "the credits are the stay's own"
  assert rejoined.quests == played.quests as "the quest log is the stay's own"
  assert rejoined.experience == 2860 as "the experience is the stay's own"
  assert asked_place(effects:) == landing
    as "the map of the landing's world is asked to take the player there"
}

pub fn a_rejoin_starts_in_world_loading_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let character = tutorial_character()
  let #(_, played_character, played) =
    world_entry_support.entry_played(tables:, character:)
  assert played.readiness == readiness.ClientLoading
    as "a play's client loads the world it was told to"
  let landing =
    place_support.at(
      world_id: 426,
      world_zone_id: 648,
      x: 4098.16015625,
      y: -665.9780883789062,
      z: -5165.10009765625,
    )
  let assert Ok(#(state, _)) =
    world_entry.rejoining(
      character: played_character,
      moving: movement.is_moving(state: played.movement),
      place: landing,
      health: None,
      told: None,
      connection: ConnectionId(1),
      tables:,
      visibility: dict.new(),
      origin: world_entry_support.origin(),
    )
    as "the character entered this world once, so the tables hold the rows its unit starts from"
  let world_entry_support.Played(unit: rejoined, ..) =
    world_entry_support.played_in(world_entry_support.joined_state(
      state:,
      tables:,
      character:,
      place: landing,
      now: world_entry_support.now(),
    ))
  assert rejoined.readiness == readiness.InWorldLoading
    as "opcode.0x637: the client moves the old unit until the join's 0xAD reaches it"
}

pub fn a_saved_choice_in_the_terminals_world_enters_at_its_landing_test() -> Nil {
  use <- owned_test.run(60_000)
  // Talk (index 0), travel (1) and the Northern Wilds choice (2) done: mask 0b111.
  place_support.assert_place(
    place: entry_place(
      character: tutorial_character(),
      quest: bon_voyage(done: 7, progress: [1, 1, 1, 0, 0]),
    ),
    world: 426,
    zone: 648,
    x: 4098.16015625,
    y: -665.9780883789062,
    z: -5165.10009765625,
    reason: "21328 done in world 3460: the player enters at WorldLocation2 42074, the Northern Wilds landing",
  )
  // The Everstar Grove choice (3) instead: mask 0b1011.
  place_support.assert_place(
    place: entry_place(
      character: tutorial_character(),
      quest: bon_voyage(done: 11, progress: [1, 1, 0, 1, 0]),
    ),
    world: 990,
    zone: 1417,
    x: -768.36572265625,
    y: -904.805419921875,
    z: -2275.0791015625,
    reason: "21329 done in world 3460: the player enters at WorldLocation2 41641, the Everstar Grove landing",
  )
  // Travel counted with no choice (mask 0b11) is no departure: the saved place.
  place_support.assert_place(
    place: entry_place(
      character: tutorial_character(),
      quest: bon_voyage(done: 3, progress: [1, 1, 0, 0, 0]),
    ),
    world: 3460,
    zone: 6009,
    x: 29.0,
    y: -853.0,
    z: -560.0,
    reason: "no choice objective done: the player enters at its saved place",
  )
  // The quest not held at all: the saved place.
  let #(_, loaded) =
    world_entry_support.loaded_holding(
      tables: character_tables.shared(),
      character: tutorial_character(),
      items: [],
      saved_experience: None,
      quests: [],
    )
  let assert world_entry.Join(effects:, ..) = loaded
    as "the character is taken into the world"
  place_support.assert_place(
    place: asked_place(effects:),
    world: 3460,
    zone: 6009,
    x: 29.0,
    y: -853.0,
    z: -560.0,
    reason: "no quest: the player enters at its saved place",
  )
}

pub fn a_saved_choice_outside_the_terminals_world_keeps_the_saved_place_test() -> Nil {
  use <- owned_test.run(60_000)
  let character =
    Character(
      ..tutorial_character(),
      place: Some(place_support.at(
        world_id: 426,
        world_zone_id: 648,
        x: 100.0,
        y: -600.0,
        z: -5000.0,
      )),
    )
  place_support.assert_place(
    place: entry_place(
      character:,
      quest: bon_voyage(done: 7, progress: [1, 1, 1, 0, 0]),
    ),
    world: 426,
    zone: 648,
    x: 100.0,
    y: -600.0,
    z: -5000.0,
    reason: "21328 done but the saved place is in world 426, not the tutorial world 3460: the player has moved on and enters where it was saved",
  )
}

/// A join from inside the world keeps the moving flag of the stay it leaves, through the
/// character's rejoin and the map's answer to the unit's start: a player that was moving enters
/// the new place moving and one that stood still enters standing (the ghost the client keeps
/// until the join's 0xAD is `readiness`'s).
pub fn a_join_from_the_world_starts_the_unit_as_moving_as_the_stay_it_leaves_was_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(_, played, entered) =
    world_entry_support.entering_played(class_id: 4, level: 1)
  let rows = [
    // #(moving, reason)
    #(True, "moving when it left"),
    #(False, "standing when it left"),
  ]
  list.each(rows, fn(row) {
    let #(moving, reason) = row
    let leaving =
      unit_state.State(
        ..entered,
        movement: movement.entered_moving(place: entered.entered_at, moving:),
      )
    let world_entry_support.Played(start:, unit:, ..) =
      world_entry_support.played_in(world_entry_support.rejoined_answer(
        character: played,
        entered: leaving,
      ))
    assert start.moving == moving as reason
    assert movement.is_moving(state: unit.movement) == moving as reason
  })
}

/// The totals the store holds of the account's currencies are the totals the character's state
/// starts with, and a currency the account has no row for is held at 0 (the server's rule: the
/// table keeps a row only for a currency the account has earned).
pub fn a_loaded_character_starts_with_the_account_totals_in_its_state_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let held_by = fn(account_currencies: List(store.HeldAccountCurrency)) {
    let played =
      world_entry_support.entry_with_account_currencies(
        tables:,
        character: tutorial_character(),
        account_currencies:,
      )
    list.map([6, 15, 18], fn(id) {
      account_currency.held(
        account_currencies: played.account_currencies,
        account_currency_type_id: id,
      )
    })
  }
  assert held_by([
      HeldAccountCurrency(account_currency_type_id: 6, amount: 3),
      HeldAccountCurrency(account_currency_type_id: 18, amount: 5000),
    ])
    == [3, 0, 5000]
    as "the loaded totals are the state's, and the currency with no row is 0"
  assert held_by([]) == [0, 0, 0]
    as "an account that earned none holds 0 of each"
}
