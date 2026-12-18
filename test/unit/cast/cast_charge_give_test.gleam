//// A ModifyAbilityCharges give in the cast rule (`genesis_prime/unit/cast/cast`,
//// `genesis_prime/shared/combat/ability_charges`). Expected values come from these places:
//// - `Spell4Effects.effectType.90`: dataBits00 is the Spell4Base, dataBits01 the number of
////   charges, dataBits02 0 gives them once, and the server tells the number held in a 0x914
////   (`opcode.0x914`).
//// - `0x1405a6c90` SetAbilityCharges: the client's count is the last number the server sent,
////   so a give is told; the client drops a 0x914 for a base its book does not hold; a rise
////   cancels the running recharge step and starts a full new one while below the most.
//// - `0x1407a16f0` and `0x1405693b0`: charge data is a Spell4 row's own, so a base whose row
////   at the held tier has none holds no count a give could change (Tremor, base 21806, has
////   none at tier 4 and 2 charges from tier 5; Jolt 35468 and Bum Rush 38445 have none at any
////   tier).
//// - A marked guess: a give row is aimed at the caster, so a creature that casts a spell with
////   such a row is the unit it reaches, and the creature holds no ability charges: the creature's
////   own activate cast gives the player nothing, an item's cast has the player as caster. The
////   client's code for a give row is not read for a creature caster.
//// - Spell4Effects 145891 (Spell4 54652, base 23274, 3 charges) and the planted spell of
////   Spell4 1, base 1, bag index 8 (`cast_support.abilities`), which holds the rows the test
////   names; the slow spell (Spell4 3, base 3, bag index 11) spends a charge of base 3.
//// - The server's choices (marked guesses): a give applies once per cast; a give row is not
////   in the go; a give changes the count at a go the cast reaches.

import genesis_prime/data/message/ability_charges
import genesis_prime/data/table/id.{
  type Spell4BaseId, Spell4BaseId, Spell4EffectsId, Spell4Id,
}
import genesis_prime/data/table/spell4
import genesis_prime/shared/combat/ability_charges.{type Charges, Charges} as rule
import genesis_prime/shared/spell/spell_plan.{type Spell}
import genesis_prime/shared/spell/spend
import genesis_prime/unit/cast/state.{type Effect, type State} as cast_state
import gleam/list
import gleam/option.{None, Some}
import shared/spell/cast_quest_advance_test as clicking
import support/ability_charges_support
import support/fixture_tables
import support/planted_table.{Integer}
import support/quest_support
import support/spell_tables
import tools/owned_test
import unit/cast/cast_support as support
import unit/spell/cast_item_use_test as items

// The planted base 1 is bag index 8 in `cast_support.abilities`, the slow spell's base 3 is
// 11.
const bag_of_giver = 8

const bag_of_slow = 11

const assassinate = Spell4BaseId(23_274)

/// The charge data of Assassinate at tier 5: 3 charges, a step of 10 000 ms giving 1 back.
fn three() -> Charges {
  Charges(most: 3, recharge_ms: 10_000, recharge_count: 1)
}

/// The caster holding the bases in its book and these charges for each, where a base not named
/// has none.
fn holding(bases bases: List(#(Spell4BaseId, Charges))) -> cast_state.Caster {
  let caster = support.caster()
  cast_state.Caster(
    ..caster,
    book: list.append(list.map(bases, fn(held) { held.0 }), caster.book),
    charges_of: fn(base: Spell4BaseId) {
      case list.find(bases, fn(held) { held.0 == base }) {
        Ok(#(_, charges)) -> Some(charges)
        Error(Nil) -> None
      }
    },
  )
}

/// The state of a caster that has spent every charge of the base under these charges.
fn spent_all(base base: Spell4BaseId, charges charges: Charges) -> State {
  let book =
    list.fold(list.repeat(Nil, charges.most), rule.new(), fn(book, _) {
      rule.spend(book:, base:, charges:).0
    })
  cast_state.State(..cast_state.new(), charges: book)
}

/// A give of this effect id of `count` charges of the base, in every phase, with no gate.
fn give(
  effect_id effect_id: Int,
  base base: Spell4BaseId,
  count count: Int,
) -> spell_plan.ChargeGive {
  spell_plan.ChargeGive(
    effect_id: Spell4EffectsId(effect_id),
    phase_flags: -1,
    condition: spell_plan.Always,
    tag: spend.EqualTo(value: 0),
    base:,
    count:,
  )
}

/// The planted spell of Spell4 1, base 1, that goes at once and holds these give rows.
fn giving(rows rows: List(spell_plan.ChargeGive)) -> Spell {
  support.with_effects(
    spell: support.child(spell4_id: 1, base: 1),
    kinds: list.map(rows, spell_plan.ChargeGiveEffect),
  )
}

fn pressed(
  spell spell: Spell,
  caster caster: cast_state.Caster,
  state state: State,
) -> #(State, List(Effect)) {
  support.press_as(
    plans: support.plans_with(spell:),
    state:,
    caster:,
    bag: bag_of_giver,
    at: 1000,
  )
}

/// The (base, number held) of each 0x914 the effects write.
fn told(effects effects: List(Effect)) -> List(#(Int, Int)) {
  ability_charges_support.told(frames: support.frames_of(
    message_id: ability_charges.message_id,
    effects:,
  ))
}

fn is_a_charge_step(due: cast_state.Due) -> Bool {
  case due {
    cast_state.ChargeStep(..) -> True
    _ -> False
  }
}

pub fn a_give_to_the_player_tells_the_number_held_in_a_0x914_test() -> Nil {
  use <- owned_test.run(60_000)
  let rows =
    spell_plan.payloads(
      spell: spell_tables.client_spell(spell4_id: 54_652),
      as_kind: spell_plan.as_charge_give,
    )
  assert list.map(rows, fn(row) { #(row.effect_id.value, row.base, row.count) })
    == [#(145_891, assassinate, 3)]
    as "Spell4 54652 holds the one type 90 row 145891: 3 charges of base 23274"
  let caster = holding(bases: [#(assassinate, three())])
  let #(state, effects) =
    pressed(
      spell: giving(rows:),
      caster:,
      state: spent_all(base: assassinate, charges: three()),
    )
  assert told(effects:) == [#(23_274, 3)]
    as "a player who spent all 3 is given 3 and told the number held (opcode.0x914)"
  assert rule.held(book: state.charges, base: assassinate, charges: three())
    == 3
    as "the number told is the number kept"
  assert support.started_timers(effects:) == []
    as "the most is reached, so no recharge step runs"
  // A give that rises below the most cancels the step the spend of the slow spell started and
  // starts a full new one (`0x1405a6c90`): the slow spell's base 3 holds 4 at most.
  let four = Charges(most: 4, recharge_ms: 10_000, recharge_count: 1)
  let caster =
    holding(bases: [#(Spell4BaseId(3), four), #(assassinate, three())])
  let #(state, spent) =
    support.press_as(
      plans: support.plans(),
      state: cast_state.new(),
      caster:,
      bag: bag_of_slow,
      at: 0,
    )
  assert told(effects: spent) == [#(3, 3)] as "the spend is told"
  let #(book, _) =
    rule.spend(book: state.charges, base: Spell4BaseId(3), charges: four)
  let state = cast_state.State(..state, charges: book)
  let assert [step] =
    support.timers_matching(state:, matching: is_a_charge_step)
    as "the spend of the slow spell started one step"
  let #(state, effects) =
    pressed(
      spell: giving(rows: [give(effect_id: 1, base: Spell4BaseId(3), count: 1)]),
      caster:,
      state:,
    )
  assert told(effects:) == [#(3, 3)]
    as "the give raises 2 held to 3, below the most"
  assert support.cancelled_timers(effects:) == [step]
    as "it cancels the step that ran"
  assert list.map(support.started_timers(effects:), fn(started) { started.1 })
    == [10_000]
    as "and starts a full new step of the row's time"
  assert list.length(support.timers_matching(state:, matching: is_a_charge_step))
    == 1
    as "one step runs"
}

pub fn a_give_of_a_base_outside_the_book_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let rows = [give(effect_id: 1, base: assassinate, count: 3)]
  let state = spent_all(base: assassinate, charges: three())
  let outside =
    cast_state.Caster(..support.caster(), charges_of: fn(base) {
      case base == assassinate {
        True -> Some(three())
        False -> None
      }
    })
  let #(after, effects) = pressed(spell: giving(rows:), caster: outside, state:)
  assert told(effects:) == []
    as "the client drops a 0x914 of a base its book does not hold, so none is written"
  assert after.charges == state.charges
    as "and the count the server keeps does not change"
  let #(_, effects) =
    pressed(
      spell: giving(rows:),
      caster: holding(bases: [#(assassinate, three())]),
      state:,
    )
  assert told(effects:) == [#(23_274, 3)]
    as "the same give to a caster whose book holds the base is told"
}

pub fn a_give_at_a_tier_with_no_charge_data_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  // The Spell4 rows of the tiers the committed rows hold: Tremor's tier 4 (49921) and tier 5
  // (49922), and tier 1 of Jolt (54342) and Bum Rush (59080).
  let tremor = Spell4BaseId(21_806)
  let charges_of_row = fn(row) {
    let assert Ok(spell) =
      spell4.get(tables: fixture_tables.shared(), id: Spell4Id(row))
      as "the committed rows hold the Spell4 row"
    rule.of_row(row: spell)
  }
  let caster_with = fn(base, charges) {
    cast_state.Caster(
      ..support.caster(),
      book: [base, ..support.caster().book],
      charges_of: fn(held) {
        case held == base {
          True -> charges
          False -> None
        }
      },
    )
  }
  let rows = fn(base) { [give(effect_id: 1, base:, count: 1)] }
  let assert Some(tier_5) = charges_of_row(49_922)
    as "Tremor's tier 5 row holds charge data"
  let state = spent_all(base: tremor, charges: tier_5)
  assert tier_5.most == 2 as "Tremor at tier 5 holds 2 charges"
  let #(after, effects) =
    pressed(
      spell: giving(rows: rows(tremor)),
      caster: caster_with(tremor, charges_of_row(49_921)),
      state:,
    )
  assert told(effects:) == []
    as "Tremor at tier 4 has no charge data, so the give tells nothing"
  assert after.charges == state.charges as "and changes nothing"
  let #(_, effects) =
    pressed(
      spell: giving(rows: rows(tremor)),
      caster: caster_with(tremor, charges_of_row(49_922)),
      state:,
    )
  assert told(effects:) == [#(21_806, 1)] as "at tier 5 the same give is told"
  list.each(
    [#(Spell4BaseId(35_468), 54_342), #(Spell4BaseId(38_445), 59_080)],
    fn(held) {
      let #(base, row) = held
      let #(after, effects) =
        pressed(
          spell: giving(rows: rows(base)),
          caster: caster_with(base, charges_of_row(row)),
          state: cast_state.new(),
        )
      assert told(effects:) == []
        as "Jolt and Bum Rush have no charge data at any tier: nothing is told"
      assert after.charges == cast_state.new().charges as "and nothing is kept"
    },
  )
}

pub fn a_give_by_a_creature_caster_does_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  // The creature's own activate cast (the Seaspine Mollusk, Creature2 26462, casts Spell4
  // 1817) is given a copy of the give row 145891; the grenade's item spell (Spell4 26663) is
  // given another. The creature's cast has the creature as its caster, an item's cast has
  // the player.
  let caster =
    cast_state.Caster(
      ..items.standing(
        level: 50,
        quests: quest_support.view_of(rows: [
          // The grenade's use needs its quest 4743 accepted.
          quest_support.accepted(quest_id: 4743, progress: [0, 0, 0, 0]),
        ]),
      ),
      book: [assassinate, ..support.caster().book],
      charges_of: fn(_) { Some(three()) },
    )
  let state = spent_all(base: assassinate, charges: three())
  let clicked = {
    use tables <- fixture_tables.added(
      table: "Spell4Effects",
      copy_of: 145_891,
      id: 999_201,
      with: [#("spellId", Integer(1817))],
    )
    let #(state, started) =
      clicking.right_click(
        state:,
        tables:,
        creature_id: 26_462,
        caster:,
        at: 1000,
      )
    let #(_, fired) =
      support.run_timers_each(
        caster:,
        state:,
        effects: started,
        from_ms: 1000,
        struck_of: fn(_) { [] },
      )
    list.append(started, list.flat_map(fired, fn(step) { step.1 }))
  }
  let thrown = {
    use tables <- fixture_tables.added(
      table: "Spell4Effects",
      copy_of: 145_891,
      id: 999_202,
      with: [#("spellId", Integer(26_663))],
    )
    let assert Ok(#(state, started)) =
      items.use_item_in(
        tables:,
        state:,
        caster:,
        item: items.grenade,
        target: items.shown(creature_id: items.a_slaver_shack, metres: 10.0),
        at: 1000,
      )
      as "the grenade at a slaver shack starts"
    let #(_, fired) =
      support.run_timers_each(
        caster:,
        state:,
        effects: started,
        from_ms: 1000,
        struck_of: fn(_) { [] },
      )
    list.append(started, list.flat_map(fired, fn(step) { step.1 }))
  }
  assert told(effects: thrown) == [#(23_274, 3)]
    as "the player's item cast with the row gives and tells the number held"
  assert told(effects: clicked) == []
    as "a creature that casts the row gives the player nothing (a guess: the row reaches the creature)"
}

pub fn a_give_applies_once_per_cast_test() -> Nil {
  use <- owned_test.run(60_000)
  // A spell of two phases, at 0 and 1000 ms: a row with phaseFlags -1 is listed by both gos
  // (`spell_effect.applies_in_phase`).
  let spell =
    spell_plan.Spell(
      ..giving(rows: [give(effect_id: 1, base: assassinate, count: 1)]),
      phase_delays_ms: [0, 1000],
    )
  let caster = holding(bases: [#(assassinate, three())])
  let #(state, effects) =
    pressed(
      spell:,
      caster:,
      state: spent_all(base: assassinate, charges: three()),
    )
  let #(state, fired) =
    support.run_timers_each(
      caster:,
      state:,
      effects:,
      from_ms: 1000,
      struck_of: fn(_) { [] },
    )
  // The recharge steps that follow (10 000 ms apart) tell their own numbers; only the tells
  // before the first of them belong to the gos.
  let before_the_first_step =
    list.filter(fired, fn(step) { step.0 < 10_000 + 1000 })
  assert list.flat_map(
      [effects, ..list.map(before_the_first_step, fn(step) { step.1 })],
      fn(step) { told(effects: step) },
    )
    == [#(23_274, 1)]
    as "a give listed by both gos is given once, so 1 charge is held and told once"
  assert list.length(before_the_first_step) >= 1
    as "the second go ran inside that window"
  assert rule.held(book: state.charges, base: assassinate, charges: three())
    == 3
    as "the steps that follow bring it back to the most"
}

pub fn a_delayed_give_row_gives_nothing_at_any_go_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4Effects 145891 (Spell4 54652, base 23274, 3 charges) with a delayTime of 100, the
  // value of the client's row 151687: the client applies an effect from the go only when its
  // delay is 0 (`0x1405d6880.delayed_apply`), and the base holds charge data, so a give would
  // show at once in the number held.
  let delayed =
    fixture_tables.changed(
      table: "Spell4Effects",
      id: 145_891,
      with: [#("delayTime", Integer(100))],
      body: fn(tables) {
        let assert Ok(spell) =
          spell_plan.spell_alone(
            tables:,
            sources: spell_plan.sources_of(tables:),
            spell4_id: 54_652,
            chain: [],
          )
          as "the spell plans with the delayed row"
        spell
      },
    )
  let spell =
    spell_plan.Spell(
      ..giving(rows: []),
      effects: delayed.effects,
      phase_delays_ms: [0, 1000],
    )
  let caster = holding(bases: [#(assassinate, three())])
  let state = spent_all(base: assassinate, charges: three())
  let #(after, effects) = pressed(spell:, caster:, state:)
  let #(after, fired) =
    support.run_timers_each(
      caster:,
      state: after,
      effects:,
      from_ms: 1000,
      struck_of: fn(_) { [] },
    )
  assert list.flat_map(
      [effects, ..list.map(fired, fn(step) { step.1 })],
      fn(step) { told(effects: step) },
    )
    == []
    as "a delayed row gives no charge and tells nothing at the first go, the second or after"
  assert rule.held(book: after.charges, base: assassinate, charges: three())
    == 0
    as "the count the server keeps stays 0"
  assert spell_plan.payloads(spell:, as_kind: spell_plan.as_charge_give) == []
    as "a delayed row is left out of the plan's effects, so no go can reach it"
}

pub fn a_caster_prerequisite_gates_a_give_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4Effects 228140 (Spell4 87364, Assassinate) waits on caster apply prerequisite 43589
  // (type 59); the gate here is the caster in combat (prerequisite 903), which the cast rule
  // reads for every gated row.
  let gated =
    spell_plan.ChargeGive(
      ..give(effect_id: 228_140, base: assassinate, count: 1),
      condition: spell_plan.GatedOnCaster(gates: [support.in_combat()]),
    )
  let state = spent_all(base: assassinate, charges: three())
  let in_combat =
    cast_state.Caster(
      ..holding(bases: [#(assassinate, three())]),
      in_combat: True,
    )
  let #(_, effects) =
    pressed(spell: giving(rows: [gated]), caster: in_combat, state:)
  assert told(effects:) == [#(23_274, 1)]
    as "a caster who passes the gate is given the charge"
  let #(after, effects) =
    pressed(
      spell: giving(rows: [gated]),
      caster: cast_state.Caster(..in_combat, in_combat: False),
      state:,
    )
  assert told(effects:) == []
    as "a caster who fails it is given nothing and told nothing"
  assert after.charges == state.charges as "and the count is unchanged"
}
