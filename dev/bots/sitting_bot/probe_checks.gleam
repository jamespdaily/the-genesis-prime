//// What a sitting bot says of the equip probes: three items the client's own check classes
//// (allowed, refused for a requirement, not equippable) moved from the bag to their worn slot,
//// and the server's answer to each judged against the client's.
////
//// ```
//// probes ─▶ new ─▶ next_step ─▶ the bot sends 0x0182 ─▶ sent ─▶ took (reply) ─▶ outcomes
//// ```

import bots/sitting_bot/cast_checks.{type Verdict, Fail, NotSeen, Pass}
import bots/sitting_bot/effects.{
  type EquipEffect, EquipMoved, EquipRefused, EquipSwapped,
}
import genesis_prime/data/message/item_place.{type ItemPlace}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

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

/// How the server answered a move: 0x0569, 0x0568 or 0x056A with its code.
type Answer {
  Moved
  Swapped
  Refused(code: Int)
}

/// A move sent and its answer, if one came in the window.
type Leg {
  Leg(probe: Probe, sent_ms: Int, answer: Option(Answer))
}

/// What the rule has read and sent: the probes in the order of their kinds, the reason for each
/// kind that has none, and the moves sent, the newest first.
pub opaque type State {
  State(probes: List(Probe), unseen: List(#(Kind, String)), legs: List(Leg))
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
  State(
    probes: list.sort(probes, fn(a, b) {
      int.compare(rank(kind: a.kind), rank(kind: b.kind))
    }),
    unseen:,
    legs: [],
  )
}

/// The place of a kind in the order the probes go: the allowed one first, so a refusal of the
/// others is read against a bot that has equipped.
fn rank(kind kind: Kind) -> Int {
  case kind {
    Allowed -> 0
    RequirementRefused -> 1
    NotEquippable -> 2
  }
}

/// The name of a kind in a line.
fn kind_name(kind kind: Kind) -> String {
  case kind {
    Allowed -> "allowed"
    RequirementRefused -> "requirement refused"
    NotEquippable -> "not equippable"
  }
}

/// The client's code of the slot check for an item that has no slot, 31.
const not_valid_for_slot = 31

/// Whether the move of the leg has an answer or its window is over.
fn settled(leg leg: Leg, now_ms now_ms: Int) -> Bool {
  option.is_some(leg.answer)
  || now_ms >= leg.sent_ms + cast_checks.reply_window_ms
}

/// The move to send next at `now_ms`, if any: none while the last one awaits its answer or its
/// window, else the first probe, in the order of the kinds, that was not sent.
pub fn next_step(state state: State, now_ms now_ms: Int) -> Option(Probe) {
  let waiting = case state.legs {
    [leg, ..] -> !settled(leg:, now_ms:)
    [] -> False
  }
  case waiting {
    True -> None
    False ->
      list.find(state.probes, fn(probe) {
        !list.any(state.legs, fn(leg) { leg.probe.kind == probe.kind })
      })
      |> option.from_result
  }
}

/// The state after a probe is sent at `at_ms`.
pub fn sent(state state: State, step step: Probe, at_ms at_ms: Int) -> State {
  State(..state, legs: [
    Leg(probe: step, sent_ms: at_ms, answer: None),
    ..state.legs
  ])
}

/// The state after the bot reads a reply at `at_ms`. The answer of the move last sent is the
/// 0x0569 or 0x0568 that names its item, or the 0x056A that comes while it waits; a reply after
/// its window, for another item, or of another kind is not read.
pub fn took(
  state state: State,
  effect effect: EquipEffect,
  at_ms at_ms: Int,
) -> State {
  case state.legs {
    [Leg(answer: None, ..) as leg, ..rest]
      if at_ms < leg.sent_ms + cast_checks.reply_window_ms
    ->
      case answer_of(probe: leg.probe, effect:) {
        Some(answer) ->
          State(..state, legs: [Leg(..leg, answer: Some(answer)), ..rest])
        None -> state
      }
    _ -> state
  }
}

/// The answer a reply is for the probe, if it is one.
fn answer_of(probe probe: Probe, effect effect: EquipEffect) -> Option(Answer) {
  case effect {
    EquipMoved(item_guid:) if item_guid == probe.item_guid -> Some(Moved)
    EquipSwapped(first_guid:, second_guid:)
      if first_guid == probe.item_guid || second_guid == probe.item_guid
    -> Some(Swapped)
    EquipRefused(code:) -> Some(Refused(code:))
    _ -> None
  }
}

/// The outcome of each kind at `now_ms`, in the order the kinds are probed.
pub fn outcomes(state state: State, now_ms now_ms: Int) -> List(Outcome) {
  list.map([Allowed, RequirementRefused, NotEquippable], fn(kind) {
    case list.find(state.legs, fn(leg) { leg.probe.kind == kind }) {
      Ok(leg) -> judged(leg:, now_ms:)
      Error(Nil) -> unsent(state:, kind:)
    }
  })
}

/// The outcome of a kind whose move was not sent: the picker's reason when it had no probe.
fn unsent(state state: State, kind kind: Kind) -> Outcome {
  let reason = case list.any(state.probes, fn(probe) { probe.kind == kind }) {
    True -> "no move was sent"
    False ->
      list.key_find(state.unseen, kind)
      |> result.unwrap("the bot was given no probe of this kind")
  }
  Outcome(kind:, verdict: NotSeen, reason:)
}

/// The outcome of a kind whose move was sent.
fn judged(leg leg: Leg, now_ms now_ms: Int) -> Outcome {
  let probe = leg.probe
  let item = "item " <> int.to_string(probe.item2_id)
  let #(verdict, reason) = case leg.answer, probe.kind {
    None, _ ->
      case settled(leg:, now_ms:) {
        True -> #(
          Fail,
          "no reply came in "
            <> int.to_string(cast_checks.reply_window_ms)
            <> " ms for "
            <> item,
        )
        False -> #(
          NotSeen,
          "the reply to the move of " <> item <> " may still come",
        )
      }
    Some(Moved), Allowed | Some(Swapped), Allowed -> #(
      Pass,
      "the server equipped " <> item <> ", which the client allows",
    )
    Some(Refused(code:)), Allowed -> #(
      Fail,
      "the client allows "
        <> item
        <> " and the server refused it with code "
        <> int.to_string(code),
    )
    Some(Refused(code:)), RequirementRefused if code != 0 -> #(
      Pass,
      "the server refused "
        <> item
        <> " with code "
        <> int.to_string(code)
        <> ", as the client refuses it",
    )
    Some(Refused(code:)), RequirementRefused -> #(
      Fail,
      "the server refused " <> item <> " with code " <> int.to_string(code),
    )
    Some(Moved), _ | Some(Swapped), _ -> #(
      Fail,
      "the server equipped what the client refuses: " <> item,
    )
    Some(Refused(code:)), NotEquippable if code == not_valid_for_slot -> #(
      Pass,
      "the server refused "
        <> item
        <> " with code 31, the client's own code of the slot check",
    )
    Some(Refused(code:)), NotEquippable -> #(
      Fail,
      "the server refused "
        <> item
        <> " with code "
        <> int.to_string(code)
        <> ", the client's check of the slot gives "
        <> int.to_string(not_valid_for_slot),
    )
  }
  Outcome(kind: probe.kind, verdict:, reason:)
}

/// The line a person reads for an outcome.
pub fn line(outcome outcome: Outcome) -> String {
  "equip probe "
  <> kind_name(kind: outcome.kind)
  <> ": "
  <> cast_checks.word(verdict: outcome.verdict)
  <> ". "
  <> outcome.reason
}
