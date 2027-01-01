//// The kill_objective content table (read by `genesis_prime/root/content/objective_set`)
//// and the load's check of its rows (`genesis_prime/character/quest/kill_objective`): the visible
//// scripted objectives whose text asks only to kill. Expected values come from these places.
//// - `QuestObjective.type.5`: a type 5 objective is done only by the server's 0x361, and
////   `0x140550c50` counts a unit of the objective's reward pane for an objective of any
////   type, so a row's pane is the list of creatures whose kill counts for it.
//// - A row must be a kill the server can see done: a visible (flag 0x8 clear), required
////   (flag 0x20 clear) type 5 objective that no creature links (`objective_link.is_linked`),
////   with a marker row, whose pane lists a creature of CreationTypeEnum 0 (the one the
////   server fights, `creation_type`), and that no spell effect or item names
////   (`Spell4Effects.effectType.42`, `0x140398cc0`).
//// - The fixture's rows (`table_rows -- QuestObjective 15996 7515 4849 1962 9659`,
////   `TargetGroup`, `Creature2`): 15996 (quest 3170, type 5, flags 3, pane 6336 that lists
////   Creature2 9635 of CreationTypeEnum 0, marker WorldLocation2 in World 22) is a kill;
////   7515 (quest 5101, flags 17, pane 7617 that lists Creature2 20041 of CreationTypeEnum 10)
////   has no creature the server fights; 4849 (quest 3769) is named by Spell4Effects 89873;
////   1962 (quest 1859) has no marker; 9659 (quest 6296, type 12) is linked by Creature2 27768.
//// - A row of the migration is a `server_choice`.
//// - Faction2Relationship 952, 726 and 711 (377, 219 and 200 to 165, level 10, the parent of
////   the Exile faction 167 and the Dominion faction 166), 771 (171 to 167, level 10) and 685
////   (166 to 171, level 0): a creature of faction 377, 219 or 200 is Friendly to both
////   player factions, one of faction 171 is Friendly to Exile and Hostile to Dominion. The
////   client lets a player attack a unit that is not Friendly (`0x1403ad540`).
//// - "I Shall Call Her..." (the fixture's big_mama and quest_buttons topics): quests 7668 and
////   8058 end in objectives 14232 and 14583 (type 5, count 10, flags 3, pane TargetGroup
////   12709, a type 11 group over 12708, which lists Creature2 37962, and 12715, itself a
////   type 11 group over 12719, which alone lists 62182). Spell4Effects 166924 and 166943
////   advance them from Spell4 66449 on its caster, and no row of the gun's spells starts it.
////   That a kill counts with or without the gun is bezgelor's rule, as the client holds
////   none.

import genesis_prime/character/quest/arrival_objective
import genesis_prime/character/quest/click_objective
import genesis_prime/character/quest/held_objective
import genesis_prime/character/quest/kill_objective
import genesis_prime/character/quest/objective
import genesis_prime/character/quest/place_objective
import genesis_prime/character/quest/quest_log
import genesis_prime/data/content/refusal.{RowId}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  Creature2DifficultyId, Creature2Id, Faction2Id, QuestObjectiveId, UnitRaceId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2
import genesis_prime/data/table/quest_objective
import genesis_prime/data/world/target_group
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/quest/objective_event
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/quest/quest_view
import genesis_prime/shared/unit/faction_level
import gleam/int
import gleam/list
import gleam/set
import gleam/string
import support/client_tables
import support/content_support
import support/database_support
import support/exo_lab_support
import support/fixture_tables
import support/planted_table.{type Cell, Integer}
import support/quest_support
import tools/owned_test
import unitest

/// The objective of quest 3170 the fixture holds as a kill: a visible, required, marked,
/// unlinked type 5 whose pane lists one creature the server fights.
const blood_for_blood = 15_996

/// The objectives the migrations and the place files list.
const kill_ids = [
  8010, 8249, 8281, 8537, 8866, 8867, 9252, 9382, 9474, 9516, 9902, 9969, 10_055,
  10_075, 10_114, 13_670, 13_899, 14_232, 14_583, 14_676, 14_681, 15_996,
]

/// What a row of the table does to the load.
type Outcome {
  Accepted
  Refused(saying: String)
  /// Refused for this rule and no other.
  RefusedFor(rule: String)
}

/// A row to check: the QuestObjective cells edited first (id, column, value), the objective
/// named, what the load does with it and why.
type Case {
  Case(
    why: String,
    edits: List(#(Int, String, Int)),
    objective: Int,
    outcome: Outcome,
  )
}

pub fn the_kill_table_refuses_a_row_that_is_not_a_fightable_visible_required_unlinked_type_5_with_a_pane_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(cases(), fn(row) {
    use tables <- quest_support.with_objectives(edits: row.edits)
    let selected = kill_objective.select(ids: [row.objective], tables:)
    case row.outcome {
      RefusedFor(rule:) -> {
        let assert Error([refusal]) = selected
          as { row.why <> ": one refusal for the objective" }
        assert refusal.rule == rule as row.why
      }
      Accepted -> {
        assert selected == Ok(set.from_list([row.objective]))
          as { row.why <> ": the load takes the row" }
      }
      Refused(saying:) -> {
        let assert Error([refusal]) = selected
          as { row.why <> ": one refusal for the objective" }
        assert refusal.row == RowId(row.objective)
        assert string.contains(refusal.rule, saying)
          as {
            row.why
            <> ": the rule says "
            <> saying
            <> "; it said "
            <> refusal.rule
          }
      }
    }
  })
}

fn cases() -> List(Case) {
  [
    Case(
      why: "quest 3170's objective 15996 is a kill of the creature of pane 6336",
      edits: [],
      objective: blood_for_blood,
      outcome: Accepted,
    ),
    Case(
      why: "a type 2 row is not a scripted objective",
      edits: [#(blood_for_blood, "type", 2)],
      objective: blood_for_blood,
      outcome: Refused("not 5 (a scripted objective)"),
    ),
    Case(
      why: "flag 0x8 hides it",
      edits: [#(blood_for_blood, "flags", 3 + 8)],
      objective: blood_for_blood,
      outcome: Refused("flag 0x8 hides it"),
    ),
    Case(
      why: "flag 0x20 makes it optional",
      edits: [#(blood_for_blood, "flags", 3 + 0x20)],
      objective: blood_for_blood,
      outcome: Refused("flag 0x20 makes it optional"),
    ),
    Case(
      why: "Creature2 27768 links objective 9659, made a kill with a pane",
      edits: [
        #(9659, "type", 5),
        #(9659, "flags", 0),
        #(9659, "worldLocationsIdIndicator00", 21_383),
        #(9659, "targetGroupIdRewardPane", 6336),
      ],
      objective: 9659,
      outcome: Refused("a creature links it"),
    ),
    Case(
      why: "objective 1962 of quest 1859 has no marker: a goal with none is taken for its pane",
      edits: [#(1962, "targetGroupIdRewardPane", 6336)],
      objective: 1962,
      outcome: Accepted,
    ),
    Case(
      why: "objective 1962 with no marker and no pane is refused for its pane alone",
      edits: [],
      objective: 1962,
      outcome: RefusedFor(
        "in Quest2 1859: QuestObjective 1962 has no reward pane, so no unit is the one to kill",
      ),
    ),
    Case(
      why: "pane 0 names no unit",
      edits: [#(blood_for_blood, "targetGroupIdRewardPane", 0)],
      objective: blood_for_blood,
      outcome: Refused("has no reward pane"),
    ),
    Case(
      why: "a pane the TargetGroup table has no row for lists no creature",
      edits: [#(blood_for_blood, "targetGroupIdRewardPane", 4_000_000)],
      objective: blood_for_blood,
      outcome: Refused("lists no creature"),
    ),
    Case(
      why: "objective 7515's pane creature 20041 is CreationTypeEnum 10, a static object",
      edits: [],
      objective: 7515,
      outcome: Refused("no creature of creation type 0"),
    ),
    Case(
      why: "Spell4Effects 89873 names objective 4849, given the kill's pane",
      edits: [#(4849, "targetGroupIdRewardPane", 6336)],
      objective: 4849,
      outcome: Refused("a spell effect or an item names it"),
    ),
    Case(
      why: "the QuestObjective table has no row 4000000",
      edits: [],
      objective: 4_000_000,
      outcome: Refused("QuestObjective table has no row"),
    ),
  ]
}

pub fn every_row_of_the_kill_table_is_a_kill_script_with_a_pane_a_fightable_creature_and_a_placeable_marker_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let database =
    database_support.new_database_with_places(on: database_support.shared())
  let rows =
    content_support.objective_ids_in(database:, table: kill_objective.table)
  assert set.to_list(rows) |> list.sort(int.compare) == kill_ids
    as "the migrations and places list the kills whose creatures start in their marker's world"
  let scripts = objective.ScriptRows(..objective.no_rows(), kills: rows)
  let arrivals = content_support.objective_ids(table: arrival_objective.table)
  let levels = faction_level.build(tables:)
  let stored = content_support.stored_spawns(database:)
  // The two goals of "I Shall Call Her..." have their markers in World 1061, where only the
  // world database stands a creature of their pane (`world_data_counts_test` holds them).
  let stood_by_the_world_database = [14_232, 14_583]
  // Worlds 22, 51 and 870 hold their stands from the world database's import, which this
  // database does not have (`world_data_counts_test` holds them).
  let is_a_target = fn(stand: spawn.Row, pane) {
    list.contains(pane, stand.creature_id)
    && list.any(
      [faction_level.exile_faction, faction_level.dominion_faction],
      fn(player) {
        faction_level.attackable_by(levels:, player:, unit: stand.faction_id)
      },
    )
  }
  let stands_in = fn(world, pane) {
    list.contains([22, 51, 870], world)
    || list.any(stored, fn(stand) {
      stand.world_id == world && is_a_target(stand, pane)
    })
  }
  let stands_somewhere = fn(pane) {
    list.any(stored, fn(stand) { is_a_target(stand, pane) })
  }
  let wrong =
    list.filter_map(quest2.all(tables), fn(row) {
      let assert Ok(quest) = quest_row.quest_of(tables:, id: row.id)
        as "the Quest2 row's objectives are rows of the table"
      Ok(
        list.index_map(quest.objectives, fn(listed, index) {
          #(quest, index, listed)
        })
        |> list.filter(fn(place) {
          set.contains(rows, { place.2 }.objective_id)
        })
        |> list.filter_map(fn(place) {
          let #(quest, index, listed) = place
          let pane =
            target_group.listed_creatures(tables:, group: listed.reward_pane)
          let fights =
            list.any(pane, fn(creature) {
              case creature2.get(tables, Creature2Id(creature)) {
                Ok(creature) -> creature.creation_type_enum == 0
                Error(Nil) -> False
              }
            })
          let assert Ok(row) =
            quest_objective.get(
              tables:,
              id: QuestObjectiveId(listed.objective_id),
            )
            as "the objective's row"
          let worlds =
            place_objective.markers(tables:, objective: row)
            |> list.map(fn(marker) { marker.world_id })
          let script =
            objective.script_of(
              tables:,
              quest_id: quest.id,
              index:,
              objective: listed,
              arrival_objectives: arrivals,
              scripts:,
            )
          // A goal with no marker has no creature placed for it, so a stored one stands,
          // or its quest stays open for ever.
          let stands = case worlds {
            [] -> stands_somewhere(pane)
            [_, ..] ->
              list.contains(stood_by_the_world_database, listed.objective_id)
              || list.all(worlds, stands_in(_, pane))
          }
          case
            script == objective.KillScript && pane != [] && fights && stands
          {
            True -> Error(Nil)
            False -> Ok(listed.objective_id)
          }
        }),
      )
    })
    |> list.flatten
  assert wrong == []
    as "each row is the kill script, its pane lists a creature of CreationTypeEnum 0, and a stand of the pane a player can attack is in each marker's world, or, with no marker, in some world"
  assert kill_objective.select(ids: kill_ids, tables:) == Ok(rows)
    as "the load takes every row over the client's own tables"
}

pub fn no_objective_is_in_two_content_tables_and_none_is_held_test() -> Nil {
  use <- owned_test.run(60_000)
  let database =
    database_support.new_database_with_places(on: database_support.shared())
  let kills =
    content_support.objective_ids_in(database:, table: kill_objective.table)
  let arrivals = content_support.objective_ids(table: arrival_objective.table)
  let clicks = content_support.objective_ids(table: click_objective.table)
  let held = content_support.objective_ids(table: held_objective.table)
  assert set.intersection(kills, arrivals) == set.new()
    as "a row is a kill or an arrival, never both"
  assert set.intersection(clicks, arrivals) == set.new()
    as "a row is a click or an arrival, never both"
  assert set.intersection(clicks, kills) == set.new()
    as "a row is a click or a kill, never both: a pane creature's kill and activation would count for one objective"
  assert set.intersection(kills, held) == set.new()
    as "a held objective stays open whatever its kind, so it is never a kill row: a quest that works today must still complete"
  assert set.intersection(clicks, held) == set.new()
    as "a held objective stays open whatever its kind, so it is never a click row: a quest that works today must still complete"
}

pub fn kevos_goal_waits_for_his_death_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let database =
    database_support.new_database_with_places(on: database_support.shared())
  let scripts = exo_lab_support.scripts(database:, tables:)
  // Quest 7376's and 7377's objectives: find her (13896, 13669), catch up (13897, 13898),
  // defeat Kevo (13899, 13670) and learn the Cube's fate, in that order.
  list.each([7376, 7377], fn(quest_id) {
    let name = "Quest2 " <> int.to_string(quest_id)
    let settle = fn(log, location) {
      exo_lab_support.settled(log:, tables:, scripts:, location:).log
    }
    let killed = fn(log, creature) {
      after_kill(log:, tables:, scripts:, creature:)
    }
    let kevo_done = fn(log) {
      exo_lab_support.done(log:, tables:, quest_id:, index: 2)
    }
    let found =
      settle(
        quest_support.logged(tables:, quest_id:, done: []),
        exo_lab_support.hall,
      )
    assert !kevo_done(killed(found, 36_265))
      as { name <> ": a kill before the second place counts nothing" }
    let caught_up = settle(found, exo_lab_support.north_room)
    assert exo_lab_support.open(log: caught_up, tables:, quest_id:, index: 2)
      && !kevo_done(caught_up)
      as { name <> ": open and not done after the two places" }
    assert !kevo_done(killed(caught_up, 35_925))
      as { name <> ": not done by the kill of another creature" }
    assert kevo_done(killed(caught_up, 36_265))
      as { name <> ": done by Kevo's kill" }
  })
}

/// Why a kill row stays on the stand-in, and what the client's tables show of it.
type Stays {
  /// Its marker is in a world the server holds no stored spawn for, so no creature of its
  /// pane can stand there (`objective_spawn.place` skips it).
  NoSpawnsInWorld(world: Int)
  /// Every creature of its pane is Friendly to both player factions, so the load leaves it
  /// out (`spawn.select`) and no player can fight one; `world_data_counts_test` holds the
  /// check against the whole world database.
  NothingStarts
  /// Its reward pane is 0: no unit is the one to kill.
  NoPane
  /// Its pane lists no creature of creation type 0.
  StaticPane
  /// Its text adds a condition the server does not check.
  Condition(text: String)
}

/// A kill row the table leaves on the stand-in: the objective, its quest and index, why.
type Stay {
  Stay(objective: Int, quest: Int, index: Int, why: Stays)
}

pub fn the_kill_rows_left_on_the_stand_in_are_listed_with_their_reasons_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let database =
    database_support.new_database_with_places(on: database_support.shared())
  let rows =
    content_support.objective_ids_in(database:, table: kill_objective.table)
  let arrivals = content_support.objective_ids(table: arrival_objective.table)
  let scripts = objective.ScriptRows(..objective.no_rows(), kills: rows)
  // The worlds the server holds stored spawns for are 22, 51, 426, 870, 990, 1061, 1387
  // and 1421.
  let stays = [
    Stay(4282, 3295, 0, NothingStarts),
    Stay(7272, 5074, 0, NothingStarts),
    Stay(7491, 5074, 1, NothingStarts),
    Stay(7492, 5074, 2, NothingStarts),
    Stay(9722, 6283, 1, NoSpawnsInWorld(1463)),
    Stay(10_080, 6506, 1, NoSpawnsInWorld(1463)),
    Stay(17_729, 9268, 0, NoSpawnsInWorld(1462)),
    Stay(17_788, 9305, 0, NoSpawnsInWorld(1462)),
    Stay(19_091, 10_013, 0, NoSpawnsInWorld(3040)),
    Stay(
      4299,
      3297,
      1,
      Condition("until you find the one that swallowed a creature"),
    ),
    Stay(8304, 5600, 0, Condition("while a Game Huntress watches")),
    Stay(15_914, 8860, 0, Condition("while an Aurin Hunter watches")),
    Stay(12_588, 6892, 0, Condition("withstand their Pincer Flurry attacks")),
    Stay(13_943, 7657, 1, Condition("zapping security leaks, a tool")),
    Stay(17_733, 9267, 0, Condition("Enrage and kill, a mechanic")),
    Stay(
      17_793,
      9308,
      0,
      Condition("Insult them before killing, an emote first"),
    ),
    Stay(17_801, 9313, 0, Condition("Taunt and kill, a taunt first")),
    Stay(8282, 5536, 0, NoPane),
    Stay(8538, 5723, 0, NoPane),
    Stay(7515, 5101, 1, StaticPane),
  ]
  assert set.size(rows) + list.length(stays) == 42
    as "the sizing found 37 kill rows with a marker, Crimson Isle's boss (8249) is one more, Kevo's two goals with no marker two more and the two goals of \"I Shall Call Her...\" two more: each is in the table or left on the stand-in"
  let wrong =
    list.filter_map(stays, fn(stay) {
      let assert Ok(quest) = quest_row.quest_of(tables:, id: stay.quest)
        as "the quest's rows are in the tables"
      let assert Ok(listed) =
        list.drop(quest.objectives, stay.index) |> list.first
        as "the quest has the objective at its index"
      let assert Ok(row) =
        quest_objective.get(tables:, id: QuestObjectiveId(stay.objective))
        as "the objective's row"
      let worlds =
        place_objective.markers(tables:, objective: row)
        |> list.map(fn(marker) { marker.world_id })
      let script =
        objective.script_of(
          tables:,
          quest_id: quest.id,
          index: stay.index,
          objective: listed,
          arrival_objectives: arrivals,
          scripts:,
        )
      let reason_holds = case stay.why {
        NoSpawnsInWorld(world:) ->
          worlds != []
          && list.all(worlds, fn(marker_world) { marker_world == world })
          && !list.contains([22, 51, 870], world)
        NothingStarts -> friendly_to_both(tables:, pane: listed.reward_pane)
        NoPane -> listed.reward_pane == 0
        StaticPane ->
          kill_objective.select(ids: [stay.objective], tables:)
          != Ok(set.from_list([stay.objective]))
        Condition(_) -> True
      }
      case
        listed.objective_id == stay.objective
        && script == objective.StandInOnAccept
        && reason_holds
        && !set.contains(rows, stay.objective)
      {
        True -> Error(Nil)
        False -> Ok(stay.objective)
      }
    })
  assert wrong == []
    as "each listed row is the stand-in on accept, outside the kill table, and its reason holds in the client's tables"
}

/// Whether the pane lists a creature and every one is Friendly to the Exile and to the
/// Dominion faction (level 8 to 10, `0x140787830`), which no player can attack (`0x1403ad540`).
fn friendly_to_both(tables tables: table_store.Tables, pane pane: Int) -> Bool {
  let creatures = target_group.listed_creatures(tables:, group: pane)
  let levels = faction_level.build(tables:)
  creatures != []
  && list.all(creatures, fn(creature) {
    let assert Ok(row) = creature2.get(tables, Creature2Id(creature))
      as "the pane's creature is in the client's table"
    faction_level.friendly_to(
      levels:,
      player: faction_level.exile_faction,
      unit: row.faction_id,
    )
    && faction_level.friendly_to(
      levels:,
      player: faction_level.dominion_faction,
      unit: row.faction_id,
    )
  })
}

pub fn the_rows_left_for_friendly_creatures_have_panes_friendly_to_both_factions_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let pane_of = fn(objective_id) {
    let assert Ok(row) =
      quest_objective.get(tables:, id: QuestObjectiveId(objective_id))
      as "the objective is in the fixture"
    row.target_group_id_reward_pane
  }
  list.each(
    [
      #(4282, [10_125, 10_150], "quest 3295's pane of factions 377 and 200"),
      #(7272, [19_965], "quest 5074's first pane, faction 219"),
      #(7491, [21_524], "quest 5074's second pane, faction 219"),
      #(7492, [21_525], "quest 5074's third pane, faction 219"),
    ],
    fn(row) {
      let #(objective_id, creatures, why) = row
      assert target_group.listed_creatures(
          tables:,
          group: pane_of(objective_id),
        )
        == creatures
        as { why <> ": the pane lists these creatures" }
      assert friendly_to_both(tables:, pane: pane_of(objective_id))
        as { why <> ": each is Friendly to both player factions" }
    },
  )
  // The check can fail: objective 9252's creature (33767, faction 171) is Friendly to Exile and
  // Hostile to Dominion, so its pane is not Friendly to both, and the load takes the row.
  assert spawn.faction_levels(tables:, faction: 171) == #(10, 0)
    as "faction 171 is level 10 to Exile (Faction2Relationship 771) and 0 to Dominion (685)"
  assert !friendly_to_both(tables:, pane: pane_of(9252))
    as "a pane with a creature Hostile to one faction is not Friendly to both"
}

pub fn a_pane_with_one_fightable_creature_among_static_ones_is_a_kill_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest 3295's objective 4282 has pane creatures 10125 and 10150, both CreationTypeEnum 0.
  // A static object (type 10) in place of one of them leaves the other, which the server
  // fights; in place of both it leaves none. Edited rows: no client row mixes the two kinds.
  let static_object = Integer(10)
  fixture_tables.changed(
    table: "Creature2",
    id: 10_150,
    with: [#("CreationTypeEnum", static_object)],
    body: fn(tables) {
      assert kill_objective.select(ids: [4282], tables:)
        == Ok(set.from_list([4282]))
        as "one fightable creature among the pane's is enough"
    },
  )
  let assert Ok(rows) =
    fixture_tables.change(
      rows: fixture_tables.rows(),
      table: "Creature2",
      id: 10_150,
      with: [#("CreationTypeEnum", static_object)],
    )
  let assert Ok(rows) =
    fixture_tables.change(rows:, table: "Creature2", id: 10_125, with: [
      #("CreationTypeEnum", static_object),
    ])
  fixture_tables.on_rows(rows:, reaching: [], body: fn(tables) {
    let assert Error([refusal]) = kill_objective.select(ids: [4282], tables:)
      as "no fightable creature in the pane is one refusal"
    assert string.contains(refusal.rule, "no creature of creation type 0")
  })
}

/// The log after the player's kill of a creature of this Creature2 row. The unit's faction,
/// race and difficulty are Kevo's, which a pane of creature ids does not read.
fn after_kill(
  log log: quest_log.QuestLog,
  tables tables: table_store.Tables,
  scripts scripts: objective.ScriptRows,
  creature creature: Int,
) -> quest_log.QuestLog {
  objective.advance(
    log:,
    tables:,
    event: objective_event.Killed(
      target: target_group.Unit(
        creature_id: Creature2Id(creature),
        faction_id: Faction2Id(1064),
        unit_race_id: UnitRaceId(76),
        set_id: 0,
      ),
      checklist_index: -1,
      difficulty: Creature2DifficultyId(5),
      hostile: True,
    ),
    reused: set.new(),
    scripts:,
    now_ms: 0,
  ).log
}

/// The place of the kill goal among the five goals of quests 7668 and 8058.
const big_mama_index = 4

/// The kill rows the migrations hold, as the server's rules read them.
fn migrated_kills() -> objective.ScriptRows {
  objective.ScriptRows(
    ..objective.no_rows(),
    kills: content_support.objective_ids(table: kill_objective.table),
  )
}

/// The count of the quest's kill goal in the log.
fn big_mama_count(
  log log: quest_log.QuestLog,
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
) -> Int {
  quest_view.objective_progress(
    view: quest_log.view(log:),
    quest: quest_view.quest_of(tables:, quest_id:),
    index: big_mama_index,
  )
}

pub fn a_kill_counts_for_the_big_mama_goal_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let scripts = migrated_kills()
  // #(quest, a creature of the pane): 37962 is of group 12708, 62182 of the deeper 12719.
  list.each(
    [#(7668, 37_962), #(7668, 62_182), #(8058, 37_962), #(8058, 62_182)],
    fn(row) {
      let #(quest_id, creature) = row
      let name =
        "Quest2 "
        <> int.to_string(quest_id)
        <> ", Creature2 "
        <> int.to_string(creature)
      let ten = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]
      let #(log, counts) =
        list.fold(
          ten,
          #(quest_support.logged(tables:, quest_id:, done: [0, 1, 2, 3]), []),
          fn(so_far, _) {
            let log = after_kill(log: so_far.0, tables:, scripts:, creature:)
            #(log, [big_mama_count(log:, tables:, quest_id:), ..so_far.1])
          },
        )
      assert list.reverse(counts) == ten as { name <> ": each kill counts one" }
      assert exo_lab_support.done(
        log:,
        tables:,
        quest_id:,
        index: big_mama_index,
      )
        as { name <> ": the tenth finishes the goal" }
    },
  )
}

pub fn a_kill_before_the_gun_is_built_counts_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let scripts = migrated_kills()
  let counted = fn(quest_id, done) {
    quest_support.logged(tables:, quest_id:, done:)
    |> after_kill(tables:, scripts:, creature: 37_962)
    |> big_mama_count(tables:, quest_id:)
  }
  list.each([7668, 8058], fn(quest_id) {
    let name = "Quest2 " <> int.to_string(quest_id)
    list.each([0, 1, 2, 3], fn(still_open) {
      let done = list.filter([0, 1, 2, 3], fn(index) { index != still_open })
      assert counted(quest_id, done) == 0
        as {
          name
          <> ": with goal "
          <> int.to_string(still_open)
          <> " open the kill counts nothing (flags 3)"
        }
    })
    assert counted(quest_id, [0, 1, 2, 3]) == 1
      as { name <> ": with the four done the same kill counts" }
  })
}

pub fn a_kill_outside_the_pane_counts_nothing_for_big_mama_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let scripts = migrated_kills()
  // Creature2 26037, the scientist of quest 5895, is in no group of TargetGroup 12709.
  let outside = 26_037
  assert !list.contains(
    target_group.listed_creatures(tables:, group: 12_709),
    outside,
  )
    as "the pane does not list the creature"
  list.each([7668, 8058], fn(quest_id) {
    let name = "Quest2 " <> int.to_string(quest_id)
    let log = quest_support.logged(tables:, quest_id:, done: [0, 1, 2, 3])
    let counted = fn(creature) {
      after_kill(log:, tables:, scripts:, creature:)
      |> big_mama_count(tables:, quest_id:)
    }
    assert counted(outside) == 0
      as { name <> ": the kill outside the pane counts nothing" }
    assert counted(37_962) == 1 as { name <> ": a pane creature's kill counts" }
  })
}

/// A row to check over the fixture with these cells edited (table, id, cells), and whether
/// the load takes the objective as a kill.
type Named {
  Named(
    why: String,
    edits: List(#(String, Int, List(#(String, Cell)))),
    objective: Int,
    taken: Bool,
  )
}

pub fn the_kill_table_takes_a_named_goal_only_for_the_big_mama_spell_test() -> Nil {
  use <- owned_test.run(60_000)
  // 13938 (quest 7652, goal 1) has no reward pane: each of its rows gives it 12709, so the
  // naming rule alone refuses it.
  let with_a_pane = #("QuestObjective", 13_938, [
    #("targetGroupIdRewardPane", Integer(12_709)),
  ])
  list.each(
    [
      Named("14232 is advanced by Spell4 66449 alone", [], 14_232, True),
      Named("14583 is advanced by Spell4 66449 alone", [], 14_583, True),
      Named(
        "4849 is advanced by another spell, Spell4 24501 of Spell4Effects 89873",
        [
          #("QuestObjective", 4849, [
            #("targetGroupIdRewardPane", Integer(6336)),
          ]),
        ],
        4849,
        False,
      ),
      Named(
        "14232 is advanced by 66449 and, with row 89873 moved to it, by 24501",
        [
          #("Spell4Effects", 89_873, [
            #("dataBits00", Integer(7668)),
            #("dataBits01", Integer(4)),
          ]),
        ],
        14_232,
        False,
      ),
      Named(
        "14232 is advanced by 66449 and an item, Item2 14762, names it",
        [
          #("Item2", 14_762, [
            #("quest2IdActivationRequired", Integer(7668)),
            #("questObjectiveActivationRequired", Integer(4)),
          ]),
        ],
        14_232,
        False,
      ),
      Named(
        "13938's one row, 90480, has targetFlags 4, so no spell advances it on the caster",
        [with_a_pane],
        13_938,
        False,
      ),
      Named(
        "13938's row with targetFlags 2 is aimed at the primary target alone",
        [
          with_a_pane,
          #("Spell4Effects", 90_480, [#("targetFlags", Integer(2))]),
        ],
        13_938,
        False,
      ),
    ],
    fn(row) {
      use tables <- fixture_tables.changes(row.edits)
      let selected = kill_objective.select(ids: [row.objective], tables:)
      case row.taken {
        True -> {
          assert selected == Ok(set.from_list([row.objective])) as row.why
        }
        False -> {
          let assert Error([refusal]) = selected as row.why
          assert string.contains(
            refusal.rule,
            "a spell effect or an item names it",
          )
            as { row.why <> ": it said " <> refusal.rule }
        }
      }
    },
  )
}
