//// What a sitting bot says of the equip probes: three items the client's own check classes
//// (allowed, refused for a requirement, not equippable) moved from the bag to their worn slot,
//// and the server's answer to each judged against the client's.
////
//// ```
//// plan ─▶ new ─▶ next_step ─▶ the bot sends 0x0182 ─▶ sent ─▶ took (reply) ─▶ outcomes, lines
//// ```
////
//// - An allowed item passes on a 0x0569 or a 0x0568 that names it, and fails on a 0x056A
////   (`CanEquip` 0x140417fc0; the swap of a taken slot is 0x0568, `opcode.0x568`).
//// - An item equippable with a requirement that fails passes on a 0x056A with a code that is not
////   0, and fails on an equip (the codes of the client's requirement check 0x1403b4710 are 39,
////   40, 41, 42, 132 and 144). Code 2, PlayerBusy, is not a refusal of the requirement
////   (`opcode.0x182`): it leaves the kind not seen.
//// - An item that is not equippable passes only on code 31, Item_NotValidforSlot (the slot
////   check 0x1403b11b0 at location 0, whose slot flags are 0 for such an item, 0x140417f60).
//// - A 0x056A names no item, so it is the answer of the move last sent and not yet answered
////   (`equip_checks.answer_to`); the wait is `cast_checks.reply_window_ms`.
//// - A 0x0567 for a probe item is counted, and no probe item should cause one.

import bots/sitting_bot/cast_checks.{type Verdict, Fail, NotSeen, Pass}
import bots/sitting_bot/effects.{type EquipEffect, EquipFlagged}
import bots/sitting_bot/equip_checks.{type Answer, Refused}
import genesis_prime/character/item/inventory
import genesis_prime/data/message/item_place.{type ItemPlace}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}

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

/// A move sent and its answer, if one came in the window.
type Leg {
  Leg(probe: Probe, sent_ms: Int, answer: Option(Answer))
}

/// A kind the plan holds no probe of, and why.
pub type Missing {
  Missing(kind: Kind, reason: String)
}

/// What the rule has read and sent: the plan, a probe or the reason for none for each kind in
/// the order the kinds are probed (the allowed one first, so a refusal of the others is read
/// against a bot that has equipped), the moves sent, the newest first, and how many messages
/// of a probe item's flags came.
pub opaque type State {
  State(plan: List(Result(Probe, Missing)), legs: List(Leg), flags: Int)
}

/// What the check says of one kind.
pub type Outcome {
  Outcome(kind: Kind, verdict: Verdict, reason: String)
}

/// A rule that has sent nothing, with this plan: the probe or the missing kind of each kind, in
/// the order the kinds are probed.
pub fn new(plan plan: List(Result(Probe, Missing))) -> State {
  State(plan:, legs: [], flags: 0)
}

/// The name of a kind in a line.
pub fn kind_name(kind kind: Kind) -> String {
  case kind {
    Allowed -> "allowed"
    RequirementRefused -> "requirement refused"
    NotEquippable -> "not equippable"
  }
}

/// Whether the move of the leg has an answer or its window is over.
fn settled(leg leg: Leg, now_ms now_ms: Int) -> Bool {
  option.is_some(leg.answer)
  || now_ms >= cast_checks.window_ends_ms(sent_ms: leg.sent_ms)
}

/// The move to send next at `now_ms`, if any: none while the last one awaits its answer or its
/// window, else the first probe not yet sent. The probes go one at a time in the order of the
/// plan, so the moves sent are the first of them.
pub fn next_step(state state: State, now_ms now_ms: Int) -> Option(Probe) {
  let waiting = case state.legs {
    [leg, ..] -> !settled(leg:, now_ms:)
    [] -> False
  }
  case waiting {
    True -> None
    False ->
      probes(state:)
      |> list.drop(list.length(state.legs))
      |> list.first
      |> option.from_result
  }
}

/// The probes of the plan, in the order the kinds are probed.
fn probes(state state: State) -> List(Probe) {
  list.filter_map(state.plan, fn(planned) { planned })
}

/// The state after a probe is sent at `at_ms`.
pub fn sent(state state: State, step step: Probe, at_ms at_ms: Int) -> State {
  State(..state, legs: [
    Leg(probe: step, sent_ms: at_ms, answer: None),
    ..state.legs
  ])
}

/// The state after the bot reads a reply at `at_ms`. A flags change of a probe item is counted.
/// The answer of the move last sent is the 0x0569 or 0x0568 that names its item, or the 0x056A
/// that comes while it waits (`equip_checks.answer_to`); a reply after its window, for another
/// item, or of another kind is not read.
pub fn took(
  state state: State,
  effect effect: EquipEffect,
  at_ms at_ms: Int,
) -> State {
  case effect, state.legs {
    EquipFlagged(item_guid:), _ ->
      case
        list.any(probes(state:), fn(probe) { probe.item_guid == item_guid })
      {
        True -> State(..state, flags: state.flags + 1)
        False -> state
      }
    _, [Leg(answer: None, ..) as leg, ..rest] ->
      case
        cast_checks.inside_window(sent_ms: leg.sent_ms, at_ms:),
        equip_checks.answer_to(effect:, item_guid: leg.probe.item_guid)
      {
        True, Some(answer) ->
          State(..state, legs: [Leg(..leg, answer: Some(answer)), ..rest])
        _, _ -> state
      }
    _, _ -> state
  }
}

/// The outcome of each kind at `now_ms`, in the order the kinds are probed.
pub fn outcomes(state state: State, now_ms now_ms: Int) -> List(Outcome) {
  list.map(state.plan, fn(planned) {
    case planned {
      Ok(probe) ->
        case list.find(state.legs, fn(leg) { leg.probe.kind == probe.kind }) {
          Ok(leg) -> judged(leg:, now_ms:)
          Error(Nil) ->
            Outcome(
              kind: probe.kind,
              verdict: NotSeen,
              reason: "no move was sent",
            )
        }
      Error(Missing(kind:, reason:)) ->
        Outcome(kind:, verdict: NotSeen, reason:)
    }
  })
}

/// The outcome of a kind whose move was sent.
fn judged(leg leg: Leg, now_ms now_ms: Int) -> Outcome {
  let probe = leg.probe
  let item = "item " <> int.to_string(probe.item2_id)
  let refused = fn(code) {
    "the server refused " <> item <> " with code " <> int.to_string(code)
  }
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
    Some(Refused(code:)), Allowed -> #(
      Fail,
      "the client allows "
        <> item
        <> " and the server refused it with code "
        <> int.to_string(code),
    )
    Some(_), Allowed -> #(
      Pass,
      "the server equipped " <> item <> ", which the client allows",
    )
    Some(Refused(code:)), RequirementRefused if code == inventory.player_busy -> #(
      NotSeen,
      "the server answered PlayerBusy for "
        <> item
        <> ", which the client gives for a move sent while another waits, not for a requirement",
    )
    Some(Refused(code:)), RequirementRefused if code != 0 -> #(
      Pass,
      refused(code) <> ", as the client refuses it",
    )
    Some(Refused(code:)), RequirementRefused -> #(Fail, refused(code))
    Some(Refused(code:)), NotEquippable
      if code == inventory.not_valid_for_slot
    -> #(Pass, refused(code) <> ", the client's own code of the slot check")
    Some(Refused(code:)), NotEquippable -> #(
      Fail,
      refused(code)
        <> ", the client's check of the slot gives "
        <> int.to_string(inventory.not_valid_for_slot),
    )
    Some(_), _ -> #(
      Fail,
      "the server equipped what the client refuses: " <> item,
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

/// The lines a person reads: each kind's, then one for the messages of a probe item's flags that
/// came during the sitting, if any came, which no probe item should cause.
pub fn lines(state state: State, now_ms now_ms: Int) -> List(String) {
  list.map(outcomes(state:, now_ms:), line)
  |> list.append(case state.flags {
    0 -> []
    flags -> [
      "equip probe: "
      <> int.to_string(flags)
      <> " messages 0x0567 for a probe item came during the sitting, which no probe item should cause",
    ]
  })
}
