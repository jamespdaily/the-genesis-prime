//// What a sitting bot says of the equip probes: three items the client's own check classes
//// (allowed, refused for a requirement, not equippable) moved from the bag to their worn slot,
//// and the server's answer to each judged against the client's.
////
//// ```
//// probes ─▶ new ─▶ next_step ─▶ the bot sends 0x0182 ─▶ sent ─▶ took (reply) ─▶ outcomes
//// ```

import bots/sitting_bot/cast_checks.{type Verdict, NotSeen}
import bots/sitting_bot/effects.{type EquipEffect}
import genesis_prime/data/message/item_place.{type ItemPlace}
import gleam/option.{type Option, None}

/// How the client answers for an item: allowed, equippable with a requirement that fails, or
/// not equippable.
pub type Kind {
  Allowed
  RequirementRefused
  NotEquippable
}

/// An item the bot moves: its kind, its Item2 id, its guid, and the places it moves from and to.
pub type Probe {
  Probe(
    kind: Kind,
    item2_id: Int,
    item_guid: Int,
    from: ItemPlace,
    to: ItemPlace,
  )
}

/// What the rule has read and sent.
pub opaque type State {
  State(probes: List(Probe), unseen: List(#(Kind, String)))
}

/// What the check says of one kind.
pub type Outcome {
  Outcome(kind: Kind, verdict: Verdict, reason: String)
}

/// A rule that has sent nothing, with these probes and the reason for each kind it has none of.
pub fn new(
  probes probes: List(Probe),
  unseen unseen: List(#(Kind, String)),
) -> State {
  State(probes:, unseen:)
}

/// The move to send next at `now_ms`, if any.
pub fn next_step(state _state: State, now_ms _now_ms: Int) -> Option(Probe) {
  None
}

/// The state after a probe is sent at `at_ms`.
pub fn sent(state state: State, step _step: Probe, at_ms _at_ms: Int) -> State {
  state
}

/// The state after the bot reads a reply at `at_ms`.
pub fn took(
  state state: State,
  effect _effect: EquipEffect,
  at_ms _at_ms: Int,
) -> State {
  state
}

/// The outcome of each kind at `now_ms`, in the order the kinds are probed.
pub fn outcomes(state _state: State, now_ms _now_ms: Int) -> List(Outcome) {
  [
    Outcome(kind: Allowed, verdict: NotSeen, reason: "not built"),
    Outcome(kind: RequirementRefused, verdict: NotSeen, reason: "not built"),
    Outcome(kind: NotEquippable, verdict: NotSeen, reason: "not built"),
  ]
}

/// The line a person reads for an outcome.
pub fn line(outcome _outcome: Outcome) -> String {
  "not built"
}
