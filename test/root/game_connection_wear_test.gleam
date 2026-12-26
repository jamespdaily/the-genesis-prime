//// The game connection's rule over a death's wear of gear: inputs in, effects out. Expected
//// values come from these places.
//// - `0x1403b5400`, GameFormula 559: armor and weapons hold their power level plus 20: Item2
////   13154 (armor, power level 5) 25 points, 37683 (weapon, power level 50) 70; 91747, a
////   shield, holds none.
//// - `opcode.0x1a7`, `opcode.0x111.durability`: the client is told an item's durability as the
////   fraction of its most it has left, and `0x1403b9690` keeps it.
//// - `opcode.0x247.durability_loss`: the combat log's type 29 holds the unit and a float.
//// - How much a death takes is not in the client: the server's guess is 5 percent of the most
////   (the game number gear_death_loss_percent), at least 1 point.

import genesis_prime/connection/connection as game_connection
import genesis_prime/platform/step/step.{type ConnectionStep, LogInfo}
import genesis_prime/platform/store/store.{DurabilityChange}
import genesis_prime/shared/combat/strike_tell
import genesis_prime/unit/exchange.{type Request} as _
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/connection_rule_support as support
import support/durability_support
import support/game_connection_support as connection_support
import tools/owned_test

/// A worn armor that lost `armor_lost` points, a worn weapon that lost `weapon_lost`, and a
/// weapon in the bags.
fn gear(armor_lost armor_lost: Int, weapon_lost weapon_lost: Int) {
  [
    durability_support.item(
      guid: 1,
      item2_id: 13_154,
      location: 0,
      bag_index: 0,
      lost: armor_lost,
    ),
    durability_support.item(
      guid: 2,
      item2_id: 37_683,
      location: 0,
      bag_index: 16,
      lost: weapon_lost,
    ),
    durability_support.item(
      guid: 3,
      item2_id: 13_176,
      location: 1,
      bag_index: 0,
      lost: 0,
    ),
  ]
}

/// The living player holding `items`, struck dead: the state and the step of the death.
fn died(
  items items: List(store.HeldItem),
) -> #(game_connection.State, ConnectionStep(Request)) {
  let #(state, _) =
    durability_support.entered(items:, credits: 0, saved_health: None)
  connection_support.killed_asking(state)
}

/// The changes the death's step asks the store for.
fn worn_asked(taken taken: ConnectionStep(Request)) {
  case durability_support.items_asked(taken:) {
    Some(store.WearItems(worn:, ..)) -> Some(worn)
    _ -> None
  }
}

/// The log lines of the step that name durability.
fn durability_lines(taken taken: ConnectionStep(Request)) {
  support.logs(taken)
  |> list.filter(fn(line) { string.contains(line.text, "durability") })
}

pub fn a_death_tells_the_client_each_worn_item_and_logs_the_loss_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, death) = died(items: gear(armor_lost: 0, weapon_lost: 69))
  assert worn_asked(taken: death)
    == Some([
      DurabilityChange(item_guid: 1, held_lost: 0, lost: 1),
      DurabilityChange(item_guid: 2, held_lost: 69, lost: 70),
    ])
    as "1 of 25 points, and the weapon's last point of 70"
  let #(_, saved) =
    durability_support.answered(state:, taken: death, answer: store.ItemsSaved)
  assert durability_support.written_of(
      taken: saved,
      ids: durability_support.answer_ids,
    )
    == [
      durability_support.durability_frame(guid: 1, fraction: 24.0 /. 25.0),
      durability_support.durability_frame(guid: 2, fraction: 0.0),
      durability_support.loss_frame(
        unit_id: connection_support.own_unit_id,
        amount: 0.05,
      ),
      // The death's own line, which the shell takes once the store has answered.
      durability_support.death_frame(unit_id: connection_support.own_unit_id),
    ]
    as "each worn item's new durability, then one combat log line for the loss"
  assert list.map(durability_lines(taken: saved), fn(line) { line.level })
    == [LogInfo]
    as "the loss is logged once"
  // A store that did not save: no frame, and the items are as they were held, so the next
  // death asks the same changes again.
  [store.ItemsNotSaved, store.SaveRefused(constraint: "durability")]
  |> list.each(fn(answer) {
    let #(state, death) = died(items: gear(armor_lost: 0, weapon_lost: 0))
    let #(state, refused) =
      durability_support.answered(state:, taken: death, answer:)
    assert durability_support.written_of(
        taken: refused,
        ids: durability_support.answer_ids,
      )
      == [
        durability_support.death_frame(unit_id: connection_support.own_unit_id),
      ]
      as "nothing is told for a loss the store did not save"
    let assert [_] = durability_lines(taken: refused) as "one log line"
    let #(state, _) =
      connection_support.read(state:, bytes: connection_support.wake_here())
    let #(_, again) = connection_support.killed_asking(state)
    assert worn_asked(taken: again) == worn_asked(taken: death)
      as "the items are held as they were"
  })
}

pub fn a_death_with_every_item_broken_saves_and_sends_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(_, one_point_left) = died(items: gear(armor_lost: 24, weapon_lost: 70))
  assert worn_asked(taken: one_point_left)
    == Some([DurabilityChange(item_guid: 1, held_lost: 24, lost: 25)])
    as "only the item with a point left is worn"
  let #(_, all_broken) = died(items: gear(armor_lost: 25, weapon_lost: 70))
  assert durability_support.items_asked(taken: all_broken) == None
    as "nothing to save"
  assert durability_support.written_of(taken: all_broken, ids: [0x01A7]) == []
}

/// The server saves a health of 0 for a player who left dead, and world entry builds the dead
/// player from it: no unit dies, so no gear is worn again.
pub fn a_player_who_enters_the_world_dead_wears_no_gear_again_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(_, entry) =
    durability_support.entered(
      items: gear(armor_lost: 1, weapon_lost: 0),
      credits: 0,
      saved_health: Some(0),
    )
  assert list.key_find(durability_support.added_durability(taken: entry), 1)
    == Ok(durability_support.fraction_bits(24.0 /. 25.0))
    as "the worn armor enters at its saved durability"
  assert durability_support.items_asked(taken: entry) == None
    as "no wear is asked"
}

pub fn an_item_is_sent_at_its_saved_durability_after_a_relog_test() -> Nil {
  use <- owned_test.run(60_000)
  let items = [
    durability_support.item(
      guid: 1,
      item2_id: 13_154,
      location: 0,
      bag_index: 0,
      lost: 5,
    ),
    durability_support.item(
      guid: 2,
      item2_id: 13_176,
      location: 1,
      bag_index: 0,
      lost: 25,
    ),
    durability_support.item(
      guid: 3,
      item2_id: 91_747,
      location: 1,
      bag_index: 1,
      lost: 0,
    ),
  ]
  let #(_, entry) =
    durability_support.entered(items:, credits: 0, saved_health: None)
  // The entry also adds the ability book's items, which are none of these.
  assert list.filter(
      durability_support.added_durability(taken: entry),
      fn(added) { added.0 <= 3 },
    )
    == [
      #(1, durability_support.fraction_bits(0.8)),
      #(2, durability_support.fraction_bits(0.0)),
      #(3, durability_support.fraction_bits(1.0)),
    ]
    as "20 of 25 points, none, and an item that holds no durability"
}

/// A death while a buy waits for the store: the shell takes no input while an ask is out, so
/// the strike is taken after the store's answer (`platform/step/asking`), and the gear is worn
/// once.
pub fn a_death_during_a_store_request_wears_the_gear_once_after_the_answer_test() -> Nil {
  use <- owned_test.run(60_000)
  let state =
    durability_support.at_the_vendor(
      items: gear(armor_lost: 0, weapon_lost: 0),
      credits: 1000,
    )
  let #(state, buy) =
    connection_support.purchase_requested(state:, unique_id: 1, quantity: 1)
  let assert Some(store.BuyFromVendor(..)) =
    durability_support.items_asked(taken: buy)
    as "the buy asks the store"
  let #(state, taken) =
    connection_support.taken_after(
      answered: durability_support.answered(
        state:,
        taken: buy,
        answer: store.Bought(amount: 970, made: [
          durability_support.item(
            guid: 900,
            item2_id: 12_044,
            location: 1,
            bag_index: 1,
            lost: 0,
          ),
        ]),
      ),
      arrived: [
        fn(state) {
          connection_support.feed(
            state:,
            event: connection_support.foe(strike_tell.Threatened(
              unit_id: 7,
              life: 3,
            )),
          )
        },
        fn(state) {
          connection_support.feed_asking(
            state:,
            event: connection_support.a_killing_strike(),
          )
        },
      ],
    )
  assert worn_asked(taken:)
    == Some([
      DurabilityChange(item_guid: 1, held_lost: 0, lost: 1),
      DurabilityChange(item_guid: 2, held_lost: 0, lost: 4),
    ])
    as "1 of 25 points and 4 of 70"
  let #(_, saved) =
    durability_support.answered(state:, taken:, answer: store.ItemsSaved)
  assert durability_support.items_asked(taken: saved) == None
    as "one death wears once"
  assert list.length(durability_support.written_of(taken: saved, ids: [0x01A7]))
    == 2
}
