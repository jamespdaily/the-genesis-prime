//// What the objective creature placement (`genesis_prime/map/objective_spawn`) says of itself:
//// the lines the start logs, the refusals of placed rows by name, and the gaps it leaves.
////
////   Placed -> `report` -> log lines; `labelled` -> refusals; `gaps` -> the coverage measure

import genesis_prime/data/content/refusal.{type Refusal}
import genesis_prime/data/gap
import genesis_prime/data/world/start_place
import genesis_prime/map/objective_spawn.{
  type Placed, type Skipped, type UnreadLink, CountOverIndexes,
  EveryReceiverHides, GoalCreatureStored, GroupCreatureStored,
  GroupNotCreatureList, NamesNoCreature, NoCreatureRow, NoMarkerRow,
  NoObjectiveAtIndex, NoObjectiveRow, NoQuestRow, NoSpawnsInWorld, NotStarted,
  TestGroup, TurretHasNoKind,
}
import genesis_prime/shared/quest/quest_row
import gleam/dict
import gleam/int
import gleam/list
import gleam/string

/// The sentence for the log that says what a skipped pair lacked.
fn describe(noun noun: String, skipped skipped: Skipped) -> String {
  let objective = noun <> " " <> int.to_string(skipped.objective_id)
  case skipped.why {
    NoCreatureRow(creature_id:) ->
      objective
      <> " names Creature2 "
      <> int.to_string(creature_id)
      <> ", which the client's table has no row of"
    NamesNoCreature(group_id:) ->
      objective
      <> "'s TargetGroup "
      <> int.to_string(group_id)
      <> " lists no creature"
    NoMarkerRow(marker_id:) ->
      objective
      <> "'s marker "
      <> int.to_string(marker_id)
      <> " has no WorldLocation2 row"
    NoSpawnsInWorld(marker_id:, world_id:) ->
      objective
      <> "'s marker "
      <> int.to_string(marker_id)
      <> " is in World "
      <> int.to_string(world_id)
      <> case world_id == start_place.skyplot_world {
        True -> ", the Skyplot, where the server places no objective's creature"
        False -> ", where the server holds no stored spawn"
      }
    TurretHasNoKind(creature_id:) ->
      objective
      <> " names Creature2 "
      <> int.to_string(creature_id)
      <> ", a turret the server has no creature_kind row of"
    NotStarted(creature_id:, unit_type:) ->
      objective
      <> " names Creature2 "
      <> int.to_string(creature_id)
      <> ", which stands as unit type "
      <> int.to_string(unit_type)
      <> ", one the server does not start"
    GoalCreatureStored(creature_id:, stored_id:, world_id:) ->
      objective
      <> " names Creature2 "
      <> int.to_string(creature_id)
      <> ", which counts for the dungeon goal that Creature2 "
      <> int.to_string(stored_id)
      <> ", stored in World "
      <> int.to_string(world_id)
      <> ", counts for"
    GroupCreatureStored(creature_id:, stored_id:, world_id:) ->
      objective
      <> " names Creature2 "
      <> int.to_string(creature_id)
      <> ", which is not stood where its group's Creature2 "
      <> int.to_string(stored_id)
      <> " is stored in the marker's zone of World "
      <> int.to_string(world_id)
    CountOverIndexes(count:) ->
      objective
      <> " counts "
      <> int.to_string(count)
      <> " units, more than the "
      <> int.to_string(quest_row.mask_bits)
      <> " checklist indexes of a mask"
    GroupNotCreatureList(group_id:) ->
      objective
      <> "'s TargetGroup "
      <> int.to_string(group_id)
      <> " is no list of creatures"
    TestGroup(group_id:) ->
      objective
      <> "'s TargetGroup "
      <> int.to_string(group_id)
      <> " is the client's group of test and placeholder creatures"
    EveryReceiverHides(creature_ids:) ->
      "Quest2 "
      <> int.to_string(skipped.objective_id)
      <> ": every creature that receives it ("
      <> string.join(list.map(creature_ids, int.to_string), ", ")
      <> ") is hidden once it is achieved"
  }
}

/// The sentence for the log that says what a creature's link to an objective lacked.
fn describe_link(link link: UnreadLink) -> String {
  let from =
    "click link of Creature2 "
    <> int.to_string(link.creature_id)
    <> " to Quest2 "
    <> int.to_string(link.quest_id)
    <> " index "
    <> int.to_string(link.index)
  case link.why {
    NoQuestRow -> from <> ": the client's table has no row of the quest"
    NoObjectiveAtIndex -> from <> ": the quest has no objective at the index"
    NoObjectiveRow(objective_id:) ->
      from
      <> ": the quest names QuestObjective "
      <> int.to_string(objective_id)
      <> ", which the client's table has no row of"
  }
}

/// The lines the start logs of a placement: how many creatures it placed for the
/// kill objectives, then each kill pair it skipped, then the same for the click
/// objectives.
pub fn report(placed placed: Placed) -> List(String) {
  list.flatten([
    [
      "kill objectives: placed "
      <> int.to_string(list.length(placed.rows))
      <> " creatures with no stored spawn in their marker's world, skipped "
      <> int.to_string(list.length(placed.skipped))
      <> " pairs",
    ],
    list.map(placed.skipped, fn(skipped) {
      describe(noun: "kill objective", skipped:)
    }),
    [
      "click objectives: placed "
      <> int.to_string(list.length(placed.click_rows))
      <> " creatures with no stored spawn at their marker, skipped "
      <> int.to_string(list.length(placed.click_skipped))
      <> " pairs and "
      <> int.to_string(list.length(placed.unread_links))
      <> " links that name no objective",
    ],
    list.map(placed.click_skipped, fn(skipped) {
      describe(noun: "click objective", skipped:)
    }),
    list.map(placed.unread_links, fn(link) { describe_link(link:) }),
    [
      "talk, use, choice and receiver stands: placed "
      <> int.to_string(list.length(placed.stand_rows))
      <> " creatures with no stored spawn in their marker's world, skipped "
      <> int.to_string(list.length(placed.stand_skipped))
      <> " pairs",
    ],
    list.map(placed.stand_skipped, fn(skipped) {
      describe(
        noun: "talk, use or choice (QuestObjective) or receiver (Quest2) stand",
        skipped:,
      )
    }),
    [
      "checklist objectives: placed "
      <> int.to_string(list.length(placed.checklist_rows))
      <> " creatures with no stored spawn of their group, skipped "
      <> int.to_string(list.length(placed.checklist_skipped))
      <> " pairs",
    ],
    list.map(placed.checklist_skipped, fn(skipped) {
      describe(noun: "checklist objective", skipped:)
    }),
  ])
}

/// The selection's refusals with those of placed rows named as such: a refusal
/// of a row whose id is one this placement gave names the table
/// "kill objective placement" or "click target placement" and the creature, the
/// world and the id, since no database holds a placed row's id. The others are
/// kept. Pass only the selection's own refusals, whose numbered rows are the spawn
/// rows.
pub fn labelled(
  refusals refusals: List(Refusal),
  placed placed: Placed,
) -> List(Refusal) {
  let by_number =
    list.append(
      list.map(placed.rows, fn(row) {
        #(objective_spawn.number_of(row:), #("kill objective placement", row))
      }),
      list.map(placed.click_rows, fn(row) {
        #(objective_spawn.number_of(row:), #("click target placement", row))
      }),
    )
    |> list.append(
      list.map(placed.stand_rows, fn(row) {
        #(
          objective_spawn.number_of(row:),
          #("talk, use, choice and receiver placement", row),
        )
      }),
    )
    |> list.append(
      list.map(placed.checklist_rows, fn(row) {
        #(objective_spawn.number_of(row:), #("checklist unit placement", row))
      }),
    )
    |> dict.from_list
  list.map(refusals, fn(refused) {
    case refused.row {
      refusal.RowId(id:) ->
        case dict.get(by_number, id) {
          Ok(#(table, row)) ->
            refusal.Refusal(
              ..refused,
              table:,
              row: refusal.RowName(
                name: "Creature2 "
                <> int.to_string(row.creature_id)
                <> " placed in World "
                <> int.to_string(row.world_id)
                <> " as spawn id "
                <> int.to_string(id),
              ),
            )
          Error(Nil) -> refused
        }
      refusal.RowName(..) -> refused
    }
  })
}

/// What the placement leaves undone, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Objective creature placement",
      missing: "where a talk, use or choice step's creature stands outside the training world (World 3460): the client reads the step's circle as a marker only (records QuestObjective.worldLocationsIdIndicator, QuestObjective.type.3.marker, QuestObjective.type.12.marker and QuestObjective.type.23.marker), so the creature stands at the circle's centre, or on a ring at half the radius when several units stand there (a guess; 618 stands, 323 of them in worlds that hold no stored spawn), no retail record checks the places, and a choice step that no terminal names spreads the creatures of its group one to a circle in the circle's order, so a group's creatures past its last circle stand nowhere (50 objectives, 100 creatures)",
    ),
    gap.Entry(
      area: "Objective creature placement",
      missing: "the units of the checklist steps (types 14, 18 and 10 with a group) that name no circle: 47 type 14 objectives with a creature-list group and no stored spawn of it have no circle, and 9 more have circles only through their QuestDirection and no indicator circle of their own; nothing is placed for them",
    ),
    gap.Entry(
      area: "Objective creature placement",
      missing: "the units of checklist objectives 2889, 2901, 7207 and 7355, which count 40, 40, 500 and 99 units, more than the 32 checklist indexes of a mask: nothing is placed for them; only the done flag of 0x35f or a move of the quest by 0x35c would complete one, which the server does not do for them",
    ),
    gap.Entry(
      area: "Objective creature placement",
      missing: "the units of checklist objectives with a circle whose group or creature cannot be placed: the union groups of 8222, 10011 and 10076 and the creature-set (type 9) groups of 8895, 11515 and 11516 list no creature, so their units are only the stored spawns of the creature_set table's creatures; the groups of 5316 and 10392 have no row; the creatures of 1915 and 3673 have no Creature2 row; TargetGroup 1 of 16257 holds the client's test and placeholder creatures, and whether its real target is TargetGroup 8312 (Creature2 52465) is unknown; and 18310 and 18329 stand on the Skyplot, a plot's world",
    ),
    gap.Entry(
      area: "Objective creature placement",
      missing: "the units of checklist objectives that their stored spawns cannot finish: the stored units of 16144 and 16152 are in another world than their circle, and 14435 has 4 of its 5 units stored and neither a circle nor a QuestDirection; nothing is placed for them; and a stored unit counts towards a checklist's units even when its own visibility prerequisite hides it while the objective is open, so none is placed in its stead (how many this leaves short is unmeasured)",
    ),
    gap.Entry(
      area: "Objective creature placement",
      missing: "where the units a checklist short of stored units misses stand (21 units of 8 objectives): at the places of its QuestDirection that no stored unit is within the radius of or nearest to, or on its circle's ring where it has none, outside what stands there already, taken first from the creatures of its group with no stored unit (guesses); objective 18202 counts a unit only at its places (record QuestObjective.21294.places) and 3 of its 4 stored units stand 1 to 4 m outside their 1 m places, so with its 2 missing units stood it still falls short",
    ),
    gap.Entry(
      area: "Objective creature placement",
      missing: "whether a receiver is hidden at the turn-in is judged knowing only that the quest is achieved, so a visibility prerequisite that names another quest or anything else of the player hides nothing (a guess); the receivers of quests 5653, 5941, 5952, 6263, 6955 and 8967 all hide then, and what retail showed there is unknown: nothing else is stood",
    ),
    gap.Entry(
      area: "Objective creature placement",
      missing: "a click on a placed checklist unit whose creature has no activate spell and no quest link, so the client offers none and sends nothing: objectives 6540 and 14176 (type 14) wait for the action bar sets 320 (spell 36177) and 365 (spell 41003), which the server does not send (record ActionBarShortcutSet.quest_sets), and which spell or item of the client credits 7038, 16337, 16476 and 19132 (type 10) is unknown",
    ),
    gap.Entry(
      area: "Objective creature placement",
      missing: "the place of a kill objective's creature that has no stored spawn where another creature of its group is stored in the marker's top zone: the server stands none, so it is nowhere until its own place is known, except one unit of a creature that is all another objective has (about 450 creatures such objectives name, those their count would not reach included, 50 of them of Creature2 difficulty 12, counted over the place files, the migrations, the world database and the imported record)",
    ),
    gap.Entry(
      area: "Objective creature placement",
      missing: "where a checklist step's units stand: the client reads an objective's circle for display only (record QuestObjective.worldLocationsIdIndicator), so the 724 units of 165 objectives stand on their circle's ring, at half its radius and at most 50 m from its centre, the units of a group taking its creatures in turn and the count dealt to the circles one at a time (guesses); the cap also draws in the other units at a circle that stands checklist units. Objectives 9730 and 10099, which count a unit at a place of their QuestDirection (record QuestObjective.21294.places), stand theirs at those places instead: one unit at the centre of each of the seven places (WorldLocation2 52820 to 52826) for a count of five (a guess: which places stood a unit in retail is unknown)",
    ),
    gap.Entry(
      area: "Objective creature placement",
      missing: "the creatures of the 3 objectives the placement would stand on a plot by their marker: QuestObjective 13100 (10 Obstructive Fyrre Trees, Creature2 34356) and 13821 (6 Rootbrute Squatters, 36245) of Quest2 7115, and 18411 (the four reset buttons of the Corrupted Laboratory, 63434, 63436, 63437 and 63443) of Quest2 9585: the server does not know which plot has the quest or the building, so it places none of them",
    ),
    gap.Entry(
      area: "Objective creature placement",
      missing: "the receivers of the 744 quests whose receiver circle is in one of the 30 worlds that hold no stored spawn: no creature stands there, because the placement serves only a world that holds a stored spawn, and each is listed at the start (`NoSpawnsInWorld`)",
    ),
    gap.Entry(
      area: "Objective creature placement",
      missing: "the receivers of the 644 quests that a creature receives and that name no receiver circle (`WorldLocation2IdReceiver` 0): the client's tables hold no place for them",
    ),
    gap.Entry(
      area: "Objective creature placement",
      missing: "an alternate receiver circle (Quest2 `WorldLocation2IdAltReceiver00` to 02, 22 quests): the receiver stands only at the circle `WorldLocation2IdReceiver` names, in one world; the turn-in rule checks no circle, and whether retail put the receiver at the alternate circle too is unknown",
    ),
    gap.Entry(
      area: "Objective creature placement",
      missing: "which of the creatures that receive one quest stands at its receiver circle when no stored row of any of them is in the circle's world (77 quests, 36 of them placed and the other 41 in a world that holds no stored spawn): the client names them all and has no rule, so the one that receives the fewest quests stands, the lowest id on a tie (a guess, Quest2 10523's 74863 over 74861)",
    ),
    gap.Entry(
      area: "Objective creature placement",
      missing: "the ground under a receiver, step stand or checklist unit whose square has no area file in the client's index (38 stands in 27 squares, in worlds that hold no stored spawn, and 93 checklist units, all those of Worlds 790, 1064 and 1629): the extractor (`scripts/data/terrain_extract.py`) takes the squares each circle's disc reaches, the circle's radius plus 32 m (a guess), and the client holds no ground file there, so these read no ground: each stands at the circle's own height, which may be off the ground the client draws",
    ),
    gap.Entry(
      area: "Objective creature placement",
      missing: "the floor under a receiver inside a building: the height read is the terrain's only, so a receiver whose circle is more than the client's 2 m lift off the terrain stands at the circle's own height",
    ),
    gap.Entry(
      area: "Objective creature placement",
      missing: "Artemis Zin 74861 stands at the centre of receiver row 51743 (WorldLocation2), where the client's tables put the receivers of Quest2 10540 and 10541, at the same point as the stored Dorian Walker 73491; both factions see both creatures, and whether retail put them at one point is unknown",
    ),
    gap.Entry(
      area: "Objective creature placement",
      missing: "the ground under the ring of a marker whose centre is not on the ground (more than the client's 2 m lift off the ground read: an interior, a cave, a prop) or has no ground read: its creatures stand at the marker's height, which may be off the ground the client draws (270 of the 2,352 placed rows have no read at their place, 123 of them checklist units; of the 877 receiver and step stands outside World 3460, 106 have no read at their place, among them 2 in World 51, 4 in World 1061, 1 in World 1232 and 98 of the 323 in worlds that hold no stored spawn)",
    ),
    gap.Entry(
      area: "Objective creature placement",
      missing: "the least gap of 1 m between units of one creature (`least_gap`): the client has no rule, and retail has same-creature siblings within 1 m (260 of 15,671 stored rows, 5th percentile gap 1.7 m); a creature stands once for the receiver circles of one world that lie within one circle's radius of each other, at the smaller circle's centre, so the two circles of Creature2 26071 in World 1387 that are 0.016 m apart (WorldLocation2 19369 and 19614) stand it once, and no two placed rows of one creature in one world stand within 1 m; the ring widens for the most units of one creature only, and it outgrows its circle at the three radius-1 markers that stand a crowd: WorldLocation2 32779 and 38258 (8 checklist units of one creature, 1.31 m) and 33429 (16 checklist units of Creature2 41696, 2.56 m), so every creature on such a ring stands outside the circle",
    ),
    gap.Entry(
      area: "Objective creature placement",
      missing: "the ground at a ring slot that has no ground read (a hole cell, a chunk with no layer) or whose ground is farther from the marker's height than the ring's radius plus 2: the creature stands at the marker's height, which may be off the ground the client draws",
    ),
  ]
}
