//// The player's standing spells (`genesis_prime/unit/cast/cast` `standing_changed`): a spell
//// the player holds while its source lasts starts as the innate passive does and
//// ends with its 0x7fe when it is no longer wanted. Every spell here is planted, so the
//// tests run without the client's tables. Expected values come from these places.
//// - `opcode.0x7ff`, `opcode.0x7fe` and `cast.target_node_end`: a cast the client
////   holds lasts until its 0x7fe, and a cast with no press has no 0x7fd.
//// - The server's choices, in the rule's doc: a spell wanted twice starts once, a call
////   that wants what stands changes and writes nothing, and a call that ends one spell
////   and starts another writes the 0x7fe first.
//// - `cast.target_node_end`: the client ends no buff on time, so a child that no time ends
////   stays until the server's 0x7fe.

import genesis_prime/data/table/id.{Spell4EffectsId}
import genesis_prime/platform/step/step.{LogWarning}
import genesis_prime/shared/spell/lasting
import genesis_prime/shared/spell/lasts
import genesis_prime/shared/spell/spell_plan.{type Spell, LandsHit}
import genesis_prime/shared/spell/spend
import genesis_prime/shared/spell/target_mechanic.{Targeting}
import genesis_prime/shared/unit/unit_news
import genesis_prime/shared/unit/unit_properties
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/state.{type Caster, type Effect, type State} as cast_state
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import tools/owned_test
import unit/cast/cast_support as support

const first = 250_101

const second = 250_102

const third = 250_103

/// The planted children of a standing spell: one that ticks and one that follows allies, both
/// with no end of their own, one that ends by time and one whose go waits its cast time.
const ticking_child = 250_201

const following_child = 250_202

const timed_child = 250_203

const waiting_child = 250_204

/// The state and effects once the wanted spells stand at the time, each go answered with
/// no unit struck.
fn standing(
  cast cast: State,
  caster caster: Caster,
  wanted wanted: List(Spell),
  at ms: Int,
) -> #(State, List(Effect)) {
  standing_as(cast:, caster:, wanted: support.without_item(wanted), at: ms)
}

/// The same for spells that each say what they are pressed from.
fn standing_as(
  cast cast: State,
  caster caster: Caster,
  wanted wanted: List(cast_state.Standing),
  at ms: Int,
) -> #(State, List(Effect)) {
  let #(state, effects) =
    cast.standing_changed(cast:, caster:, wanted:, now: support.at(ms:))
  support.answered_as(caster:, state:, effects:, at: ms, struck: [], rolls: [])
}

/// A Proxy row that casts `spell` on the caster at the go, and at each tick when `period`
/// names one.
fn proxy_of(
  id id: Int,
  spell spell: Spell,
  period period: option.Option(spell_plan.Periodic),
) -> spell_plan.Kind {
  spell_plan.ProxyEffect(
    spell_plan.Proxy(
      period:,
      effect_id: Spell4EffectsId(id),
      delay_ms: 0,
      phase_flags: -1,
      condition: spell_plan.Always,
      tag: spend.always,
      target: spell_plan.OnCaster,
      spell:,
      ability: None,
      gains: [],
    ),
  )
}

/// The standing spell `first` with a Proxy to each of these children.
fn parent_of(children children: List(Spell)) -> Spell {
  support.with_effects(
    spell: support.standing_spell(first),
    kinds: list.index_map(children, fn(child, index) {
      proxy_of(id: 103_000 + index, spell: child, period: None)
    }),
  )
}

/// A child with a property modifier until removed and a periodic Proxy on the caster.
fn ticking() -> Spell {
  support.with_effects(spell: support.standing_spell(ticking_child), kinds: [
    proxy_of(
      id: 103_100,
      spell: support.child(spell4_id: 250_205, base: 250_205),
      period: Some(
        spell_plan.Periodic(
          schedule: support.open_schedule(delay_ms: 500, tick_ms: 500),
          persistence: None,
          at_go: [],
        ),
      ),
    ),
  ])
}

/// A child that is a field with no end, whose only row is a change of the allies in its area
/// until removed: with nobody inside, its field alone says that no time ends it.
fn following() -> Spell {
  let row = support.armor_modifier_row(id: 103_200, aim: spell_plan.AimsAtArea)
  spell_plan.Spell(
    ..support.with_effects(
      spell: support.child(spell4_id: following_child, base: following_child),
      kinds: [
        spell_plan.ModifierEffect(
          spell_plan.PropertyModifier(
            ..row,
            row: lasting.LastingRow(delay_ms: 0, lasts: lasts.UntilRemoved),
          ),
        ),
      ],
    ),
    method: spell_plan.OtherMethod(id: 10),
    targeting: Targeting(
      kind: target_mechanic.Caster,
      mechanics_flags: 41,
      valid_targets: 0,
    ),
  )
}

/// A child whose property modifier lasts 60 s.
fn timed() -> Spell {
  let assert [row] =
    spell_plan.payloads(
      spell: support.standing_spell(timed_child),
      as_kind: spell_plan.as_modifier,
    )
    as "a planted standing spell holds one property modifier"
  support.spell_holding(spell4_id: timed_child, base: timed_child, modifiers: [
    spell_plan.PropertyModifier(
      ..row,
      row: lasting.LastingRow(
        delay_ms: 0,
        lasts: lasts.For(duration_ms: 60_000),
      ),
    ),
  ])
}

/// A child whose go waits 1000 ms and whose modifier lasts until removed.
fn waiting() -> Spell {
  spell_plan.Spell(..support.standing_spell(waiting_child), cast_time_ms: 1000)
}

/// The ids of the casts of this spell the effects started, in the order they started.
fn casts_of(
  effects effects: List(Effect),
  spell4_id spell4_id: Int,
) -> List(Int) {
  list.filter_map(support.started_in(effects:), fn(start) {
    case start.spell4_id == spell4_id {
      True -> Ok(start.cast_id)
      False -> Error(Nil)
    }
  })
}

/// The ids of the casts the state holds, live or lingering, in order.
fn held_ids(state state: State) -> List(Int) {
  list.map(cast_state.holders(cast: state), fn(entry) { entry.0 })
}

/// The source of the property modifier of the cast `cast_id` of the planted spell.
fn modifier_of(
  cast_id cast_id: Int,
  spell4_id spell4_id: Int,
) -> unit_properties.Source {
  unit_properties.Source(
    cast_id:,
    effect_id: support.standing_modifier_id(spell4_id:),
  )
}

fn look_timers(state state: State) -> Int {
  list.length(
    support.timers_matching(state:, matching: fn(due) {
      case due {
        cast_state.FieldLook(..) -> True
        _ -> False
      }
    }),
  )
}

/// The key of a standing spell that comes from no item.
fn keyed(spell4_id spell4_id: Int) -> cast_state.StandingKey {
  cast_state.StandingKey(spell4_id:, from: None)
}

fn started_ids(effects effects: List(Effect)) -> List(Int) {
  list.map(support.started_in(effects:), fn(start) { start.cast_id })
}

fn message_ids(effects effects: List(Effect)) -> List(Int) {
  list.map(support.writes(effects:), fn(frame) { frame.message_id })
}

pub fn standing_changed_starts_each_wanted_spell_not_yet_standing_in_list_order_and_the_same_list_again_changes_nothing_and_writes_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  let caster = support.caster()
  let wanted = [
    support.standing_spell(first),
    support.standing_spell(second),
    support.standing_spell(first),
  ]
  let #(state, effects) =
    standing(cast: cast_state.new(), caster:, wanted:, at: 1000)
  let assert [first_cast, _] = started_ids(effects:)
    as "the first call started two casts"
  assert support.started_spell4_ids(effects:) == [first, second]
    as "two spells start two casts in list order, and the spell wanted twice starts once"
  assert dict.to_list(state.standing)
    == list.zip(started_ids(effects:), [
      keyed(spell4_id: first),
      keyed(spell4_id: second),
    ])
    as "each cast stands for its own spell, from no item"
  let #(again, written) =
    cast.standing_changed(
      cast: state,
      caster:,
      wanted: support.without_item(wanted),
      now: support.at(ms: 2000),
    )
  assert again == state
    as "the same list changes no state: the spell wanted twice is the one that stands"
  assert written == [] as "and writes nothing"
  let #(swapped, swap) =
    cast.standing_changed(
      cast: state,
      caster:,
      wanted: support.without_item([
        support.standing_spell(second),
        support.standing_spell(third),
      ]),
      now: support.at(ms: 3000),
    )
  assert message_ids(effects: swap) == [0x07FE, 0x07FF]
    as "opcode.0x7fe, opcode.0x7ff: one call that drops a spell and adds another writes the 0x7fe of the first before the 0x7ff of the second"
  assert support.finished_ids(support.writes(effects: swap)) == [first_cast]
    as "the 0x7fe is the first spell's cast"
  assert support.started_spell4_ids(effects: swap) == [third]
  assert set.from_list(dict.values(swapped.standing))
    == set.from_list([keyed(spell4_id: second), keyed(spell4_id: third)])
    as "the spell that was kept stands on, and the added one stands beside it"
}

pub fn standing_changed_ends_a_lingering_spell_no_longer_wanted_with_its_0x7fe_and_takes_its_modifiers_procs_and_timers_with_it_and_leaves_the_others_test() -> Nil {
  use <- owned_test.run(10_000)
  let caster = support.caster()
  let proc_cast = support.child(spell4_id: 250_900, base: 250_900)
  let holder =
    support.standing_holder(first, fires_on: LandsHit, casts: proc_cast)
  let kept = support.standing_spell(second)
  let #(state, effects) =
    standing(cast: cast_state.new(), caster:, wanted: [holder, kept], at: 1000)
  let assert [holder_cast, kept_cast] = started_ids(effects:)
  let assert [#(child_timer, 5000)] = support.started_timers(effects:)
    as "the holder's Proxy waits its delay"
  assert dict.keys(state.lingering) |> list.sort(by: int.compare)
    == [holder_cast, kept_cast]
    as "the setup: both casts linger with their nodes"
  assert dict.size(state.procs) == 1 as "and the holder holds its Proc row"
  let #(state, ended) =
    cast.standing_changed(
      cast: state,
      caster:,
      wanted: support.without_item([kept]),
      now: support.at(ms: 2000),
    )
  assert support.finished_ids(support.writes(effects: ended)) == [holder_cast]
    as "opcode.0x7fe: the spell no longer wanted ends with its 0x7fe to the caster"
  assert list.filter_map(support.tells(effects: ended), fn(told) {
      case told {
        unit_news.CastFinished(cast_id:) -> Ok(cast_id)
        _ -> Error(Nil)
      }
    })
    == [holder_cast]
    as "and to the map, once"
  assert support.caster_change_ends(effects: ended)
    == [
      unit_properties.Source(
        cast_id: holder_cast,
        effect_id: support.standing_modifier_id(spell4_id: first),
      ),
    ]
    as "the CasterChangeEnds takes its until-removed modifier off"
  assert dict.size(state.procs) == 0 as "its Proc row is gone"
  assert cast_state.timers_in_order(cast: state) == []
    as "and its pending child's timer"
  assert list.contains(support.cancelled_timers(effects: ended), child_timer)
    as "is cancelled, not left to fire"
  assert dict.keys(state.lingering) == [kept_cast]
    as "the other standing spell keeps its cast"
  // A spell whose cast is still live, before its go.
  let live_spell =
    spell_plan.Spell(..support.standing_spell(third), cast_time_ms: 1000)
  let #(state, started) =
    standing(cast: state, caster:, wanted: [kept, live_spell], at: 3000)
  let assert [live_cast] = started_ids(effects: started)
  let assert [#(go_timer, 1000)] = support.started_timers(effects: started)
    as "the setup: the go waits the cast time, so the cast is live"
  assert dict.has_key(state.casts, live_cast)
  let #(state, stopped) =
    cast.standing_changed(
      cast: state,
      caster:,
      wanted: support.without_item([kept]),
      now: support.at(ms: 3500),
    )
  assert support.finished_ids(support.writes(effects: stopped)) == [live_cast]
    as "a live cast no longer wanted ends with its 0x7fe"
  assert list.contains(support.cancelled_timers(effects: stopped), go_timer)
    as "its go timer is cancelled"
  assert support.caster_change_starts(effects: stopped) == []
    as "and nothing is applied"
  assert !dict.has_key(state.casts, live_cast)
    as "the cast is no longer live, and no later cast takes it for a standing one"
  assert dict.values(state.standing) == [keyed(spell4_id: second)]
}

pub fn ending_a_standing_spell_that_holds_stealth_writes_the_stealth_change_and_records_the_event_test() -> Nil {
  use <- owned_test.run(10_000)
  let caster = support.caster()
  let hiding =
    support.stealthing(spell4_id: first, base: first, rows: [
      support.stealth_row(id: 100_010, breaks: spell_plan.KeptOnDamage),
    ])
  let #(state, started) =
    standing(cast: cast_state.new(), caster:, wanted: [hiding], at: 1000)
  assert list.contains(started, cast_state.StealthChanged(stealthed: True))
    as "the setup: the standing spell's go puts the caster in stealth"
  assert cast_state.stealthed(cast: state)
  let #(ended, effects) =
    cast.standing_changed(
      cast: state,
      caster:,
      wanted: [],
      now: support.at(ms: 2000),
    )
  assert !cast_state.stealthed(cast: ended)
    as "the cast's end drops its stealth source"
  assert list.filter(effects, fn(effect) {
      effect == cast_state.StealthChanged(stealthed: False)
    })
    == [cast_state.StealthChanged(stealthed: False)]
    as "the caster is told the stealth is gone, once, as every other end tells it"
  assert list.length(
      list.filter(ended.pending, fn(event) {
        event.trigger == spell_plan.LeftStealth
      }),
    )
    == 1
    as "and the event of leaving stealth is recorded for the procs that wait for it"
}

pub fn a_standing_spell_the_plans_left_out_logs_one_warning_per_spell_for_the_stay_in_the_world_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, effects) =
    cast.standing_unbuilt(cast: cast_state.new(), spell4_ids: [
      first,
      second,
      first,
    ])
  assert effects
    == [
      cast_state.Log(
        level: LogWarning,
        text: "the standing spell with Spell4 250101 is in no plan, so it is not started",
      ),
      cast_state.Log(
        level: LogWarning,
        text: "the standing spell with Spell4 250102 is in no plan, so it is not started",
      ),
    ]
    as "one warning for each spell, in the order given, though the list names one twice"
  let #(again, effects) =
    cast.standing_unbuilt(cast: state, spell4_ids: [second, first])
  assert effects == [] as "a second call for the same spells logs nothing"
  assert again == state
  let #(_, effects) =
    cast.standing_unbuilt(cast: cast_state.new(), spell4_ids: [first])
  assert list.length(effects) == 1
    as "a new join builds a new cast state, which logs the spell again"
  let #(_, effects) = cast.standing_unbuilt(cast: state, spell4_ids: [third])
  assert list.length(effects) == 1
    as "a spell not logged yet is logged beside those that were"
}

pub fn a_log_asked_for_under_a_key_is_written_once_per_state_and_another_key_writes_beside_it_test() -> Nil {
  use <- owned_test.run(10_000)
  let log = fn(text) { fn() { cast_state.Log(level: LogWarning, text:) } }
  let #(state, effects) =
    cast_state.logged_once(
      cast: cast_state.new(),
      key: cast_state.UnbuiltSpell(spell4_id: first),
      log: log("one"),
    )
  assert effects == [cast_state.Log(level: LogWarning, text: "one")]
    as "the first ask for a key writes its log"
  let #(again, effects) =
    cast_state.logged_once(
      cast: state,
      key: cast_state.UnbuiltSpell(spell4_id: first),
      log: log("two"),
    )
  assert effects == [] as "the same key asked again writes nothing"
  assert again == state as "and leaves the state as it was"
  let #(_, effects) =
    cast_state.logged_once(
      cast: state,
      key: cast_state.UnbuiltStandingSpell(spell4_id: first),
      log: log("three"),
    )
  assert effects == [cast_state.Log(level: LogWarning, text: "three")]
    as "a key of another case on the same spell is its own log"
  let #(_, effects) =
    cast_state.logged_once(
      cast: cast_state.new(),
      key: cast_state.UnbuiltSpell(spell4_id: first),
      log: log("four"),
    )
  assert effects == [cast_state.Log(level: LogWarning, text: "four")]
    as "a new state, the next join's, writes the key again"
}

pub fn a_standing_spells_endless_child_ends_with_it_and_a_timed_child_runs_on_test() -> Nil {
  use <- owned_test.run(10_000)
  let caster = support.caster()
  // With no row that gives a node, as Spell4 82688, two casts of it stand side by side.
  let parent =
    support.without_effects(
      spell: parent_of([ticking(), following(), timed(), waiting()]),
      as_kind: spell_plan.as_modifier,
    )
  let mine = cast_state.Standing(spell: parent, from: None)
  let other =
    cast_state.Standing(
      spell: parent,
      from: Some(cast_state.Item(item_level: 10, passed_in: 1.0)),
    )
  let #(state, effects) =
    standing_as(
      cast: cast_state.new(),
      caster:,
      wanted: [mine, other],
      at: 1000,
    )
  let assert [kept_parent, other_parent] = casts_of(effects:, spell4_id: first)
    as "the setup: the same spell stands twice, from no item and from an item"
  // The second cast of a child takes the node of the first off the caster, which ends it.
  let started = held_ids(state:)
  let held_of = fn(spell4_id) {
    casts_of(effects:, spell4_id:) |> list.filter(list.contains(started, _))
  }
  let ticking_ids = held_of(ticking_child)
  let timed_ids = held_of(timed_child)
  let waiting_ids = held_of(waiting_child)
  let endless =
    list.flatten([ticking_ids, held_of(following_child), waiting_ids])
    |> list.sort(int.compare)
  assert #(
      list.length(ticking_ids),
      list.length(endless),
      list.length(timed_ids),
    )
    == #(1, 5, 1)
    as "the setup: the children are held"
  assert #(
      dict.size(state.fields),
      look_timers(state:),
      support.tick_timers(state:),
    )
    == #(2, 2, 1)
    as "the setup: the fields are looked at and the periodic row ticks"
  assert list.length(waiting_ids) == 2
    && list.all(waiting_ids, dict.has_key(state.casts, _))
    as "the setup: a child with a cast time is live before its go"
  // One of the two goes: the other still stands.
  let #(state, one_gone) =
    cast.standing_changed(
      cast: state,
      caster:,
      wanted: [mine],
      now: support.at(ms: 2000),
    )
  assert support.finished_ids(support.writes(effects: one_gone))
    == [other_parent]
    as "while another standing cast of the spell is left, its children stay"
  assert held_ids(state:)
    == list.sort([kept_parent, ..list.append(endless, timed_ids)], int.compare)
    as "nothing else ends"
  // The last one goes.
  let #(state, ended) =
    cast.standing_changed(
      cast: state,
      caster:,
      wanted: [],
      now: support.at(ms: 2500),
    )
  assert support.finished_ids(support.writes(effects: ended))
    == [kept_parent, ..endless]
    as "opcode.0x7fe: the standing cast ends, then each child that no time ends, the lowest cast id first, the one still before its go too"
  list.each(ticking_ids, fn(cast_id) {
    assert list.contains(
      support.caster_change_ends(effects: ended),
      modifier_of(cast_id:, spell4_id: ticking_child),
    )
      as "the child's modifier is taken off"
  })
  list.each(timed_ids, fn(cast_id) {
    assert !list.contains(
      support.caster_change_ends(effects: ended),
      modifier_of(cast_id:, spell4_id: timed_child),
    )
      as "a child that ends by time keeps its modifier"
  })
  assert dict.size(state.fields) == 0 && look_timers(state:) == 0
    as "the field ends"
  assert support.tick_timers(state:) == 0 as "and the ticks"
  assert dict.size(state.casts) == 0
    as "the child that waited for its go never goes"
  assert held_ids(state:) == list.sort(timed_ids, int.compare)
    as "a child with an end of its own runs on"
}

pub fn a_death_leaves_a_standing_spells_endless_child_standing_test() -> Nil {
  use <- owned_test.run(10_000)
  let caster = support.caster()
  let parent = parent_of([ticking(), following(), timed()])
  let #(state, effects) =
    standing(cast: cast_state.new(), caster:, wanted: [parent], at: 1000)
  let assert [parent_id] = casts_of(effects:, spell4_id: first)
  let assert [ticking_id] = casts_of(effects:, spell4_id: ticking_child)
  let assert [following_id] = casts_of(effects:, spell4_id: following_child)
  let assert [timed_id] = casts_of(effects:, spell4_id: timed_child)
  let #(state, died) =
    cast.died(
      cast: state,
      caster: support.dead_caster(),
      now: support.at(ms: 2000),
    )
  assert support.finished_ids(support.writes(effects: died)) == [timed_id]
    as "nothing is written for the standing cast and its endless children; a child that ends by time ends"
  assert support.caster_change_ends(effects: died)
    == [modifier_of(cast_id: timed_id, spell4_id: timed_child)]
    as "their modifiers are held"
  let endless = list.sort([ticking_id, following_id], int.compare)
  assert held_ids(state:) == [parent_id, ..endless]
  assert dict.keys(state.fields) == [following_id] && look_timers(state:) == 1
    as "the child's field is still looked at"
  assert support.tick_timers(state:) == 1
    as "and the child's periodic row ticks"
  assert dict.to_list(state.standing) == [#(parent_id, keyed(spell4_id: first))]
    as "a child is kept, not as a standing cast of its own"
  // The source goes afterwards.
  let #(state, ended) =
    cast.standing_changed(
      cast: state,
      caster: support.dead_caster(),
      wanted: [],
      now: support.at(ms: 3000),
    )
  assert support.finished_ids(support.writes(effects: ended))
    == [parent_id, ..endless]
    as "opcode.0x7fe: the spell and its endless children end"
  assert list.contains(
    support.caster_change_ends(effects: ended),
    modifier_of(cast_id: ticking_id, spell4_id: ticking_child),
  )
  assert held_ids(state:) == []
  assert dict.size(state.fields) == 0
    && look_timers(state:) == 0
    && support.tick_timers(state:) == 0
}
