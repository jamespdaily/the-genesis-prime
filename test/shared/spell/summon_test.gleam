//// The summon rule (genesis_prime/shared/spell/summon) and the cast rule's use of it. The
//// spells are the client's rows: the Engineer's bot summons (Spell4 42814 Artillerybot, 42810
//// Repairbot, 42894 Bruiserbot, Artillerybot tier 4 56251) and the limiter 56487 they start.

import genesis_prime/data/message/cast_result
import genesis_prime/data/table/id.{
  Creature2Id, Spell4BaseId, Spell4EffectsId, Spell4Id,
}
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/spell/summon.{
  type Effect, type State, Bot, EndCast, Gone, Key, LimiterStarted, OwnerDied,
  Summoned,
}
import genesis_prime/shared/unit/unit_id_range
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/state as cast_state
import gleam/list
import gleam/option.{None}
import gleam/set
import support/spell_tables
import tools/owned_test
import unit/cast/cast_support as support

const exile = 167

const dominion = 166

const artillery = 27_002

const repair = 26_998

const bruiser = 27_082

const limiter_spell = 56_487

/// An Engineer whose action set holds the Artillerybot, the Repairbot and the Bruiserbot,
/// in bag order 0, 1 and 2.
fn engineer(faction faction: Int) -> cast_state.Caster {
  let bases = [
    Spell4BaseId(artillery),
    Spell4BaseId(repair),
    Spell4BaseId(bruiser),
  ]
  cast_state.Caster(
    ..support.caster(),
    abilities: bases,
    book: bases,
    factions: prerequisite.Factions(current: faction, base: faction),
  )
}

fn plans(artillery_spell spell4_id: Int) -> spell_plan.Plans {
  support.plans_of([
    spell_tables.client_spell(spell4_id),
    spell_tables.client_spell(42_810),
    spell_tables.client_spell(42_894),
  ])
}

fn press(
  state state: cast_state.State,
  plans plans: spell_plan.Plans,
  bag bag: Int,
  at ms: Int,
) -> #(cast_state.State, List(cast_state.Effect)) {
  support.press_as(
    plans:,
    state:,
    caster: engineer(faction: exile),
    bag:,
    at: ms,
  )
}

fn made(effects: List(cast_state.Effect)) -> List(summon.Summon) {
  list.filter_map(effects, fn(effect) {
    case effect {
      cast_state.SummonMade(summon:) -> Ok(summon)
      _ -> Error(Nil)
    }
  })
}

fn gone(effects: List(cast_state.Effect)) -> List(summon.Summon) {
  list.filter_map(effects, fn(effect) {
    case effect {
      cast_state.SummonGone(summon:) -> Ok(summon)
      _ -> Error(Nil)
    }
  })
}

/// The limiter casts the caster holds now.
fn stacks(state: cast_state.State) -> Int {
  list.count(cast_state.views(cast: state, caster_unit_id: 7), fn(view) {
    view.spell4_id == Spell4Id(limiter_spell)
  })
}

pub fn a_bot_row_whose_faction_prerequisite_holds_starts_one_summon_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each([#(exile, 42_683, 97_661), #(dominion, 59_846, 178_149)], fn(row) {
    let #(faction, creature, effect) = row
    let #(_, effects) =
      support.press_as(
        plans: plans(artillery_spell: 42_814),
        state: cast_state.new(),
        caster: engineer(faction:),
        bag: 0,
        at: 1000,
      )
    let assert [summoned] = made(effects)
      as "one bot row passes its faction prerequisite (30100 or 30101)"
    assert summoned.bot.creature_id == Creature2Id(creature)
    assert summoned.key.effect_id == Spell4EffectsId(effect)
    assert summoned.key.phase == 0
    assert summoned.key.cast_id > 0
  })
}

pub fn a_second_press_of_the_same_bot_ends_the_first_and_leaves_one_stack_test() -> Nil {
  use <- owned_test.run(60_000)
  let plans = plans(artillery_spell: 42_814)
  let #(state, first) = press(state: cast_state.new(), plans:, bag: 0, at: 1000)
  let assert [old] = made(first)
  assert stacks(state) == 1
  let #(state, second) = press(state:, plans:, bag: 0, at: 5000)
  assert list.map(gone(second), fn(ended) { ended.unit_id }) == [old.unit_id]
    as "the first summon ends"
  let assert [new] = made(second)
  assert new.unit_id != old.unit_id as "a unit id is not given twice"
  assert stacks(state) == 1 as "Spell4 56487 has one stack for the one bot"
}

pub fn with_two_bots_out_every_bot_press_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #("a third bot", 42_814, 2),
      #("one of the two again, Prerequisite 23199", 42_814, 0),
      #("Artillerybot tier 4 passes Prerequisite 15375", 56_251, 0),
    ],
    fn(row) {
      let #(name, artillery_spell, bag) = row
      let plans = plans(artillery_spell:)
      let #(state, first) =
        press(state: cast_state.new(), plans:, bag: 0, at: 1000)
      let #(state, second) = press(state:, plans:, bag: 1, at: 5000)
      assert list.length(made(list.append(first, second))) == 2
      let #(_, third) = press(state:, plans:, bag:, at: 9000)
      assert made(third) == [] as name
      assert gone(third) == [] as name
      assert support.refusals(third) == [cast_result.PrereqCasterCast] as name
    },
  )
}

fn summoned(cast_id: Int, base: Int) -> summon.Input {
  Summoned(
    owner: 7,
    key: Key(cast_id:, effect_id: Spell4EffectsId(97_661), phase: 0),
    spell4_id: Spell4Id(42_814),
    spell4_base: Spell4BaseId(base),
    bot: Bot(creature_id: Creature2Id(42_683), attack: None),
    alive: True,
  )
}

/// The state after these inputs, and the effects of the last.
fn run(inputs: List(summon.Input)) -> #(State, List(Effect)) {
  list.fold(inputs, #(summon.new(), []), fn(so_far, input) {
    summon.step(so_far.0, input)
  })
}

pub fn a_bot_leaves_when_the_new_action_set_lacks_its_summon_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _) =
    run([
      summoned(1, artillery),
      LimiterStarted(cast_id: 1, limiter: 101),
      summoned(2, repair),
      LimiterStarted(cast_id: 2, limiter: 102),
    ])
  let assert [first, second] = summon.summons(state)
  let #(kept, effects) =
    summon.step(
      state,
      summon.ActionSetChanged(bases: set.from_list([Spell4BaseId(artillery)])),
    )
  assert effects == [Gone(second), EndCast(102)]
    as "the set holds no Repairbot button"
  assert summon.summons(kept) == [first]
    as "the set holds the Artillerybot button, so it stays"
}

pub fn an_ended_summon_ends_its_limiter_and_the_next_press_is_allowed_test() -> Nil {
  use <- owned_test.run(60_000)
  let plans = plans(artillery_spell: 42_814)
  let #(state, _) = press(state: cast_state.new(), plans:, bag: 0, at: 1000)
  let #(state, _) = press(state:, plans:, bag: 1, at: 5000)
  assert stacks(state) == 2
  let #(state, ended) =
    cast.action_set_changed(
      cast: state,
      caster: engineer(faction: exile),
      bases: set.from_list([Spell4BaseId(artillery), Spell4BaseId(bruiser)]),
      now: support.at(ms: 7000),
    )
  assert list.length(gone(ended)) == 1
  assert stacks(state) == 1 as "rows 134749 and 134751: the limiter's cast ends"
  let #(_, next) = press(state:, plans:, bag: 2, at: 9000)
  assert list.length(made(next)) == 1
}

pub fn a_summon_ended_before_its_limiter_starts_leaves_no_stack_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _) = run([summoned(1, repair)])
  let assert [only] = summon.summons(state)
  let #(state, ended) = summon.step(state, OwnerDied)
  assert ended == [Gone(only)]
  let #(state, late) =
    summon.step(state, LimiterStarted(cast_id: 1, limiter: 101))
  assert late == [EndCast(101)]
    as "row 134751's child that starts after the end is ended at once"
  assert summon.summons(state) == []
}

pub fn the_owners_death_ends_every_summon_and_no_standing_cast_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _) =
    run([
      summoned(1, artillery),
      LimiterStarted(cast_id: 1, limiter: 101),
      summoned(2, repair),
      LimiterStarted(cast_id: 2, limiter: 102),
    ])
  let assert [first, second] = summon.summons(state)
  let #(state, effects) = summon.step(state, OwnerDied)
  assert effects == [Gone(first), EndCast(101), Gone(second), EndCast(102)]
    as "only the summons' own limiters are ended: no other cast is named"
  assert summon.summons(state) == []
}

pub fn a_go_while_the_owner_is_dead_starts_no_summon_test() -> Nil {
  use <- owned_test.run(5000)
  let #(_, alive) = run([summoned(1, artillery)])
  assert list.length(alive) == 1 as "a living owner's go makes the bot"
  let dead = case summoned(1, artillery) {
    Summoned(owner:, key:, spell4_id:, spell4_base:, bot:, ..) ->
      Summoned(owner:, key:, spell4_id:, spell4_base:, bot:, alive: False)
    _ -> panic as "a go"
  }
  let #(state, effects) = run([dead])
  assert effects == []
  assert summon.summons(state) == []
}

pub fn a_stale_end_or_limiter_start_for_an_ended_summon_changes_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _) =
    run([summoned(1, artillery), LimiterStarted(cast_id: 1, limiter: 101)])
  let assert [only] = summon.summons(state)
  let without_it = summon.ActionSetChanged(bases: set.new())
  let #(ended, effects) = summon.step(state, without_it)
  assert effects == [Gone(only), EndCast(101)]
  // The end's own EndCast comes back as the limiter's end, and the others may still follow.
  list.each(
    [summon.LimiterEnded(limiter: 101), without_it, OwnerDied],
    fn(input) {
      let #(after, effects) = summon.step(ended, input)
      assert effects == []
      assert summon.summons(after) == []
    },
  )
  let #(_, late) = summon.step(ended, LimiterStarted(cast_id: 1, limiter: 103))
  assert late == [EndCast(103)]
    as "a limiter of an ended summon is ended and changes nothing else"
}

pub fn a_bots_unit_id_names_its_owner_and_meets_no_other_range_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _) = run([summoned(1, artillery), summoned(2, repair)])
  assert list.map(summon.summons(state), fn(one) { one.unit_id })
    == [
      unit_id_range.bot_unit_id(owner: 7, count: 0),
      unit_id_range.bot_unit_id(owner: 7, count: 1),
    ]
  list.each(
    [
      #(1, 0),
      #(1, 1023),
      #(unit_id_range.unit_id_limit - 1, 0),
      #(unit_id_range.unit_id_limit - 1, 1023),
    ],
    fn(row) {
      let #(owner, count) = row
      let unit_id = unit_id_range.bot_unit_id(owner:, count:)
      assert unit_id_range.bot_owner(unit_id:) == Ok(owner)
      assert unit_id > unit_id_range.ghost_unit_id(unit_id_range.unit_id_limit)
      assert unit_id > unit_id_range.loot_id(counter: 1_000_000)
      assert unit_id < 0xC0000000 as "below the client's own units"
    },
  )
  assert unit_id_range.bot_owner(unit_id: 7) == Error(Nil)
  assert unit_id_range.bot_owner(unit_id: unit_id_range.loot_id(counter: 1))
    == Error(Nil)
  assert unit_id_range.bot_owner(unit_id: 0xC0000000) == Error(Nil)
}

pub fn a_new_bot_never_takes_the_unit_id_of_one_that_is_out_test() -> Nil {
  use <- owned_test.run(5000)
  // The Repairbot stays out while the Artillerybot is made and ended 1,100 times, more than
  // the 1,024 ids an owner has.
  let #(first, _) = run([summoned(0, repair)])
  let assert [kept] = summon.summons(first)
  list.repeat(Nil, 1100)
  |> list.index_fold(first, fn(state, _, index) {
    let #(state, _) = summon.step(state, summoned(index + 1, artillery))
    let assert [still, made] = summon.summons(state) as "both are out"
    assert still.unit_id == kept.unit_id
    assert made.unit_id != kept.unit_id
      as "the id of the bot that is out is not given again"
    let others = set.from_list([Spell4BaseId(repair)])
    summon.step(state, summon.ActionSetChanged(bases: others)).0
  })
  Nil
}
