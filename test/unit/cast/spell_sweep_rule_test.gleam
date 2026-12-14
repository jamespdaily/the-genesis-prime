//// What the press rule does with each ability of a level 50 bag of the six classes the sweep
//// seats, held to the client's raw rows (`bots/spell_sweep/expect`): a planned ability is
//// cast with the table's cast time and cooldown, a second press inside the cooldown is
//// refused with the kind the table says, a Targeted spell with no target is refused, and an
//// ability the plans leave out is refused as unknown.

import bots/sitting_bot/ability.{Known}
import bots/spell_sweep/expect.{type Expected}
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/spell_go
import genesis_prime/data/table/id.{Spell4BaseId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/item/loadout
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/ability_book
import genesis_prime/shared/spell/class_resource
import genesis_prime/shared/spell/spell_area
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/spell/target_mechanic
import genesis_prime/unit/cast/state.{type Effect} as cast_state
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/client_tables
import tools/owned_test
import unit/cast/cast_support as support
import unit/cast/class_resource_support
import unitest

/// The client's Class ids of Warrior, Engineer, Esper, Medic, Stalker and Spellslinger.
const classes = [1, 2, 3, 4, 5, 7]

/// The sweep's faction: the Dominion.
const faction = 166

const level = 50

/// An instant spell has written its go by this long after its press (a spell of phases writes
/// it at its phase's delay).
const go_within_ms = 5000

/// A press at this time; the cooldowns a test reads start here.
const press_ms = 1000

/// A caster of the class at level 50 with the class resource full, its bag and its book.
fn caster_of(
  tables tables: table_store.Tables,
  class_id class_id: Int,
) -> #(cast_state.Caster, List(id.Spell4BaseId)) {
  let assert Ok(set) =
    loadout.of(tables:, class_id: id.ClassId(class_id), faction_id: faction)
    as "the committed rows give every class and faction a loadout"
  let bag = ability_book.bag(loadout: set, level:, house_item: False)
  let book = ability_book.book(tables:, loadout: set, level:, house_item: False)
  let resource = class_resource_support.resource_of(class_id)
  let base = support.caster()
  let caster =
    cast_state.Caster(
      ..base,
      abilities: bag,
      book:,
      resources: class_resource.new(
        resource: class_resource.Resource(..resource, start: resource.max),
        properties: class_resource_support.properties_of(
          class_id:,
          changes: [],
          level:,
        ),
      ),
      player: prerequisite.Player(..base.player, class_id:, level:),
      factions: prerequisite.Factions(current: faction, base: faction),
      checker: prerequisite.Checker(
        items: [],
        book:,
        world_difficulty: 0,
        in_duel: False,
        healthy_gaming_state: 0,
        tradeskill_tiers: prerequisite.no_tradeskill_tiers(),
        bar: None,
        achievements: None,
      ),
    )
  #(caster, bag)
}

fn expectations(
  tables tables: table_store.Tables,
  class_id class_id: Int,
) -> List(Expected) {
  let assert Ok(names) = ability.spell_names_in(tables:)
    as "the client's language file is extracted on this machine"
  let known = Known(tables:, language: names.language)
  let assert Ok(rows) =
    expect.of_choices(
      tables:,
      choices: ability.class_choices(known:, class_id:, faction_id: faction),
    )
    as "every ability of the class has a tier-1 row and a target mechanic"
  rows
}

fn bag_index_of(bag bag: List(id.Spell4BaseId), row row: Expected) -> Int {
  let assert Ok(found) =
    list.index_map(bag, fn(base, index) { #(base, index) })
    |> list.find(fn(entry) { entry.0 == Spell4BaseId(row.spell4_base_id) })
    as "the level 50 bag holds each ability of the class"
  found.1
}

fn planned(plans plans: spell_plan.Plans, row row: Expected) -> Bool {
  case spell_plan.in_plans(plans:, base: Spell4BaseId(row.spell4_base_id)) {
    Ok(_) -> True
    Error(Nil) -> False
  }
}

fn name_of(row row: Expected) -> String {
  "class "
  <> int.to_string(row.class_id)
  <> " Spell4 "
  <> int.to_string(row.spell4_id)
  <> " "
  <> row.name
}

/// One planned ability pressed: not refused, and the plan, the frames and the timer carry the
/// raw row's times.
fn cast_checked(
  plans plans: spell_plan.Plans,
  caster caster: cast_state.Caster,
  bag bag: List(id.Spell4BaseId),
  row row: Expected,
) -> Nil {
  let bag_index = bag_index_of(bag:, row:)
  let target = support.target_the_client_sends(caster:, plans:, bag_index:)
  let #(state, effects) =
    support.pressed_in(
      plans:,
      state: cast_state.new(),
      caster:,
      bag_index:,
      target:,
      at: press_ms,
    )
  let refusals = support.refusal_results(effects:)
  let explained =
    refusals != []
    && list.all(refusals, list.contains(expect.explained_refusals(row:), _))
  assert refusals == [] || explained
    as {
      name_of(row:)
      <> " is refused "
      <> string.inspect(refusals)
      <> ", which its rows do not explain"
    }
  let assert Ok(spell) =
    spell_plan.in_plans(plans:, base: Spell4BaseId(row.spell4_base_id))
  assert spell.spell4_id.value == row.spell4_id
    as { name_of(row:) <> ": the plan is the tier 1 row" }
  assert spell.cast_time_ms == row.cast_time_ms
    as { name_of(row:) <> ": the plan's cast time is the row's" }
  assert spell.cooldown_ms == row.cooldown_ms
    as { name_of(row:) <> ": the plan's cooldown is the row's" }
  case explained {
    True -> Nil
    False -> cast_frames_checked(caster:, state:, effects:, row:)
  }
}

/// The frames of an ability that was not refused: an instant spell writes its go (at its
/// press or at a phase's delay), any other tells its 0x7ff to the map, and one with a cast time
/// starts a timer of the table's cast time.
fn cast_frames_checked(
  caster caster: cast_state.Caster,
  state state: cast_state.State,
  effects effects: List(Effect),
  row row: Expected,
) -> Nil {
  let instant =
    row.cast_time_ms == 0 && row.channel_ms == 0 && row.threshold_ms == 0
  case instant {
    True -> {
      let #(_, fired) =
        support.run_timers_until_as(
          caster:,
          state:,
          effects:,
          from_ms: press_ms,
          until_ms: press_ms + go_within_ms,
        )
      let later = list.flat_map(fired, fn(step) { step.1 })
      assert support.frames_of(
          message_id: spell_go.message_id,
          effects: list.append(effects, later),
        )
        != []
        as {
          name_of(row:)
          <> ": an instant spell writes its go within "
          <> int.to_string(go_within_ms)
          <> " ms"
        }
    }
    False -> {
      assert list.any(support.started_told(effects:), fn(told) {
        told.0 == row.spell4_id
      })
        as { name_of(row:) <> ": a cast tells its 0x7ff to the map" }
      assert row.cast_time_ms == 0
        || list.any(support.started_timers(effects:), fn(timer) {
          timer.1 == row.cast_time_ms
        })
        as {
          name_of(row:)
          <> ": a timer runs the table's cast time "
          <> int.to_string(row.cast_time_ms)
        }
    }
  }
}

/// Each planned ability of each class: the target the client sends for its kind is not
/// refused; a spell with a cast time tells its 0x7ff to the map and starts a timer of the table's cast
/// time, an instant spell writes its 0x7f4; and the plan's cast time and cooldown are the
/// raw row's. The 155 abilities are the ones the plans hold at level 50.
pub fn every_planned_ability_casts_with_table_times_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let plans = spell_plan.plans_with_later(tables:)
  let counted =
    list.map(classes, fn(class_id) {
      let #(caster, bag) = caster_of(tables:, class_id:)
      let rows =
        list.filter(expectations(tables:, class_id:), planned(plans:, row: _))
      list.each(rows, cast_checked(plans:, caster:, bag:, row: _))
      list.length(rows)
    })
  assert int.sum(counted) == 155
    as "155 of the 168 abilities of the six classes are planned at level 50"
  Nil
}

/// A second press 1000 ms after the first press of an instant spell whose longest cooldown is
/// over the queue window is refused with the kind the table gives (group, then own, then
/// global: the client's check 0x1403b14c0).
pub fn second_press_in_cooldown_refused_with_table_kind_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let plans = spell_plan.plans_with_later(tables:)
  let counted =
    list.map(classes, fn(class_id) {
      let #(caster, bag) = caster_of(tables:, class_id:)
      let rows =
        list.filter(expectations(tables:, class_id:), fn(row) {
          planned(plans:, row:) && option.is_some(row.second_press)
        })
      list.each(rows, fn(row) {
        let assert Some(kind) = row.second_press
        let bag_index = bag_index_of(bag:, row:)
        let target =
          support.target_the_client_sends(caster:, plans:, bag_index:)
        let press = fn(state, at) {
          support.pressed_in(plans:, state:, caster:, bag_index:, target:, at:)
        }
        let #(state, first) = press(cast_state.new(), press_ms)
        assert support.refusal_results(effects: first) == []
          as { name_of(row:) <> ": the first press is not refused" }
        let at = fn(ms) {
          let #(state, _) =
            support.run_timers_until_as(
              caster:,
              state:,
              effects: first,
              from_ms: press_ms,
              until_ms: ms,
            )
          state
        }
        let #(_, second) =
          press(
            at(press_ms + expect.second_press_by_ms),
            press_ms + expect.second_press_by_ms,
          )
        assert support.refusal_results(effects: second)
          == [cast_result.to_value(kind)]
          as {
            name_of(row:)
            <> ": the second press is refused with the table's kind"
          }
      })
      list.length(rows)
    })
  assert int.sum(counted) > 0 as "some instant spell holds a cooldown"
  Nil
}

/// A press of a Targeted spell with no target is refused NoTarget (91), as the client's
/// own check refuses kinds 1, 3, 5 and 8 before it sends the press.
pub fn targeted_ability_without_target_refused_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let plans = spell_plan.plans_with_later(tables:)
  let counted =
    list.map(classes, fn(class_id) {
      let #(caster, bag) = caster_of(tables:, class_id:)
      let rows =
        list.filter(expectations(tables:, class_id:), fn(row) {
          planned(plans:, row:) && row.kind == target_mechanic.Targeted
        })
      list.each(rows, fn(row) {
        let #(_, effects) =
          support.pressed_in(
            plans:,
            state: cast_state.new(),
            caster:,
            bag_index: bag_index_of(bag:, row:),
            target: 0,
            at: press_ms,
          )
        assert support.refusal_results(effects:) == [91]
          as {
            name_of(row:) <> ": a Targeted press with no target is NoTarget"
          }
      })
      list.length(rows)
    })
  assert int.sum(counted) == 4
    as "four planned abilities are Targeted: three of class 3 and one of class 7"
  Nil
}

/// The abilities the plans leave out are exactly 13 of the 168 at level 50, and a press of
/// each is refused SpellUnknown (4).
pub fn unplanned_abilities_refused_unknown_spell_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let plans = spell_plan.plans_with_later(tables:)
  let assert Ok(left_out) =
    spell_plan.unplanned(tables:, area_checked: spell_area.checker)
    as "the plans load"
  let left_out_ids = list.map(left_out, fn(left) { left.spell4_id })
  let counted =
    list.map(classes, fn(class_id) {
      let #(caster, bag) = caster_of(tables:, class_id:)
      let rows =
        list.filter(expectations(tables:, class_id:), fn(row) {
          !planned(plans:, row:)
        })
      list.each(rows, fn(row) {
        assert list.contains(left_out_ids, row.spell4_id)
          as {
            name_of(row:) <> " is among the spells the plans list as unplanned"
          }
        let #(_, effects) =
          support.pressed_in(
            plans:,
            state: cast_state.new(),
            caster:,
            bag_index: bag_index_of(bag:, row:),
            target: 0,
            at: press_ms,
          )
        assert support.refusal_results(effects:) == [4]
          as { name_of(row:) <> ": an unplanned ability is SpellUnknown" }
      })
      list.length(rows)
    })
  assert int.sum(counted) == 13
    as "13 of the 168 abilities are left out of the plans"
  Nil
}

/// A press of a bag index past the bag is refused SpellUnknown (4), as 0x14039a040 gives for
/// a bag index the client's bag never names.
pub fn press_past_bag_refused_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let plans = spell_plan.plans_with_later(tables:)
  list.each(classes, fn(class_id) {
    let #(caster, bag) = caster_of(tables:, class_id:)
    let past =
      expect.bag_slots(abilities: expectations(tables:, class_id:), level:)
    assert past == list.length(bag)
      as "the bag the expectation counts is the bag the rule holds"
    let #(_, effects) =
      support.pressed_in(
        plans:,
        state: cast_state.new(),
        caster:,
        bag_index: past,
        target: 0,
        at: press_ms,
      )
    assert support.refusal_results(effects:) == [4]
      as "a bag index past the bag is SpellUnknown"
  })
}
