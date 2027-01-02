//// The client's whole tables read for the cast-a-spell objectives (`QuestObjective.type.11`):
//// which of them name a spell, which belong to a timed quest, and which spells the server
//// plans. Each test reads the client's files and passes only where they are on the machine.

import genesis_prime/character/quest/objective
import genesis_prime/character/quest/quest_log
import genesis_prime/data/kind/objective_kind
import genesis_prime/data/table/id.{Spell4Id, Spell4TargetMechanicsId}
import genesis_prime/data/table/loader/store.{type Tables}
import genesis_prime/data/table/quest2
import genesis_prime/data/table/quest_objective
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_base
import genesis_prime/data/table/spell4_target_mechanics
import genesis_prime/data/world/target_group
import genesis_prime/shared/combat/area
import genesis_prime/shared/public_event/goals
import genesis_prime/shared/quest/objective_event
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/spell/spell_plan
import genesis_prime/unit/spell/shortcut_spell.{Aimed, CannotBePlanned, Planned}
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/set
import shared/quest/prerequisite_support
import support/client_tables
import support/quest_support
import tools/owned_test
import unitest

fn cast_rows(tables tables: Tables) -> List(quest_objective.QuestObjective) {
  quest_objective.all(tables)
  |> list.filter(fn(row) {
    result.is_ok(objective_kind.cast_spell(objective_kind.of_row(row)))
  })
}

pub fn the_cast_objectives_without_a_spell_are_the_known_six_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("registry")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let without =
    cast_rows(tables:)
    |> list.filter(fn(row) {
      case spell4.get(tables:, id: Spell4Id(row.data)) {
        Ok(_) -> False
        Error(Nil) -> True
      }
    })
    |> list.map(fn(row) { row.id })
    |> list.sort(by: int.compare)
  assert without == [7378, 8042, 9882, 15_816, 16_525, 16_577]
    as "QuestObjective rows of type 11 whose data has no Spell4 row (measured over the client's table): the client refuses the press of such a spell (0x14039b340, 22), so no button is given for them and they cannot be finished"
}

pub fn no_cast_objective_belongs_to_a_timed_quest_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let rows = cast_rows(tables:)
  assert rows != [] as "the client's table holds type 11 objectives"
  assert list.filter(rows, fn(row) { row.max_time_allowed_ms != 0 }) == []
    as "every type 11 objective has maxTimeAllowedMS 0"
  let cast_ids = set.from_list(list.map(rows, fn(row) { row.id }))
  let timed =
    quest2.all(tables)
    |> list.filter(fn(quest) {
      quest.max_time_allowed_ms != 0
      && list.any(
        [
          quest.objective0,
          quest.objective01,
          quest.objective02,
          quest.objective03,
          quest.objective04,
          quest.objective05,
        ],
        set.contains(cast_ids, _),
      )
    })
    |> list.map(fn(quest) { quest.id })
  assert timed == []
    as "every quest that lists a type 11 objective has maxTimeAllowedMS 0, so no cast button closes by a deadline and the expiry sends no 0x176"
}

pub fn the_self_aimed_objective_spells_plan_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let shortcuts = shortcut_spell.shortcuts(tables:)
  let planned_ids =
    dict.to_list(shortcuts.spells)
    |> list.filter_map(fn(entry) {
      case entry.1 {
        Planned(..) -> Ok(entry.0)
        Aimed(..) | shortcut_spell.NoSpell4Row | CannotBePlanned(..) ->
          Error(Nil)
      }
    })
  // The spells of rows 5197, 13884, 5181 and 18165 are aimed at the caster, and plan.
  list.each([25_306, 40_471, 25_287, 70_503], fn(spell4_id) {
    assert list.contains(planned_ids, spell4_id)
      as "the spell of a self-aimed cast objective plans (`spell_plan.spell_alone`)"
  })
}

/// The type 11 objectives' spells that plan as Aimed: the plan holds the tool spells and the
/// items' spells too, which are not the cast objectives' own.
fn aimed_ids(
  tables tables: Tables,
  shortcuts shortcuts: shortcut_spell.Shortcuts,
) -> List(Int) {
  let named = set.from_list(list.map(cast_rows(tables:), fn(row) { row.data }))
  dict.to_list(shortcuts.spells)
  |> list.filter_map(fn(entry) {
    case entry.1, set.contains(named, entry.0) {
      Aimed(..), True -> Ok(entry.0)
      _, False -> Error(Nil)
      Planned(..), True
      | shortcut_spell.NoSpell4Row, True
      | CannotBePlanned(..), True
      -> Error(Nil)
    }
  })
  |> list.sort(by: int.compare)
}

/// Whether the spell's Spell4TargetMechanics row takes a target of the player's choice
/// (targetType 1, 3, 5 or 8), by the rows themselves.
fn targeted(tables tables: Tables, spell4_id spell4_id: Int) -> Bool {
  let assert Ok(row) = spell4.get(tables:, id: Spell4Id(spell4_id))
    as "the spell has a Spell4 row"
  let assert Ok(base) =
    spell4_base.get(tables:, id: spell4.spell4_base_id_base_spell(row))
    as "the spell has a Spell4Base row"
  let assert Ok(mechanics) =
    spell4_target_mechanics.get(
      tables:,
      id: Spell4TargetMechanicsId(base.spell4_target_mechanic_id),
    )
    as "the base has a Spell4TargetMechanics row"
  list.contains([1, 3, 5, 8], mechanics.target_type)
}

pub fn the_targeted_objective_spells_plan_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let shortcuts = shortcut_spell.shortcuts(tables:)
  // The spells of the self-aimed rows that cannot be planned (1316 and 32620, whose
  // Spell4TargetMechanics row 1 aims at the caster) are not among the targeted ones.
  let cannot_be_planned =
    dict.to_list(shortcuts.spells)
    |> list.filter_map(fn(entry) {
      case entry.1 {
        CannotBePlanned(..) ->
          case targeted(tables:, spell4_id: entry.0) {
            True -> Ok(entry.0)
            False -> Error(Nil)
          }
        Planned(..) | Aimed(..) | shortcut_spell.NoSpell4Row -> Error(Nil)
      }
    })
    |> list.sort(by: int.compare)
  assert list.length(aimed_ids(tables:, shortcuts:)) == 71
    as "all 71 distinct spells the 73 targeted type 11 rows and the 14 of types 35 and 36 name plan as Aimed (`spell_plan.spell_alone`, measured over the client's table), Spell4 35436 among them without its until-removed Knockdown row, Spell4 34470, 34471 and 34474, whose effect type 17 rows 68247, 68258 and 68251 (flags 3, the caster and the primary target) the plan refused as an unread aim before #794, and Spell4 43461, whose effect 99378 (type 17, aimed at the primary target) is behind target gate Prerequisite 21, a condition of type 12 that the cast rule decides from the flag of the unit the press names"
  assert cannot_be_planned == [] as "no targeted spell is refused as not built"
}

/// The rows whose Aimed spell has a CasterCast the server reads none of, or a TargetCast
/// the connection cannot judge on a creature whose health it was told.
fn unjudgeable_rows(tables tables: Tables) -> List(Int) {
  let shortcuts = shortcut_spell.shortcuts(tables:)
  let assert Ok(log) = quest_log.from_rows(rows: [], tables:)
    as "an empty quest log holds no row to refuse"
  let pose = area.Pose(at: area.Point(x: 0.0, z: 0.0), yaw: 0.0)
  let target =
    prerequisite.of_target(
      under: [],
      caster_unit: 1,
      in_combat: False,
      target: pose,
      caster: pose,
      quests: quest_log.view(log: log),
      creature_id: 0,
      factions: prerequisite.Factions(current: 0, base: 0),
      dead: False,
      cc_states: [],
      health: Some(prerequisite.Vital(current: 100.0, maximum: 100.0)),
      checker: prerequisite_support.empty_checker(),
      goals: goals.none(),
    )
  cast_rows(tables:)
  |> list.filter(fn(row) {
    case shortcut_spell.planned_of(shortcuts:, spell4_id: row.data) {
      Ok(Aimed(spell:, ..)) ->
        caster_cast_unread(spell:) || target_cast_unread(spell:, target:)
      Ok(Planned(..)) | Ok(shortcut_spell.NoSpell4Row) -> False
      Ok(CannotBePlanned(..)) | Error(Nil) -> False
    }
  })
  |> list.map(fn(row) { row.id })
  |> list.sort(by: int.compare)
}

fn caster_cast_unread(spell spell: spell_plan.Spell) -> Bool {
  case spell.caster_cast {
    spell_plan.CastGate(prerequisite: gate) ->
      prerequisite.unread_types(prerequisite: gate) != []
    spell_plan.RequirementWaiver(..) | spell_plan.NoCasterCast -> False
  }
}

fn target_cast_unread(
  spell spell: spell_plan.Spell,
  target target: prerequisite.Subject,
) -> Bool {
  case spell.target_cast {
    Some(gate) ->
      case prerequisite.check(prerequisite: gate, subject: target) {
        prerequisite.NotRead(..) -> True
        prerequisite.Passes | prerequisite.Fails -> False
      }
    None -> False
  }
}

pub fn every_targeted_rows_cast_conditions_are_read_but_the_known_rows_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("registry")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  assert unjudgeable_rows(tables:)
    == [13_649, 13_680, 14_966, 15_332, 17_880, 17_933]
    as "the targeted type 11, 35 and 36 rows (13649 and 13680, of types 35, name Spell4 39797, whose CasterCast is Prerequisite 31553 of type 84) whose spell has a CasterCast of a PrerequisiteType the server does not read (102) or a TargetCast of type 71 or 102 that the connection cannot judge on a creature whose health it was told (measured over the client's table); rows 14966 and 15332 name Spell4 42891, whose TargetCast is Prerequisite 16955, of type 102"
}

/// The QuestObjective rows of types 35 and 36 of the client's table.
fn spell_use_rows(
  tables tables: Tables,
) -> List(quest_objective.QuestObjective) {
  quest_objective.all(tables)
  |> list.filter(fn(row) { row.type_ == 35 || row.type_ == 36 })
  |> list.sort(by: fn(a, b) { int.compare(a.id, b.id) })
}

pub fn every_35_36_objective_has_a_planned_spell_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("registry")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let rows = spell_use_rows(tables:)
  assert list.length(rows) == 16
    as "QuestObjective.tbl holds 10 rows of type 35 and 6 of type 36"
  assert list.filter(rows, fn(row) {
      result.is_error(spell4.get(tables:, id: Spell4Id(row.data)))
    })
    == []
    as "every type 35 or 36 row names a spell with a Spell4 row, so each holds a button"
  let shortcuts = shortcut_spell.shortcuts(tables:)
  let spells = list.unique(list.map(rows, fn(row) { row.data }))
  assert list.length(spells) == 13 as "the 16 rows name 13 distinct spells"
  let planned =
    list.map(spells, fn(spell4_id) {
      #(spell4_id, shortcut_spell.planned_of(shortcuts:, spell4_id:))
    })
  let aimed =
    list.filter_map(planned, fn(entry) {
      case entry.1 {
        Ok(Aimed(..)) -> Ok(entry.0)
        _ -> Error(Nil)
      }
    })
  assert list.length(aimed) == 12
    as "12 of the 13 spells plan as Aimed, Spell4 39797 among them behind its CasterCast, Prerequisite 31553 of type 84, which the server does not read"
  assert list.filter_map(planned, fn(entry) {
      case entry.1 {
        Ok(Planned(..)) -> Ok(entry.0)
        _ -> Error(Nil)
      }
    })
    == [36_077]
    as "Spell4 36077, aimed at the caster, is the one that plans alone"
}

pub fn whole_table_every_kind_35_36_objective_counts_one_cast_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("registry")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let rows = spell_use_rows(tables:)
  let counted =
    list.flat_map(rows, fn(row) {
      quest2.all(tables)
      |> list.filter(fn(quest) {
        list.contains(quest_row.objective_ids(quest:), row.id)
      })
      |> list.map(fn(quest) {
        one_cast_counts(tables:, quest_id: quest.id, objective_id: row.id)
      })
    })
  assert list.length(counted) == list.length(rows)
    as "each of the 16 rows is listed by one quest, and a cast of its spell at a unit it takes counts one for it"
}

/// Casts the objective's spell at a unit of its pane (any unit for pane 0) in a log where
/// the quest is accepted with the objectives before it done, and asserts the objective
/// counts one. Returns the objective id.
fn one_cast_counts(
  tables tables: Tables,
  quest_id quest_id: Int,
  objective_id objective_id: Int,
) -> Int {
  let assert Ok(quest) = quest_row.quest_of(tables:, id: quest_id)
    as "the quest reads"
  let #(before, from) =
    list.split_while(quest.objectives, fn(each) {
      each.objective_id != objective_id
    })
  let assert [this, ..] = from as "the quest lists the objective"
  let index = list.length(before)
  let progress =
    list.map(quest.objectives, fn(each) {
      case
        list.contains(
          list.map(before, fn(b) { b.objective_id }),
          each.objective_id,
        )
      {
        True -> each.count
        False -> 0
      }
    })
  let done_mask = int.bitwise_shift_left(1, index) - 1
  let assert Ok(log) =
    quest_log.from_rows(
      rows: [
        quest_support.active(
          quest_id:,
          state: 1,
          placeholder: 0,
          tracked: False,
          done_mask:,
          progress:,
        ),
      ],
      tables:,
    )
    as "the rows are ones the client takes"
  let creature = case this.reward_pane {
    0 -> 73_464
    pane -> {
      let assert [first, ..] =
        target_group.listed_creatures(tables:, group: pane)
        as "the pane lists a creature"
      first
    }
  }
  let assert Ok(spell4_id) = objective_kind.cast_spell(this.kind)
    as "a type 35 or 36 objective is a cast of a spell"
  let advanced =
    quest_support.advanced(
      tables:,
      log:,
      event: objective_event.Cast(
        spell4_id:,
        target: Some(objective_event.CastTarget(
          unit: target_group.Unit(
            creature_id: id.Creature2Id(creature),
            faction_id: id.Faction2Id(0),
            unit_race_id: id.UnitRaceId(0),
            set_id: 0,
          ),
          ref: quest_support.unit_ref(unit_id: 900),
          checklist_index: -1,
        )),
      ),
    )
  assert list.contains(
    advanced.effects,
    objective.SendProgress(quest_id:, objective_index: index, progress: 1),
  )
    as {
      "row "
      <> int.to_string(objective_id)
      <> " of quest "
      <> int.to_string(quest_id)
      <> " counts one cast"
    }
  objective_id
}
