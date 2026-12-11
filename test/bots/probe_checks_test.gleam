//// What the sitting bot's rule for the equip probe (`bots/sitting_bot/probe_checks`) says of the
//// answer to one move of an item from the bag to its worn slot. The client's own answer for the
//// item is saved in the sweep (its `CanEquip` 0x140417fc0 and `IsEquippable` 0x140417f60), so the
//// kind of a probe is that answer: allowed, equippable with a requirement that fails, or not
//// equippable. The replies are the client's: 0x0569 for an item moved to an empty slot, 0x0568
//// for an item that took another's slot (the client's AutoEquip 0x140399de0 names such a slot for
//// an item whose slots are all taken, and the client then shows a swap), 0x056A for a refusal with
//// its code. The code of a slot refusal, 31, is the client's own check of the slot, 0x1403b11b0:
//// location 0 needs the joined flags 0x400 and slot flags that are not 0. The wait is the one
//// `cast_checks.reply_window_ms` gives, 5000 ms, a marked guess of this tool.

import bots/sitting_bot/cast_checks.{Fail, NotSeen, Pass}
import bots/sitting_bot/effects.{
  EquipFlagged, EquipMoved, EquipRefused, EquipSwapped,
}
import bots/sitting_bot/probe_checks.{
  type Outcome, type Probe, type State, Allowed, Missing, NotEquippable, Probe,
  RequirementRefused,
}
import genesis_prime/data/message/item_place.{ItemPlace}
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import tools/owned_test

const allowed_guid = 5001

const refused_guid = 5002

const not_equippable_guid = 5003

fn worn(index index: Int) -> item_place.ItemPlace {
  ItemPlace(location: 0, bag_index: index)
}

fn bag(index index: Int) -> item_place.ItemPlace {
  ItemPlace(location: 1, bag_index: index)
}

/// The probe of a kind: its item, its guid and the bag slot it is in, bound for worn slot 0.
fn probe(
  kind kind: probe_checks.Kind,
  item2_id item2_id: Int,
  item_guid item_guid: Int,
  bag_index bag_index: Int,
) -> Probe {
  Probe(
    kind:,
    item2_id:,
    item_guid:,
    from: bag(index: bag_index),
    to: worn(index: 0),
  )
}

fn allowed() -> Probe {
  probe(kind: Allowed, item2_id: 81_359, item_guid: allowed_guid, bag_index: 0)
}

fn requirement_refused() -> Probe {
  probe(
    kind: RequirementRefused,
    item2_id: 6411,
    item_guid: refused_guid,
    bag_index: 1,
  )
}

fn not_equippable() -> Probe {
  probe(
    kind: NotEquippable,
    item2_id: 7343,
    item_guid: not_equippable_guid,
    bag_index: 2,
  )
}

/// A rule that holds the three probes and has sent nothing.
fn fresh() -> State {
  probe_checks.new(plan: [
    Ok(allowed()),
    Ok(requirement_refused()),
    Ok(not_equippable()),
  ])
}

/// The outcome the rule gives for the kind at `now_ms`.
fn outcome_of(
  state state: State,
  kind kind: probe_checks.Kind,
  now_ms now_ms: Int,
) -> Outcome {
  let assert Ok(outcome) =
    probe_checks.outcomes(state:, now_ms:)
    |> list.find(fn(outcome) { outcome.kind == kind })
    as "the rule gives an outcome for each kind"
  outcome
}

/// A rule that sent the probe at 0 ms and read the reply at 100 ms.
fn answered(probe probe: Probe, reply reply: effects.EquipEffect) -> State {
  probe_checks.sent(state: fresh(), step: probe, at_ms: 0)
  |> probe_checks.took(effect: reply, at_ms: 100)
}

/// The outcome for the probe's kind at 200 ms, after the reply to it at 100 ms.
fn judged(probe probe: Probe, reply reply: effects.EquipEffect) -> Outcome {
  outcome_of(state: answered(probe:, reply:), kind: probe.kind, now_ms: 200)
}

pub fn an_allowed_probe_moved_passes_test() -> Nil {
  use <- owned_test.run(5000)
  let outcome =
    judged(probe: allowed(), reply: EquipMoved(item_guid: allowed_guid))
  assert outcome.verdict == Pass
    as "a 0x0569 for the item the client allows is the server agreeing with it"
  assert string.starts_with(
    probe_checks.line(outcome:),
    "equip probe allowed: PASS.",
  )
    as "the line names the probe and the word"
}

pub fn an_allowed_probe_swapped_passes_test() -> Nil {
  use <- owned_test.run(5000)
  // A worn piece's swap is a failure of its own check (the bot names an empty slot); a probe
  // goes to the slot the client's AutoEquip names, which is a taken one when every slot of the
  // item holds a piece, and the client then shows a swap, 0x0568.
  let outcome =
    judged(
      probe: allowed(),
      reply: EquipSwapped(first_guid: allowed_guid, second_guid: 7777),
    )
  assert outcome.verdict == Pass
    as "a swap of the probe with the piece in its slot is an accepted equip"
}

pub fn an_allowed_probe_refused_fails_test() -> Nil {
  use <- owned_test.run(5000)
  let outcome = judged(probe: allowed(), reply: EquipRefused(code: 42))
  assert outcome.verdict == Fail
    as "the client allows the item, so a refusal is the server's own error"
  assert string.contains(outcome.reason, "42")
    as "the reason names the code the server gave"
}

pub fn a_requirement_refused_probe_refused_passes_test() -> Nil {
  use <- owned_test.run(5000)
  // The exact code of a requirement refusal is a stated gap of the check: the client's
  // 0x1403b4710 gives 39 to 42, 132 and 144, and the sweep holds only the client's yes or no.
  let rows = [
    #(39, "a race the item does not allow"),
    #(42, "a level the bot has not reached"),
    #(1, "any code that is not 0"),
  ]
  list.each(rows, fn(row) {
    let #(code, why) = row
    let outcome =
      judged(probe: requirement_refused(), reply: EquipRefused(code:))
    assert outcome.verdict == Pass
      as { "a non-zero refusal for " <> why <> " agrees with the client" }
  })
}

pub fn a_requirement_refused_probe_equipped_fails_test() -> Nil {
  use <- owned_test.run(5000)
  let moved =
    judged(
      probe: requirement_refused(),
      reply: EquipMoved(item_guid: refused_guid),
    )
  assert moved.verdict == Fail as "an equip of what the client refuses fails"
  assert string.contains(
    moved.reason,
    "the server equipped what the client refuses",
  )
    as "the reason says what went wrong"
  let swapped =
    judged(
      probe: requirement_refused(),
      reply: EquipSwapped(first_guid: refused_guid, second_guid: 7777),
    )
  assert swapped.verdict == Fail
    as "a swap of the item into a slot is an equip all the same"
  assert string.contains(
    swapped.reason,
    "the server equipped what the client refuses",
  )
    as "the reason says what went wrong"
}

pub fn a_not_equippable_probe_test() -> Nil {
  use <- owned_test.run(5000)
  // The client's check of the slot, 0x1403b11b0, gives 31 (Item_NotValidforSlot) for an item whose
  // slot flags are 0, a proxy item such as the Warped Iron Breastplate, Item2 7343.
  let rows = [
    #(EquipRefused(code: 31), Pass, "the client's own code 31"),
    #(EquipRefused(code: 40), Fail, "a refusal with another code"),
    #(EquipMoved(item_guid: not_equippable_guid), Fail, "an equip"),
    #(
      EquipSwapped(first_guid: not_equippable_guid, second_guid: 7777),
      Fail,
      "a swap",
    ),
  ]
  list.each(rows, fn(row) {
    let #(reply, verdict, name) = row
    let outcome = judged(probe: not_equippable(), reply:)
    assert outcome.verdict == verdict as name
  })
}

pub fn a_probe_with_no_reply_test() -> Nil {
  use <- owned_test.run(5000)
  let none_sent = fresh()
  assert outcome_of(state: none_sent, kind: Allowed, now_ms: 100_000).verdict
    == NotSeen
    as "a probe whose move was never sent is not seen"
  assert string.contains(
    outcome_of(state: none_sent, kind: Allowed, now_ms: 0).reason,
    "no move was sent",
  )
    as "the reason says no move was sent"
  let waiting = probe_checks.sent(state: fresh(), step: allowed(), at_ms: 1000)
  let window = cast_checks.reply_window_ms
  assert outcome_of(state: waiting, kind: Allowed, now_ms: 1000 + window - 1).verdict
    == NotSeen
    as "inside its window the reply may still come"
  let late = outcome_of(state: waiting, kind: Allowed, now_ms: 1000 + window)
  assert late.verdict == Fail as "a reply that did not come in the window fails"
  assert string.contains(late.reason, "no reply")
    as "the reason says no reply came"
  // A reply after the window is not read as the answer.
  let after =
    probe_checks.took(
      state: waiting,
      effect: EquipMoved(item_guid: allowed_guid),
      at_ms: 1000 + window,
    )
  assert outcome_of(state: after, kind: Allowed, now_ms: 1000 + window + 1).verdict
    == Fail
    as "a reply after the window is not the answer"
}

pub fn probes_go_one_at_a_time_test() -> Nil {
  use <- owned_test.run(5000)
  let kind_of = fn(step) { option.map(step, fn(probe: Probe) { probe.kind }) }
  assert kind_of(probe_checks.next_step(state: fresh(), now_ms: 0))
    == Some(Allowed)
    as "the allowed probe goes first"
  let one = probe_checks.sent(state: fresh(), step: allowed(), at_ms: 0)
  assert probe_checks.next_step(state: one, now_ms: 100) == None
    as "no next step while one awaits its answer"
  assert probe_checks.next_step(
      state: one,
      now_ms: cast_checks.reply_window_ms - 1,
    )
    == None
    as "or its window"
  assert kind_of(probe_checks.next_step(
      state: one,
      now_ms: cast_checks.reply_window_ms,
    ))
    == Some(RequirementRefused)
    as "the window's end frees the next, the requirement-refused one"
  let answered_one =
    probe_checks.took(
      state: one,
      effect: EquipMoved(item_guid: allowed_guid),
      at_ms: 100,
    )
  assert kind_of(probe_checks.next_step(state: answered_one, now_ms: 100))
    == Some(RequirementRefused)
    as "an answer frees the next at once"
  let two =
    probe_checks.sent(
      state: answered_one,
      step: requirement_refused(),
      at_ms: 200,
    )
  assert probe_checks.next_step(state: two, now_ms: 300) == None
    as "the second awaits its answer too"
  let answered_two =
    probe_checks.took(state: two, effect: EquipRefused(code: 42), at_ms: 300)
  assert kind_of(probe_checks.next_step(state: answered_two, now_ms: 300))
    == Some(NotEquippable)
    as "the not-equippable one goes last"
  let three =
    probe_checks.sent(state: answered_two, step: not_equippable(), at_ms: 400)
  let answered_three =
    probe_checks.took(state: three, effect: EquipRefused(code: 31), at_ms: 500)
  assert probe_checks.next_step(state: answered_three, now_ms: 500) == None
    as "no probe is left after the third"
}

pub fn another_guids_answer_is_not_the_probes_test() -> Nil {
  use <- owned_test.run(5000)
  let window = cast_checks.reply_window_ms
  let state = answered(probe: allowed(), reply: EquipMoved(item_guid: 9999))
  assert outcome_of(state:, kind: Allowed, now_ms: 100).verdict == NotSeen
    as "a 0x0569 for another item leaves the probe waiting"
  assert outcome_of(state:, kind: Allowed, now_ms: window).verdict == Fail
    as "and, with nothing else, the probe has no reply"
  let swapped_elsewhere =
    answered(
      probe: allowed(),
      reply: EquipSwapped(first_guid: 9998, second_guid: 9999),
    )
  assert outcome_of(state: swapped_elsewhere, kind: Allowed, now_ms: window).verdict
    == Fail
    as "a 0x0568 that names neither guid is no answer either"
}

pub fn a_kind_with_no_probe_keeps_its_reason_test() -> Nil {
  use <- owned_test.run(5000)
  let state =
    probe_checks.new(plan: [
      Ok(allowed()),
      Error(Missing(kind: RequirementRefused, reason: "no id of this kind")),
      Ok(not_equippable()),
    ])
  let outcome = outcome_of(state:, kind: RequirementRefused, now_ms: 100_000)
  assert outcome.verdict == NotSeen
    as "a kind the plan holds no probe of is not seen, however late"
  assert outcome.reason == "no id of this kind"
    as "its reason is the one the plan gave"
  let one = probe_checks.sent(state:, step: allowed(), at_ms: 0)
  let answered_one =
    probe_checks.took(
      state: one,
      effect: EquipMoved(item_guid: allowed_guid),
      at_ms: 100,
    )
  assert option.map(
      probe_checks.next_step(state: answered_one, now_ms: 100),
      fn(probe: Probe) { probe.kind },
    )
    == Some(NotEquippable)
    as "the probe after a missing kind goes next"
}

pub fn flags_messages_of_a_probe_item_are_reported_test() -> Nil {
  use <- owned_test.run(5000)
  assert list.length(probe_checks.lines(state: fresh(), now_ms: 0)) == 3
    as "with no 0x0567 the lines are the three kinds'"
  let flagged =
    fresh()
    |> probe_checks.took(
      effect: EquipFlagged(item_guid: allowed_guid),
      at_ms: 10,
    )
    |> probe_checks.took(
      effect: EquipFlagged(item_guid: not_equippable_guid),
      at_ms: 20,
    )
  let lines = probe_checks.lines(state: flagged, now_ms: 0)
  assert list.length(lines) == 4
    as "each message of 0x0567 for a probe item is counted, in one more line"
  assert list.any(lines, string.contains(
    _,
    "2 messages 0x0567 for a probe item",
  ))
    as "the line gives the count of messages"
}

pub fn flags_messages_of_another_item_are_not_counted_test() -> Nil {
  use <- owned_test.run(5000)
  let flagged =
    fresh()
    |> probe_checks.took(effect: EquipFlagged(item_guid: 9999), at_ms: 10)
  assert list.length(probe_checks.lines(state: flagged, now_ms: 0)) == 3
    as "a 0x0567 for an item that is no probe is not what the check looks for"
}

pub fn a_busy_refusal_is_not_a_requirement_refusal_test() -> Nil {
  use <- owned_test.run(5000)
  // Code 2 is PlayerBusy (`opcode.0x182`): the client gives it for a move sent while another
  // waits, so it says nothing of the item's requirement.
  let outcome =
    judged(probe: requirement_refused(), reply: EquipRefused(code: 2))
  assert outcome.verdict == NotSeen
    as "a PlayerBusy refusal is not the client's refusal of a requirement"
}
