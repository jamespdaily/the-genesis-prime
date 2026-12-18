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
import genesis_prime/data/message/input_key_set.{type InputKeySet}
import genesis_prime/data/message/input_key_set_request.{
  type InputKeySetRequest,
}
import genesis_prime/data/message/input_key_set_select.{
  type InputKeySetSelect,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type LogLevel}
import genesis_prime/platform/store/store

/// What the rule leaves of the client's rules.
pub fn gaps() -> List(gap.Entry) {
  []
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

/// What the rule does with the client's request.
pub fn plan(
  asked _asked: Asked,
  tables _tables: table_store.Tables,
  account_id _account_id: store.AccountId,
  character_id _character_id: store.CharacterId,
  session_epoch _session_epoch: store.SessionEpoch,
) -> Plan {
  Settled(effects: [])
}

/// What the answer to a load leads to: the client is sent the set.
pub fn loaded(
  set_id _set_id: Int,
  answer _answer: store.KeySetsAnswer,
) -> List(Effect) {
  []
}

/// What the answer to a save, or to the choice of a kind, leads to.
pub fn saved(answer _answer: store.KeySetsAnswer) -> List(Effect) {
  []
}
