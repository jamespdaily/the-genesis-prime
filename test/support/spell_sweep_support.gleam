//// The spell sweep on a whole server: a level 50 character of a class stands at the marker
//// ring on a server and a driven clock of its own, and the sweep (`bots/spell_sweep`) presses
//// each ability of its bag. A run of the six classes is made once for each faction and kept
//// for the run's other tests.

import bots/game_client
import bots/sitting_bot/ability.{Known}
import bots/spell_sweep
import bots/spell_sweep/crash
import bots/spell_sweep/expect.{type Expected}
import bots/spell_sweep/flag
import bots/spell_sweep/gate
import bots/spell_sweep/plan
import genesis_prime/data/table/creature2
import genesis_prime/data/table/creature2_display_info
import genesis_prime/data/table/id.{
  Creature2DisplayInfoId, Creature2Id, Spell4Id,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/combat/area
import genesis_prime/shared/combat/hit_radius
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/spell/spell_area
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import support/client_tables
import support/database_support
import support/driven_time
import support/fixed_seed
import support/game_wire_support
import support/login_support

/// The level the sweep's characters are made at: the bag then holds every ability of the class.
pub const level = 50

/// The faction the gate's run and the baseline are taken at: the ring's creature 73492 is
/// hostile to the Exile (167) only, so the Targeted abilities reach a hostile creature there
/// and the baseline can show a lost effect.
pub const gate_faction = 167

/// What one class's sweep gave.
pub type ClassRun {
  ClassRun(
    class_id: Int,
    faction_id: Int,
    slots: Int,
    expected: List(Expected),
    sweep: spell_sweep.Sweep,
  )
}

/// The abilities of the class at the faction, from the client's raw rows.
pub fn expectations(
  class_id class_id: Int,
  faction_id faction_id: Int,
) -> List(Expected) {
  let tables = client_tables.shared()
  let assert Ok(names) = ability.spell_names_in(tables:)
    as "the client's language file is extracted on this machine"
  let known = Known(tables:, language: names.language)
  let assert Ok(rows) =
    expect.of_choices(
      tables:,
      choices: ability.class_choices(known:, class_id:, faction_id:),
    )
    as "every ability of the class has a tier-1 row and a target mechanic"
  rows
}

/// One class's sweep on a server and a clock of its own.
pub fn run_class(
  class_id class_id: Int,
  faction_id faction_id: Int,
) -> ClassRun {
  let tables = client_tables.shared()
  let watch = crash.start()
  let time = driven_time.new()
  let started =
    game_wire_support.world_with_the_markers_creatures(tables:, time:)
  let #(game, frames, have, _character) =
    game_wire_support.a_player_of_a_faction_at_the_marker_ring(
      started:,
      class_id:,
      faction_id:,
      sixth: 0,
      level:,
      saved_experience: None,
    )
  let expected = expectations(class_id:, faction_id:)
  let creature = game_wire_support.the_target_at_slot_0(frames:).unit_id
  let swept =
    spell_sweep.sweep(
      seat: spell_sweep.Seat(
        game:,
        entry: frames,
        creature:,
        read: fn(have) { game_wire_support.read_settled(time:, game:, have:) },
        advance: fn(ms) { driven_time.advance(time:, ms:) },
        crashes: fn() { crash.lines(watch:) },
      ),
      have:,
      abilities: expected,
      passes: [],
    )
  crash.stop(watch:)
  game_client.close(game:)
  login_support.stop(started)
  ClassRun(
    class_id:,
    faction_id:,
    slots: spell_sweep.bag_slots(entry: frames),
    expected:,
    sweep: swept,
  )
}

/// The six classes' sweeps at the faction, made once for the run.
pub fn run_of(faction_id faction_id: Int) -> List(ClassRun) {
  database_support.once("spell_sweep_run_" <> int.to_string(faction_id), fn() {
    // The run is made once and shared by the tests, so the first to ask would give its name
    // and salt to the dice of every sweep: the sweep's answers are held to a baseline and
    // must not depend on either. The name is not chosen from any line's answer.
    fixed_seed.under(name: "spell sweep run", run: fn() {
      list.map(gate.classes, fn(class_id) { run_class(class_id:, faction_id:) })
    })
  })
}

/// The run as the gate reads it: the classes it seated and a line for each ability.
pub fn gate_run(runs runs: List(ClassRun)) -> gate.Run {
  let plan = plan.of_tables(client_tables.shared())
  gate.Run(
    seated: list.map(runs, fn(run) { run.class_id }),
    lines: list.flat_map(runs, fn(run) {
      spell_sweep.lines(rows: run.sweep.rows, planned: planned_in(plan:))
    }),
  )
}

fn planned_in(plan plan: plan.Plan) -> fn(spell_sweep.Row) -> Bool {
  fn(row: spell_sweep.Row) {
    plan.is_planned(plan:, row: row.expected, tier: row.tier)
  }
}

/// What fails the part: the gate's failures against the baseline, each flagged row (a crash, a
/// refusal of a planned ability its raw rows do not explain, an answer of an ability the plans
/// leave out that is not the refusal as an unknown spell) and each row the plans neither hold nor
/// list.
pub fn part_failures(
  baseline baseline: List(gate.Line),
  runs runs: List(ClassRun),
) -> List(String) {
  let plan = plan.of_tables(client_tables.shared())
  let rows = list.flat_map(runs, fn(run) { run.sweep.rows })
  let named = fn(row: spell_sweep.Row) {
    "class "
    <> int.to_string(row.expected.class_id)
    <> " spell "
    <> int.to_string(row.expected.spell4_id)
    <> " tier "
    <> int.to_string(row.tier)
    <> ": "
  }
  list.flatten([
    gate.compare(baseline:, run: gate_run(runs:)).failures,
    list.map(spell_sweep.flags(rows:, planned: planned_in(plan:)), fn(flagged) {
      named(flagged.0) <> flag.describe(flag: flagged.1)
    }),
    list.filter_map(rows, fn(row) {
      case plan.status(plan:, row: row.expected, tier: row.tier) {
        plan.Unlisted ->
          Ok(named(row) <> "the plans neither hold it nor list it unplanned")
        _ -> Error(Nil)
      }
    }),
  ])
}

/// The creature of the ring the sweep presses at: the creature Creature2 73492 that stands at
/// the ring's slot 0 (`game_wire_support.the_target_at_slot_0`).
const ring_creature = 73_492

/// Why the first go of a Caster-kind ability struck no unit in the sweep's scene, from the
/// client's rows read as the server's area rule reads them. The sweep's answer is its first go's.
pub type Why {
  /// The first go strikes, selects, heals and acts on no unit: what it holds is Proxy spells
  /// for the children to carry, or properties of the caster, so no unit is named in a row.
  StrikesNobody
  /// The spell's area finds the caster's allies, and the character stands with none.
  FindsOnlyAllies
  /// The first go selects units from an area that does not reach the creature, which stands
  /// 12 m from the caster, with its hit radius.
  ReachesNone
}

/// The reason a Caster-kind ability's first go names no unit, or `Error(Nil)` when its area
/// reaches the creature at that go or the spell has no area: the line is then unexplained.
pub fn why_no_target(
  tables tables: table_store.Tables,
  scene scene: spell_sweep.PressScene,
  spell4_id spell4_id: Int,
) -> Result(Why, Nil) {
  use spell <- result.try(
    spell_area.of_spell(spell_area.areas(tables), Spell4Id(spell4_id))
    |> result.replace_error(Nil),
  )
  use strike <- result.try(
    spell_area.phase(spell:, phase: 0, spent: None)
    |> result.replace_error(Nil),
  )
  let acts =
    strike.selects_area
    || strike.strikes_primary_target
    || strike.acts_on_each_unit
    || strike.heals != []
    || strike.damage != []
    || strike.ticking != []
    || strike.controls != []
  case acts, spell.finds_allies {
    False, _ -> Ok(StrikesNobody)
    True, True -> Ok(FindsOnlyAllies)
    True, False -> reaches_none(tables:, scene:, spell:)
  }
}

/// `ReachesNone` when the first go's area does not reach the creature where the frames placed it
/// at the press, with the caster facing it (the server's own scene choice, not the client's).
/// A creature that was dead or in a fight at the press stands where the frames last placed it
/// and moves on, so the line is then unexplained.
fn reaches_none(
  tables tables: table_store.Tables,
  scene scene: spell_sweep.PressScene,
  spell spell: spell_area.SpellArea,
) -> Result(Why, Nil) {
  use <- bool.guard(
    !scene.creature_alive || scene.creature_fighting,
    Error(Nil),
  )
  let assert Ok(creature) = creature2.get(tables, Creature2Id(ring_creature))
    as "the ring's creature has a Creature2 row"
  let assert Ok(display) =
    spawn.first_display(
      looks: spawn.looks(tables:),
      group: creature.creature2_display_group_id,
    )
    as "the creature's display group has an entry"
  let assert Ok(info) =
    creature2_display_info.get(tables, Creature2DisplayInfoId(display))
    as "the creature's display has a Creature2DisplayInfo row"
  let caster = area.Point(x: scene.caster.0, z: scene.caster.2)
  let there = area.Point(x: scene.creature.0, z: scene.creature.2)
  let candidate =
    area.Candidate(
      unit_id: 2,
      at: there,
      hit_radius: hit_radius.of_creature(display: info),
      missing_health: 0,
    )
  let pose =
    area.Pose(
      at: caster,
      yaw: game_client.yaw_toward(from: #(caster.x, caster.z), target: #(
        there.x,
        there.z,
      )),
    )
  case spell.row, spell_area.inside(spell:, phase: 0) {
    Some(row), Some(inside) ->
      case
        area.select_ordered(
          candidates: [candidate],
          centre: pose,
          row:,
          inside:,
          seed: 0,
        )
      {
        [] -> Ok(ReachesNone)
        _ -> Error(Nil)
      }
    _, _ -> Error(Nil)
  }
}
