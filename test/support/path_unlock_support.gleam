//// What the tests of the path unlock share: the frames the client reads, and the character
//// rule's step on a forwarded request and on the store's outcome of its ask.

import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_rule.{type Out, type Rules, Ask, ToLink}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/data/message/account_currency_set.{AccountCurrencySet}
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/path_unlock_request.{PathUnlockRequest}
import genesis_prime/data/message/path_unlock_result.{PathUnlockResult}
import genesis_prime/link/message as link_message
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store
import genesis_prime/shared/unit/unit_facts.{type Facts, Facts, OwnLife}
import gleam/list
import support/facts_support

/// The AccountCurrencyType of the Service Token (row 9).
pub const service_token = 9

/// The 0x06BE the client reads: `result`, then the mask.
pub fn result_frame(result result: Int, mask mask: Int) -> Frame {
  Frame(
    message_id: 0x06BE,
    body: bit_stream.must(
      PathUnlockResult(result:, unlocked_paths: mask),
      path_unlock_result.encode,
    ),
  )
}

/// The 0x0967 of the Service Token's new total, both bonus words 0.
pub fn total_frame(total total: Int) -> Frame {
  Frame(
    message_id: 0x0967,
    body: bit_stream.must(
      AccountCurrencySet(
        account_currency_type_id: service_token,
        total:,
        signature_bonus: 0,
        field_4: 0,
      ),
      account_currency_set.encode,
    ),
  )
}

/// The facts the unit read, with the fight flag as given.
pub fn facts(in_combat in_combat: Bool) -> Facts {
  let none = facts_support.none()
  Facts(..none, life: OwnLife(..none.life, in_combat:))
}

/// The request for `path` the unit forwarded as intent `seq`, with the combat it read.
pub fn requested(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  path path: Int,
  in_combat in_combat: Bool,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: character_message.Forwarded(
      seq:,
      intent: intent_character.PathUnlock(request: PathUnlockRequest(path:)),
      facts: facts(in_combat:),
    ),
  )
}

/// The character rule's step on the store's outcome of its ask.
pub fn answered(
  state state: State,
  rules rules: Rules,
  outcome outcome: character_ask.Outcome,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: character_message.Answered(outcome),
  )
}

/// The frames each settled intent carries, in order, with its number.
pub fn settled(outs outs: List(Out)) -> List(#(Int, List(Frame))) {
  list.filter_map(outs, fn(out) {
    case out {
      ToLink(link_message.Settled(seq:, frames:)) -> Ok(#(seq, frames))
      _ -> Error(Nil)
    }
  })
}

/// The store requests the outs ask.
pub fn asked(outs outs: List(Out)) -> List(store.Request) {
  list.filter_map(outs, fn(out) {
    case out {
      Ask(request:, ..) -> Ok(request)
      _ -> Error(Nil)
    }
  })
}
