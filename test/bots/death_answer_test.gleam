//// What a bot answers to the server's resurrection offer (`death_answer`). Expected values
//// come from these places.
//// - The offered byte of the 0x1b3 (`opcode.0x1b3`, reader `0x14008def0`, handler
////   `0x1403c1080`): flag 1 offers Wake Here, flag 2 Holocrypt, and the client's Death window
////   (`UI/Death/death.lua` 354 to 425, fact `death.window`) sends the choice with the same
////   number in its 0x15a (`opcode.0x15a`, value 0).
//// - The window's countdowns, in milliseconds, from the same message: no choice can be sent
////   while the death penalty runs, Wake Here also waits for its cooldown, and Holocrypt has
////   none (`death.window`).
//// - The bot's own order is a choice of the bot, not of the game: Wake Here when it is
////   offered, Holocrypt only when it is not.
//// - Wake Here is enabled only when the player's credits cover its cost, and no currency is
////   sent, so a cost above 0 leaves it disabled (`death.window`): the bot counts it as not
////   offered.

import bots/death_answer.{Choose, Stop, Wait}
import genesis_prime/data/message/resurrection_window.{ResurrectionWindow}
import gleam/int
import gleam/list
import gleam/string
import tools/owned_test

const wake_here = 1

const holocrypt = 2

/// An offer that holds these flags and countdowns, as the server writes it for a dead unit.
fn offering(
  choices choices: Int,
  penalty_ms penalty_ms: Int,
  cooldown_ms cooldown_ms: Int,
) -> resurrection_window.ResurrectionWindow {
  costing(choices:, cost: 0, penalty_ms:, cooldown_ms:)
}

/// An offer as `offering` makes it, with a Wake Here cost.
fn costing(
  choices choices: Int,
  cost cost: Int,
  penalty_ms penalty_ms: Int,
  cooldown_ms cooldown_ms: Int,
) -> resurrection_window.ResurrectionWindow {
  ResurrectionWindow(
    ghost_unit_id: 0x100001,
    wake_here_cost: cost,
    death_penalty_ms: penalty_ms,
    dead: 1,
    choices:,
    caster_asked: 0,
    wake_here_cooldown_ms: cooldown_ms,
    forced_release_ms: 0,
  )
}

pub fn the_bot_answers_a_resurrection_offer_by_its_offered_choices_test() -> Nil {
  use <- owned_test.run(5000)
  // Each row: the offered byte, the Wake Here cost, and the answer with no countdown running.
  // The bot takes Wake Here whenever flag 1 is in the byte and its cost is 0, whatever else
  // is, and Holocrypt only when Wake Here is not taken; a byte with neither is a stop that
  // names the byte (4 asks a caster, 32 exits the instance and 64 spends a service token:
  // none is a choice the bot takes). A cost above 0 leaves the client's Wake Here disabled
  // (`death.window`), so it counts as not offered: Holocrypt when offered, else a stop.
  let rows = [
    #(1, 0, Choose(wake_here)),
    #(3, 0, Choose(wake_here)),
    #(5, 0, Choose(wake_here)),
    #(2, 0, Choose(holocrypt)),
    #(6, 0, Choose(holocrypt)),
    // A built dungeon's offer.
    #(34, 0, Choose(holocrypt)),
    #(0, 0, Stop(choices: 0)),
    #(4, 0, Stop(choices: 4)),
    #(32, 0, Stop(choices: 32)),
    #(96, 0, Stop(choices: 96)),
    #(3, 1, Choose(holocrypt)),
    #(7, 250, Choose(holocrypt)),
    #(1, 1, Stop(choices: 1)),
    #(5, 250, Stop(choices: 5)),
  ]
  list.each(rows, fn(row) {
    let #(choices, cost, expected) = row
    let offer = costing(choices:, cost:, penalty_ms: 0, cooldown_ms: 0)
    assert death_answer.answer(offer:, waited_ms: 0) == expected
      as {
        "offered byte "
        <> string.inspect(choices)
        <> " at cost "
        <> string.inspect(cost)
        <> ": "
        <> string.inspect(death_answer.answer(offer:, waited_ms: 0))
      }
  })
}

pub fn the_bot_sends_a_choice_only_when_its_flag_is_in_the_offered_byte_test() -> Nil {
  use <- owned_test.run(5000)
  // Every offered byte, at no cost and at a cost, with no countdown running: flag 1 offers
  // Wake Here and flag 2 Holocrypt, and the client's window sends a choice only for a flag it
  // shows enabled (`death.window`; Wake Here only when its cost is 0 as no currency is sent).
  // The bot takes Wake Here when it can, Holocrypt when it cannot and the byte has flag 2,
  // and stops with the byte otherwise: never a choice whose flag is not in the byte.
  int.range(from: 0, to: 256, with: Nil, run: fn(_, choices) {
    list.each([0, 1, 4000], fn(cost) {
      let offer = costing(choices:, cost:, penalty_ms: 0, cooldown_ms: 0)
      let wake_here_enabled = int.bitwise_and(choices, 1) != 0 && cost == 0
      let expected = case wake_here_enabled, int.bitwise_and(choices, 2) != 0 {
        True, _ -> Choose(wake_here)
        False, True -> Choose(holocrypt)
        False, False -> Stop(choices:)
      }
      assert death_answer.answer(offer:, waited_ms: 0) == expected
        as {
          "offered byte "
          <> string.inspect(choices)
          <> " at cost "
          <> string.inspect(cost)
          <> ": "
          <> string.inspect(death_answer.answer(offer:, waited_ms: 0))
        }
    })
  })
}

pub fn a_countdown_on_the_offer_is_waited_out_before_the_choice_is_sent_test() -> Nil {
  use <- owned_test.run(5000)
  // Each row: the offered byte, the death penalty and the Wake Here cooldown in
  // milliseconds, and the answer after each time already waited (`waited_ms`, answer): the
  // wait is what is left of the countdown that gates the choice the bot takes, and the choice
  // follows once the time has run.
  let rows = [
    // Wake Here waits for its cooldown.
    #(1, 0, 4000, [#(0, Wait(4000)), #(1500, Wait(2500)), #(4000, Choose(1))]),
    // The death penalty gates every choice, Holocrypt too.
    #(2, 5000, 0, [#(0, Wait(5000)), #(5000, Choose(2)), #(9000, Choose(2))]),
    // The longer of the penalty and the cooldown gates Wake Here.
    #(3, 1000, 4000, [#(0, Wait(4000)), #(3999, Wait(1)), #(4000, Choose(1))]),
    #(3, 4000, 1000, [#(0, Wait(4000)), #(4000, Choose(1))]),
    // The cooldown is Wake Here's: Holocrypt alone does not wait for it.
    #(2, 0, 4000, [#(0, Choose(2))]),
    // No choice, no wait: the stop comes first.
    #(0, 3000, 0, [#(0, Stop(choices: 0))]),
  ]
  list.each(rows, fn(row) {
    let #(choices, penalty_ms, cooldown_ms, after) = row
    let offer = offering(choices:, penalty_ms:, cooldown_ms:)
    list.each(after, fn(waited) {
      let #(waited_ms, expected) = waited
      assert death_answer.answer(offer:, waited_ms:) == expected
        as {
          "offered "
          <> string.inspect(#(choices, penalty_ms, cooldown_ms))
          <> " after "
          <> string.inspect(waited_ms)
          <> " ms: "
          <> string.inspect(death_answer.answer(offer:, waited_ms:))
        }
    })
  })
}
