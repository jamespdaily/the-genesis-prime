//// What the press rule does with each ability of a level 50 bag of the six classes the sweep
//// seats, held to the client's raw rows (`bots/spell_sweep/expect`): a planned ability is
//// cast with the table's cast time and cooldown, a second press inside the cooldown is
//// refused with the kind the table says, a Targeted spell with no target is refused, and an
//// ability the plans leave out is refused as unknown.

import bots/game_client
import bots/spell_sweep/expect.{type Expected}
import bots/spell_sweep/gate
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
import support/spell_sweep_support
import support/spell_tables
import tools/owned_test
import unit/cast/cast_support as support
import unit/cast/class_resource_support
import unitest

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
  let bag = ability_book.bag(loadout: set, level:)
  let book = ability_book.book(tables:, loadout: set, level:)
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
        materials: [],
        generic_unlocks: None,
        looks: None,
        amps: None,
        entitlements: None,
      ),
    )
  #(caster, bag)
}

fn expectations(class_id class_id: Int) -> List(Expected) {
  spell_sweep_support.expectations(class_id:, faction_id: faction)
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
/// raw row's. The counted abilities are the ones the plans hold at level 50, among them class 2
/// Spell4 41543 Mortar Strike, whose child's ring telegraph a player's reading builds, class 3
/// Spell4 32815 Restraint, whose proxy spell 38836 holds effect 84023 behind prerequisite
/// 29553, a type 56 gate on the struck unit, class 5 Spell4 39565 Stim Drone, whose
/// stat-modifier rows hold factor parameters the plan reads, class 5 Spell4 39246 False
/// Retreat, whose Return Proxy opens no threshold, class 7 Spell4 39134 Voidspring, whose
/// field's area is ordered by the lowest health, and class 7 Spell4 38507 Runic Healing, whose
/// surge alternate takes Spell Power (vital 9).
pub fn every_planned_ability_casts_with_table_times_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let plans = spell_plan.plans_with_later(tables:)
  let counted =
    list.map(gate.classes, fn(class_id) {
      let #(caster, bag) = caster_of(tables:, class_id:)
      let rows = list.filter(expectations(class_id:), planned(plans:, row: _))
      list.each(rows, cast_checked(plans:, caster:, bag:, row: _))
      #(
        list.length(rows),
        list.count(rows, fn(row: Expected) { row.cast_time_ms > 0 }),
      )
    })
  let #(planned, with_cast_time) = list.unzip(counted)
  assert int.sum(planned) == spell_sweep_support.planned_abilities
    as "this many of the 168 abilities of the six classes are planned at level 50"
  assert int.sum(with_cast_time) == spell_sweep_support.planned_with_cast_time
    as "this many of the planned abilities have a cast time"
  Nil
}

/// A second press 1000 ms after the first press of an instant spell whose longest cooldown is
/// over the queue window is refused with the kind the table gives (group, then own, then
/// global: the client's check 0x1403b14c0).
pub fn second_press_in_cooldown_refused_with_table_kind_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let plans = spell_plan.plans_with_later(tables:)
  let counted =
    list.map(gate.classes, fn(class_id) {
      let #(caster, bag) = caster_of(tables:, class_id:)
      let rows =
        list.filter(expectations(class_id:), fn(row) {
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
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let plans = spell_plan.plans_with_later(tables:)
  let counted =
    list.map(gate.classes, fn(class_id) {
      let #(caster, bag) = caster_of(tables:, class_id:)
      let rows =
        list.filter(expectations(class_id:), fn(row) {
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

/// The abilities the plans leave out are exactly 4 of the 168 at level 50, and a press of
/// each is refused SpellUnknown (4).
pub fn unplanned_abilities_refused_unknown_spell_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let plans = spell_plan.plans_with_later(tables:)
  let assert Ok(left_out) =
    spell_plan.unplanned(tables:, area_checked: spell_area.checker)
    as "the plans load"
  let left_out_ids = list.map(left_out, fn(left) { left.spell4_id })
  let counted =
    list.map(gate.classes, fn(class_id) {
      let #(caster, bag) = caster_of(tables:, class_id:)
      let rows =
        list.filter(expectations(class_id:), fn(row) { !planned(plans:, row:) })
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
  assert !list.contains(left_out_ids, 39_246)
    as "Spell4 39246 False Retreat is planned: Spell4Thresholds 300 opens nothing under 39254, and its two hit rows, TelegraphDamage 10975 on the caster and 9465 on the target, centre alike on a press at the caster"
  assert int.sum(counted) == 4
    as "4 of the 168 abilities are left out of the plans: a Stealth row with a time is planned, so the Stalker's Tactical Retreat (Spell4 38912) is one of the planned"
  Nil
}

/// A press of a bag index past the bag is refused SpellUnknown (4), as 0x14039a040 gives for
/// a bag index the client's bag never names.
pub fn press_past_bag_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let plans = spell_plan.plans_with_later(tables:)
  list.each(gate.classes, fn(class_id) {
    let #(caster, bag) = caster_of(tables:, class_id:)
    let past =
      expect.bag_slots(
        abilities: expectations(class_id:),
        gated: spell_tables.gated_rows_of(tables:, class_id:, level:),
        level:,
      )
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

/// What the client's picker names for a target type, written from its table
/// (`PickCastTarget 0x14055bdc0`): the caster for 0, 2, 6 and 7, the selected unit for 1, 3, 5
/// and 8, and none for any other.
fn client_picks(
  target_type target_type: Int,
  caster caster: Int,
  selected selected: Int,
) -> Int {
  case target_type {
    0 | 2 | 6 | 7 -> caster
    1 | 3 | 5 | 8 -> selected
    _ -> 0
  }
}

/// What the cast tests name in the press of a planned ability: a Targeted one the caster or the
/// selected unit, any other what the client's picker names.
fn cast_tests_send(
  row row: Expected,
  wanted wanted: Int,
  sent sent: Int,
  own own: Int,
  selected selected: Int,
) -> Nil {
  case row.kind {
    target_mechanic.Targeted -> {
      assert list.contains([own, selected], sent)
        as {
          name_of(row:)
          <> ": a Targeted press names the player's current target"
        }
      Nil
    }
    _ -> {
      assert sent == wanted
        as {
          name_of(row:)
          <> ": the cast tests send what the client's picker names"
        }
      Nil
    }
  }
}

/// The target the client sends for each ability of the six classes: the caster's own unit id
/// for a row of target type 0, 2, 6 or 7, the player's current target for 1, 3, 5 or 8, and none
/// for any other, and no ability is of cast method 3 (the picker names none for it). The 168
/// abilities are held to the picker's table by their raw rows, and the planned ones to the
/// target the cast tests send.
pub fn the_target_the_client_sends_is_the_casters_own_unit_for_each_caster_kind_row_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let plans = spell_plan.plans_with_later(tables:)
  let counted =
    list.map(gate.classes, fn(class_id) {
      let #(caster, bag) = caster_of(tables:, class_id:)
      assert caster.unit_id != 0
        && caster.unit_id != support.creature_in_sight_unit_id
        as "the caster's own unit id is neither none nor the creature in sight"
      let selected = support.creature_in_sight_unit_id
      list.map(expectations(class_id:), fn(row) {
        let assert Ok(#(base, mechanics)) =
          target_mechanic.rows_of_base(
            tables:,
            base_id: Spell4BaseId(row.spell4_base_id),
          )
          as { name_of(row:) <> " has its base and target mechanic rows" }
        assert base.cast_method != 3
          as { name_of(row:) <> " is not of cast method 3, which names none" }
        let wanted =
          client_picks(
            target_type: mechanics.target_type,
            caster: caster.unit_id,
            selected:,
          )
        assert game_client.picked_target(
            kind: row.kind,
            caster: caster.unit_id,
            selected:,
          )
          == wanted
          as {
            name_of(row:)
            <> ": the press names what the client's picker names for target type "
            <> int.to_string(mechanics.target_type)
          }
        case planned(plans:, row:) {
          False -> Nil
          True ->
            cast_tests_send(
              row:,
              wanted:,
              sent: support.target_the_client_sends(
                caster:,
                plans:,
                bag_index: bag_index_of(bag:, row:),
              ),
              own: caster.unit_id,
              selected:,
            )
        }
        row.kind
      })
    })
    |> list.flatten
  assert list.length(counted) == 168 as "the six classes hold 168 abilities"
  assert list.contains(counted, target_mechanic.Caster)
    && list.contains(counted, target_mechanic.Targeted)
    as "the abilities hold both Caster and Targeted rows"
  Nil
}

/// A press of a Caster-kind ability that names the caster's own unit id casts the same as one
/// that names 0: the same effects, at the caster, with no refusal the 0 press did not give. The
/// client names the caster's own id (`PickCastTarget 0x14055bdc0`), and the server casts a
/// Caster or unread kind at the caster whatever it is named (`press.at_a_unit`).
pub fn a_caster_kind_press_naming_the_casters_own_id_casts_as_one_naming_0_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let plans = spell_plan.plans_with_later(tables:)
  let counted =
    list.map(gate.classes, fn(class_id) {
      let #(caster, bag) = caster_of(tables:, class_id:)
      let rows =
        list.filter(expectations(class_id:), fn(row) {
          planned(plans:, row:) && row.kind == target_mechanic.Caster
        })
      list.each(rows, fn(row) {
        let bag_index = bag_index_of(bag:, row:)
        let own =
          game_client.picked_target(
            kind: row.kind,
            caster: caster.unit_id,
            selected: support.creature_in_sight_unit_id,
          )
        assert own == caster.unit_id
          as { name_of(row:) <> ": the press names the caster's own unit id" }
        let press = fn(target) {
          support.pressed_in(
            plans:,
            state: cast_state.new(),
            caster:,
            bag_index:,
            target:,
            at: press_ms,
          )
        }
        let #(_, named_own) = press(own)
        let #(_, named_none) = press(0)
        assert named_own == named_none
          as {
            name_of(row:)
            <> ": a press naming the caster's own id casts as one naming 0"
          }
      })
      list.length(rows)
    })
  assert int.sum(counted) > 0 as "some planned ability is of a Caster kind"
  Nil
}
