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
import genesis_prime/connection/state as connection_state
import genesis_prime/platform/socket/exchange.{AskStore, FromStore} as _
import genesis_prime/platform/step/step.{type ConnectionStep, LogInfo}
import genesis_prime/platform/store/store
import genesis_prime/shared/combat/strike_tell
import genesis_prime/unit/exchange.{type Request} as _
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/connection_rule_support as support
import support/durability_support
import support/game_connection_support as connection_support
import support/map_loss_support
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
  connection_support.killed(state)
}

/// The log lines of the step that name durability.
fn durability_lines(taken taken: ConnectionStep(Request)) {
  support.logs(taken)
  |> list.filter(fn(line) { string.contains(line.text, "durability") })
}

pub fn a_death_tells_the_client_each_worn_item_and_logs_the_loss_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(_, death) = died(items: gear(armor_lost: 0, weapon_lost: 69))
  assert support.asked(death) == None as "the death waits for nothing"
  let death_line =
    durability_support.death_frame(unit_id: connection_support.own_unit_id)
  let written =
    durability_support.written_of(
      taken: death,
      ids: durability_support.answer_ids,
    )
  // Where the death's own line stands among the character's frames is the order of two
  // processes, which the unit driver does not keep, so it is not asserted.
  assert list.filter(written, fn(frame) { frame != death_line })
    == [
      durability_support.durability_frame(guid: 1, fraction: 24.0 /. 25.0),
      durability_support.durability_frame(guid: 2, fraction: 0.0),
      durability_support.loss_frame(
        unit_id: connection_support.own_unit_id,
        amount: 0.05,
      ),
    ]
    as "1 of 25 points and the weapon's last point of 70: each worn item's new durability, then one combat log line for the loss"
  assert list.count(written, fn(frame) { frame == death_line }) == 1
  assert list.map(durability_lines(taken: death), fn(line) { line.level })
    == [LogInfo]
    as "the loss is logged once"
}

pub fn a_death_with_every_item_broken_saves_and_sends_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(_, one_point_left) = died(items: gear(armor_lost: 24, weapon_lost: 70))
  assert durability_support.written_of(taken: one_point_left, ids: [0x01A7])
    == [durability_support.durability_frame(guid: 1, fraction: 0.0)]
    as "only the item with a point left is worn"
  let #(_, all_broken) = died(items: gear(armor_lost: 25, weapon_lost: 70))
  assert durability_support.items_asked(taken: all_broken) == None
    as "nothing to save"
  assert durability_support.written_of(taken: all_broken, ids: [0x01A7]) == []
  assert !list.contains(
    support.timers_started(all_broken),
    connection_state.save_timer,
  )
    as "the save timer is left as it runs, with nothing to save"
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
          connection_support.feed(
            state:,
            event: connection_support.a_killing_strike(),
          )
        },
      ],
    )
  assert durability_support.items_asked(taken:) == None
    as "the death asks the store nothing"
  assert durability_support.written_of(taken:, ids: [0x01A7])
    == [
      durability_support.durability_frame(guid: 1, fraction: 24.0 /. 25.0),
      durability_support.durability_frame(guid: 2, fraction: 66.0 /. 70.0),
    ]
    as "1 of 25 points and 4 of 70"
  let #(_, saved) = save_timer_fired(state:)
  assert list.filter(wear_saved(taken: saved), fn(worn) { worn.0 <= 2 })
    == [#(1, 1), #(2, 4)]
    as "one death wears once"
}

/// The save timer fires at a time after the death's.
fn save_timer_fired(
  state state: game_connection.State,
) -> #(game_connection.State, ConnectionStep(Request)) {
  connection_support.fired_at(
    state:,
    timer: connection_state.save_timer,
    ms: 2000,
  )
}

/// The wear the step's place save holds: each item's guid and the points it has lost, by
/// guid.
fn wear_saved(taken taken: ConnectionStep(Request)) -> List(#(Int, Int)) {
  let assert AskStore(store.Move(store.SavePlace(wear:, ..))) =
    connection_support.ask_request(taken)
    as "the step asks a save of the place"
  list.map(wear, fn(worn) { #(worn.item_guid, worn.lost) })
  |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
}

/// A death is one step: the client is told of it and of the wear, and the store is asked
/// nothing. The wear is saved by the next place save, and the save timer is left as it runs: a
/// save asked soon after the death would hold the click on the resurrection window until its
/// answer, up to 5 s with a slow store, since the connection takes no input while an ask is out.
pub fn a_death_is_told_whole_with_its_wear_and_asks_the_store_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, death) = died(items: gear(armor_lost: 0, weapon_lost: 0))
  assert support.asked(death) == None as "the death asks the store nothing"
  let ids =
    list.map(connection_support.written(taken: death), fn(frame) {
      frame.message_id
    })
  assert list.filter([0x0262, 0x01B3, 0x0636], list.contains(ids, _))
    == [0x0262, 0x01B3, 0x0636]
    as "the ghost, the resurrection window and the control change are in the death's own step"
  assert list.count(ids, fn(id) { id == 0x01A7 }) == 2
  assert !list.contains(
    support.timers_started(death),
    connection_state.save_timer,
  )
    as "the save timer is left as it runs"
  let #(_, fired) = save_timer_fired(state:)
  assert wear_saved(taken: fired) == [#(1, 1), #(2, 4), #(3, 0)]
    as "the save holds the loss of each item worn or in the bags"
}

/// What ends or moves the stay right after a death, before the 60 s save: each save that follows
/// holds the death's wear. A map change saves nothing of its own, so its row is the next save.
pub fn the_save_of_a_logout_a_map_change_a_lost_map_and_a_stop_hold_a_deaths_wear_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(dead, _) = died(items: gear(armor_lost: 0, weapon_lost: 0))
  [
    #("a logout", fn() {
      let #(state, _) =
        connection_support.read(
          state: dead,
          bytes: connection_support.camp_request_message(True),
        )
      connection_support.read(
        state:,
        bytes: connection_support.camp_finished_message(),
      ).1
    }),
    #("a map change", fn() {
      let #(state, _) = connection_support.at_the_holocrypt_from(dead:)
      save_timer_fired(state:).1
    }),
    #("a lost map", fn() {
      map_loss_support.map_lost_at(
        state: dead,
        address: connection_support.own_address(),
        ms: 2000,
        report: map_loss_support.report_with(health: Some(0)),
      ).1
    }),
    #("a server stop", fn() {
      connection_support.at(
        state: dead,
        ms: 2000,
        event: step.Stopping(deadline_ms: 9000),
      ).1
    }),
  ]
  |> list.each(fn(row) {
    let #(why, saves) = row
    assert wear_saved(taken: saves()) == [#(1, 1), #(2, 4), #(3, 0)] as why
  })
}

/// A move whose new map refuses the player ends the stay in character select, as a camp does, so
/// the wear since the last save is saved first; the client is sent there whatever the answer is,
/// for the play it asks next reads the store.
pub fn a_join_the_map_refuses_after_a_death_saves_the_wear_before_character_select_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(dead, _) = died(items: gear(armor_lost: 0, weapon_lost: 0))
  [
    #("saved", connection_support.place_saved(), []),
    #("unavailable", step.Answer(FromStore(store.Unavailable)), [
      "the place was not saved",
    ]),
    #("no answer in time", step.NoAnswerInTime, [
      "whether the place was saved is unknown",
    ]),
  ]
  |> list.each(fn(row) {
    let #(why, outcome, warned) = row
    let #(state, refused) = connection_support.holocrypt_refusing(dead:)
    assert wear_saved(taken: refused) == [#(1, 1), #(2, 4), #(3, 0)] as why
    assert !to_character_select(taken: refused)
      as { why <> ": the client waits for the save" }
    let #(_, selected) =
      connection_support.answer(state:, taken: refused, outcome:)
    assert to_character_select(taken: selected)
      && support.asked(selected) == None
      as { why <> ": the client is sent to character select" }
    let lines = list.map(support.logs(selected), fn(line) { line.text })
    assert list.all(warned, fn(text) {
        list.any(lines, string.contains(_, text))
      })
      && list.is_empty(warned) == list.is_empty(lines)
      as { why <> ": a save with no answer is warned of" }
  })
}

fn to_character_select(taken taken: ConnectionStep(Request)) -> Bool {
  list.contains(connection_support.written_ids(taken), 0x0594)
}

pub fn a_place_save_that_fails_after_a_death_keeps_the_player_and_saves_the_wear_on_the_next_try_test() -> Nil {
  use <- owned_test.run(60_000)
  [
    #("unavailable", step.Answer(FromStore(store.Unavailable))),
    #("no answer in time", step.NoAnswerInTime),
  ]
  |> list.each(fn(row) {
    let #(why, outcome) = row
    let #(state, _) =
      durability_support.entered(
        items: gear(armor_lost: 0, weapon_lost: 0),
        credits: 0,
        saved_health: None,
      )
    let #(state, _) = connection_support.killed(state)
    let #(state, save) = save_timer_fired(state:)
    assert wear_saved(taken: save) == [#(1, 1), #(2, 4), #(3, 0)]
      as { why <> ": the save holds the wear" }
    let asked = connection_support.ask_request(save)
    let #(state, waiting) =
      connection_support.answer(state:, taken: save, outcome:)
    assert !support.stops(waiting) && support.asked(waiting) == None
      as { why <> ": the player stays" }
    assert list.contains(
      support.timers_started(waiting),
      connection_state.save_retry_timer,
    )
      as { why <> ": the save is asked again after a wait" }
    let #(state, again) =
      connection_support.fired_at(
        state:,
        timer: connection_state.save_retry_timer,
        ms: 3000,
      )
    assert connection_support.ask_request(again) == asked
      as { why <> ": the same save, with the wear" }
    let #(_, saved) =
      connection_support.answer(
        state:,
        taken: again,
        outcome: connection_support.place_saved(),
      )
    assert !support.stops(saved) as { why <> ": play goes on" }
  })
}
