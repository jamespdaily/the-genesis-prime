//// What a talk to a creature, a use of one, a kill or a spell cast counts for the open
//// objectives of the player's quest log, and what the client is told of it. A rule: the
//// log and the event in, the log and the effects out.
////
//// ```
//// the log, the tables, an Event ─▶ advance ─▶ the log and the effects
//// the log, the tables ─▶ talk_targets, use_targets ─▶ whether a talk or a use counts
//// the log, the items, the zones, the place, the clock ─▶ settle ─▶ the log and the effects
//// the buttons held, the open cast objectives ─▶ button_changes ─▶ the removes and adds
//// the effects ─▶ frames ─▶ a 0x361 per progress, a 0x35c per state
//// ```
////
//// - An objective takes an event only while it is open (quest active, not done, reachable:
////   `0x1405510d0`, `0x140553790`), and every open objective that counts the event counts
////   once for it. Which objectives count an event is `counts` (`0x140550c50`).
//// - A checklist objective counts each unit once, by the bit of the unit's checklist index
////   (`0x140611680`). A use or a cast at a unit counts each unit once (`quest_log.used`;
////   the client keeps no per-unit record, `0x1405517a0`, so the once is the server's
////   choice), except an objective in `reused` (`objective_units.reused`).
//// - A type 10 objective whose data names a TargetGroup (`QuestObjective.type.10`) is a
////   checklist of the group's units, and a use or a kill of a unit of the group sets its bit
////   (`counts`; the client names no event for it, so which event counts is the server's
////   guess). A kill releases no unit and takes the index of the dead unit as the picture
////   shows it.
//// - A use that counts a unit new to an objective also releases it (`ReleaseUnit`); a
////   departures terminal (`departures.is_terminal`), the exit of a start zone
////   (`zone_exit.is_exit`), the starter of a Soldier event (`soldier_event.is_starter`),
////   at which the event runs after the press, and a creature that gives or receives a
////   quest none of whose objectives counts it (`stays_for_another_quest`) stay.
//// - A type 15 objective whose reward pane lists creatures (TargetGroup type 1) counts a
////   kill only once every one is dead, each recorded once (`group_member`,
////   `quest_log.kill_marked`); the client's needed value is 1 for count 1 (`0x140551840`).
//// - A type 5 objective (`QuestObjective.type.5`) that no creature links follows its
////   `Script` (`script_of`): a row of the kill table takes a kill and a row of the click
////   table a use, each by the reward pane alone (`ScriptRows.kills`, `ScriptRows.clicks`,
////   `counts`); a row of the tool table takes a press of its linked spell
////   (`shared/quest/tool_link`) at a unit of the group it counts, one count for each unit
////   (`counted_already`), or, with no such group, one count for each cast of it on the
////   caster, and holds that spell's button while it is open (`buttons`), as
////   does a row for a type 14 checklist, whose press sets the unit's bit; an
////   arrival one is done at its marker (`arrivals`), a named-action one by a cast that counts
////   for it (`objective_action`), and a stand-in on accept or with the quest
////   (`stand_in_scripts`, a server choice); a held one stays open.
//// - A hidden type 5 objective that has no marker and whose linking creatures stand nowhere
////   stands in with the quest, as an unlinked one does (`uncountable_hidden`, a temporary
////   guess: no creature can count it).
//// - A hidden required objective with no marker, reward pane or creature link that is a
////   checklist with no unit or a virtual item stands in with the quest too, as a temporary
////   guess (`names_nothing_to_count`).
//// - A touch of a creature counts only for a touch goal (`ScriptRows.touches`,
////   genesis_prime/unit/movement/touch), once for each spawn, and releases no unit; the
////   hidden goal behind a touch goal stands in with the quest (`follows_a_touch`).
//// - A type 12 objective whose data is 0 names no creature: a use of a creature that links
////   it counts, as for a type 5, and so does a use of a unit of its reward pane, as the
////   client counts it (`0x140550c50`).
//// - A type 22 objective with no marker counts the yes at the exit whose row names it
////   (`zone_exit.goal`), as no position decides it; one with a marker counts by position.
//// - A type 32 objective (a virtual item) that no creature links is done by a kill of a
////   creature of its reward pane where `ScriptRows.virtual_panes` holds it (`killed_in_pane`),
////   or by a press of one (a use that is not by an item) where `ScriptRows.virtual_presses`
////   holds it: a server choice either way, since the client counts no virtual item. A broken
////   primal crystal counts every fragment of its goal (`fragments`).
//// - A type 32 objective that creatures link counts the use of one, and a kill of one that
////   no press counts (`linked_kill_counts`).
//// - A type 11 objective (`QuestObjective.type.11`) is a cast of the spell in its data: the
////   client holds a button for it while it is open (a 0x176 shortcut of kind 2), and the
////   server counts one for each cast of the spell at its go (`buttons`, `button_changes`).
////   A cast at a unit counts only for a unit of the reward pane, and for any unit when the
////   objective names none (`0x140550c50`). The go is the moment a cast counts by a guess,
////   until a retail recording of quest 3915, 4832 or 7618 shows it.
//// - A type 37 objective (`QuestObjective.type.37`) holds the number of tradeskills the
////   character holds of those a trainer teaches (`tradeskill_book.trainable_count`), set by
////   `settle`; a learn counts nothing of its own, so a player that holds two already is done.
////   That is the server's choice. The nine achievements of type 37 are not earned, so such a
////   player is still offered the quest, which is complete at the accept (Prerequisite 22591).
//// - A type 35 or 36 objective (`QuestObjective.type.35`, `.type.36`) is counted as a type
////   11 one, with the same button, go and pane rule. The client has no rule of its own for
////   them, so each of these is a guess: that a cast counts at all, that a type 35 (use a
////   spell until a kill) and a type 36 (a hit) both count at the cast with no kill or hit
////   needed, and that a self-aimed spell counts with no target.
//// - A quest no creature receives (`communicator.completed_by_server`) is completed by the
////   server once it is Achieved: `CompleteByServer` follows the 0x35c that makes it
////   Achieved, and `server_completions` lists the quests a log already holds Achieved.

import genesis_prime/character/quest/collect_source
import genesis_prime/character/quest/communicator
import genesis_prime/character/quest/place_objective
import genesis_prime/character/quest/quest as quest_rules
import genesis_prime/character/quest/quest_log.{type QuestLog}
import genesis_prime/character/tradeskill/tradeskill_book
import genesis_prime/data/gap
import genesis_prime/data/kind/objective_kind
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/quest_spell_shortcut.{QuestSpellShortcut}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  type Creature2Id, type Item2Id, type PathSoldierActivateId, type Spell4Id,
  Creature2Id, Quest2Id, QuestObjectiveId, Spell4Id, TargetGroupId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/path_soldier_activate
import genesis_prime/data/table/quest2
import genesis_prime/data/table/quest_objective
import genesis_prime/data/table/spell4
import genesis_prime/data/table/tradeskill_schematic2
import genesis_prime/data/world/combatant
import genesis_prime/data/world/game_number.{type GameNumbers}
import genesis_prime/data/world/soldier_event
import genesis_prime/data/world/spawn_id.{type SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/data/world/target_group
import genesis_prime/data/world/touch_goal.{type TouchGoal, TouchGoal}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store.{
  type HeldItem, type HeldMaterial, type HeldTradeskill,
}
import genesis_prime/shared/creature/creature_quest
import genesis_prime/shared/player/departures
import genesis_prime/shared/player/zone_exit
import genesis_prime/shared/quest/objective_action
import genesis_prime/shared/quest/objective_event.{
  type Event, type SpawnedUnit, Cast, CastTarget, Killed, SpawnedUnit, TalkedTo,
  Touched, Used,
}
import genesis_prime/shared/quest/objective_link
import genesis_prime/shared/quest/place_count
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/quest/quest_view.{type QuestView}
import genesis_prime/shared/quest/tool_link
import genesis_prime/shared/quest/unit_standing
import genesis_prime/shared/spell/activate
import genesis_prime/shared/unit/unit_facts
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/set.{type Set}
import gleam/string

/// The QuestObjective flag that hides an objective from the player
/// (`QuestObjective.flags.8`); it does not change whether the objective is done.
const hidden_flag = 8

/// The state number of an Achieved quest in 0x035C.
const achieved_state = 2

/// The primal crystals of Farside (Creature2 38425, 38445 and 38446), each of which gives the
/// ten fragments of its goal when it breaks (goals of count 10; one fragment a crystal would
/// want five respawns of each). A value of bezgelor's (`@crystal_pieces` in
/// apps/bezgelor_world/lib/bezgelor_world/quest/objective_rules.ex at 3211739ae, read there
/// off a recording of the retail quest "Power Denied": the step is done as the crystal
/// bursts); the client's rows of the crystal and its harvest info name no number.
const primal_crystals = [38_425, 38_445, 38_446]

const fragments_of_a_crystal = 10

/// A spell button the client holds for an open cast objective.
pub type Button {
  Button(spell4_id: Spell4Id, objective_id: Int)
}

/// A change to the buttons the client holds.
pub type ButtonChange {
  Remove(button: Button)
  Add(button: Button)
}

/// 0x176 for a change to the buttons the client holds (`opcode.0x176`): the spell, kind 2
/// (an objective), the objective's id, and 1 to add or 0 to remove.
pub fn button_frame(change change: ButtonChange) -> Frame {
  let #(button, add) = case change {
    Add(button:) -> #(button, 1)
    Remove(button:) -> #(button, 0)
  }
  let body =
    bit_stream.must(
      QuestSpellShortcut(
        spell4_id: button.spell4_id.value,
        kind: 2,
        id: button.objective_id,
        add:,
      ),
      quest_spell_shortcut.encode,
    )
  Frame(message_id: quest_spell_shortcut.message_id, body:)
}

/// The buttons of the log's open objectives that a press of a spell does: each open objective
/// of type 11 whose data names a spell that has a Spell4 row (`QuestObjective.type.11.button`),
/// and each open goal of the tool table, the button of the spell it is linked to
/// (`tool_link.link_of`). The client refuses a press of a spell with no record (`0x14039b340`,
/// 22), so a button for one would be dead and is not given.
pub fn buttons(
  log log: QuestLog,
  tables tables: table_store.Tables,
  scripts scripts: ScriptRows,
) -> Set(Button) {
  list.flat_map(
    quest_view.active_ids(view: quest_log.view(log: log)),
    fn(quest_id) {
      quest_log.open_objectives(
        log:,
        quest: quest_view.quest_of(tables:, quest_id:),
      )
      |> list.map(fn(open) { #(quest_id, open.0, open.1) })
    },
  )
  |> list.filter_map(fn(open) {
    let #(quest_id, index, objective) = open
    case objective_kind.cast_spell(objective.kind) {
      Ok(spell4_id) ->
        case spell4.get(tables:, id: spell4_id) {
          Ok(_) -> Ok(Button(spell4_id:, objective_id: objective.objective_id))
          Error(Nil) -> Error(Nil)
        }
      Error(Nil) ->
        tool_button(tables:, quest_id:, index:, objective:, scripts:)
    }
  })
  |> set.from_list
}

/// The button of an objective of the tool table: the spell it is linked to, when it has one.
fn tool_button(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
  index index: Int,
  objective objective: quest_row.Objective,
  scripts scripts: ScriptRows,
) -> Result(Button, Nil) {
  use <- bool.guard(
    !set.contains(scripts.tools, objective.objective_id),
    Error(Nil),
  )
  tool_link.link_of(tables:, quest_id:, index:, objective:)
  |> result.map(fn(link) {
    Button(
      spell4_id: Spell4Id(link.spell4_id),
      objective_id: objective.objective_id,
    )
  })
  |> result.replace_error(Nil)
}

/// The changes that take the client from the buttons it holds to these: the removes
/// first, then the adds, each by objective id so that the order is the same every time.
/// The client keys an entry by spell, kind and id, ignores an add it holds and removes only
/// an exact match (`0x1403b9fb0`), so a button held in both is not sent again.
pub fn button_changes(
  held held: Set(Button),
  now now: Set(Button),
) -> List(ButtonChange) {
  let ordered = fn(buttons: Set(Button)) {
    list.sort(set.to_list(buttons), fn(one: Button, other: Button) {
      int.compare(one.objective_id, other.objective_id)
    })
  }
  list.append(
    list.map(ordered(set.difference(held, now)), Remove),
    list.map(ordered(set.difference(now, held)), Add),
  )
}

/// What the client is told: one objective's new progress (0x361), and a quest's new
/// state (0x35c): 2 (Achieved) once its last open objective is done, 1 (Accepted) when
/// a count fell and an objective is not done again (`0x1405fb830`, `0x1405fbdc0`).
pub type Effect {
  SendProgress(quest_id: Int, objective_index: Int, progress: Int)
  SendState(quest_id: Int, state: Int)
  /// The quest just became Achieved and no creature receives it: the server completes it
  /// (genesis_prime/character/quest/quest_turn_in `completed_by_server`). It sends nothing itself.
  CompleteByServer(quest_id: Int)
  /// A use counted a unit new to an objective: the unit goes out of sight of everyone for
  /// the release time, and the effect follows every progress, state and completion effect
  /// of the same event (`advance`). It sends nothing itself.
  ReleaseUnit(unit_id: Int)
}

/// The log after the event and the effects in order: a quest at a time in quest id
/// order, its progress messages in objective order, then its state when the event moved
/// it. A quest that was Achieved already is not told again.
pub type Advanced {
  Advanced(log: QuestLog, effects: List(Effect))
}

/// Whether a talk to the unit, of the checklist index, counts for an open objective of
/// the log: a type 3 objective that names its Creature2 id (`0x140553110`), or a type 18
/// objective whose TargetGroup holds it while its bit is not yet set (`0x140611680`: the
/// client marks the unit only then). Every quest of the log has its rows in the tables.
pub fn talk_targets(
  log log: QuestLog,
  tables tables: table_store.Tables,
) -> fn(target_group.Unit, Int) -> Bool {
  // The script tables decide only what a kill or a use counts for, so a talk reads none.
  let offered =
    counted_by(view: quest_log.view(log:), tables:, scripts: no_rows())
  fn(unit, checklist_index) {
    offered(TalkedTo(target: unit, checklist_index:))
  }
}

/// Whether a use of the unit, of the checklist index, counts for an open objective of the
/// log: the objectives a `Used` event counts for (`counts`) while the unit's bit is not
/// yet set, as a talk's is (`talk_targets`), and while this unit is not one the objective
/// counted already (`quest_log.is_used`; an objective in `reused` keeps no such set), or a
/// creature a row links to an open collect objective, whose use gives its item
/// (`collect_source.offered_use`). A unit no open objective counts a use of is offered no
/// use by the server.
pub fn use_targets(
  view view: QuestView,
  tables tables: table_store.Tables,
  scripts scripts: ScriptRows,
) -> fn(target_group.Unit, Int, SpawnedUnit) -> Bool {
  let offered = counted_by(view:, tables:, scripts:)
  fn(unit, checklist_index, ref) {
    offered(Used(target: unit, checklist_index:, unit: ref, by_item: False))
    || collect_source.offered_use(view:, tables:, unit:, spawn: ref.spawn_id)
  }
}

fn counted_by(
  view view: QuestView,
  tables tables: table_store.Tables,
  scripts scripts: ScriptRows,
) -> fn(Event) -> Bool {
  let open =
    list.flat_map(quest_view.active_ids(view:), fn(quest_id) {
      let quest = quest_view.quest_of(tables:, quest_id:)
      quest_view.open_objectives(view:, quest:)
      |> list.map(fn(open) { #(quest, open.0, open.1) })
    })
  fn(event) {
    list.any(open, fn(found) {
      let #(quest, index, objective) = found
      counts(tables:, event:, quest_id: quest.id, index:, objective:, scripts:)
      && !counted_already(view:, quest:, index:, event:)
    })
  }
}

/// Whether the objective at `index` has counted the unit of the event already: the unit's
/// bit is set in a checklist objective's mask (`0x140611680`: the client marks the unit
/// only then), or the objective has counted this unit of the map run
/// (`quest_view.is_used`; an objective in `reused` keeps no such record). A kill counts
/// by the bit alone: it keeps no record of the unit.
pub fn counted_already(
  view view: QuestView,
  quest quest: quest_row.Quest,
  index index: Int,
  event event: Event,
) -> Bool {
  case event {
    TalkedTo(checklist_index:, ..) ->
      quest_view.is_marked(view:, quest:, index:, bit: checklist_index)
    Used(checklist_index:, unit:, ..) ->
      quest_view.is_marked(view:, quest:, index:, bit: checklist_index)
      || quest_view.is_used(view:, quest:, index:, unit: unit.spawn_id)
    Cast(
      target: Some(CastTarget(
        ref: SpawnedUnit(spawn_id:, ..),
        checklist_index:,
        ..,
      )),
      ..,
    ) ->
      quest_view.is_marked(view:, quest:, index:, bit: checklist_index)
      || quest_view.is_used(view:, quest:, index:, unit: spawn_id)
    Killed(checklist_index:, ..) ->
      quest_view.is_marked(view:, quest:, index:, bit: checklist_index)
    Touched(unit:, ..) ->
      quest_view.is_used(view:, quest:, index:, unit: unit.spawn_id)
    Cast(target: None, ..) -> False
  }
}

/// The log and the messages after the player talked to, used or killed a creature, or
/// cast a spell. `reused` is the objectives whose unit may count again
/// (`objective_units.reused`). A use that counts a unit new to any objective of any quest
/// ends the effects with one `ReleaseUnit`, after every quest's effects, unless the unit is
/// a departures terminal, the exit of a start zone, the starter of a Soldier event or a
/// creature that gives or receives a quest that does not count it
/// (`stays_for_another_quest`).
pub fn advance(
  log log: QuestLog,
  tables tables: table_store.Tables,
  event event: Event,
  reused reused: Set(Int),
  scripts scripts: ScriptRows,
  now_ms now_ms: Int,
) -> Advanced {
  let #(advanced, credited_a_new_unit) =
    list.fold(
      quest_view.active_ids(view: quest_log.view(log: log)),
      #(Advanced(log:, effects: []), False),
      fn(so_far, quest_id) {
        let #(advanced, credited_before) = so_far
        let #(advanced, credited) =
          advance_quest(
            so_far: advanced,
            tables:,
            quest: quest_view.quest_of(tables:, quest_id:),
            now_ms:,
            reused:,
            counts: fn(index, objective) {
              counts(tables:, event:, quest_id:, index:, objective:, scripts:)
            },
            amount: fn(objective) {
              case event {
                Killed(target:, ..) ->
                  fragments(objective:, creature_id: target.creature_id)
                TalkedTo(..) | Used(..) | Cast(..) | Touched(..) -> 1
              }
            },
            group_member: fn(objective) {
              case event {
                Killed(target:, ..) ->
                  group_member(tables:, objective:, target:)
                _ -> Error(Nil)
              }
            },
            checklist_index: case event {
              TalkedTo(checklist_index:, ..)
              | Used(checklist_index:, ..)
              | Killed(checklist_index:, ..)
              | Cast(target: Some(CastTarget(checklist_index:, ..)), ..) ->
                checklist_index
              Cast(target: None, ..) | Touched(..) -> -1
            },
            used_unit: case event {
              Used(unit:, ..)
              | Touched(unit:, ..)
              | Cast(target: Some(CastTarget(ref: unit, ..)), ..) ->
                Ok(unit.spawn_id)
              TalkedTo(..) | Killed(..) | Cast(target: None, ..) -> Error(Nil)
            },
          )
        #(advanced, credited_before || credited)
      },
    )
  let #(advanced, credited_a_new_unit) =
    collect_uses_remembered(
      advanced:,
      tables:,
      event:,
      reused:,
      credited: credited_a_new_unit,
    )
  case event, credited_a_new_unit {
    Used(target:, unit:, ..), True ->
      case
        departures.is_terminal(creature_id: target.creature_id)
        || zone_exit.is_exit(tables:, creature_id: target.creature_id)
        || soldier_event.is_starter(tables:, creature_id: target.creature_id)
        || stays_for_another_quest(
          tables:,
          event:,
          creature_id: target.creature_id,
          scripts:,
        )
      {
        True -> advanced
        False ->
          Advanced(
            ..advanced,
            effects: list.append(advanced.effects, [
              ReleaseUnit(unit_id: unit.unit_id),
            ]),
          )
      }
    Used(..), _
    | TalkedTo(..), _
    | Killed(..), _
    | Cast(..), _
    | Touched(..), _
    -> advanced
  }
}

/// The log after a use of a creature linked to open collect objectives remembered the object
/// for each (`collect_source.linked_uses`), and whether it did for any: the use gives the
/// item once for each object, as a type 5 use counts once, and the object is released after
/// it. A collect objective in `reused` (`objective_units.reused`) has fewer creatures than its
/// count, so its object is neither remembered nor released: it gives its item at each use, as
/// a type 5 objective in `reused` counts again. A dye crate (`collect_source.collection_of`) is
/// never remembered either. A collect objective takes no progress from a use, so it sends none
/// (`quest_log.use_remembered`).
fn collect_uses_remembered(
  advanced advanced: Advanced,
  tables tables: table_store.Tables,
  event event: Event,
  reused reused: Set(Int),
  credited credited: Bool,
) -> #(Advanced, Bool) {
  case event {
    Used(target:, unit:, by_item: False, ..) -> {
      let linked =
        collect_source.linked_uses(
          view: quest_log.view(log: advanced.log),
          tables:,
          target:,
          spawn: unit.spawn_id,
        )
        |> list.filter(fn(found) {
          let #(_, _, objective, _) = found
          !set.contains(reused, objective.objective_id)
          && result.is_error(collect_source.collection_of(target.creature_id))
        })
      let log =
        list.fold(linked, advanced.log, fn(log, found) {
          let #(quest_id, index, _, _) = found
          quest_log.use_remembered(
            log:,
            quest: quest_view.quest_of(tables:, quest_id:),
            index:,
            unit: unit.spawn_id,
          )
        })
      #(Advanced(..advanced, log:), credited || linked != [])
    }
    Used(by_item: True, ..)
    | TalkedTo(..)
    | Killed(..)
    | Cast(..)
    | Touched(..) -> #(advanced, credited)
  }
}

/// Whether the creature gives or receives a quest none of whose objectives counts the use
/// (Creature2 questIdGiven00 to 24 and questIdReceive00 to 24, `creature_quest.quest_ids`; `counts`
/// decides it for each objective, whatever the player's log holds). Such a creature is a
/// person or a place the player returns to, and stays. A creature that gives or receives
/// only quests whose objectives count it is those quests' own object, which a click starts
/// and collects, and it is released: a rescue cage that gives a quest for each faction is
/// counted by both. A creature without a row gives and receives nothing, and a quest the
/// tables cannot read counts nothing.
///
/// The client says nothing of a counted creature leaving; the split is the server's choice.
/// Over the client's tables the objectives that count a use of a creature that gives or
/// receives a quest are the cases of `test/character/quest/objective_release_test.gleam`, which names those
/// that stay.
fn stays_for_another_quest(
  tables tables: table_store.Tables,
  event event: Event,
  creature_id creature_id: Creature2Id,
  scripts scripts: ScriptRows,
) -> Bool {
  case creature2.get(tables, creature_id) {
    Ok(row) ->
      list.any(creature_quest.quest_ids(row), fn(quest_id) {
        quest_id != 0
        && !quest_counts_the_use(tables:, event:, quest_id:, scripts:)
      })
    Error(Nil) -> False
  }
}

/// Whether an objective of the quest counts the event.
fn quest_counts_the_use(
  tables tables: table_store.Tables,
  event event: Event,
  quest_id quest_id: Int,
  scripts scripts: ScriptRows,
) -> Bool {
  case quest_row.quest_of(tables:, id: quest_id) {
    Ok(quest) ->
      list.index_map(quest.objectives, fn(objective, index) {
        counts(tables:, event:, quest_id:, index:, objective:, scripts:)
      })
      |> list.any(fn(counted) { counted })
    Error(quest_row.NoQuestRow) | Error(quest_row.NoObjectiveRow(_)) -> False
  }
}

/// Whether the event counts for the objective at `index` of the quest (`0x140550c50`).
/// Public so that the units `objective_units.units_of` lists can be checked against it
/// for every objective of the client's tables.
pub fn counts(
  tables tables: table_store.Tables,
  event event: Event,
  quest_id quest_id: Int,
  index index: Int,
  objective objective: quest_row.Objective,
  scripts scripts: ScriptRows,
) -> Bool {
  case event {
    TalkedTo(target:, ..) ->
      {
        objective_kind.talked_creature(objective.kind) == Ok(target.creature_id)
      }
      || {
        case objective_kind.talked_checklist_group(objective.kind) {
          Ok(group) ->
            target_group.contains(tables:, group: group.value, unit: target)
          Error(Nil) -> False
        }
      }
    Used(target:, by_item:, ..) ->
      { objective_kind.used_creature(objective.kind) == Ok(target.creature_id) }
      || {
        case objective_kind.used_checklist_group(objective.kind) {
          Ok(group) ->
            target_group.contains(tables:, group: group.value, unit: target)
          Error(Nil) -> False
        }
      }
      || {
        case objective_kind.used_group(objective.kind) {
          Ok(group) ->
            target_group.contains(tables:, group: group.value, unit: target)
            && is_the_terminals_choice(
              objective_id: objective.objective_id,
              creature_id: target.creature_id,
            )
          Error(Nil) -> False
        }
      }
      || {
        case objective_kind.checklist_target(objective.kind) {
          Ok(objective_kind.UnitOfSoldier(path_soldier_activate_id:)) ->
            objective.checklist
            && activates_creature(
              tables:,
              path_soldier_activate: path_soldier_activate_id,
              creature_id: target.creature_id,
            )
          Ok(objective_kind.UnitsOfGroup(_)) | Error(Nil) -> False
        }
      }
      || {
        !by_item
        && objective_kind.is_linked_use(objective.kind)
        && list.contains(
          objective_link.links(tables:, creature_id: target.creature_id),
          #(quest_id, index),
        )
      }
      || {
        !by_item
        && {
          objective_kind.is_use_of_no_creature(objective.kind)
          || in_script_rows(objective:, rows: scripts.clicks)
          || in_virtual_panes(objective:, rows: scripts.virtual_presses)
        }
        && in_listed_group(tables:, group: objective.reward_pane, unit: target)
      }
      || {
        !by_item
        && zone_exit.goal(tables:, creature_id: target.creature_id)
        == Some(objective.objective_id)
        && place_objective.is_unmarked(
          tables:,
          stored: scripts.stored_places,
          objective_id: objective.objective_id,
        )
      }
    Cast(spell4_id:, target:) ->
      {
        objective_kind.cast_spell(objective.kind) == Ok(spell4_id)
        && case target {
          Some(CastTarget(unit:, ..)) -> in_pane(tables:, objective:, unit:)
          None -> True
        }
      }
      || {
        set.contains(scripts.tools, objective.objective_id)
        && case target {
          Some(CastTarget(unit:, ..)) ->
            in_listed_group(
              tables:,
              group: tool_link.counted_group(objective:),
              unit:,
            )
          None -> tool_link.counted_group(objective:) == 0
        }
        && pressed_tool(tables:, quest_id:, index:, objective:, spell4_id:)
      }
    Killed(target:, difficulty:, hostile:, ..) -> {
      let by_data = case objective_kind.placed_target(objective.kind) {
        Ok(objective_kind.OneCreature(creature2_id:)) ->
          creature2_id == target.creature_id
        Ok(objective_kind.GroupOf(target_group_id:)) ->
          target_group.contains(
            tables:,
            group: target_group_id.value,
            unit: target,
          )
        Error(Nil) -> False
      }
      // A type 46 objective counts a Hostile unit of its rank or higher (`0x140550c50`,
      // case 0x2e).
      let by_rank = case objective_kind.kills_by_difficulty(objective.kind) {
        Ok(lowest) ->
          hostile
          && prerequisite.compared_difficulty(difficulty: difficulty.value)
          >= lowest.value
        Error(Nil) -> False
      }
      // A type 10 objective with a group counts a kill of a unit of the group as it counts
      // a use: the client names no event for it (a guess).
      let by_checklist = case
        objective_kind.killed_checklist_group(objective.kind)
      {
        Ok(group) ->
          target_group.contains(tables:, group: group.value, unit: target)
        Error(Nil) -> False
      }
      by_data
      || by_rank
      || by_checklist
      || killed_in_pane(tables:, objective:, target:, scripts:)
      || linked_kill_counts(
        tables:,
        quest_id:,
        index:,
        objective:,
        creature_id: target.creature_id,
      )
    }
    Touched(target:, ..) ->
      list.contains(
        scripts.touches,
        TouchGoal(
          creature_id: target.creature_id,
          quest_id:,
          index:,
          objective_id: objective.objective_id,
        ),
      )
  }
}

/// Whether a kill of the creature counts one for the virtual-item objective at `index` of
/// the quest by the creature's own link to it (`objective_link.links`): where no press can
/// count the creature, as it has no activate spell (`activate.offers_its_spell`), where no
/// spell effect advances the objective, whose cast would count it twice
/// (`objective_action.by_effect`), and where a player can target the creature
/// (`Creature2.flags.bit0`). The client counts no virtual item, so the kill as the event is
/// the server's choice, and one item for each death is a guess: no client row gives a
/// number.
pub fn linked_kill_counts(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
  index index: Int,
  objective objective: quest_row.Objective,
  creature_id creature_id: Creature2Id,
) -> Bool {
  use <- bool.guard(
    when: !objective_kind.is_virtual_item(objective.kind)
      || objective_action.by_effect(tables:, quest_id:, index:),
    return: False,
  )
  case creature2.get(tables, creature_id) {
    Ok(row) ->
      !activate.offers_its_spell(row:)
      && !combatant.untargetable(creature: row)
      && list.contains(objective_link.links(tables:, creature_id:), #(
        quest_id,
        index,
      ))
    Error(Nil) -> False
  }
}

/// Whether a kill of the unit counts for the objective by its reward pane
/// (`0x140550c50`): a kill objective (`objective_kind.is_kill`), a kill script (a type 5
/// objective of the kill table, `ScriptRows.kills`) or a type 32 objective that no creature
/// links and that is in `ScriptRows.virtual_panes`, whose pane lists the unit. The client
/// counts a unit of the pane for an objective of any type but counts no virtual item, so a
/// kill as the event of a type 32 objective is the server's choice, marked as a guess
/// (genesis_prime/character/quest/virtual_pane).
fn killed_in_pane(
  tables tables: table_store.Tables,
  objective objective: quest_row.Objective,
  target target: target_group.Unit,
  scripts scripts: ScriptRows,
) -> Bool {
  let kills =
    objective_kind.is_kill(objective.kind)
    || in_script_rows(objective:, rows: scripts.kills)
    || in_virtual_panes(objective:, rows: scripts.virtual_panes)
  kills && in_listed_group(tables:, group: objective.reward_pane, unit: target)
}

/// Whether the objective is a type 32 one of the set, which a kill
/// (`ScriptRows.virtual_panes`) or a press (`ScriptRows.virtual_presses`) of a creature of its
/// pane counts.
fn in_virtual_panes(
  objective objective: quest_row.Objective,
  rows rows: Set(Int),
) -> Bool {
  objective_kind.is_virtual_item(objective.kind)
  && set.contains(rows, objective.objective_id)
}

/// Whether the group is named and the unit is in it: a script row counts no unit when it
/// names none.
fn in_listed_group(
  tables tables: table_store.Tables,
  group group: Int,
  unit unit: target_group.Unit,
) -> Bool {
  group != 0 && target_group.contains(tables:, group:, unit:)
}

/// Whether the objective is a type 5 objective (a scripted one) of the content table whose
/// ids are `rows`.
fn in_script_rows(
  objective objective: quest_row.Objective,
  rows rows: Set(Int),
) -> Bool {
  objective.kind == objective_kind.Scripted
  && set.contains(rows, objective.objective_id)
}

/// Whether the spell is the one the objective of the tool table is linked to
/// (`tool_link.link_of`).
fn pressed_tool(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
  index index: Int,
  objective objective: quest_row.Objective,
  spell4_id spell4_id: Spell4Id,
) -> Bool {
  tool_link.link_of(tables:, quest_id:, index:, objective:)
  |> result.map(fn(link) { link.spell4_id == spell4_id.value })
  |> result.unwrap(or: False)
}

/// Whether the unit is in the objective's reward pane, which counts a unit for any
/// objective type (`0x140550c50`); an objective with no pane counts any unit (the server's
/// choice: `0x140550c50` says nothing of an objective with no pane).
fn in_pane(
  tables tables: table_store.Tables,
  objective objective: quest_row.Objective,
  unit unit: target_group.Unit,
) -> Bool {
  objective.reward_pane == 0
  || target_group.contains(tables:, group: objective.reward_pane, unit:)
}

/// The entry of the objective's named group the killed unit is, and how many creatures the
/// group lists: for a type 15 objective whose reward pane is a TargetGroup of Creature2 ids
/// (`TargetGroup.type.1`), the position of the unit's Creature2 id among the pane's
/// non-zero data words. `Error(Nil)` for any other objective or unit, which counts a pane
/// kill as one (`counts`).
fn group_member(
  tables tables: table_store.Tables,
  objective objective: quest_row.Objective,
  target target: target_group.Unit,
) -> Result(#(Int, Int), Nil) {
  use <- bool.guard(
    when: !objective_kind.kills_by_cluster(objective.kind)
      || objective.reward_pane == 0,
    return: Error(Nil),
  )
  let creatures =
    target_group.creatures_of(tables:, group: objective.reward_pane)
  use member <- result.map(
    list.index_map(creatures, fn(creature, at) { #(creature, at) })
    |> list.key_find(target.creature_id),
  )
  #(member, list.length(creatures))
}

/// Whether a use of the creature counts for a type 23 objective: the client counts a use of
/// any unit of the objective's group, and the server holds a departures choice objective to
/// its own terminal (`departures.choice_terminal`).
fn is_the_terminals_choice(
  objective_id objective_id: Int,
  creature_id creature_id: Creature2Id,
) -> Bool {
  case departures.choice_terminal(objective_id:) {
    None -> True
    Some(terminal) -> terminal == creature_id
  }
}

/// How much a kill of the creature adds to the objective: the fragments of a primal crystal for
/// a virtual item, else one.
fn fragments(
  objective objective: quest_row.Objective,
  creature_id creature_id: Creature2Id,
) -> Int {
  case
    objective_kind.is_virtual_item(objective.kind)
    && list.contains(primal_crystals, creature_id.value)
  {
    True -> fragments_of_a_crystal
    False -> 1
  }
}

/// What the objectives of one quest have counted so far for one event: the log, the
/// progress effects in reverse order, whether the quest became Achieved, and whether any
/// objective counted a unit new to it.
pub type Pass {
  Pass(
    log: QuestLog,
    progress: List(Effect),
    became_achieved: Bool,
    credited_a_new_unit: Bool,
  )
}

/// One quest's objectives that are open and that the event counts for, each counted
/// once, and whether any of them counted a unit new to it. An Achieved quest still has its
/// objectives with flag 0x20 open.
///
/// ```
/// an objective the event counts for ─ a named kill group's member ─▶ kill_marked
///                                   ├ a checklist                ─▶ marked (the unit's bit)
///                                   ├ a unit, not in reused      ─▶ used (the unit's record)
///                                   └ no unit, or in reused      ─▶ one more, no record
/// ```
fn advance_quest(
  so_far so_far: Advanced,
  tables tables: table_store.Tables,
  quest quest: quest_row.Quest,
  now_ms now_ms: Int,
  reused reused: Set(Int),
  counts counts: fn(Int, quest_row.Objective) -> Bool,
  amount amount: fn(quest_row.Objective) -> Int,
  group_member group_member: fn(quest_row.Objective) -> Result(#(Int, Int), Nil),
  checklist_index checklist_index: Int,
  used_unit used_unit: Result(SpawnId, Nil),
) -> #(Advanced, Bool) {
  let named =
    quest_log.open_objectives(log: so_far.log, quest:)
    |> list.filter(fn(open) { counts(open.0, open.1) })
  let counted =
    list.fold(
      named,
      Pass(
        log: so_far.log,
        progress: [],
        became_achieved: False,
        credited_a_new_unit: False,
      ),
      fn(pass, open) {
        let #(index, objective) = open
        case group_member(objective), objective.checklist {
          Ok(#(member, members)), _ ->
            case
              quest_log.kill_marked(
                log: pass.log,
                quest:,
                index:,
                member:,
                members:,
              )
            {
              // A kill that leaves a member of the group alive, or kills one already
              // dead, tells nothing: the client's progress stays 0. The kill that
              // fills the group counts as a kill does.
              Ok(#(marked, True)) ->
                progressed_by(
                  pass: Pass(..pass, log: marked),
                  quest:,
                  index:,
                  amount: 1,
                  now_ms:,
                )
              Ok(#(marked, False)) -> Pass(..pass, log: marked)
              // An open objective takes the kill, so this does not happen.
              Error(Nil) -> pass
            }
          Error(Nil), True ->
            case
              quest_log.marked(
                log: pass.log,
                quest:,
                index:,
                bit: checklist_index,
                now_ms:,
              )
            {
              // A unit whose bit is set counts for nothing and tells nothing.
              Ok(marked) if marked.changed ->
                counted_a_new_unit(pass:, quest:, index:, counted: marked)
              Ok(_) | Error(Nil) -> pass
            }
          Error(Nil), False ->
            case used_unit, set.contains(reused, objective.objective_id) {
              Ok(unit), False ->
                case
                  quest_log.used(log: pass.log, quest:, index:, unit:, now_ms:)
                {
                  // A unit this objective counted already counts for nothing and tells
                  // nothing.
                  Ok(used) if used.changed ->
                    counted_a_new_unit(pass:, quest:, index:, counted: used)
                  Ok(_) | Error(Nil) -> pass
                }
              // A kill, a talk, a cast aimed at the caster, and an objective whose unit
              // counts again, count at each event with no record of the unit: one, but for
              // a broken crystal (`fragments`).
              Ok(_), True | Error(Nil), _ ->
                progressed_by(
                  pass:,
                  quest:,
                  index:,
                  amount: amount(objective),
                  now_ms:,
                )
            }
        }
      },
    )
  let state = case counted.became_achieved {
    True -> achieved(tables:, quest_id: quest.id)
    False -> []
  }
  #(
    Advanced(
      log: counted.log,
      effects: list.flatten([
        so_far.effects,
        list.reverse(counted.progress),
        state,
      ]),
    ),
    counted.credited_a_new_unit,
  )
}

/// The pass after the objective at `index` counted a unit new to it (its `marked` or
/// `used` changed the log): the progress it sends and whether it made the quest Achieved.
fn counted_a_new_unit(
  pass pass: Pass,
  quest quest: quest_row.Quest,
  index index: Int,
  counted counted: quest_log.Counted,
) -> Pass {
  Pass(
    log: counted.log,
    progress: [
      SendProgress(
        quest_id: quest.id,
        objective_index: index,
        progress: counted.progress,
      ),
      ..pass.progress
    ],
    became_achieved: pass.became_achieved
      || counted.moved == quest_log.BecameAchieved,
    credited_a_new_unit: True,
  )
}

/// The pass after `amount` more counted for the quest's objective at `index`, added to what the
/// quest's earlier objectives made; a count with no unit record credits no unit.
pub fn progressed_by(
  pass pass: Pass,
  quest quest: quest_row.Quest,
  index index: Int,
  amount amount: Int,
  now_ms now_ms: Int,
) -> Pass {
  case quest_log.progressed(log: pass.log, quest:, index:, amount:, now_ms:) {
    Ok(progressed) ->
      Pass(
        ..pass,
        log: progressed.log,
        progress: [
          SendProgress(
            quest_id: quest.id,
            objective_index: index,
            progress: progressed.progress,
          ),
          ..pass.progress
        ],
        became_achieved: pass.became_achieved || progressed.became_achieved,
      )
    // An open objective takes progress, so this does not happen.
    Error(Nil) -> pass
  }
}

/// Whether the PathSoldierActivate row is the activation of the creature.
fn activates_creature(
  tables tables: table_store.Tables,
  path_soldier_activate path_soldier_activate_id: PathSoldierActivateId,
  creature_id creature_id: Creature2Id,
) -> Bool {
  case path_soldier_activate.get(tables:, id: path_soldier_activate_id) {
    Ok(row) -> Creature2Id(row.creature2_id) == creature_id
    Error(Nil) -> False
  }
}

/// `settle` for the character, which reads the unit through the facts the unit gave it: the
/// place is the facts' and so are the units that stand there.
pub fn settle_on(
  log log: QuestLog,
  tables tables: table_store.Tables,
  items items: List(HeldItem),
  materials materials: List(HeldMaterial),
  tradeskills tradeskills: List(HeldTradeskill),
  zones zones: List(Int),
  facts facts: unit_facts.Facts,
  numbers numbers: GameNumbers,
  arrival_objectives arrival_objectives: Set(Int),
  scripts scripts: ScriptRows,
  held_objectives held_objectives: Set(Int),
  unix_ms unix_ms: Int,
  now_ms now_ms: Int,
) -> Advanced {
  settle(
    log:,
    tables:,
    items:,
    materials:,
    tradeskills:,
    zones:,
    place: facts.place,
    standing: fn() { unit_standing.of_facts(tables:, facts:) },
    numbers:,
    arrival_objectives:,
    scripts:,
    held_objectives:,
    unix_ms:,
    now_ms:,
  )
}

/// The log and the messages after what the player holds, the zones they stand in and
/// the place they stand at changed (`zones` is the player's zone and its parents, which
/// a visit names one of; empty when the player is nowhere yet, as at login; `shown` is
/// the units they are shown, none at login).
///
/// The client counts nothing for objective types 4, 33 and 17: it stores the value the
/// server sends and the objective is done once the value reaches its count
/// (`0x140575a80`, `0x14079d700`, `0x1406115a0`); a type 38 objective is done the same
/// way, once the server's 0x361 value reaches its count, but nothing in the client says
/// what raises it. So the server sets each type 4
/// objective to the number of its Item2 held in the locations the accept check counts
/// (`quest.held_count`), a type 33 or 38 objective to that of its schematic's output item
/// (`held_item`),
/// and a type 17 objective to done while its zone is among `zones` (or at once when its
/// count is 0). A type 37 objective (learn tradeskills) is set, the same way, to the number
/// of tradeskills of `tradeskills` that a trainer teaches
/// (`tradeskill_book.trainable_count`). A count that falls takes the done bit away, and an
/// Achieved quest with an objective not done is Accepted again. A held count is set whether
/// or not its objective is reachable; a visit counts only once it is open (`0x140553790`),
/// so a visit that an earlier count opens counts in the same pass. A quest at a time in id
/// order, its progress messages in objective order for each objective that changed, then one
/// state message when the quest's state is not what it was.
///
/// The client sends nothing for a type 22 objective (a place) and the position decides
/// (`place_objective`): an open one is done once the player's place is at one of its
/// markers by the client's arrival test (`0x140485fa0`), an optional one (flag 0x20) also
/// once the required type 22 objective of its quest that has the same data is done at a
/// marker the player is at, and a place-counted checklist counts, at each place reached,
/// the checklist index of the shown unit that stands there. A type 22 objective with a
/// count above 1 is left alone: nothing says how many visits it takes, and the server
/// does not count them. An objective such a pass opens is settled in the same
/// call.
///
/// The client sends nothing for a type 24 objective either (`QuestObjective.type.24`):
/// it is done once the quest its data names is finished (`quest_log.finished`, at
/// `unix_ms`, the Unix time in milliseconds, whose repeat periods `numbers` sets). The
/// objective counts when it is open, and an objective that this opens counts in the same
/// call. That a completion is what sets it is read from the objective's text and title,
/// not from client code.
///
/// `standing` is read only for a place-counted objective that the player could reach a
/// place of (`place_objective.indexes_counted`): for a type 14 objective one whose circle
/// holds the player, for a type 10 one any place of the player's world. So a player in no
/// world of such a place never has the units' standings worked out.
pub fn settle(
  log log: QuestLog,
  tables tables: table_store.Tables,
  items items: List(HeldItem),
  materials materials: List(HeldMaterial),
  tradeskills tradeskills: List(HeldTradeskill),
  zones zones: List(Int),
  place place: Place,
  standing standing: fn() -> List(unit_standing.Standing),
  numbers numbers: GameNumbers,
  arrival_objectives arrival_objectives: Set(Int),
  scripts scripts: ScriptRows,
  held_objectives held_objectives: Set(Int),
  unix_ms unix_ms: Int,
  now_ms now_ms: Int,
) -> Advanced {
  list.fold(
    quest_view.active_ids(view: quest_log.view(log: log)),
    Advanced(log:, effects: []),
    fn(so_far, quest_id) {
      // The quest as the log holds it, so a type 31 slot counts as the row picked for it.
      let quest =
        quest_view.as_logged(
          view: quest_log.view(log: so_far.log),
          quest: quest_view.quest_of(tables:, quest_id:),
        )
      let before = quest_log.stored_state(log: so_far.log, quest_id:)
      let held =
        list.index_fold(
          quest.objectives,
          Settling(log: so_far.log, progress: []),
          fn(settling, objective, index) {
            case
              held_value(tables:, objective:, items:, materials:, tradeskills:)
            {
              Ok(value) -> set_count(settling:, quest:, index:, value:, now_ms:)
              Error(Nil) -> settling
            }
          },
        )
      let settling =
        opened(
          settling: held,
          quest:,
          tables:,
          zones:,
          place:,
          standing:,
          numbers:,
          arrival_objectives:,
          scripts:,
          held_objectives:,
          unix_ms:,
          now_ms:,
        )
      let after = quest_log.stored_state(log: settling.log, quest_id:)
      let state = case after != before {
        True -> [
          SendState(quest_id:, state: after),
          ..case after == achieved_state {
            True -> completion_of(tables:, quest_id:)
            False -> []
          }
        ]
        False -> []
      }
      Advanced(
        log: settling.log,
        effects: list.flatten([
          so_far.effects,
          list.reverse(settling.progress),
          state,
        ]),
      )
    },
  )
}

/// The visits, place objectives and finished-quest objectives that are done, again while
/// a pass counted anything, because a count can open the objective after it (a type 22
/// objective's flags, a later objective of the quest).
fn opened(
  settling settling: Settling,
  quest quest: quest_row.Quest,
  tables tables: table_store.Tables,
  zones zones: List(Int),
  place place: Place,
  standing standing: fn() -> List(unit_standing.Standing),
  numbers numbers: GameNumbers,
  arrival_objectives arrival_objectives: Set(Int),
  scripts scripts: ScriptRows,
  held_objectives held_objectives: Set(Int),
  unix_ms unix_ms: Int,
  now_ms now_ms: Int,
) -> Settling {
  let next =
    visits(settling:, quest:, zones:, now_ms:)
    |> arrivals(
      quest:,
      tables:,
      place:,
      standing:,
      arrival_objectives:,
      scripts:,
      held_objectives:,
      now_ms:,
    )
    |> finishes(quest:, tables:, numbers:, unix_ms:, now_ms:)
    |> stand_in_scripts(
      quest:,
      tables:,
      arrival_objectives:,
      scripts:,
      held_objectives:,
      now_ms:,
    )
  case list.length(next.progress) > list.length(settling.progress) {
    True ->
      opened(
        settling: next,
        quest:,
        tables:,
        zones:,
        place:,
        standing:,
        numbers:,
        arrival_objectives:,
        scripts:,
        held_objectives:,
        unix_ms:,
        now_ms:,
      )
    False -> next
  }
}

/// The content tables that choose the real rule of a type 5 objective, beside
/// `arrival_objectives`: the QuestObjective ids each holds. A kind of scripted step that
/// needs a set adds a field here and its empty value to `no_rows`.
pub type ScriptRows {
  ScriptRows(
    /// The objectives done by killing the creatures of their reward pane
    /// (genesis_prime/character/quest/kill_objective).
    kills: Set(Int),
    /// The objectives done by activating a creature of their reward pane with its own
    /// activate spell (genesis_prime/character/quest/click_objective).
    clicks: Set(Int),
    /// The objectives done by pressing the button of the spell linked to them at the units
    /// of their reward pane (genesis_prime/character/quest/tool_objective).
    tools: Set(Int),
    /// The type 32 objectives no creature links that a kill of a creature of their reward
    /// pane counts, where every such slot of their quest has a pane creature that stands
    /// (genesis_prime/character/quest/virtual_pane).
    virtual_panes: Set(Int),
    /// The type 32 objectives no creature links that a press of a creature of their reward
    /// pane counts (genesis_prime/character/quest/virtual_pane `presses`).
    virtual_presses: Set(Int),
    /// The hidden objectives no creature can count (`uncountable_hidden`).
    uncountable_hidden: Set(Int),
    /// The places stored for a place objective, by its QuestObjective id, which count it
    /// beside its own markers (genesis_prime/character/quest/place_goal_marker).
    stored_places: Dict(Int, List(place_objective.StoredPlace)),
    /// The goals a player meets by moving through a creature
    /// (genesis_prime/data/world/touch_goal).
    touches: List(TouchGoal),
  )
}

/// The rows of no table: every type 5 objective that no creature links is a stand-in.
pub fn no_rows() -> ScriptRows {
  ScriptRows(
    kills: set.new(),
    clicks: set.new(),
    tools: set.new(),
    virtual_panes: set.new(),
    virtual_presses: set.new(),
    uncountable_hidden: set.new(),
    stored_places: dict.new(),
    touches: [],
  )
}

/// The name the load keeps `uncountable_hidden` under (`objective_set.put`).
pub const uncountable_hidden_table = "uncountable_hidden_objective"

/// The hidden objectives nothing can count: those that name nothing to count
/// (`names_nothing_to_count`) and the type 5 ones that creatures link of which none is in
/// `standing` (the Creature2 ids with a spawn, stored or placed, in some world; a creature
/// that only an event of the open world, a summon or a house prop brings is not in it), each
/// with no marker, and the one behind a touch goal (`follows_a_touch`). A quest that
/// requires one would stay Accepted for ever, so the server completes such a one with the
/// quest (`script_of`), as a temporary guess.
pub fn uncountable_hidden(
  tables tables: table_store.Tables,
  standing standing: Set(Int),
  touches touches: List(TouchGoal),
) -> Set(Int) {
  list.fold(quest_log.quests(tables:), set.new(), fn(found, quest) {
    list.index_fold(quest.objectives, found, fn(found, objective, index) {
      case
        names_nothing_to_count(tables:, quest_id: quest.id, index:, objective:)
        || no_linking_creature_stands(
          tables:,
          quest_id: quest.id,
          index:,
          objective:,
          standing:,
        )
        || follows_a_touch(tables:, quest_id: quest.id, objective:, touches:)
      {
        True -> set.insert(found, objective.objective_id)
        False -> found
      }
    })
  })
}

/// Whether the objective is the hidden goal behind a touch goal: hidden and required, a
/// type 14 checklist with no quest direction whose TargetGroup the client offers a use of
/// none of, in a quest that has a touch goal (the capacitors of quest 7759, which light as
/// the shards are passed). Nothing the player does counts it.
fn follows_a_touch(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
  objective objective: quest_row.Objective,
  touches touches: List(TouchGoal),
) -> Bool {
  int.bitwise_and(objective.flags, hidden_flag) != 0
  && int.bitwise_and(objective.flags, quest_row.optional_flag) == 0
  && list.any(touches, fn(goal) { goal.quest_id == quest_id })
  && case objective_kind.used_each_group(objective.kind) {
    Ok(group) ->
      place_count.never_offers(tables:, group: group.value)
      && result.map(
        quest_objective.get(
          tables:,
          id: QuestObjectiveId(objective.objective_id),
        ),
        fn(found) { found.quest_direction_id },
      )
      == Ok(0)
    Error(Nil) -> False
  }
}

/// Whether the objective is hidden (flag 8) and has no marker.
fn hidden_and_unmarked(objective objective: quest_row.Objective) -> Bool {
  int.bitwise_and(objective.flags, hidden_flag) != 0 && !objective.marked
}

/// Whether the objective at `index` of the quest names nothing any event could count: it is
/// hidden, required (no flag 0x20) and unmarked, has no reward pane and no creature links it,
/// and it is a checklist the client gives no unit (type 10 with data 0 or type 13, and type 14
/// with data 0) or a virtual item (type 32).
pub fn names_nothing_to_count(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
  index index: Int,
  objective objective: quest_row.Objective,
) -> Bool {
  hidden_and_unmarked(objective:)
  && int.bitwise_and(objective.flags, quest_row.optional_flag) == 0
  && objective.reward_pane == 0
  && {
    objective.kind == objective_kind.ServerChecklist
    || objective.kind == objective_kind.ChecklistUse(TargetGroupId(0))
    || objective_kind.is_virtual_item(objective.kind)
  }
  && !objective_link.is_linked(tables:, quest_id:, index:)
}

/// Whether the objective is a hidden unmarked type 5 one that creatures link, none of which
/// is in `standing`.
fn no_linking_creature_stands(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
  index index: Int,
  objective objective: quest_row.Objective,
  standing standing: Set(Int),
) -> Bool {
  use <- bool.guard(
    objective.kind != objective_kind.Scripted
      || !hidden_and_unmarked(objective:),
    False,
  )
  let linking = objective_link.creatures_linked(tables:, quest_id:, index:)
  linking != []
  && !list.any(linking, fn(creature) { set.contains(standing, creature.value) })
}

/// How the rules treat an objective of a quest, decided in one place so no objective falls
/// between two rules.
pub type Script {
  /// Not a type 5 objective, and not one nothing can count: the stand-in and place rules
  /// leave it alone.
  NotScripted
  /// A creature's row links it, so a use of that creature counts it (`counts`).
  UsedByCreature
  /// Visible and optional (flag 0x20): the quest does not wait for it, and nothing here
  /// completes it.
  Optional
  /// Visible, required and marked, in neither the kill nor the tool table, and a spell
  /// effect or an item names it (`objective_action.named`): it stays open until that cast
  /// counts for it.
  NamedAction
  /// Visible and required, with a stored place (`ScriptRows.stored_places`), or marked and
  /// listed in the arrival table: done when the player stands at one of its places.
  PlaceScript
  /// Visible, required and listed in the kill table: done by killing the creatures of its
  /// reward pane (`counts`). `objective_spawn.place` stands them at a marked goal's marker;
  /// an unmarked one counts the creatures that stand for themselves.
  KillScript
  /// Visible, required, marked and listed in the click table: done by activating a creature
  /// of its reward pane (`counts`), which `objective_spawn.place` stands at its marker.
  ClickScript
  /// Visible, required, marked and listed in the tool table: done by pressing the button
  /// of its linked spell at units of its reward pane (`counts`), even when a spell effect
  /// names it.
  ToolScript
  /// Visible, required and marked, and none of the above: done when it is open, whatever
  /// else the quest holds.
  StandInOnAccept
  /// Hidden, or visible, required and unmarked with no stored place and no kill row, or
  /// one nothing can count: done once every other required objective of the quest is.
  StandInWithQuest
}

/// The `Script` of the objective at `index` of the quest. One nothing can count
/// (`uncountable_hidden`), of whatever type, waits for the quest. Else a type 5 objective
/// (`QuestObjective.type.5`, done only by the server's 0x361) that a creature links is the
/// use rule's. Of the others, a
/// hidden one (flag 8, `QuestObjective.flags.8`, which shows no marker) waits for the
/// quest, with its data whatever it is and optional or not; a visible
/// optional one (flag 0x20) is left alone because the quest's Achieved rule skips it
/// (`0x1405fbc40`). A visible required one with a stored place is a place script. Else one
/// without a marker waits for the quest (a `worldLocationsIdIndicator` that names no
/// WorldLocation2 row is no marker: no position is at it, `0x140485fa0`) unless the kill
/// table holds it. A marked one sends the player to a place (`0x140553890`) and is the named
/// action's (unless the tool or the kill table holds it), a place script
/// (`arrival_objectives`), a kill script, a click script or a tool script (`scripts`) or a
/// stand-in on accept, in that order. The held objectives are not looked at here: each rule
/// leaves a held one open.
pub fn script_of(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
  index index: Int,
  objective objective: quest_row.Objective,
  arrival_objectives arrival_objectives: Set(Int),
  scripts scripts: ScriptRows,
) -> Script {
  use <- bool.guard(
    set.contains(scripts.uncountable_hidden, objective.objective_id),
    StandInWithQuest,
  )
  use <- bool.guard(objective.kind != objective_kind.Scripted, NotScripted)
  use <- bool.guard(
    objective_link.is_linked(tables:, quest_id:, index:),
    UsedByCreature,
  )
  use <- bool.guard(
    int.bitwise_and(objective.flags, hidden_flag) != 0,
    StandInWithQuest,
  )
  use <- bool.guard(
    int.bitwise_and(objective.flags, quest_row.optional_flag) != 0,
    Optional,
  )
  use <- bool.guard(
    dict.has_key(scripts.stored_places, objective.objective_id),
    PlaceScript,
  )
  use <- bool.guard(
    !objective.marked && !set.contains(scripts.kills, objective.objective_id),
    StandInWithQuest,
  )
  use <- bool.guard(
    !set.contains(scripts.tools, objective.objective_id)
      && !set.contains(scripts.kills, objective.objective_id)
      && objective_action.named(tables:, quest_id:, index:),
    NamedAction,
  )
  use <- bool.guard(
    set.contains(arrival_objectives, objective.objective_id),
    PlaceScript,
  )
  use <- bool.guard(
    set.contains(scripts.kills, objective.objective_id),
    KillScript,
  )
  use <- bool.guard(
    set.contains(scripts.clicks, objective.objective_id),
    ClickScript,
  )
  use <- bool.guard(
    set.contains(scripts.tools, objective.objective_id),
    ToolScript,
  )
  StandInOnAccept
}

/// The quest's stand-in scripts (`script_of`), a held one left open:
/// - those that stand in on accept are done as soon as they are open
///   (`quest_view.objective_open`, so flags 1 and 2 keep one closed behind the objectives
///   before it), whatever the quest's other objectives are;
/// - those that stand in with the quest are done once every other required objective of
///   the quest is done except the stand-ins and the objectives the client keeps closed
///   until a script is done (`other_required_objectives_done`).
/// Such an objective is done by nothing the client or a player does, and the Achieved rule
/// (`0x1405fbc40`) waits for it, so the quest would stay Accepted for ever; this completion
/// is a server choice: a script the server can complete is completed, as a guess until a
/// real trigger replaces it. The quest is Achieved only when every required objective is
/// done, so a stand-in beside an open objective leaves the quest Accepted. A held
/// objective is not waited for, nor is another stand-in, so a quest with several completes
/// the free ones that are open together, and a quest with no other required objective
/// completes at once. A script the client keeps closed (`0x140553790`) behind an objective
/// that is not done stays open for a later settle, and a done objective is not counted
/// again.
fn stand_in_scripts(
  settling settling: Settling,
  quest quest: quest_row.Quest,
  tables tables: table_store.Tables,
  arrival_objectives arrival_objectives: Set(Int),
  scripts scripts: ScriptRows,
  held_objectives held_objectives: Set(Int),
  now_ms now_ms: Int,
) -> Settling {
  let classified =
    list.index_map(quest.objectives, fn(objective, index) {
      #(
        index,
        objective,
        script_of(
          tables:,
          quest_id: quest.id,
          index:,
          objective:,
          arrival_objectives:,
          scripts:,
        ),
      )
    })
  let open_and_free = fn(settling: Settling, wanted: Script) {
    list.filter(classified, fn(triple) {
      triple.2 == wanted
      && !set.contains(held_objectives, { triple.1 }.objective_id)
      && quest_view.objective_open(
        view: quest_log.view(log: settling.log),
        quest:,
        index: triple.0,
      )
    })
  }
  let on_accept =
    list.fold(
      open_and_free(settling, StandInOnAccept),
      settling,
      fn(settling, triple) {
        set_count(
          settling:,
          quest:,
          index: triple.0,
          value: quest_row.completing_value(objective: triple.1),
          now_ms:,
        )
      },
    )
  let waiting = open_and_free(on_accept, StandInWithQuest)
  case
    waiting != []
    && other_required_objectives_done(
      log: on_accept.log,
      quest:,
      scripts: list.filter_map(classified, fn(triple) {
        case triple.2 {
          StandInOnAccept | StandInWithQuest -> Ok(triple.0)
          NotScripted
          | UsedByCreature
          | Optional
          | NamedAction
          | PlaceScript
          | KillScript
          | ClickScript
          | ToolScript -> Error(Nil)
        }
      }),
    )
  {
    True ->
      list.fold(waiting, on_accept, fn(settling, triple) {
        set_count(
          settling:,
          quest:,
          index: triple.0,
          value: quest_row.completing_value(objective: triple.1),
          now_ms:,
        )
      })
    False -> on_accept
  }
}

/// The rules the objective at `index` of the quest breaks as a visible script a creature
/// does not link, none when it is one: type 5 (`QuestObjective.type.5`, done only by the
/// server's 0x361), flag 0x8 clear (else it is a hidden script), flag 0x20 clear (else the
/// quest does not wait for it), and no creature linking it (`objective_link.is_linked`). A
/// marker does not break it: a marked one is a place script, a stand-in on accept or the
/// named action's (`script_of`). Its data is not read: the server completes it whatever the
/// data, which no client rule gives it.
pub fn visible_script_broken(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
  index index: Int,
  objective objective: quest_row.Objective,
) -> List(String) {
  list.flatten([
    case objective.kind == objective_kind.Scripted {
      True -> []
      False -> [
        "QuestObjective "
        <> int.to_string(objective.objective_id)
        <> " is of a type that is not 5 (a scripted objective)",
      ]
    },
    unplayed_broken(tables:, quest_id:, index:, objective:),
  ])
}

/// What keeps a content table's row from an objective of any kind: none when the player sees
/// it, its quest waits for it and no creature links it.
pub fn unplayed_broken(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
  index index: Int,
  objective objective: quest_row.Objective,
) -> List(String) {
  list.flatten([
    case int.bitwise_and(objective.flags, hidden_flag) != 0 {
      True -> ["flag 0x8 hides it, so it is a hidden script"]
      False -> []
    },
    case int.bitwise_and(objective.flags, quest_row.optional_flag) != 0 {
      True -> ["flag 0x20 makes it optional, so its quest does not wait for it"]
      False -> []
    },
    case objective_link.is_linked(tables:, quest_id:, index:) {
      True -> ["a creature links it, so that creature completes it"]
      False -> []
    },
  ])
}

/// Whether every required objective of the quest is done except the `scripts` and the
/// objectives the client keeps closed until a script is done: such an
/// objective is unreachable (`0x140553790`) while the script is not done, so waiting for
/// it would hold the script, and the quest, for ever.
fn other_required_objectives_done(
  log log: quest_log.QuestLog,
  quest quest: quest_row.Quest,
  scripts scripts: List(Int),
) -> Bool {
  let holding =
    list.filter(scripts, fn(index) {
      !quest_view.objective_done(view: quest_log.view(log: log), quest:, index:)
    })
  quest_log.required_objectives_done(
    log:,
    quest:,
    ignoring: list.append(
      scripts,
      quest_log.locked_behind(log:, quest:, holding:),
    ),
  )
}

/// Every open type 24 objective of the quest whose quest is finished done. A done
/// objective is not open, so it is not counted again.
fn finishes(
  settling settling: Settling,
  quest quest: quest_row.Quest,
  tables tables: table_store.Tables,
  numbers numbers: GameNumbers,
  unix_ms unix_ms: Int,
  now_ms now_ms: Int,
) -> Settling {
  quest_log.open_objectives(log: settling.log, quest:)
  |> list.filter(fn(open) {
    let #(_, objective) = open
    case objective_kind.finished_quest(objective.kind) {
      Ok(quest2_id) ->
        quest_log.finished(
          log: settling.log,
          quest_id: quest2_id.value,
          tables:,
          numbers:,
          unix_ms:,
        )
      Error(Nil) -> False
    }
  })
  |> list.fold(settling, fn(settling, open) {
    set_count(
      settling:,
      quest:,
      index: open.0,
      value: { open.1 }.count,
      now_ms:,
    )
  })
}

/// The open place objectives of the quest that the place completes or counts, again
/// while a pass opened an objective that the place reaches too: the type 22 objectives at
/// a marker, the place scripts (`script_of`, a held one left open) at a marker, the
/// optional type 22 ones with their required sibling, and the place-counted checklists'
/// units. A done objective is not counted again, which ends the loop.
fn arrivals(
  settling settling: Settling,
  quest quest: quest_row.Quest,
  tables tables: table_store.Tables,
  place place: Place,
  standing standing: fn() -> List(unit_standing.Standing),
  arrival_objectives arrival_objectives: Set(Int),
  scripts scripts: ScriptRows,
  held_objectives held_objectives: Set(Int),
  now_ms now_ms: Int,
) -> Settling {
  let at_markers =
    quest_log.open_objectives(log: settling.log, quest:)
    |> list.filter(fn(open) {
      let #(index, objective) = open
      {
        { is_place(objective:) && objective.count == 1 }
        || {
          script_of(
            tables:,
            quest_id: quest.id,
            index:,
            objective:,
            arrival_objectives:,
            scripts:,
          )
          == PlaceScript
          && !set.contains(held_objectives, objective.objective_id)
        }
      }
      && place_objective.at_marker(
        tables:,
        stored: scripts.stored_places,
        objective_id: objective.objective_id,
        place:,
      )
    })
    |> list.fold(settling, fn(settling, open) {
      set_count(
        settling:,
        quest:,
        index: open.0,
        value: { open.1 }.count,
        now_ms:,
      )
    })
  let with_siblings =
    quest_log.open_objectives(log: at_markers.log, quest:)
    |> list.filter(fn(open) {
      let #(_, objective) = open
      is_place(objective:)
      && objective.count == 1
      && int.bitwise_and(objective.flags, quest_row.optional_flag) != 0
      && required_sibling_arrived(
        settling: at_markers,
        quest:,
        tables:,
        place:,
        stored: scripts.stored_places,
        optional: objective,
      )
    })
    |> list.fold(at_markers, fn(settling, open) {
      set_count(
        settling:,
        quest:,
        index: open.0,
        value: { open.1 }.count,
        now_ms:,
      )
    })
  let counted =
    quest_log.open_objectives(log: with_siblings.log, quest:)
    |> list.fold(with_siblings, fn(settling, open) {
      place_objective.indexes_counted(
        tables:,
        objective_id: { open.1 }.objective_id,
        place:,
        standing:,
      )
      |> list.fold(settling, fn(settling, bit) {
        mark(settling:, quest:, index: open.0, bit:, now_ms:)
      })
    })
  case list.length(counted.progress) > list.length(settling.progress) {
    True ->
      arrivals(
        settling: counted,
        quest:,
        tables:,
        place:,
        standing:,
        arrival_objectives:,
        scripts:,
        held_objectives:,
        now_ms:,
      )
    False -> counted
  }
}

/// Whether the held objective is one of a place (type 22).
fn is_place(objective objective: quest_row.Objective) -> Bool {
  objective.kind == objective_kind.ReachPlace
}

/// Whether a required type 22 objective of the quest with the optional one's non-zero
/// data is done and its marker is where the player is. The optional objectives of the
/// tutorial's places (rotate the camera, follow the arrow, double-jump) hint at what a
/// position cannot show, and share the data, one server trigger, of the required
/// objective they hint at (`QuestObjective.type.22`).
fn required_sibling_arrived(
  settling settling: Settling,
  quest quest: quest_row.Quest,
  tables tables: table_store.Tables,
  place place: Place,
  stored stored: Dict(Int, List(place_objective.StoredPlace)),
  optional optional: quest_row.Objective,
) -> Bool {
  optional.data != 0
  && list.index_map(quest.objectives, fn(objective, index) {
    #(index, objective)
  })
  |> list.any(fn(sibling) {
    let #(index, objective) = sibling
    is_place(objective:)
    && objective.data == optional.data
    && int.bitwise_and(objective.flags, quest_row.optional_flag) == 0
    && quest_view.objective_progress(
      view: quest_log.view(log: settling.log),
      quest:,
      index:,
    )
    >= objective.count
    && place_objective.at_marker(
      tables:,
      stored:,
      objective_id: objective.objective_id,
      place:,
    )
  })
}

/// The bit of a checklist objective set, with its progress message when the bit was
/// not set. An objective that is not open takes nothing.
fn mark(
  settling settling: Settling,
  quest quest: quest_row.Quest,
  index index: Int,
  bit bit: Int,
  now_ms now_ms: Int,
) -> Settling {
  case quest_log.marked(log: settling.log, quest:, index:, bit:, now_ms:) {
    Ok(marked) if marked.changed ->
      Settling(log: marked.log, progress: [
        SendProgress(
          quest_id: quest.id,
          objective_index: index,
          progress: marked.progress,
        ),
        ..settling.progress
      ])
    Ok(_) | Error(Nil) -> settling
  }
}

/// A quest's log while it is settled and the progress messages so far, latest first.
type Settling {
  Settling(log: QuestLog, progress: List(Effect))
}

/// The count an objective takes from what the character holds: that of its `held_item` for a
/// type 4, 33 or 38 objective, the tradeskills a trainer teaches for a type 37 one, or
/// `Error(Nil)` for an objective of another type.
fn held_value(
  tables tables: table_store.Tables,
  objective objective: quest_row.Objective,
  items items: List(HeldItem),
  materials materials: List(HeldMaterial),
  tradeskills tradeskills: List(HeldTradeskill),
) -> Result(Int, Nil) {
  case held_item(tables:, objective:) {
    Ok(item2_id) ->
      Ok(quest_rules.held_count(tables:, items:, materials:, item2_id:))
    Error(Nil) if objective.kind == objective_kind.LearnTradeskills ->
      Ok(tradeskill_book.trainable_count(book: tradeskills, tables:))
    Error(Nil) -> Error(Nil)
  }
}

/// The Item2 whose held count a type 4, 33 or 38 objective takes as its progress, or
/// `Error(Nil)` for an objective of another type. A type 33 objective's schematic is a
/// row of the table (the tables test checks every one a quest names), so a missing row
/// ends the process; a type 38 objective's schematic may have no row (972 rows name none),
/// and then `Error(Nil)`.
fn held_item(
  tables tables: table_store.Tables,
  objective objective: quest_row.Objective,
) -> Result(Item2Id, Nil) {
  case
    objective_kind.collected_item(objective.kind),
    objective_kind.output_schematic(objective.kind)
  {
    Ok(item2_id), _ -> Ok(item2_id)
    Error(Nil), Ok(#(schematic_id, row)) -> {
      let schematic = tradeskill_schematic2.get(tables:, id: schematic_id)
      case row {
        objective_kind.RowRequired -> {
          let assert Ok(schematic) = schematic
            as "a type 33 objective names a TradeskillSchematic2 row"
          Ok(tradeskill_schematic2.item2_id_output(schematic))
        }
        objective_kind.RowMayBeMissing ->
          result.map(schematic, tradeskill_schematic2.item2_id_output)
      }
    }
    Error(Nil), Error(Nil) -> Error(Nil)
  }
}

/// The objective at `index` set to `value`, with its progress message when its progress
/// changed. Only a quest in the active list is settled and `index` is one of its
/// objectives, so the count is always taken.
fn set_count(
  settling settling: Settling,
  quest quest: quest_row.Quest,
  index index: Int,
  value value: Int,
  now_ms now_ms: Int,
) -> Settling {
  let assert Ok(counted) =
    quest_log.counted(log: settling.log, quest:, index:, value:, now_ms:)
    as "a settled quest is in the active list and the index is one of its objectives"
  Settling(log: counted.log, progress: case counted.changed {
    True -> [
      SendProgress(
        quest_id: quest.id,
        objective_index: index,
        progress: counted.progress,
      ),
      ..settling.progress
    ]
    False -> settling.progress
  })
}

/// Every open visit of the quest whose zone is among `zones` done, again while a visit
/// that the last one opened is not (`0x140553790`). Data 0 names no zone, though the
/// chain of zone 0 holds it. A visit of count 0 is done wherever the player stands, with
/// no zone to match, because the client's done test is the value at least the count
/// (`0x1406115a0`) and the value is 0: `set_count` gives it its done bit and, its
/// progress staying 0, no progress message. A done visit is not counted again, which
/// ends the loop.
fn visits(
  settling settling: Settling,
  quest quest: quest_row.Quest,
  zones zones: List(Int),
  now_ms now_ms: Int,
) -> Settling {
  let waiting =
    quest_log.open_objectives(log: settling.log, quest:)
    |> list.filter(fn(open) {
      let #(index, objective) = open
      case objective_kind.visited_zone(objective.kind) {
        Ok(zone) ->
          objective.count == 0
          || {
            zone.value != 0
            && list.contains(zones, zone.value)
            && quest_view.objective_progress(
              view: quest_log.view(log: settling.log),
              quest:,
              index:,
            )
            < objective.count
          }
        Error(Nil) -> False
      }
    })
  case waiting {
    [] -> settling
    _ ->
      list.fold(waiting, settling, fn(settling, open) {
        set_count(
          settling:,
          quest:,
          index: open.0,
          value: { open.1 }.count,
          now_ms:,
        )
      })
      |> visits(quest:, zones:, now_ms:)
  }
}

/// What follows the progress that made the quest Achieved: its state 2 (0x35c) and, for a quest
/// no creature receives, the server's completion (`completion_of`).
pub fn achieved(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
) -> List(Effect) {
  [
    SendState(quest_id:, state: achieved_state),
    ..completion_of(tables:, quest_id:)
  ]
}

/// The server's completion of the quest, when no creature receives it and the client's
/// turn-in does not take it (`communicator.completed_by_server`): the effect that follows
/// the 0x35c that makes it Achieved.
fn completion_of(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
) -> List(Effect) {
  let assert Ok(row) = quest2.get(tables:, id: Quest2Id(quest_id))
    as {
      "quest "
      <> int.to_string(quest_id)
      <> " of the log has a Quest2 row (the load fails without one)"
    }
  case communicator.completed_by_server(tables:, quest: row) {
    True -> [CompleteByServer(quest_id:)]
    False -> []
  }
}

/// The quests of the log that are Achieved and that the server completes, in quest id
/// order: what a login or an entry owes the player when the log already holds them.
pub fn server_completions(
  log log: QuestLog,
  tables tables: table_store.Tables,
) -> List(Int) {
  quest_view.active_ids(view: quest_log.view(log: log))
  |> list.filter(fn(quest_id) {
    quest_log.stored_state(log:, quest_id:) == achieved_state
    && completion_of(tables:, quest_id:) != []
  })
}

/// The messages the effects tell the client, in the effects' order: each progress as
/// 0x361 and each state as 0x35c. A completion by the server and a release send nothing.
pub fn frames(effects effects: List(Effect)) -> List(Frame) {
  list.filter_map(effects, fn(effect) {
    case effect {
      SendProgress(quest_id:, objective_index:, progress:) ->
        Ok(quest_log.quest_objective_progress_frame(
          quest_id:,
          objective_index:,
          progress:,
        ))
      SendState(quest_id:, state:) ->
        Ok(quest_log.quest_state_frame(quest_id:, state:, objective_id: 0))
      CompleteByServer(..) | ReleaseUnit(..) -> Error(Nil)
    }
  })
}

/// The type 10 objectives whose TargetGroup holds fewer spawns in the world (the world
/// database's stored rows and the units the server places) than the objective's count. Each
/// unit sets one bit, and a checklist is no objective in `objective_units.reused`, so none of
/// them reaches its count. The list is measured by objective_spawn_test
/// the_type_10_objectives_with_fewer_targets_than_their_count_are_the_ones_the_gap_names_test.
pub const short_group_objectives: List(Int) = [16_257]

/// The gap of those objectives, in the words of the coverage measure's type 10 reason and of
/// `gaps`.
pub fn short_group_gap() -> String {
  short_gap(which: "the type 10 objectives", ids: short_group_objectives)
  <> "; open: whether the world database's spawns for them are incomplete"
}

/// The gap of the objectives of these ids that hold fewer units than their count.
fn short_gap(which which: String, ids ids: List(Int)) -> String {
  "an objective whose TargetGroup holds fewer units in the world than its count never reaches its count, since each unit sets one bit: "
  <> which
  <> " "
  <> string.join(list.map(ids, int.to_string), with: ", ")
  <> ", over the world database's stored spawns and the units the server places"
}

/// The type 14 and 18 objectives whose TargetGroup holds fewer spawns in the world (the world
/// database's stored rows and the units the server places) than the objective's count: most
/// name no circle, so nothing is placed for them (`genesis_prime/map/objective_spawn`). The
/// list is measured by checklist_stand_test
/// a_checklist_objective_with_fewer_units_than_count_is_named_test.
pub const short_checklist_objectives: List(Int) = [
  1915,
  3673,
  3872,
  3913,
  4734,
  4832,
  5368,
  5370,
  5373,
  5868,
  5879,
  5884,
  5887,
  5901,
  5906,
  5913,
  5939,
  5940,
  6083,
  6111,
  6218,
  6298,
  6317,
  6319,
  6321,
  6351,
  6860,
  7207,
  7341,
  7355,
  9522,
  9964,
  10_011,
  10_076,
  10_225,
  14_039,
  14_063,
  14_435,
  14_540,
  14_940,
  14_941,
  15_008,
  15_009,
  15_010,
  15_014,
  15_064,
  15_177,
  15_195,
  15_207,
  15_241,
  15_360,
  15_366,
  16_136,
  16_140,
  16_235,
  17_863,
  18_310,
  18_329,
  18_560,
  18_620,
  18_639,
  18_729,
  18_750,
  18_992,
  18_997,
  21_151,
  21_152,
  21_342,
  21_351,
]

/// What the objectives count differently from the client, or by a guess.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Quest objectives",
      missing: "how the capacitors of the quest Tresayne's Late Arrival light is not known: the server lights all three with the fifth energy shard, and not one by one, as a guess",
    ),
    gap.Entry(
      area: "Quest objectives",
      missing: "the first goal of quest 7761, to burn eight corpses, is done as soon as the quest is accepted, with nothing burnt",
    ),
    gap.Entry(
      area: "Quest objectives",
      missing: "what raises a type 37 (learn tradeskills) objective: the client does not say, so the number of tradeskills the character knows of those a trainer teaches is the server's choice; the nine achievements of type 37 are not earned, so a player that already knows two is still offered the quest (Prerequisite 22591), which is complete at the accept",
    ),
    gap.Entry(
      area: "Quest objectives",
      missing: "what raises a type 38 (work order) objective: the client does not say, so the count of the schematic's output item the player carries is the server's guess, and the 972 rows with no TradeskillSchematic2 row count nothing",
    ),
    gap.Entry(
      area: "Quest objectives",
      missing: "a kill that counts for one of the 26 type 15 rows by a unit's cluster, for which the server has no unit data: only a kill by the objective's reward pane counts",
    ),
    gap.Entry(
      area: "Quest objectives",
      missing: "what raises a type 10 objective whose data names a TargetGroup: the client names no world event for it, so a use or a kill of a unit of the group sets the unit's bit, one bit for each spawn, as the server's guess; a kill of a unit the player's picture does not show has no bit and counts nothing",
    ),
    gap.Entry(area: "Quest objectives", missing: short_group_gap()),
    gap.Entry(
      area: "Quest objectives",
      missing: short_gap(
        which: "the type 14 and 18 objectives",
        ids: short_checklist_objectives,
      ),
    ),
    gap.Entry(
      area: "Quest objectives",
      missing: "what raises 35 of the 37 type 10 rows with data 0, the 5 type 10 rows whose data names no TargetGroup row and the 3 type 13 rows: their data names no unit, so no use or kill counts for them and only the server sets their progress; the other two type 10 rows with data 0 count a Flank Point that stands at a place",
    ),
    gap.Entry(
      area: "Quest objectives",
      missing: "a Flank Point of the quests 7664 and 8054 is secured on foot or mounted, from 4 m past its hit radius and at any height, all three guesses: retail is only known to count it in the quest's tank",
    ),
    gap.Entry(
      area: "Quest objectives",
      missing: "the tank of the quests 7664 and 8054 cannot be driven and cannot fight, its stomp does nothing, and the roots and Leachers of the quests do not come",
    ),
    gap.Entry(
      area: "Quest objectives",
      missing: "a kill that counts for a type 46 objective by a unit that holds the player on its threat list: the server reads hostility from the faction level and the character's reputation standings only, so a Neutral unit of the rank that the player kills counts nothing",
    ),
    gap.Entry(
      area: "Quest objectives",
      missing: "the unit the tool of quest 8604 is used on stays hostile and keeps its look and its name: the server applies none of the effects of types 9, 31 and 82 of Spell4 43164. Only the player who used it is refused a second use on that unit, and another player may still use it",
    ),
    gap.Entry(
      area: "Quest objectives",
      missing: "the place a spell-cast objective names: the cast counts wherever the player stands",
    ),
    gap.Entry(
      area: "Quest objectives",
      missing: "how many items the death of a creature linked to a virtual-item objective gives: no client row or retail record gives a number, so each Fangstem of quest 7388 gives one Fire Flower, as a guess",
    ),
    gap.Entry(
      area: "Quest objectives",
      missing: "whether Marcel Vinos (Creature2 41904) stays after quest 7176 is handed in: his row's own gate can never hold for the quest, so the server shows him while the quest is achieved or completed, the second as a guess",
    ),
    gap.Entry(
      area: "Quest objectives",
      missing: "when Brinlanya Moonstone of quest 6810 appears: her row names no condition, so the server shows her once the goal of the quest's data device is done, as a guess",
    ),
    gap.Entry(
      area: "Quest objectives",
      missing: "a way to finish quest 6585: its goal names Spell4 34169, which hits only a unit the player is not shown, so a press of the player's tool (Spell4 34168) is refused and counts nothing",
    ),
    gap.Entry(
      area: "Quest objectives",
      missing: "a cast of a spell aimed at the caster whose objective sets a reward pane: it counts at the go, not on a unit of the pane",
    ),
    gap.Entry(
      area: "Quest objectives",
      missing: "what completes a type 24 objective: the client's code does not show it, so the server reads it from the objective's text and title",
    ),
    gap.Entry(
      area: "Quest objectives",
      missing: "the zone a visit (type 17) counts for: the client reports the most specific zone it stands in and has no zone rule beyond the parent walk of prerequisite 26, so the server counts a visit when the objective's zone is the player's zone or one of its parents, which credits an inner area of the zone as a guess",
    ),
    gap.Entry(
      area: "Quest objectives",
      missing: "the zone the client reports for a visit: the server trusts it, because it has no zone for a point of the ground, so a modified client can report any zone and complete any visit",
    ),
    gap.Entry(
      area: "Quest objectives",
      missing: "a visit made by a ride (a taxi or a teleporter): the client sends its zone report only when it controls the move, and which zone it reports after a move the server controls is not known",
    ),
    gap.Entry(
      area: "Quest objectives",
      missing: "a count of 0 for an objective of a kind other than a script or a visit: the client's done test is the value at least the count, which a count of 0 meets at once, and the server checks that only for those two kinds",
    ),
    gap.Entry(
      area: "Quest objectives",
      missing: "the real trigger of 26 goals the player never sees and nothing in the game can count, each hidden and with no marker: the server finishes each once the quest's other required goals are done, as a temporary guess. 25 name no creature, reward pane or unit (types 10 and 14 with data 0 and type 32); one (QuestObjective 8565 of quest 5633, Into the Wild) is linked by one creature that has no spawn. A text says what 14 of the 25 counted; for the others that is not known",
    ),
    gap.Entry(
      area: "Quest objectives",
      missing: "the calls that the four hidden goals of quest 7380 time: they do not come at 3, 6, 8 and 10 scrolls",
    ),
    gap.Entry(
      area: "Quest objectives",
      missing: "the look of what a hidden goal counts one by one: the forges of quest 7911 do not look destroyed until the quest is Achieved, and the drills of quest 4753 do not vanish one by one",
    ),
    gap.Entry(
      area: "Quest objectives",
      missing: "what the Field Journal Pages of quests 7752 and 8076 count: using one counts nothing",
    ),
    gap.Entry(
      area: "Quest objectives",
      missing: "a way to finish quest 9958: its hidden goal 19035, which Pele's Torso, Leg and Arm (Creature2 70247 to 70249) link, counts no use of them",
    ),
    gap.Entry(
      area: "Quest objectives",
      missing: "a way to finish quests 4812 and 6794: the creature of the first goal of 4812 is offered behind a prerequisite, the second goal of 6794 is one only an instance run could complete, and its hidden goal 11509, which three creatures link, counts no use of them",
    ),
    gap.Entry(
      area: "Quest objectives",
      missing: "the real trigger of a required objective the server has no script for (a hidden one, or a visible one with a marker): the server completes it when the quest is accepted or opened, or once the quest's other required objectives are done, as a guess",
    ),
  ]
}
