//// The character rule's key bindings: the client asks for a key set (0x0570), saves its bindings
//// (0x056F) and chooses the set it uses (0x0571). Expected values come from these places.
//// - `opcode.0x570`: the body is a set id, 0 for the account's set and the character's own id for
////   the character's set. The answer is a 0x56F of the same id.
//// - `opcode.0x56f`: the client applies a set for the current kind only, skips an action id it
////   does not know, and raises its update event on a count of 0, so a request with no saved set
////   still gets a 0x56F with count 0 under the asked id. The layout is the client's writer
////   0x14008cb70: a 32-bit count, each binding (14 bits of action id, twelve 32-bit values), then
////   the 64-bit set id; the expected bodies are packed here in that order with
////   `message_support.packed`, so they owe nothing to the codec.
//// - `opcode.0x571`: a kind, 3 for the account's set and 4 for the character's.
//// - The server's choices, marked as such in `genesis_prime/character/keys/keys`: a set id that is
////   neither 0 nor the player's own is refused; so is a save of an action id that is no
////   InputAction row, or named twice; and so is a kind other than 3 and 4 (the client's Lua sends
////   any number and its own message 0x25e clamps the others to 3).

import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_rule.{type Out, Ask, Log, ToLink}
import genesis_prime/character/keys/keys
import genesis_prime/character/message as character_message
import genesis_prime/data/message/input_key_set.{InputKeySet}
import genesis_prime/data/message/input_key_set_request.{InputKeySetRequest}
import genesis_prime/data/message/input_key_set_select.{InputKeySetSelect}
import genesis_prime/data/message/key_binding.{type KeyBinding, KeyBinding}
import genesis_prime/data/table/input_action
import genesis_prime/link/message as link_message
import genesis_prime/platform/socket/frame.{Frame}
import genesis_prime/platform/step/step
import genesis_prime/platform/store/store
import gleam/int
import gleam/list
import support/character_rule_driver_support as driver
import support/message_support
import tools/owned_test

/// The id of the client's message 0x056F.
const key_set_message = 0x056F

/// The twelve values of a binding in the order the client writes them: the device, the code and
/// the modifier of inputs 1, 2 and 3, then three values it writes as 0.
const twelve = [11, 12, 13, 21, 22, 4_294_967_295, 31, 32, 33, 0, 0, 0]

/// A binding of the action with `twelve` for its values.
fn binding(action_id action_id: Int) -> KeyBinding {
  KeyBinding(
    action_id:,
    device_1: 11,
    device_2: 12,
    device_3: 13,
    code_1: 21,
    code_2: 22,
    code_3: 4_294_967_295,
    modifier_1: 31,
    modifier_2: 32,
    modifier_3: 33,
    unread_10: 0,
    unread_11: 0,
    unread_12: 0,
  )
}

/// The character in the world, the rules it plays under, and the account's id.
fn player() -> #(State, character_rule.Rules) {
  let #(player, rules) = driver.a_medic_at(level: 3)
  #(player.character, rules)
}

/// The rule's step on the client's request: the state it holds and what it carries out.
fn taken(
  state state: State,
  rules rules: character_rule.Rules,
  asked asked: keys.Asked,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: character_message.KeysAsked(asked:),
  )
}

/// The rule's step on the store's answer to the ask it made.
fn answered(
  state state: State,
  rules rules: character_rule.Rules,
  answer answer: store.KeySetsAnswer,
) -> List(Out) {
  let #(_, outs) =
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Answered(
        outcome: character_ask.Answered(answer: store.ForKeySets(answer:)),
      ),
    )
  outs
}

/// Whether the outs are one log line of the warning level and no ask: the refusal.
fn refused(outs outs: List(Out)) -> Bool {
  case outs {
    [Log(level: step.LogWarning, ..)] -> True
    _ -> False
  }
}

/// The 0x056F frame of a set, with its bytes packed in the client's order.
fn set_frame(words words: List(#(Int, List(Int))), set_id set_id: Int) -> Out {
  let bindings =
    list.flat_map(words, fn(binding) {
      let #(action_id, values) = binding
      [#(14, action_id), ..list.map(values, fn(value) { #(32, value) })]
    })
  ToLink(
    link_message.Frames(frames: [
      Frame(
        message_id: key_set_message,
        body: message_support.packed(
          list.flatten([
            [#(32, list.length(words))],
            bindings,
            [#(64, set_id)],
          ]),
        ),
      ),
    ]),
  )
}

pub fn key_set_request_other_character_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = player()
  let own = store.character_id_number(id: state.character_id)
  // The account's set (0) and the player's own are asked of the store, each with its scope.
  let #(_, outs) =
    taken(
      state:,
      rules:,
      asked: keys.Requests(InputKeySetRequest(key_set_id: 0)),
    )
  assert outs
    == [
      Ask(
        request: store.KeySets(request: store.LoadKeySet(
          account_id: rules.account_id,
          character_id: state.character_id,
          scope: store.AccountSet,
        )),
        kind: character_ask.LoadingKeySet(set_id: 0),
      ),
    ]
    as "set 0 asks for the account's set"
  let #(_, outs) =
    taken(
      state:,
      rules:,
      asked: keys.Requests(InputKeySetRequest(key_set_id: own)),
    )
  assert outs
    == [
      Ask(
        request: store.KeySets(request: store.LoadKeySet(
          account_id: rules.account_id,
          character_id: state.character_id,
          scope: store.CharacterSet,
        )),
        kind: character_ask.LoadingKeySet(set_id: own),
      ),
    ]
    as "the player's own id asks for the character's set"
  // Another character's id, the one before and after the player's own, and the edges of 64 bits,
  // is refused with a warning and nothing asked, for a request and for a save alike.
  list.each([own + 1, own - 1, 1, 18_446_744_073_709_551_615], fn(id) {
    let named = int.to_string(id)
    let #(_, outs) =
      taken(
        state:,
        rules:,
        asked: keys.Requests(InputKeySetRequest(key_set_id: id)),
      )
    assert refused(outs:)
      as { "a request of set " <> named <> " is refused with a warning" }
    let #(_, outs) =
      taken(
        state:,
        rules:,
        asked: keys.Saves(InputKeySet(bindings: [], key_set_id: id)),
      )
    assert refused(outs:)
      as { "a save of set " <> named <> " is refused with a warning" }
  })
}

pub fn key_set_select_accepts_only_account_3_and_character_4_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = player()
  // Server choice: a kind of 3 or 4 is kept, as the stock window sends it.
  list.each([3, 4], fn(kind) {
    let #(_, outs) =
      taken(state:, rules:, asked: keys.Selects(InputKeySetSelect(kind:)))
    assert outs
      == [
        Ask(
          request: store.KeySets(request: store.SaveKeySetKind(
            account_id: rules.account_id,
            character_id: state.character_id,
            session_epoch: state.saves.session_epoch,
            kind:,
          )),
          kind: character_ask.SavingKeySetKind(kind:),
        ),
      ]
      as { "kind " <> int.to_string(kind) <> " is kept" }
  })
  // Any other number the client's Lua may send, up to the 32 bits the field holds, is refused
  // with a warning and nothing asked.
  list.each([0, 1, 2, 5, 255, 4_294_967_295], fn(kind) {
    let #(_, outs) =
      taken(state:, rules:, asked: keys.Selects(InputKeySetSelect(kind:)))
    assert refused(outs:)
      as { "kind " <> int.to_string(kind) <> " is refused with a warning" }
  })
}

pub fn key_set_with_no_saved_set_answers_an_empty_set_with_the_asked_id_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = player()
  let own = store.character_id_number(id: state.character_id)
  // Every request is answered, the account's and the character's, with a count of 0 under the
  // id that was asked.
  list.each([0, own], fn(id) {
    let #(asking, _) =
      taken(
        state:,
        rules:,
        asked: keys.Requests(InputKeySetRequest(key_set_id: id)),
      )
    assert answered(
        state: asking,
        rules:,
        answer: store.KeySetLoaded(bindings: []),
      )
      == [set_frame(words: [], set_id: id)]
      as {
        "set " <> int.to_string(id) <> " with nothing saved is answered empty"
      }
  })
  // A saved set is answered as saved: each binding's twelve values in the order they were
  // stored, the bindings in the store's order.
  let #(asking, _) =
    taken(
      state:,
      rules:,
      asked: keys.Requests(InputKeySetRequest(key_set_id: 0)),
    )
  assert answered(
      state: asking,
      rules:,
      answer: store.KeySetLoaded(bindings: [
        store.KeyBinding(action_id: 3, words: twelve),
        store.KeyBinding(action_id: 16_383, words: twelve),
      ]),
    )
    == [set_frame(words: [#(3, twelve), #(16_383, twelve)], set_id: 0)]
    as "a saved set is answered as saved"
}

pub fn key_set_save_with_unknown_action_id_is_refused_as_a_server_choice_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = player()
  let rows = input_action.all(rules.tables)
  assert rows != [] as "the client's InputAction table is loaded"
  let saves = fn(bindings) {
    taken(
      state:,
      rules:,
      asked: keys.Saves(InputKeySet(bindings:, key_set_id: 0)),
    )
  }
  // Every row of the client's table is accepted, with its twelve values as sent.
  list.each(rows, fn(row) {
    let #(_, outs) = saves([binding(action_id: row.id)])
    assert outs
      == [
        Ask(
          request: store.KeySets(
            request: store.SaveKeySet(
              account_id: rules.account_id,
              character_id: state.character_id,
              session_epoch: state.saves.session_epoch,
              scope: store.AccountSet,
              bindings: [store.KeyBinding(action_id: row.id, words: twelve)],
            ),
          ),
          kind: character_ask.SavingKeySet,
        ),
      ]
      as { "action " <> int.to_string(row.id) <> " is saved as sent" }
  })
  // Server choice: the client skips an id it does not know, so the server refuses it instead of
  // storing a row nothing reads. The ids tried are 0, the id after the last row and the top of
  // the field's 14 bits.
  let ids = list.map(rows, fn(row) { row.id })
  let last = list.fold(ids, 0, int.max)
  list.each([0, last + 1, 16_383], fn(id) {
    case list.contains(ids, id) {
      True -> Nil
      False -> {
        let #(_, outs) = saves([binding(action_id: id)])
        assert refused(outs:)
          as { "action " <> int.to_string(id) <> " is refused with a warning" }
      }
    }
  })
  // One unknown id among known ones refuses the whole save, and nothing is asked.
  let assert [first, ..] = ids
  let #(_, outs) =
    saves([binding(action_id: first), binding(action_id: last + 1)])
  assert refused(outs:)
    as "a save holding one unknown action id is refused whole"
  // Server choice: an action named twice is refused whole, since the client's own window lists each
  // action once and the store holds one row for each.
  let #(_, outs) = saves([binding(action_id: first), binding(action_id: first)])
  assert refused(outs:) as "a save naming one action twice is refused whole"
  // The character's own set is saved under its scope.
  let #(_, outs) =
    taken(
      state:,
      rules:,
      asked: keys.Saves(InputKeySet(
        bindings: [binding(action_id: first)],
        key_set_id: store.character_id_number(id: state.character_id),
      )),
    )
  assert outs
    == [
      Ask(
        request: store.KeySets(
          request: store.SaveKeySet(
            account_id: rules.account_id,
            character_id: state.character_id,
            session_epoch: state.saves.session_epoch,
            scope: store.CharacterSet,
            bindings: [store.KeyBinding(action_id: first, words: twelve)],
          ),
        ),
        kind: character_ask.SavingKeySet,
      ),
    ]
    as "the character's own set is saved under the character's scope"
}
