//// The character's rule for experience, level and the bars (part 7a1 of #1483; the Design's
//// 4.3 and 4.6, part 0 row C and decision 1, and the review of the shape). Each decision is a
//// row of a table at the layer that makes it: the unit's copy rule, the barrier, the rule's
//// step. Expected values come from the Design's text, the opcodes the existing tests name
//// (`game_wire_ability_test`: a rise from 3 to 4 gives a Medic 0x111 and 0x1a0; the rise to 10
//// gives 0x169) and the rows each table names, never from the rule under test.

import cast_support
import character_intent_support
import character_tables
import facts_support
import genesis_prime/character/message as character_message
import genesis_prime/connection/frame.{type Frame, Frame}
import genesis_prime/game/barrier.{
  type Barrier, type Release, Release, Settled, Wait,
}
import genesis_prime/game/character_rule.{
  type Out, type Rules, Rules, ToLink, ToUnit,
}
import genesis_prime/game/copies.{Applied, Copies, Stale}
import genesis_prime/game/experience.{Credited, GainSent, LevelRose, Progress}
import genesis_prime/game/intent/character as intent_character
import genesis_prime/game/quest_log
import genesis_prime/game/world_entry
import genesis_prime/link/message as link_message
import genesis_prime/shared/copy.{
  type Kind, BarsChanged, BarsKind, LevelChanged, LevelKind, Revisions,
}
import genesis_prime/shared/kill_credit.{Credit}
import genesis_prime/table/id.{Creature2Id, EldanAugmentationId, Faction2Id}
import genesis_prime/unit/message as unit_message
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import limited_action_set_support as limited
import map_support
import owned_test
import spawn_support
import world_entry_support

const medic = 4

fn frame(id: Int) -> Frame {
  Frame(id, <<>>)
}

fn no_bars() -> copy.Bars {
  copy.Bars(held_tiers: [], held_amps: [])
}

fn no_quests() -> copy.Quests {
  let assert Ok(log) =
    quest_log.from_rows(rows: [], tables: character_tables.shared())
    as "an empty log is made from no rows"
  copy.Quests(view: quest_log.view(log:), held_buttons: set.new())
}

// ---- 1. the unit's copy rule: applied only above the held revision, for each kind ----

pub fn a_copy_is_applied_only_above_the_held_revision_for_each_copy_kind_test() -> Nil {
  use <- owned_test.run(10_000)
  let amps = copy.Bars(held_tiers: [], held_amps: [EldanAugmentationId(220)])
  let level_change = LevelChanged(level: 4, after_stat: [])
  // (held bars, held level) revisions, the copy's revision and change, then what the unit
  // holds after: Ok(copies) when applied, Error(held revision of the kind) when not.
  let rows = [
    #(
      "bars: a revision above the held one is applied",
      #(2, 0),
      #(3, BarsChanged(bars: amps)),
      Ok(Copies(
        bars: amps,
        quests: no_quests(),
        revisions: Revisions(bars: 3, level: 0, quests: 0),
      )),
    ),
    #(
      "bars: the held revision again is not applied",
      #(2, 0),
      #(2, BarsChanged(bars: amps)),
      Error(2),
    ),
    #(
      "bars: an older revision is not applied",
      #(2, 0),
      #(1, BarsChanged(bars: amps)),
      Error(2),
    ),
    #(
      "level: a revision above the held one is applied and moves only the level's revision",
      #(5, 1),
      #(2, level_change),
      Ok(Copies(
        bars: no_bars(),
        quests: no_quests(),
        revisions: Revisions(bars: 5, level: 2, quests: 0),
      )),
    ),
    #(
      "level: the held revision again is not applied",
      #(5, 3),
      #(3, level_change),
      Error(3),
    ),
    #(
      "level: an older revision is not applied",
      #(0, 3),
      #(2, level_change),
      Error(3),
    ),
    #(
      "a revision of one kind is judged against that kind's, not the other's (bars held at 9)",
      #(9, 0),
      #(1, level_change),
      Ok(Copies(
        bars: no_bars(),
        quests: no_quests(),
        revisions: Revisions(bars: 9, level: 1, quests: 0),
      )),
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, #(bars, level), #(revision, change), then) = row
    let held =
      Copies(
        bars: no_bars(),
        quests: no_quests(),
        revisions: Revisions(bars:, level:, quests: 0),
      )
    let taken = copies.take(copies: held, revision:, change:)
    case then {
      Ok(copies) -> {
        assert taken == Applied(copies:, change:) as name
      }
      Error(at) -> {
        assert taken == Stale(held: at) as name
      }
    }
  })
}

// ---- 2. a client intent is settled only after the unit applied each copy it changed ----

fn settled(seq: Int, frames: List(Frame)) -> Release {
  Release(frames: [], settled: Some(Settled(seq:, frames:)))
}

const nothing = Release(frames: [], settled: None)

fn fresh() -> Barrier {
  barrier.new(revisions: Revisions(bars: 0, level: 0, quests: 0))
}

/// One step of a barrier table.
type Move {
  Decide(seq: Int, waits: List(barrier.Wait), frames: List(Frame))
  Apply(kind: Kind, revision: Int)
  Reattach(revisions: copy.Revisions)
}

/// Runs the moves in order from a fresh barrier and gives each release.
fn run(moves: List(Move)) -> List(Release) {
  let #(_, releases) =
    list.fold(moves, #(fresh(), []), fn(held, move) {
      let #(barrier, releases) = held
      let #(barrier, release) = case move {
        Decide(seq:, waits:, frames:) ->
          barrier.intent_decided(barrier:, seq:, waits:, frames:)
        Apply(kind:, revision:) -> barrier.applied(barrier:, kind:, revision:)
        Reattach(revisions:) -> barrier.reattached(barrier:, revisions:)
      }
      #(barrier, list.append(releases, [release]))
    })
  releases
}

pub fn a_client_intent_is_settled_only_after_the_unit_applied_each_copy_it_changed_test() -> Nil {
  use <- owned_test.run(10_000)
  let bars_1 = Wait(kind: BarsKind, revision: 1, before: [frame(0x19D)])
  let level_1 = Wait(kind: LevelKind, revision: 1, before: [])
  let rows = [
    #("no copy changed: settled at once", [Decide(1, [], [frame(0x1)])], [
      settled(1, [frame(0x1)]),
    ]),
    #(
      "one copy: settled at its Applied, not before",
      [Decide(1, [bars_1], [frame(0x1)]), Apply(BarsKind, 1)],
      [nothing, settled(1, [frame(0x1)])],
    ),
    #(
      "two copies, one Applied: not settled until both are (bars first)",
      [
        Decide(1, [bars_1, level_1], []),
        Apply(BarsKind, 1),
        Apply(LevelKind, 1),
      ],
      [nothing, nothing, settled(1, [])],
    ),
    #(
      "two copies, one Applied: not settled until both are (level first)",
      [
        Decide(1, [bars_1, level_1], []),
        Apply(LevelKind, 1),
        Apply(BarsKind, 1),
      ],
      [nothing, nothing, settled(1, [])],
    ),
    #(
      "an Applied of an older revision does not end a wait on a newer one",
      [
        Decide(1, [Wait(..bars_1, revision: 2)], []),
        Apply(BarsKind, 1),
        Apply(BarsKind, 2),
      ],
      [nothing, nothing, settled(1, [])],
    ),
    #(
      "an Applied above the waited revision ends it: the unit applies a kind in order",
      [Decide(1, [bars_1], []), Apply(BarsKind, 3)],
      [nothing, settled(1, [])],
    ),
    #(
      "an Applied of another kind does not end a wait",
      [Decide(1, [bars_1], []), Apply(LevelKind, 1), Apply(BarsKind, 1)],
      [nothing, nothing, settled(1, [])],
    ),
    #("an Applied with nothing waiting changes nothing", [Apply(BarsKind, 1)], [
      nothing,
    ]),
    // A new unit start, after a Copy sent to the unit that left, in both orders (the
    // character takes the old unit's end before the join, so `Attached` is either after
    // the Copy or, with the Copy never sent, before the intent is decided).
    #(
      "the Copy went to the unit that left, then the new unit: its start ends the wait, and the answer the copy carried is written first (review L1)",
      [
        Decide(1, [bars_1], [frame(0x1)]),
        Reattach(Revisions(bars: 1, level: 0, quests: 0)),
      ],
      [
        nothing,
        Release(frames: [frame(0x19D)], settled: Some(Settled(1, [frame(0x1)]))),
      ],
    ),
    #(
      "the new unit first, the old unit's late Applied after: nothing waits, nothing is released",
      [Reattach(Revisions(bars: 1, level: 0, quests: 0)), Apply(BarsKind, 1)],
      [nothing, nothing],
    ),
    #(
      "the frames of an intent come after the frames of its copy: the unit's burst is written at Applied, then Settled",
      [Decide(7, [bars_1], [frame(0x5), frame(0x6)]), Apply(BarsKind, 1)],
      [nothing, settled(7, [frame(0x5), frame(0x6)])],
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, moves, releases) = row
    assert run(moves) == releases as name
  })
}

/// The Applied of an address that is not the attached unit is dropped by the character before
/// the barrier, and the new unit's start (`Attached`) ends what the old unit left waiting:
/// the rule's step, on a real entry (Design 4.2a, review M2).
pub fn the_rule_takes_an_applied_only_from_the_attached_unit_and_attached_releases_the_waits_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = a_spellslinger_at(level: 10)
  let old = entered.address
  let other = map_support.address(number: 99)
  let #(state, outs) =
    character_rule.step(
      state: entered.character,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Forwarded(
        seq: 1,
        intent: a_pick_of_amps(),
        facts: facts_support.none(),
      ),
    )
  let assert [ToUnit(unit_message.Copy(revision: 1, ..))] = outs
    as "the pick changes the bars: one copy, revision 1"
  // A message of an address that is not the attached unit's is dropped with a log line.
  let #(dropped, outs) =
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Applied(
        from: other,
        kind: BarsKind,
        revision: 1,
      ),
    )
  assert dropped == state as "an Applied from another unit changes nothing"
  assert list.all(outs, is_log) as "and is only logged"
  // The unit's own Applied settles the intent.
  let #(_, outs) =
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Applied(from: old, kind: BarsKind, revision: 1),
    )
  assert outs == [ToLink(link_message.Settled(seq: 1, frames: []))]
    as "the attached unit's Applied settles intent 1 (the answer went in the copy)"
  // Order 1: the unit leaves before it applies, the new unit is attached: the wait ends.
  let new = map_support.address(number: 100)
  let #(attached, outs) =
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Attached(
        address: new,
        revisions: Revisions(bars: 1, level: 0, quests: 0),
      ),
    )
  let assert [ToLink(link_message.Frames(answer)), ToLink(settled)] = outs
    as "the answer the lost copy carried is written, then the intent is settled"
  assert list.map(answer, fn(frame) { frame.message_id })
    == [0x019D, 0x01A0, 0x0169, 0x01A3, 0x00B2]
    as "the builder's answer (opcode.0xb2 and the existing builder test's order)"
  assert settled == link_message.Settled(seq: 1, frames: [])
  assert attached.unit == new as "the character is attached to the new unit"
  // Order 2: the old unit's late Applied after the new unit is attached is dropped.
  let #(after, outs) =
    character_rule.step(
      state: attached,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Applied(from: old, kind: BarsKind, revision: 1),
    )
  assert after == attached
    as "a late Applied of the unit that left changes nothing"
  assert list.all(outs, is_log)
}

// ---- 3. a character frame after an unapplied level waits for its Applied ----

pub fn a_character_frame_after_an_unapplied_level_waits_for_its_applied_test() -> Nil {
  use <- owned_test.run(10_000)
  let quest = frame(0x35C)
  let chat = frame(0x1C3)
  let own = fn(kind_of_frame: Frame) {
    // The frames the character makes by itself: a timer-driven quest frame, a chat frame.
    fn(barrier: Barrier) {
      barrier.own_frames(barrier:, frames: [kind_of_frame])
    }
  }
  let #(sent, revision) = barrier.sent(barrier: fresh(), kind: LevelKind)
  assert revision == 1 as "the first Level is revision 1"
  // Before the Level is sent a frame goes out at once.
  let #(_, now) = own(quest)(fresh())
  assert now == [quest] as "no level waits: the frame is written at once"
  // After the Level is sent and before its Applied: held, in order.
  let #(held, now) = own(quest)(sent)
  assert now == [] as "a timer-driven quest frame waits for the Applied"
  let #(held, now) = own(chat)(held)
  assert now == [] as "a chat frame waits too"
  // A client intent decided in the window waits as well, with no copy of its own.
  let #(held, released) =
    barrier.intent_decided(barrier: held, seq: 4, waits: [], frames: [
      frame(0x569),
    ])
  assert released == nothing
    as "a client intent's frames wait for the Level's Applied"
  // The Level's Applied releases the held frames in order, then the intent's Settled.
  let #(open, released) =
    barrier.applied(barrier: held, kind: LevelKind, revision: 1)
  assert released
    == Release(frames: [quest, chat], settled: Some(Settled(4, [frame(0x569)])))
    as "after the Applied: the held frames oldest first, then the Settled"
  let #(_, now) = own(quest)(open)
  assert now == [quest] as "after the Applied frames go out at once again"
  // A second Level sent before the first is applied moves the wait: the first Applied
  // releases nothing, the second does.
  let #(twice, second) = barrier.sent(barrier: sent, kind: LevelKind)
  assert second == 2
  let #(twice, _) = own(quest)(twice)
  let #(twice, released) =
    barrier.applied(barrier: twice, kind: LevelKind, revision: 1)
  assert released == nothing as "Applied 1 does not end the wait on revision 2"
  let #(_, released) =
    barrier.applied(barrier: twice, kind: LevelKind, revision: 2)
  assert released == Release(frames: [quest], settled: None)
    as "Applied 2 releases what was held"
  // A copy of another kind is no level wait: a bars copy holds no frame.
  let #(bars, _) = barrier.sent(barrier: fresh(), kind: BarsKind)
  let #(_, now) = own(chat)(bars)
  assert now == [chat] as "only a Level holds the character's own frames"
}

// ---- 4. the level message carries the character's frames in the client's order ----

fn a_medic_at(level level: Int) -> #(world_entry.Entered, Rules) {
  a_character_of(class_id: medic, level:)
}

fn a_spellslinger_at(level level: Int) -> #(world_entry.Entered, Rules) {
  a_character_of(class_id: limited.spellslinger, level:)
}

fn a_character_of(
  class_id class_id: Int,
  level level: Int,
) -> #(world_entry.Entered, Rules) {
  let #(_, entered) = world_entry_support.entering(class_id:, level:)
  #(
    entered,
    Rules(
      tables: character_tables.shared(),
      numbers: spawn_support.numbers,
      loadout: entered.loadout,
      quests: world_entry_support.quest_rules(),
    ),
  )
}

fn a_pick_of_amps() -> intent_character.Intent {
  intent_character.ActionSetSaved(
    save: character_intent_support.action_set_save(
      body: limited.amps_body(class_id: limited.spellslinger, amp_ids: [
        259,
        220,
        221,
        222,
      ]),
    ),
  )
}

fn is_log(out: Out) -> Bool {
  case out {
    character_rule.Log(..) -> True
    ToLink(..)
    | ToUnit(..)
    | character_rule.Trade(..)
    | character_rule.Draw(..)
    | character_rule.Ask(..)
    | character_rule.StartsSaveTimer
    | character_rule.StartsQuestResetTimer(..)
    | character_rule.MovesQuestDeadline(..) -> False
  }
}

/// What a `Level` copy carries, as the frame ids and the level: the character's frames before
/// the unit's 0x938 and after it.
fn level_copy(out: Out) -> #(Int, Int, List(Int), List(Int)) {
  let assert ToUnit(unit_message.Copy(
    revision:,
    change: LevelChanged(level:, after_stat:),
    before:,
  )) = out
    as "a level copy"
  #(
    revision,
    level,
    cast_support.ids(frames: before),
    cast_support.ids(frames: after_stat),
  )
}

pub fn the_level_message_carries_the_characters_frames_in_the_clients_order_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = a_medic_at(level: 3)
  let gain = fn(effects, level) {
    character_message.Credited(credited: Credited(
      progress: Progress(experience: 3000, level:),
      effects:,
    ))
  }
  // A gain that makes no rise sends no level message: the 0x1ac goes to the link.
  let #(state, outs) =
    character_rule.step(
      state: entered.character,
      rules:,
      now: world_entry_support.now(),
      message: gain([GainSent(gain: 5, kind: 2, unit_id: 7)], 3),
    )
  let assert [ToLink(link_message.Frames(frames))] = outs
    as "a gain with no rise is the character's frame alone, and no copy"
  assert cast_support.ids(frames: frames) == [0x01AC]
  assert state.experience == 3000 as "the experience is the character's"
  // A rise from 3 to 4 gives a Medic Fissure: 0x1ac first (before the unit's 0x938), then the
  // ability and its book entry after it (the wire test's order: 0x1ac, 0x938, 0x111, 0x1a0).
  let #(state, outs) =
    character_rule.step(
      state: entered.character,
      rules:,
      now: world_entry_support.now(),
      message: gain(
        [GainSent(gain: 5, kind: 2, unit_id: 7), LevelRose(level: 4)],
        4,
      ),
    )
  let assert [one] = outs as "one message for the rise"
  assert level_copy(one) == #(1, 4, [0x01AC], [0x0111, 0x01A0])
    as "revision 1: 0x1ac before the level, then 0x111 and 0x1a0 after it, then the unit's bases"
  assert state.loaded.level == 4 as "the level is the character's"
  // A rise to 10 sends the points (0x169, the client's re-read after 0x938).
  let #(ten, rules_ten) = a_medic_at(level: 9)
  let #(_, outs) =
    character_rule.step(
      state: ten.character,
      rules: rules_ten,
      now: world_entry_support.now(),
      message: gain(
        [GainSent(gain: 5, kind: 3, unit_id: 0), LevelRose(level: 10)],
        10,
      ),
    )
  let assert [rise] = outs
  let #(_, level, before, after) = level_copy(rise)
  assert level == 10
  assert before == [0x01AC]
  assert list.take(after, 1) == [0x0169]
    as "XpPerLevel.abilityPointsPerLevel: the rise to 10 gives the first point (the wire test of the rise)"
  // Two rises in a row: the second copy is revision 2, and the first Applied does not
  // release what the character holds.
  let #(after_one, _) =
    character_rule.step(
      state: entered.character,
      rules:,
      now: world_entry_support.now(),
      message: gain(
        [GainSent(gain: 5, kind: 2, unit_id: 7), LevelRose(level: 4)],
        4,
      ),
    )
  let #(_, outs) =
    character_rule.step(
      state: after_one,
      rules:,
      now: world_entry_support.now(),
      message: gain(
        [GainSent(gain: 5, kind: 2, unit_id: 7), LevelRose(level: 5)],
        5,
      ),
    )
  let assert [two] = outs
  let #(revision, level, before, _) = level_copy(two)
  assert #(revision, level, before) == #(2, 5, [0x01AC])
    as "the second rise is revision 2, with its own 0x1ac"
  // A command's gain comes in as `Credited` as a kill's does: the same message.
  let #(_, outs) =
    character_rule.step(
      state: entered.character,
      rules:,
      now: world_entry_support.now(),
      message: gain(
        [GainSent(gain: 1000, kind: 6, unit_id: 0), LevelRose(level: 4)],
        4,
      ),
    )
  let assert [command] = outs
  assert level_copy(command).2 == [0x01AC]
    as "a command's gain: 0x1ac with kind of the command"
  // A kill's credit from the attached unit is a gain; from another unit it is dropped.
  let credit =
    Credit(
      unit_id: 7,
      creature_id: Creature2Id(73_464),
      faction_id: Faction2Id(0),
      level: 1,
    )
  let #(_, outs) =
    character_rule.step(
      state: entered.character,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Event(
        from: entered.address,
        facts: facts_support.none(),
        event: character_message.Killed(credit:),
      ),
    )
  let assert [ToLink(link_message.Frames(killed))] = outs
    as "a kill of the attached unit gives 0x1ac"
  assert cast_support.ids(frames: killed) == [0x01AC]
  let #(unchanged, outs) =
    character_rule.step(
      state: entered.character,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Event(
        from: map_support.address(number: 99),
        facts: facts_support.none(),
        event: character_message.Killed(credit:),
      ),
    )
  assert unchanged == entered.character
    as "a kill told by another unit changes nothing"
  assert list.all(outs, is_log)
}

// ---- the ability builder: the answer rides in the copy, an unchanged save settles at once ----

pub fn a_save_that_changes_the_bars_sends_a_copy_with_the_answer_and_one_that_does_not_settles_at_once_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = a_spellslinger_at(level: 10)
  let #(state, outs) =
    character_rule.step(
      state: entered.character,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Forwarded(
        seq: 1,
        intent: a_pick_of_amps(),
        facts: facts_support.none(),
      ),
    )
  let assert [
    ToUnit(unit_message.Copy(revision: 1, change: BarsChanged(bars:), before:)),
  ] = outs
    as "the pick changes the held AMPs: one copy of the bars"
  assert bars.held_amps
    == [
      EldanAugmentationId(220),
      EldanAugmentationId(221),
      EldanAugmentationId(222),
      EldanAugmentationId(259),
    ]
    as "the AMPs, ascending (the existing builder test)"
  assert cast_support.ids(frames: before)
    == [0x019D, 0x01A0, 0x0169, 0x01A3, 0x00B2]
    as "the answer is in the copy, before the unit's standing spells (the existing builder test's order)"
  // The same save again changes no bars: the answer settles the intent at once.
  let #(_, outs) =
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Forwarded(
        seq: 2,
        intent: a_pick_of_amps(),
        facts: facts_support.none(),
      ),
    )
  let assert [ToLink(link_message.Settled(seq: 2, frames:))] = outs
    as "no copy: Settled at once, with the answer"
  assert cast_support.ids(frames: frames)
    == [0x019D, 0x01A0, 0x0169, 0x01A3, 0x00B2]
}
