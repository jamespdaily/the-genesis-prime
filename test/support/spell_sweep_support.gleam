//// The spell sweep on a whole server: a level 50 character of a class stands at the marker
//// ring on a server and a driven clock of its own, and the sweep (`bots/spell_sweep`) presses
//// each ability of its bag. A run of the six classes is made once for each faction and stand
//// and kept for the run's other tests.

import bots/game_client
import bots/group_bot
import bots/sitting_bot/ability.{Known}
import bots/spell_sweep
import bots/spell_sweep/crash
import bots/spell_sweep/expect.{type Expected}
import bots/spell_sweep/flag
import bots/spell_sweep/gate
import bots/spell_sweep/must_reach
import bots/spell_sweep/plan
import bots/spell_sweep/tier_pass
import genesis_prime/character/ability/ability_points
import genesis_prime/data/message/group_invited
import genesis_prime/data/message/group_join
import genesis_prime/data/table/creature2
import genesis_prime/data/table/creature2_display_info
import genesis_prime/data/table/id.{
  Creature2DisplayInfoId, Creature2Id, Spell4BaseId, Spell4Id,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/combat/area
import genesis_prime/shared/combat/hit_radius
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/spell/spell_area
import genesis_prime/shared/spell/spell_tier
import gleam/bool
import gleam/dict
import gleam/function
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import support/character_tables
import support/client_tables
import support/database_support
import support/driven_time
import support/fixed_seed
import support/fixture_tables
import support/game_wire_support
import support/login_support
import support/planted_table

/// Where a class's character stands and with whom.
pub type Stand {
  /// 2 m from the creature, grouped with a second character of its class and faction that
  /// stands beside it: each ability has a foe and an ally in reach.
  Near
  /// 12 m from the creature, alone.
  Far
}

/// How far from the creature each stand puts the character, in metres.
const near_standoff = 2.0

const far_standoff = 12.0

/// The level the sweep's characters are made at: the bag then holds every ability of the class.
pub const level = 50

/// The faction the gate's run and the baseline are taken at: the ring's creature 73492 is
/// hostile to the Exile (167) only, so the Targeted abilities reach a hostile creature there
/// and the baseline can show a lost effect.
pub const gate_faction = 167

/// How many of the 168 abilities of the six classes the plans hold at level 50. The rule test
/// of every pull request and the nightly's sweep both read it, so the two cannot differ.
pub const planned_abilities = 163

/// How many of those have a cast time.
pub const planned_with_cast_time = 25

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

/// The world-data folder the sweep's world loads: no row, so the world holds only the
/// migrations' seeded spawns (the ring's creatures). The shared folder plants three Virtual
/// Battle Beasts on a route through the ring, and a beast in reach of a press answered it with
/// a cast on one run and no target on the next, as the sim time of the press shifted.
const no_world_data_spawns = "test/fixture/world_data_ring"

/// The content tables of the world with the deflect taken off the creatures of the ring (Creature2
/// 73492 and 73567, which share a Creature2Difficulty): that row's multiplier 101 is the base of
/// their deflect chance (CreatureLevel row 101 0.05 times the multiplier), and a deflected strike
/// lists no description row, which the sweep reads as no target in reach. Taken off, "no target"
/// means nobody was in reach.
fn content_without_deflect(
  tables tables: table_store.Tables,
) -> table_store.Tables {
  let difficulty_of = fn(creature_id) {
    let assert Ok(creature) = creature2.get(tables, Creature2Id(creature_id))
      as "the ring's creature has a Creature2 row"
    creature.creature2_difficulty_id
  }
  let difficulty = difficulty_of(ring_creature)
  assert difficulty_of(ring_second_creature) == difficulty
    as "the ring's two creatures share a Creature2Difficulty"
  let assert Ok(rows) =
    fixture_tables.change_all(rows: fixture_tables.rows(), edits: [
      #("Creature2Difficulty", difficulty, [
        #("unitPropertyMultiplier101", planted_table.Float(0.0)),
      ]),
    ])
    as "the creature's Creature2Difficulty row holds the column unitPropertyMultiplier101"
  use edited <- fixture_tables.on_rows(rows:, reaching: [])
  character_tables.content_over(tables: edited)
}

/// One class's sweep on a server and a clock of its own.
pub fn run_class(
  class_id class_id: Int,
  faction_id faction_id: Int,
  tiers tiers: Bool,
  stand stand: Stand,
) -> ClassRun {
  let tables = client_tables.shared()
  let watch = crash.start()
  let time = driven_time.new()
  let started =
    game_wire_support.world_over_content(
      folder: no_world_data_spawns,
      content: content_without_deflect(tables:),
      tables:,
      time:,
      tutorial: False,
      numbers: function.identity,
    )
  let seated = fn(number, character_name) {
    game_wire_support.a_numbered_player_standing_off(
      started:,
      number:,
      character_name:,
      class_id:,
      faction_id:,
      sixth: 0,
      level:,
      saved_experience: None,
      standoff: case stand {
        Near -> near_standoff
        Far -> far_standoff
      },
    )
  }
  let #(game, frames, have, character) = seated(1, "Zed Qu")
  let #(frames, have, mate) = case stand {
    Far -> #(frames, have, None)
    Near -> {
      let #(ally, ally_entry, ally_have, ally_character) = seated(2, "Ann Qu")
      group_bot.invite(game:, name: "Ann Qu", realm_name: "")
      let #(invited, ally_have) =
        group_bot.await(
          game: ally,
          have: ally_have,
          message_id: group_invited.message_id,
          decode: group_invited.decode,
        )
      group_bot.accept(game: ally, invite_id: invited.invite_id)
      // The sweeper's frames up to its group are part of its entry, so none that places a
      // unit is lost.
      let #(joined, have) =
        game_client.read_until(game:, have:, found: fn(frames) {
          list.any(frames, fn(frame) {
            frame.message_id == group_join.message_id
          })
        })
      #(
        list.append(frames, joined),
        have,
        Some(#(
          ally,
          spell_sweep.Mate(
            unit_id: game_client.unit_create_player_in(frames: ally_entry).unit_id,
            character_id: ally_character,
            read: fn(have) {
              game_wire_support.read_settled(time:, game: ally, have:)
            },
            have: ally_have,
          ),
        )),
      )
    }
  }
  let expected = expectations(class_id:, faction_id:)
  let creature = game_wire_support.the_target_at_slot_0(frames:).unit_id
  let passes = case tiers {
    True -> tier_passes(tables:, expected:)
    False -> []
  }
  let swept =
    spell_sweep.sweep(
      seat: spell_sweep.Seat(
        game:,
        entry: frames,
        creature:,
        character_id: character,
        read: fn(have) { game_wire_support.read_settled(time:, game:, have:) },
        advance: fn(ms) { driven_time.advance(time:, ms:) },
        crashes: fn() { crash.lines(watch:) },
        mate: case mate {
          Some(#(_, found)) -> Some(found)
          None -> None
        },
      ),
      have:,
      abilities: expected,
      passes:,
    )
  crash.stop(watch:)
  game_client.close(game:)
  case mate {
    Some(#(ally, _)) -> game_client.close(game: ally)
    None -> Nil
  }
  login_support.stop(started)
  ClassRun(
    class_id:,
    faction_id:,
    slots: spell_sweep.bag_slots(entry: frames),
    expected:,
    sweep: swept,
  )
}

/// The tier rows of the class's abilities in the passes they are bought in. A tier that costs
/// more than all the points is a swept ability that cannot be bought, and stops the run.
fn tier_passes(
  tables tables: table_store.Tables,
  expected expected: List(Expected),
) -> List(List(#(tier_pass.Item, Expected))) {
  let tiers = spell_tier.tiers(tables:)
  let bases =
    tier_pass.bought_bases(
      tiers:,
      bases: list.map(expected, fn(row) { Spell4BaseId(row.spell4_base_id) }),
    )
  let items = tier_pass.items_of(tiers:, bases:, level:)
  let tier_pass.Passes(passes:, unreachable:) =
    tier_pass.plan(items:, points: ability_points.total(tables:, level:))
  assert unreachable == []
    as "every tier of a swept ability can be bought within the ability points"
  let assert Ok(rows) =
    expect.of_tiers(
      tables:,
      tier_ones: expected,
      tiers: list.map(items, fn(item) {
        #(item.base.value, item.tier, item.spell4_id.value)
      }),
    )
    as "every tier row has a Spell4 row of its ability"
  let by_id =
    list.zip(items, rows)
    |> list.map(fn(entry) { #({ entry.0 }.spell4_id.value, entry.1) })
    |> dict.from_list
  list.map(passes, fn(pass) {
    list.map(pass, fn(item) {
      let assert Ok(row) = dict.get(by_id, item.spell4_id.value)
        as "each item has its expectation"
      #(item, row)
    })
  })
}

/// The six classes' sweeps at the faction and stand, one after another.
fn six_classes(
  faction_id faction_id: Int,
  tiers tiers: Bool,
  stand stand: Stand,
) -> List(ClassRun) {
  // A run that tests share would take the name and salt of the dice from the first test to
  // ask: the sweep's answers are held to a baseline and must not depend on either. The name
  // is not chosen from any line's answer, and the tier-1 presses of every run use it.
  fixed_seed.under(name: "spell sweep run", run: fn() {
    list.map(gate.classes, fn(class_id) {
      run_class(class_id:, faction_id:, tiers:, stand:)
    })
  })
}

/// The six classes' sweeps at the faction, each ability pressed at tier 1, made once for the
/// run.
pub fn run_of(faction_id faction_id: Int) -> List(ClassRun) {
  database_support.once("spell_sweep_run_" <> int.to_string(faction_id), fn() {
    six_classes(faction_id:, tiers: False, stand: Far)
  })
}

/// The six classes' sweeps at the faction, stood near, with the tiers 2 to 9 bought and
/// pressed after the tier-1 presses, and how long they took on the real clock, in
/// milliseconds: the run is made once, so the time is that run's, however many tests read it.
pub fn tiered_run_of(faction_id faction_id: Int) -> #(List(ClassRun), Int) {
  database_support.once(
    "spell_sweep_tiered_run_" <> int.to_string(faction_id),
    fn() {
      spell_sweep.timed(fn() {
        six_classes(faction_id:, tiers: True, stand: Near)
      })
    },
  )
}

/// The same sweeps stood far, where an area that does not reach the creature has a reason
/// (`why_no_target`). One nightly test reads it, so it is made by that test and not kept. It
/// runs beside other tests, so a row's crash lines may be another test's: read the answers and
/// the scenes alone.
pub fn far_tiered_run_of(faction_id faction_id: Int) -> List(ClassRun) {
  six_classes(faction_id:, tiers: True, stand: Far)
}

/// The run as the gate reads it: the classes it seated, a line for each ability and what each
/// line's spell has to reach.
pub fn gate_run(runs runs: List(ClassRun)) -> gate.Run {
  let plan = plan.of_tables(client_tables.shared())
  let lines =
    list.flat_map(runs, fn(run) {
      spell_sweep.lines(rows: run.sweep.rows, planned: planned_in(plan:))
    })
  gate.Run(
    seated: list.map(runs, fn(run) { run.class_id }),
    lines:,
    expected: expected_of(lines:),
  )
}

/// What each line's spell has to reach, from the client's tables. A row they lack stops the
/// run and names it.
pub fn expected_of(
  lines lines: List(gate.Line),
) -> dict.Dict(Int, must_reach.CalledFor) {
  case
    must_reach.of_spells(
      tables: client_tables.shared(),
      spell4_ids: list.map(lines, fn(line) { line.spell4_id }),
    )
  {
    Ok(expected) -> expected
    Error(failure) -> panic as must_reach.describe(failure:)
  }
}

fn planned_in(plan plan: plan.Plan) -> fn(spell_sweep.Row) -> Bool {
  fn(row: spell_sweep.Row) {
    plan.is_planned(plan:, row: row.expected, tier: row.tier)
  }
}

/// What fails the part: the gate's failures against the baseline, each flagged row (a crash, a
/// refusal of a planned ability its raw rows do not explain, an answer of an ability the plans
/// leave out that is not the refusal as an unknown spell), each row the plans neither hold nor
/// list, and each class whose node wrote error lines while the bot played the character again and
/// saved a tier pass (they belong to no ability's row).
pub fn part_failures(
  baseline baseline: List(gate.Line),
  runs runs: List(ClassRun),
) -> List(String) {
  let plan = plan.of_tables(client_tables.shared())
  let rows = list.flat_map(runs, fn(run) { run.sweep.rows })
  list.flatten([
    gate.compare(baseline:, run: gate_run(runs:)).failures,
    flag_lines(rows:),
    list.filter_map(rows, fn(row) {
      case plan.status(plan:, row: row.expected, tier: row.tier) {
        plan.Unlisted ->
          Ok(row_name(row) <> "the plans neither hold it nor list it unplanned")
        _ -> Error(Nil)
      }
    }),
    list.filter_map(runs, fn(run) {
      case run.sweep.outside {
        [] -> Error(Nil)
        lines ->
          Ok(
            "class "
            <> int.to_string(run.class_id)
            <> ": error lines written while the bot played again and saved a tier pass: "
            <> string.join(lines, " | "),
          )
      }
    }),
  ])
}

/// Each flag of the rows (`spell_sweep.flags`) as a line that names its row.
pub fn flag_lines(rows rows: List(spell_sweep.Row)) -> List(String) {
  let plan = plan.of_tables(client_tables.shared())
  list.map(spell_sweep.flags(rows:, planned: planned_in(plan:)), fn(flagged) {
    row_name(flagged.0) <> flag.describe(flag: flagged.1)
  })
}

fn row_name(row: spell_sweep.Row) -> String {
  "class "
  <> int.to_string(row.expected.class_id)
  <> " spell "
  <> int.to_string(row.expected.spell4_id)
  <> " tier "
  <> int.to_string(row.tier)
  <> ": "
}

/// The creature of the ring the sweep presses at: the creature Creature2 73492 that stands at
/// the ring's slot 0 (`game_wire_support.the_target_at_slot_0`).
const ring_creature = 73_492

/// The creature of the ring's slot 1 (Creature2 73567; the slots hold 73492, 73567, 73492).
const ring_second_creature = 73_567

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
      health: 0,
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
