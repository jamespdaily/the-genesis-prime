//// How a connection's state ends the player while an ask is out. The AMP reset's transaction
//// saves the player's place, so an end with it out saves nothing more (`state.holds_a_player`);
//// reason 8 is `LostUserServer` (the fact file's `0x1400168a0`).

import genesis_prime/data/message/amp_reset_request.{AmpResetRequest}
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/disconnect_reason.{LostUserServer}
import genesis_prime/platform/socket/exchange.{AskStore} as _
import genesis_prime/platform/step/step
import genesis_prime/platform/store/store
import gleam/option.{None, Some}
import shared/spell/ability_book_support
import support/connection_rule_support as rule_support
import support/game_connection_support as support
import tools/owned_test

pub fn a_connection_whose_amp_reset_is_lost_ends_with_no_save_test() -> Nil {
  use <- owned_test.run(10_000)
  // A Spellslinger of level 50 with 50000 credits and AMP 220 in set 0, whose Full reset
  // costs 11111.
  let state =
    ability_book_support.entered_holding_action_sets(
      class_id: 7,
      level: 50,
      currencies: [store.HeldCurrency(currency_type_id: 1, amount: 50_000)],
      action_sets: store.ActionSets(
        active: 0,
        opened_sets: [],
        slots: [],
        tiers: [],
        amps: [
          store.AmpRow(action_set: 0, eldan_augmentation_id: 220),
        ],
      ),
    )
  let #(state, taken) =
    support.read(
      state:,
      bytes: support.keyed_world_message(
        message_id: amp_reset_request.message_id,
        body: bit_stream.must(
          AmpResetRequest(action_set_index: 0, reset_type: 0, id: 0),
          amp_reset_request.encode,
        ),
      ),
    )
  let assert Some(ask) = rule_support.asked(taken) as "the reset is asked"
  let assert AskStore(store.Items(store.ResetAmps(..))) = ask.request
    as "of the store"
  let #(_, lost) = support.answer(state:, taken:, outcome: step.NoAnswerInTime)
  assert support.disconnect(taken: lost, cipher: support.keyed())
    == LostUserServer
    as "the connection ends with reason 8"
  assert rule_support.asked(lost) == None
    as "and no save is asked: the reset's transaction may still commit"
}
