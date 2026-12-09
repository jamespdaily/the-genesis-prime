//// The end of an input that saves the achievement a learned recipe ticked, on the game
//// connection and then over the real store. Expected values come from these places.
//// - `opcode.0xaf`, reader `0x14008c590`: the 0xAF carries the entries whose words changed, each
////   with its whole new words, and the client's list holds only what a 0xAE or a 0xAF told it
////   (`opcode.0xae`, reader `0x14008c4d0`), so the next play's 0xAE is what a relog shows.
//// - `0x14048c100`: a type 44 slot's object is a TradeskillSchematic2 row, so learning the recipe
////   ticks the slot; that a learn is what ticks it is the server's marked guess. The one slot of
////   the achievement here is bit 0, so the learn leaves word A 1 and, the checklist being whole,
////   the completion time.
//// - Item2 49348 holds no charges (maxCharges 0) and casts Spell4 77545, whose one type 38 row
////   (Spell4Effects 202733) names TradeskillSchematic2 3296, so its press asks the store to learn
////   the recipe (`game_connection_recipe_item_test`) and the answer tells it in 0x085F.
//// - The learn's answer is an input of the connection, so the batch is asked when that input ends
////   (`connection/character.completing`) and the 0xAF is written when the store answers that ask:
////   the recipe's frame first, the entry's after.
//// - The time on a completed change is the FILETIME of the input that drains the owed recipe
////   (`game_connection_support.filetime`, the tests' clock), a marked choice of the server.

import character/world_entry_support
import connection/game_connection_dev_command_store_support as store_support
import genesis_prime/data/message/achievement_entry.{
  type AchievementEntry, AchievementEntry,
}
import genesis_prime/data/message/achievement_update.{
  type AchievementUpdate, AchievementUpdate,
}
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/schematic_learned
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/step/step.{type ConnectionStep}
import genesis_prime/platform/store/store
import genesis_prime/unit/exchange.{type Request}
import gleam/list
import gleam/option.{None}
import platform/store/account_store_support.{type Stored}
import shared/item/item_charge_support as support_items
import support/achievement_support
import support/connection_rule_support as rule_support
import support/game_connection_support as connection_support
import support/planted_table.{Integer}
import tools/owned_test

const chargeless_item = 49_348

const chargeless_recipe = 3296

const the_place = ItemPlace(location: 1, bag_index: 0)

const frame_0x85f = 0x085F

/// The tables with Item2 49348 usable at level 1 and a type 44 achievement whose one slot is the
/// recipe it teaches.
fn with_the_recipe_and_its_achievement(
  body body: fn(table_store.Tables) -> a,
) -> a {
  achievement_support.with_listed_after(
    changes: [#("Item2", chargeless_item, [#("requiredLevel", Integer(0))])],
    listed: [
      achievement_support.schematic_listing(id: 20_001, schematics: [
        chargeless_recipe,
      ]),
    ],
    body:,
  )
}

/// The bag items the store holds.
fn bag_rows(stored stored: Stored) -> List(store.HeldItem) {
  support_items.loaded(stored:).1
}

fn recipes_told(taken taken: ConnectionStep(Request)) -> List(Int) {
  connection_support.decoded(
    connection_support.heard(taken, connection_support.keyed()),
    frame_0x85f,
    schematic_learned.decode,
  )
  |> list.map(fn(message) { message.tradeskill_schematic2_id })
}

/// The updates of the 0xAF frames the step writes.
fn updates_of(taken taken: ConnectionStep(Request)) -> List(AchievementUpdate) {
  world_entry_support.achievement_updates(frames: connection_support.written(
    taken,
  ))
}

/// The entry the achievement holds once its one recipe is learned: word A 1 and the time.
fn the_entry() -> AchievementEntry {
  AchievementEntry(
    achievement_id: 20_001,
    word_a: 1,
    word_b: 0,
    completed_filetime: connection_support.filetime,
  )
}

/// A recipe item with no charge is pressed, the store learns the recipe, the end of the answer's
/// input asks the store to save the achievement once, the client is written the recipe and then,
/// after the second answer, one 0xAF; the store holds the bit and the next play's 0xAE lists the
/// entry with the words the 0xAF sent.
pub fn a_learned_schematic_sends_one_0xaf_and_the_saved_row_is_in_the_next_plays_0xae_test() -> Nil {
  use <- owned_test.run(120_000)
  use tables <- with_the_recipe_and_its_achievement
  let stored =
    support_items.stored_holding(items: [
      support_items.bag_item(
        item2: chargeless_item,
        bag_index: 0,
        count: 1,
        charges: 0,
      ),
    ])
  let state = support_items.seeing_a_shack(tables:, items: bag_rows(stored:))
  let #(state, pressed) =
    support_items.pressed(state:, client_cast_id: 9, place: the_place, at: 0)
  let assert store.Schematics(store.LearnSchematic(
    tradeskill_schematic2_id:,
    ..,
  )) =
    store_support.store_request(request: connection_support.ask_request(pressed))
    as "the press asks the store to learn the recipe"
  assert tradeskill_schematic2_id == chargeless_recipe
  assert store_support.saved_achievements(taken: pressed) == []
    as "the press owes nothing: the store has not answered"
  let #(state, learned) =
    support_items.answered_at(
      state:,
      taken: pressed,
      outcome: store_support.stored_answer(stored:, taken: pressed),
      at: 0,
    )
  assert recipes_told(taken: learned) == [chargeless_recipe]
    as "the learn's answer tells the recipe"
  assert store_support.saved_achievements(taken: learned)
    == [achievement_support.met(id: 20_001)]
    as "and the end of its input asks the store once, with the one change"
  assert updates_of(taken: learned) == []
    as "nothing is written for the achievement before the store has answered"
  let #(_, saved) =
    support_items.answered_at(
      state:,
      taken: learned,
      outcome: store_support.stored_answer(stored:, taken: learned),
      at: 0,
    )
  assert updates_of(taken: saved)
    == [AchievementUpdate(remove: 0, entries: [the_entry()])]
    as "the answer writes one 0xAF with the entry as saved"
  assert recipes_told(taken: saved) == []
    as "and tells the recipe no second time"
  assert rule_support.asked(saved) == None as "and asks the store nothing more"
  assert store_support.schematics_found(stored:) == [chargeless_recipe]
    as "the store holds the recipe"
  assert store_support.achievements_found(stored:)
    == [achievement_support.met(id: 20_001)]
    as "and the achievement's row"
  assert store_support.next_plays_achievement_entries(tables:, stored:)
    == [the_entry()]
    as "the next play's 0xAE lists the same entry"
  account_store_support.stop(stored.store)
}
