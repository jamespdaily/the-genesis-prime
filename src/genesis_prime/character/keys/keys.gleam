//// The player's key bindings: the client asks for a key set (0x0570), saves its bindings (0x056F)
//// and chooses the set it uses (0x0571). A pure rule: the character's rule asks the store and
//// carries the effects out.
////
//// ```
//// 0x0570 ─▶ plan ─▶ Settled(effects)   a refusal, logged, nothing asked
////                └▶ Load(set_id) ─ the store reads the set ─▶ loaded ─▶ 0x056F to the client
//// 0x056F ─▶ plan ─▶ Save ─ the store replaces the set ─▶ saved ─▶ effects
//// 0x0571 ─▶ plan ─▶ Choose(kind) ─ the store keeps the kind ─▶ saved ─▶ effects
//// ```

import genesis_prime/data/gap
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/input_key_set.{type InputKeySet, InputKeySet}
import genesis_prime/data/message/input_key_set_request.{type InputKeySetRequest}
import genesis_prime/data/message/input_key_set_select.{type InputKeySetSelect}
import genesis_prime/data/message/key_binding.{type KeyBinding, KeyBinding}
import genesis_prime/data/table/id.{InputActionId}
import genesis_prime/data/table/input_action
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{type LogLevel, LogDebug, LogWarning}
import genesis_prime/platform/store/store
import gleam/int
import gleam/list
import gleam/set

/// What the rule leaves of the client's rules.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Key bindings",
      missing: "the meaning of the twelve numbers a binding holds: the client's reader takes the device, the key code and the modifier of each of an action's three inputs, and the server stores the twelve as sent and answers them as saved, reading none, with the last three, which the client writes as 0 and never reads, kept like the rest. The server's own choices, marked guesses: a save that names an action no InputAction row holds is refused whole, since the client skips such an action and nothing would read the row; so is a save that names one action twice, which the client's own window does not send; a set id that is neither 0 (the account's set) nor the player's own character id is refused for a request and a save, since the client asks for no other; the kind of 0x0571 is kept only as 3 (the account's set) or 4 (the character's set), where the client's own message clamps any other to 3, and the kind chosen is kept for the character's next login. A request for a set that was never saved is answered with an empty set under the asked id, which the client's own reader accepts and applies as the default bindings",
    ),
  ]
}

/// What the client asked of its key bindings.
pub type Asked {
  /// The client's 0x0570: the key set with this id is wanted.
  Requests(message: InputKeySetRequest)
  /// The client's 0x056F: this key set is saved.
  Saves(message: InputKeySet)
  /// The client's 0x0571: the set of this kind is the one used.
  Selects(message: InputKeySetSelect)
}

/// What the rule carries out, in order.
pub type Effect {
  Send(frame: Frame)
  Log(level: LogLevel, text: String)
}

/// What the rule does with the client's request before it asks the store anything.
pub type Plan {
  /// The request is refused or logged here: nothing is asked.
  Settled(effects: List(Effect))
  /// The store is asked for the set `set_id`, which the client is then sent.
  Load(set_id: Int, request: store.Request)
  /// The store is asked to replace a set.
  Save(request: store.Request)
  /// The store is asked to keep the kind of set the client chose.
  Choose(kind: Int, request: store.Request)
}

/// The set a client's set id names: 0 is the account's set and the character's own id is its set.
fn scope(
  set_id set_id: Int,
  character_id character_id: store.CharacterId,
) -> Result(store.KeySetScope, Nil) {
  case set_id {
    0 -> Ok(store.AccountSet)
    id ->
      case id == store.character_id_number(id: character_id) {
        True -> Ok(store.CharacterSet)
        False -> Error(Nil)
      }
  }
}

/// The twelve numbers of a binding in the order the client writes them.
fn words(binding binding: KeyBinding) -> List(Int) {
  [
    binding.device_1,
    binding.device_2,
    binding.device_3,
    binding.code_1,
    binding.code_2,
    binding.code_3,
    binding.modifier_1,
    binding.modifier_2,
    binding.modifier_3,
    binding.unread_10,
    binding.unread_11,
    binding.unread_12,
  ]
}

/// The binding of the action that holds the twelve numbers, or an error when there are not twelve.
fn binding(stored stored: store.KeyBinding) -> Result(KeyBinding, Nil) {
  case stored.words {
    [d1, d2, d3, c1, c2, c3, m1, m2, m3, u10, u11, u12] ->
      Ok(KeyBinding(
        action_id: stored.action_id,
        device_1: d1,
        device_2: d2,
        device_3: d3,
        code_1: c1,
        code_2: c2,
        code_3: c3,
        modifier_1: m1,
        modifier_2: m2,
        modifier_3: m3,
        unread_10: u10,
        unread_11: u11,
        unread_12: u12,
      ))
    _ -> Error(Nil)
  }
}

/// Why a save is refused.
type Refusal {
  /// The save names an action no InputAction row holds.
  UnknownAction(action_id: Int)
  /// The save names one action twice.
  NamedTwice
}

/// Whether a save names an action no InputAction row holds, or one action twice.
fn refusal(
  bindings bindings: List(KeyBinding),
  tables tables: table_store.Tables,
) -> Result(Nil, Refusal) {
  let ids = list.map(bindings, fn(binding) { binding.action_id })
  case
    list.find(ids, fn(id) {
      input_action.get(tables:, id: InputActionId(value: id)) == Error(Nil)
    })
  {
    Ok(id) -> Error(UnknownAction(action_id: id))
    Error(Nil) ->
      case set.size(set.from_list(ids)) == list.length(ids) {
        True -> Ok(Nil)
        False -> Error(NamedTwice)
      }
  }
}

/// What the rule does with the client's request.
pub fn plan(
  asked asked: Asked,
  tables tables: table_store.Tables,
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
) -> Plan {
  case asked {
    Requests(message:) ->
      case scope(set_id: message.key_set_id, character_id:) {
        Ok(scope) ->
          Load(
            set_id: message.key_set_id,
            request: store.KeySets(request: store.LoadKeySet(
              account_id:,
              character_id:,
              scope:,
            )),
          )
        Error(Nil) ->
          refused(
            "the key set "
            <> int.to_string(message.key_set_id)
            <> " is asked for, which is neither the account's (0) nor the character's own",
          )
      }
    Saves(message:) ->
      case scope(set_id: message.key_set_id, character_id:) {
        Error(Nil) ->
          refused(
            "the key set "
            <> int.to_string(message.key_set_id)
            <> " is saved, which is neither the account's (0) nor the character's own",
          )
        Ok(scope) ->
          case refusal(bindings: message.bindings, tables:) {
            Error(UnknownAction(action_id:)) ->
              refused(
                "a key set is saved with the action "
                <> int.to_string(action_id)
                <> ", which is no InputAction row",
              )
            Error(NamedTwice) ->
              refused("a key set is saved that names one action twice")
            Ok(Nil) ->
              Save(
                request: store.KeySets(request: store.SaveKeySet(
                  account_id:,
                  character_id:,
                  session_epoch:,
                  scope:,
                  bindings: list.map(message.bindings, fn(binding) {
                    store.KeyBinding(
                      action_id: binding.action_id,
                      words: words(binding:),
                    )
                  }),
                )),
              )
          }
      }
    Selects(message:) ->
      case message.kind {
        3 | 4 ->
          Choose(
            kind: message.kind,
            request: store.KeySets(request: store.SaveKeySetKind(
              account_id:,
              character_id:,
              session_epoch:,
              kind: message.kind,
            )),
          )
        kind ->
          refused(
            "the key set kind "
            <> int.to_string(kind)
            <> " is chosen, which is neither the account's (3) nor the character's (4)",
          )
      }
  }
}

/// A refusal: one warning line, nothing asked and nothing sent.
fn refused(reason reason: String) -> Plan {
  Settled(effects: [Log(level: LogWarning, text: reason)])
}

/// What the answer to a load leads to: the client is sent the set.
pub fn loaded(
  set_id set_id: Int,
  answer answer: store.KeySetsAnswer,
) -> List(Effect) {
  case answer {
    store.KeySetLoaded(bindings:) ->
      case list.try_map(bindings, binding) {
        Ok(wire) -> [
          Send(frame: Frame(
            message_id: input_key_set.message_id,
            body: bit_stream.must(
              value: InputKeySet(bindings: wire, key_set_id: set_id),
              encode: input_key_set.encode,
            ),
          )),
        ]
        Error(Nil) -> [
          Log(
            level: LogWarning,
            text: "the store holds a binding without twelve numbers for the key set "
              <> int.to_string(set_id),
          ),
        ]
      }
    store.KeySetSaved | store.KeySetNotHeld | store.KeySetRefused(..) -> [
      Log(level: LogWarning, text: unexpected(answer:)),
    ]
  }
}

/// What the answer to a save, or to the choice of a kind, leads to.
pub fn saved(answer answer: store.KeySetsAnswer) -> List(Effect) {
  case answer {
    store.KeySetSaved -> [Log(level: LogDebug, text: "a key set was saved")]
    store.KeySetLoaded(..) | store.KeySetNotHeld | store.KeySetRefused(..) -> [
      Log(level: LogWarning, text: unexpected(answer:)),
    ]
  }
}

/// The log line of an answer that does not lead on: a refusal or a login that moved on.
fn unexpected(answer answer: store.KeySetsAnswer) -> String {
  case answer {
    store.KeySetNotHeld ->
      "a key set was not saved: another login holds the character"
    store.KeySetRefused(constraint:) ->
      "a key set was not saved: the database refused it by " <> constraint
    store.KeySetLoaded(..) -> "a key set was answered where a save was asked"
    store.KeySetSaved -> "a key set was saved where a load was asked"
  }
}
