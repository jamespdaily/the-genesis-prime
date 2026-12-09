//// How the character's rule takes the client's 0x06BD, the unlock of a path in the path window
//// (`character_rule`, `path_window`), and how the store's answer ends it. Expected values come
//// from these places.
//// - `opcode.0x6bd` and `opcode.0x6be`: a refusal is one 0x06BE with the code (0x3F in combat,
////   0xA2 for a path already held, 0xA3 for fewer tokens than the cost) and the character's
////   whole mask; a saved unlock is 0x06BE(0, the new mask). The cost is 60 (`path_window_test`).
//// - `opcode.0x967`: the new token total is a 0x0967 of type 9 with both bonus words 0.
//// - Marked guess: the saved unlock writes the 0x0967 before the 0x06BE (the client does not
////   settle the order).
//// - The combat fact is the one the unit read in the step that forwarded the request, so two
////   requests are each decided by their own.
//// - A store answer that saved nothing, or a refusal of the database, ends the connection with
////   the state kept (`character_ask`), because no frame repairs a stale client.

import genesis_prime/character/account_currency
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_rule.{type Out, type Rules, Ask, Ends}
import genesis_prime/character/path_window.{Unlock}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store
import gleam/list
import gleam/option.{None}
import support/character_rule_driver_support as driver
import support/path_unlock_support as support
import tools/owned_test

/// A player holding the paths of `mask` and `tokens` Service Tokens.
fn holding(mask mask: Int, tokens tokens: Int) -> #(State, Rules) {
  let #(player, rules) = driver.a_medic_at(level: 3)
  #(
    State(
      ..player.character,
      unlocked_paths: mask,
      account_currencies: account_currency.from_held([
        store.HeldAccountCurrency(
          account_currency_type_id: support.service_token,
          amount: tokens,
        ),
      ]),
    ),
    rules,
  )
}

/// The store's answer to the ask.
fn answered(
  state state: State,
  rules rules: Rules,
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  support.answered(
    state:,
    rules:,
    outcome: character_ask.Answered(answer: store.ForItems(answer:)),
  )
}

/// The frames the outs write to the link outside a settled intent.
fn written(outs outs: List(Out)) -> List(Frame) {
  driver.link_frames(outs:)
}

fn unlock_request(
  state state: State,
  rules rules: Rules,
  unlock unlock: path_window.Unlock,
) -> store.Request {
  store.Items(store.UnlockPath(
    account_id: rules.account_id,
    character_id: state.character_id,
    session_epoch: state.saves.session_epoch,
    held_paths: unlock.held_paths,
    paths_after: unlock.paths_after,
    account_currency_type_id: support.service_token,
    held: unlock.held,
    after: unlock.after,
  ))
}

fn tokens_of(state state: State) -> Int {
  account_currency.held(
    account_currencies: state.account_currencies,
    account_currency_type_id: support.service_token,
  )
}

pub fn a_path_unlock_sends_the_frames_the_decision_calls_for_and_asks_the_store_only_when_allowed_test() -> Nil {
  use <- owned_test.run(60_000)
  // Each refusal is exactly one 0x06BE with the whole mask (0b0101: paths 0 and 2), no 0x0967
  // and no ask, and the state is as it was.
  list.each(
    [
      #(
        3,
        True,
        100,
        0x3F,
        "in combat, with the path locked and the tokens enough",
      ),
      #(2, True, 100, 0x3F, "in combat, with the path held"),
      #(3, True, 0, 0x3F, "in combat, with no tokens"),
      #(2, False, 100, 0xA2, "out of combat, the path held"),
      #(3, False, 59, 0xA3, "out of combat, a locked path, 59 tokens"),
      #(3, False, 0, 0xA3, "out of combat, a locked path, no tokens"),
    ],
    fn(row) {
      let #(path, in_combat, tokens, code, why) = row
      let #(state, rules) = holding(mask: 0b0101, tokens:)
      let #(after, outs) =
        support.requested(state:, rules:, seq: 4, path:, in_combat:)
      assert support.settled(outs:)
        == [#(4, [support.result_frame(result: code, mask: 0b0101)])]
        as {
          why
          <> ": one 0x06BE with the code and the whole mask settles the intent"
        }
      assert written(outs:) == [] as { why <> ": nothing else is written" }
      assert support.asked(outs:) == [] as { why <> ": the store is not asked" }
      assert after.unlocked_paths == 0b0101
        as { why <> ": the mask is as it was" }
      assert tokens_of(state: after) == tokens
        as { why <> ": the tokens are as they were" }
      assert after.asking == None as { why <> ": no ask is pending" }
    },
  )
  // A path from 4 to 7 is ignored: no frame, no ask, one log line.
  let #(state, rules) = holding(mask: 0b0101, tokens: 100)
  let #(ignored, outs) =
    support.requested(state:, rules:, seq: 1, path: 5, in_combat: False)
  assert support.asked(outs:) == [] as "a path above 3 does not ask the store"
  assert list.flat_map(support.settled(outs:), fn(one) { one.1 }) == []
    as "a path above 3 gets no frame"
  assert driver.logs(outs:) != [] as "a path above 3 is logged"
  assert ignored.unlocked_paths == 0b0101
  // An allowed unlock asks with the account, the character, the login's epoch, the held mask
  // and total and the new ones; nothing is sent before the answer.
  let #(state, rules) = holding(mask: 0b0101, tokens: 100)
  let unlock =
    Unlock(held_paths: 0b0101, paths_after: 0b1101, held: 100, after: 40)
  let #(asking, outs) =
    support.requested(state:, rules:, seq: 1, path: 3, in_combat: False)
  assert support.asked(outs:) == [unlock_request(state:, rules:, unlock:)]
    as "the ask holds the account, the character, the epoch, the held values and the new ones"
  assert list.any(outs, fn(out) {
    case out {
      Ask(kind: character_ask.Unlocking(unlock: kind_unlock, seq: 1), ..) ->
        kind_unlock == unlock
      _ -> False
    }
  })
    as "the ask's kind carries the unlock and the intent's number"
  assert support.settled(outs:) == []
    as "nothing settles the intent before the answer"
  assert written(outs:) == [] as "nothing is written before the answer"
  assert asking.unlocked_paths == 0b0101
    as "the mask changes only at the answer"
  assert tokens_of(state: asking) == 100
    as "the tokens change only at the answer"
  // The saved answer writes the new total, then the new mask with result 0, and replaces the
  // mask and the snapshot.
  let #(saved, outs) =
    answered(state: asking, rules:, answer: store.CurrencySet(amount: 40))
  assert support.settled(outs:)
    == [
      #(1, [
        support.total_frame(total: 40),
        support.result_frame(result: 0, mask: 0b1101),
      ]),
    ]
    as "the saved unlock writes 0x0967 and then 0x06BE(0, the new mask)"
  assert support.asked(outs:) == [] as "a saved unlock asks nothing more"
  assert saved.unlocked_paths == 0b1101 as "the mask is replaced"
  assert tokens_of(state: saved) == 40
    as "the snapshot holds the total the store saved"
  assert saved.asking == None as "the ask is over"
  an_unsaved_unlock_ends_the_connection_with_the_state_kept()
  two_requests_are_each_decided_on_their_own()
}

/// A store answer that saved nothing, or a refusal of the database, ends the connection with
/// the mask and the tokens kept.
fn an_unsaved_unlock_ends_the_connection_with_the_state_kept() -> Nil {
  list.each(
    [
      #(
        store.ItemsNotSaved,
        "the held state or the login was not the saved one",
      ),
      #(
        store.SaveRefused(constraint: "c"),
        "a check of the database refused the value",
      ),
    ],
    fn(row) {
      let #(answer, why) = row
      let #(state, rules) = holding(mask: 0b0101, tokens: 100)
      let #(asking, _) =
        support.requested(state:, rules:, seq: 1, path: 3, in_combat: False)
      let #(after, outs) = answered(state: asking, rules:, answer:)
      assert list.any(outs, fn(out) {
        case out {
          Ends(..) -> True
          _ -> False
        }
      })
        as { why <> ": the connection ends" }
      assert support.settled(outs:) == []
        as { why <> ": no frame settles the intent" }
      assert written(outs:) == [] as { why <> ": nothing is written" }
      assert after.unlocked_paths == 0b0101 as { why <> ": the mask is kept" }
      assert tokens_of(state: after) == 100
        as { why <> ": the tokens are kept" }
    },
  )
}

/// Two requests are each decided against the state and the combat fact of their own.
fn two_requests_are_each_decided_on_their_own() -> Nil {
  // The first unlock is saved, then a second request for the same path is a held path (0xA2)
  // with the new mask, and one for another locked path asks with the new held values.
  let #(state, rules) = holding(mask: 0b0001, tokens: 200)
  let #(asking, _) =
    support.requested(state:, rules:, seq: 1, path: 2, in_combat: False)
  let #(saved, _) =
    answered(state: asking, rules:, answer: store.CurrencySet(amount: 140))
  assert saved.unlocked_paths == 0b0101
  let #(again, outs) =
    support.requested(state: saved, rules:, seq: 2, path: 2, in_combat: False)
  assert support.settled(outs:)
    == [#(2, [support.result_frame(result: 0xA2, mask: 0b0101)])]
    as "the same path twice: the second finds it held"
  assert support.asked(outs:) == []
  assert again.unlocked_paths == 0b0101
  let #(_, outs) =
    support.requested(state: saved, rules:, seq: 2, path: 3, in_combat: False)
  assert support.asked(outs:)
    == [
      unlock_request(
        state: saved,
        rules:,
        unlock: Unlock(
          held_paths: 0b0101,
          paths_after: 0b1101,
          held: 140,
          after: 80,
        ),
      ),
    ]
    as "another locked path asks with the mask and the total the first left"
  // Each request is decided by the combat fact forwarded with it: in a fight, then not, then
  // in a fight again.
  let #(state, rules) = holding(mask: 0b0001, tokens: 200)
  let #(fought, outs) =
    support.requested(state:, rules:, seq: 1, path: 2, in_combat: True)
  assert support.settled(outs:)
    == [#(1, [support.result_frame(result: 0x3F, mask: 0b0001)])]
    as "the first request met a fight"
  let #(asking, outs) =
    support.requested(state: fought, rules:, seq: 2, path: 2, in_combat: False)
  assert support.asked(outs:)
    == [
      unlock_request(
        state: fought,
        rules:,
        unlock: Unlock(
          held_paths: 0b0001,
          paths_after: 0b0101,
          held: 200,
          after: 140,
        ),
      ),
    ]
    as "the second request met no fight, whatever the first met"
  let #(saved, _) =
    answered(state: asking, rules:, answer: store.CurrencySet(amount: 140))
  let #(_, outs) =
    support.requested(state: saved, rules:, seq: 3, path: 3, in_combat: True)
  assert support.settled(outs:)
    == [#(3, [support.result_frame(result: 0x3F, mask: 0b0101)])]
    as "the third request met a fight, and the refusal carries the mask the unlock saved"
}
