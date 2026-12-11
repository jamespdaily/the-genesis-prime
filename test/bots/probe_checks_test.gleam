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
import bots/sitting_bot/effects.{EquipMoved, EquipRefused, EquipSwapped}
import bots/sitting_bot/probe_checks.{
  type Outcome, type Probe, type State, Allowed, NotEquippable, Probe,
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

fn allowed() -> Probe {
  Probe(
    kind: Allowed,
    item2_id: 81_359,
    item_guid: allowed_guid,
    from: bag(index: 0),
    to: worn(index: 0),
  )
}

fn requirement_refused() -> Probe {
  Probe(
    kind: RequirementRefused,
    item2_id: 6411,
    item_guid: refused_guid,
    from: bag(index: 1),
    to: worn(index: 0),
  )
}

fn not_equippable() -> Probe {
  Probe(
    kind: NotEquippable,
    item2_id: 7343,
    item_guid: not_equippable_guid,
    from: bag(index: 2),
    to: worn(index: 0),
  )
}

/// A rule that holds the three probes and has sent nothing.
fn fresh() -> State {
  probe_checks.new(
    probes: [allowed(), requirement_refused(), not_equippable()],
    unseen: [],
  )
}

/// The state after the rule sends the probe at `at_ms`.
fn sent(state state: State, probe probe: Probe, at_ms at_ms: Int) -> State {
  probe_checks.sent(state:, step: probe, at_ms:)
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
  fresh()
  |> sent(probe:, at_ms: 0)
  |> probe_checks.took(effect: reply, at_ms: 100)
}

pub fn an_allowed_probe_moved_passes_test() -> Nil {
  use <- owned_test.run(5000)
  let outcome =
    outcome_of(
      state: answered(
        probe: allowed(),
        reply: EquipMoved(item_guid: allowed_guid),
      ),
      kind: Allowed,
      now_ms: 200,
    )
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
    outcome_of(
      state: answered(
        probe: allowed(),
        reply: EquipSwapped(first_guid: allowed_guid, second_guid: 7777),
      ),
      kind: Allowed,
      now_ms: 200,
    )
  assert outcome.verdict == Pass
    as "a swap of the probe with the piece in its slot is an accepted equip"
}

pub fn an_allowed_probe_refused_fails_test() -> Nil {
  use <- owned_test.run(5000)
  let outcome =
    outcome_of(
      state: answered(probe: allowed(), reply: EquipRefused(code: 42)),
      kind: Allowed,
      now_ms: 200,
    )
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
      outcome_of(
        state: answered(
          probe: requirement_refused(),
          reply: EquipRefused(code:),
        ),
        kind: RequirementRefused,
        now_ms: 200,
      )
    assert outcome.verdict == Pass
      as { "a non-zero refusal for " <> why <> " agrees with the client" }
  })
}

pub fn a_requirement_refused_probe_equipped_fails_test() -> Nil {
  use <- owned_test.run(5000)
  let moved =
    outcome_of(
      state: answered(
        probe: requirement_refused(),
        reply: EquipMoved(item_guid: refused_guid),
      ),
      kind: RequirementRefused,
      now_ms: 200,
    )
  assert moved.verdict == Fail as "an equip of what the client refuses fails"
  assert string.contains(
    moved.reason,
    "the server equipped what the client refuses",
  )
    as "the reason says what went wrong"
  let swapped =
    outcome_of(
      state: answered(
        probe: requirement_refused(),
        reply: EquipSwapped(first_guid: refused_guid, second_guid: 7777),
      ),
      kind: RequirementRefused,
      now_ms: 200,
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
    let outcome =
      outcome_of(
        state: answered(probe: not_equippable(), reply:),
        kind: NotEquippable,
        now_ms: 200,
      )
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
  let waiting = sent(state: fresh(), probe: allowed(), at_ms: 1000)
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
  let one = sent(state: fresh(), probe: allowed(), at_ms: 0)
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
  let two = sent(state: answered_one, probe: requirement_refused(), at_ms: 200)
  assert probe_checks.next_step(state: two, now_ms: 300) == None
    as "the second awaits its answer too"
  let answered_two =
    probe_checks.took(state: two, effect: EquipRefused(code: 42), at_ms: 300)
  assert kind_of(probe_checks.next_step(state: answered_two, now_ms: 300))
    == Some(NotEquippable)
    as "the not-equippable one goes last"
  let three = sent(state: answered_two, probe: not_equippable(), at_ms: 400)
  let answered_three =
    probe_checks.took(state: three, effect: EquipRefused(code: 31), at_ms: 500)
  assert probe_checks.next_step(state: answered_three, now_ms: 500) == None
    as "no probe is left after the third"
  // The order is the kinds', not the order the probes were given in.
  let reversed =
    probe_checks.new(
      probes: [not_equippable(), requirement_refused(), allowed()],
      unseen: [],
    )
  assert kind_of(probe_checks.next_step(state: reversed, now_ms: 0))
    == Some(Allowed)
    as "the probes go in the order of their kinds, however they were given"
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
