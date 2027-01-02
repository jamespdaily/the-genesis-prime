//// The tutorial bot's plan for every type 5 and type 32 slot of the client's whole tables
//// (`bots/quest_plan.slot_action`), against what the server does with the slot. The planner
//// and the server's rules must agree: a wait the server never ends would leave the bot
//// waiting for ever, and a visit, a kill or a use the server does not count would leave it
//// at work that does nothing. The expected values are the server's own rules, run over the
//// same rows and the sets its migrations seed (`objective.settle`, `objective.counts`) and
//// the held set: nothing here reads the planner's choice of class.
////
//// How many slots each class holds is the coverage measure's to say (posted on the issue
//// that built this); here a class that holds none fails, so no claim below is empty.

import bots/quest_plan.{
  AwaitUpdate, DestroyTurret, HeldObjective, NoChecklistWay, NoToolUnit,
  NoVirtualWay, Press, PressOneOf, Slay, StandIn, Stop, UnhandledObjective,
  UseTool, UseToolAlone, UseUnit, Visit,
}
import bots/route_bot/moving
import genesis_prime/character/quest/objective
import genesis_prime/character/quest/place_objective
import genesis_prime/character/quest/virtual_pane
import genesis_prime/data/kind/objective_kind
import genesis_prime/data/table/creature2
import genesis_prime/data/table/creature2_display_group_entry
import genesis_prime/data/table/creature2_display_info
import genesis_prime/data/table/id.{
  Creature2DifficultyId, Creature2DisplayInfoId, Creature2Id, QuestObjectiveId,
  RaceId, Spell4Id,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2
import genesis_prime/data/table/quest_objective
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_effects
import genesis_prime/data/world/start_place
import genesis_prime/data/world/target_group
import genesis_prime/shared/combat/hit_radius
import genesis_prime/shared/quest/objective_action
import genesis_prime/shared/quest/objective_event.{CastTarget}
import genesis_prime/shared/quest/objective_link
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/spell/activate
import genesis_prime/shared/spell/spell_plan.{type Limits, Limits}
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/set
import gleam/string
import support/client_tables
import support/fixture_tables
import support/place_support
import support/planted_table.{Integer}
import support/quest_plan_support
import support/quest_support
import support/settle_support
import tools/owned_test
import unitest

/// A required type 5 or type 32 slot of a quest of the tables.
type Slot {
  Slot(quest: quest_row.Quest, index: Int, objective: quest_row.Objective)
}

/// Each required slot of type 5 or 32 that a quest of the tables holds, in quest then slot
/// order. An optional slot (flag 0x20) is one the planner never works on.
fn required_slots(tables tables: table_store.Tables) -> List(Slot) {
  quest2.all(tables)
  |> list.flat_map(fn(row) {
    case quest_row.quest_of(tables:, id: { quest2.id(row) }.value) {
      Ok(quest) ->
        list.index_map(quest.objectives, fn(objective, index) {
          Slot(quest:, index:, objective:)
        })
      Error(..) -> []
    }
  })
  |> list.filter(fn(slot) {
    let scripted = case slot.objective.kind {
      objective_kind.Scripted | objective_kind.CollectVirtualItem(..) -> True
      _ -> False
    }
    scripted
    && !quest_row.has_flag(
      flags: slot.objective.flags,
      flag: quest_row.optional_flag,
    )
  })
}

/// What a slot is as a pair, for a failure line: its quest and its slot.
fn named(slot slot: Slot) -> #(Int, Int) {
  #(slot.quest.id, slot.index)
}

/// The QuestObjective row's type number of the slot.
fn type_number(tables tables: table_store.Tables, slot slot: Slot) -> Int {
  let assert Ok(row) =
    quest_objective.get(
      tables:,
      id: QuestObjectiveId(slot.objective.objective_id),
    )
    as "the slot's objective is a row of the tables"
  row.type_
}

pub fn every_type_5_and_32_slot_the_planner_plays_is_one_the_server_counts_and_every_stop_names_its_reason_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  // The goals nothing can count, as the load derives them where every creature stands.
  let sources =
    quest_plan_support.finishing_hidden(
      sources: quest_plan_support.sources_over(tables:),
      standing: quest_plan_support.everyone_spawned(tables:),
    )
  let scripts = sources.scripts
  let planned =
    list.map(required_slots(tables:), fn(slot) {
      #(
        slot,
        quest_plan.slot_action(
          sources:,
          quest_id: slot.quest.id,
          slot: slot.index,
          objective: slot.objective,
          stored: 0,
        ),
      )
    })
  let waits =
    list.filter(planned, fn(pair) {
      case pair.1 {
        AwaitUpdate(StandIn(..)) -> True
        _ -> False
      }
    })
  let visits =
    list.filter_map(planned, fn(pair) {
      case pair.1 {
        Visit(place:, ..) -> Ok(#(pair.0, place))
        _ -> Error(Nil)
      }
    })
  let kills =
    list.filter_map(planned, fn(pair) {
      case pair.1 {
        Slay(creatures:, ..) -> Ok(#(pair.0, creatures))
        DestroyTurret(creature:, ..) -> Ok(#(pair.0, [creature]))
        _ -> Error(Nil)
      }
    })
  // A press of several creatures a quest link names is a use of each, as a press of one is.
  let linked = fn(slot: Slot, ways: List(quest_plan.Way)) {
    let creatures =
      objective_link.creatures_linked(
        tables:,
        quest_id: slot.quest.id,
        index: slot.index,
      )
    list.all(ways, fn(way) {
      list.any(creatures, fn(creature) { creature.value == way.creature })
    })
  }
  let uses =
    list.flat_map(planned, fn(pair) {
      case pair.1 {
        UseUnit(creature:, ..) | Press(creature:, ..) -> [#(pair.0, creature)]
        PressOneOf(ways:, ..) ->
          case linked(pair.0, ways) {
            True -> list.map(ways, fn(way) { #(pair.0, way.creature) })
            False -> []
          }
        _ -> []
      }
    })
  let stops =
    list.filter_map(planned, fn(pair) {
      case pair.1 {
        Stop(reason) -> Ok(#(pair.0, reason))
        _ -> Error(Nil)
      }
    })
  let other =
    list.filter(planned, fn(pair) {
      case pair.1 {
        AwaitUpdate(StandIn(..))
        | Visit(..)
        | Slay(..)
        | DestroyTurret(..)
        | UseUnit(..)
        | Press(..)
        | PressOneOf(..)
        | UseTool(..)
        | UseToolAlone(..)
        | Stop(..) -> False
        _ -> True
      }
    })
    |> list.map(fn(pair) { named(pair.0) })
  assert other == []
    as {
      "slots planned as an action no class of a type 5 or 32 slot has, as quest and slot: "
      <> string.inspect(other)
    }
  assert waits != [] as "some slot is a stand-in the bot waits for"
  assert visits != [] as "some slot is a place script the bot visits"
  assert kills != [] as "some slot is a kill script the bot slays"
  assert uses != []
    as "some slot is a click script or a linked one the bot uses"

  // A wait: the server credits it once the player has done the rest of the quest.
  let uncredited =
    list.group(waits, fn(pair) { { pair.0 }.quest.id })
    |> dict.to_list
    |> list.flat_map(fn(entry) {
      let slots = list.map(entry.1, fn(pair) { pair.0 })
      let assert [first, ..] = slots as "a group holds a slot"
      let sent =
        settle_support.sent_over_settles(
          tables:,
          quest: first.quest,
          scripts: list.map(slots, fn(slot) { slot.index }),
          place: place_support.live_character_place(),
          arrivals: scripts.arrivals,
          rows: scripts.rows,
          held: set.to_list(scripts.held),
          done_mask: 0,
          sent: [],
        )
      list.filter(slots, fn(slot) { !list.contains(sent, slot.index) })
      |> list.map(named)
    })
  assert uncredited == []
    as {
      "stand-in slots the settles never credit, as quest and slot: "
      <> string.inspect(uncredited)
    }

  // A visit: the server counts the player's arrival at the place the bot walks to.
  let unvisited =
    list.filter(visits, fn(visit) {
      let #(slot, place) = visit
      let sent =
        settle_support.sent_over_settles(
          tables:,
          quest: slot.quest,
          scripts: [slot.index],
          place:,
          arrivals: scripts.arrivals,
          rows: scripts.rows,
          held: set.to_list(scripts.held),
          done_mask: 0,
          sent: [],
        )
      !list.contains(sent, slot.index)
    })
    |> list.map(fn(visit) { named(visit.0) })
  assert unvisited == []
    as {
      "place scripts whose arrival the server does not count, as quest and slot: "
      <> string.inspect(unvisited)
    }

  // A slay: a kill of each creature it names counts for the slot.
  let uncounted_kills =
    list.flat_map(kills, fn(kill) {
      let #(slot, creatures) = kill
      list.filter(creatures, fn(creature) {
        !objective.counts(
          tables:,
          event: objective_event.Killed(
            target: quest_plan_support.unit_of(tables:, creature:),
            checklist_index: -1,
            difficulty: Creature2DifficultyId(0),
            hostile: False,
          ),
          quest_id: slot.quest.id,
          index: slot.index,
          objective: slot.objective,
          scripts: scripts.rows,
        )
      })
      |> list.map(fn(creature) { #(named(slot), creature) })
    })
  assert uncounted_kills == []
    as {
      "creatures a slay names whose kill the server does not count, as quest, slot and creature: "
      <> string.inspect(uncounted_kills)
    }

  // A use or a press: a use of the creature counts for the slot.
  let uncounted_uses =
    list.filter(uses, fn(use_) {
      let #(slot, creature) = use_
      !objective.counts(
        tables:,
        event: objective_event.Used(
          target: quest_plan_support.unit_of(tables:, creature:),
          checklist_index: 0,
          unit: quest_support.unit_ref(unit_id: 1),
          by_item: False,
        ),
        quest_id: slot.quest.id,
        index: slot.index,
        objective: slot.objective,
        scripts: scripts.rows,
      )
    })
    |> list.map(fn(use_) { #(named(use_.0), use_.1) })
  assert uncounted_uses == []
    as {
      "creatures a use or press names whose use the server does not count, as quest, slot and creature: "
      <> string.inspect(uncounted_uses)
    }

  // A press with no target: a cast of the spell with no unit counts for the slot.
  let alone =
    list.filter_map(planned, fn(pair) {
      case pair.1 {
        UseToolAlone(spell4_id:, ..) -> Ok(#(pair.0, spell4_id))
        _ -> Error(Nil)
      }
    })
  assert alone != [] as "some slot is a press with no target"
  let uncounted_alone =
    list.filter(alone, fn(press) {
      let #(slot, spell4_id) = press
      !objective.counts(
        tables:,
        event: objective_event.Cast(
          spell4_id: Spell4Id(spell4_id),
          target: None,
        ),
        quest_id: slot.quest.id,
        index: slot.index,
        objective: slot.objective,
        scripts: scripts.rows,
      )
    })
    |> list.map(fn(press) { named(press.0) })
  assert uncounted_alone == []
    as {
      "slots pressed with no target whose cast the server does not count, as quest and slot: "
      <> string.inspect(uncounted_alone)
    }

  // A press of several ways: a spell effect advances the slot, and each creature it names
  // has an activate column whose spell holds that effect (`Spell4Effects.effectType.42`:
  // the quest and the slot), so the server counts the slot at the go.
  let presses =
    list.filter_map(planned, fn(pair) {
      case pair.1 {
        PressOneOf(ways:, ..) ->
          case linked(pair.0, ways) {
            True -> Error(Nil)
            False -> Ok(#(pair.0, ways))
          }
        _ -> Error(Nil)
      }
    })
  assert presses != [] as "some slot is a press of the spell that advances it"
  let advances =
    spell4_effects.all(tables)
    |> list.filter(fn(effect) { effect.effect_type == 42 })
    |> list.map(fn(effect) {
      #(effect.spell_id, effect.data_bits00, effect.data_bits01)
    })
    |> set.from_list
  let uncounted_presses =
    list.flat_map(presses, fn(press) {
      let #(slot, ways) = press
      list.filter(ways, fn(way) {
        let assert Ok(row) =
          creature2.get(tables:, id: Creature2Id(way.creature))
          as "a creature the plan presses is a row of the tables"
        !list.any(activate.creature_of(row:).columns, fn(column) {
          set.contains(advances, #(column.spell4_id, slot.quest.id, slot.index))
        })
      })
      |> list.map(fn(way) { #(named(slot), way.creature) })
    })
  assert uncounted_presses == []
    as {
      "creatures a press names whose spell does not advance the slot, as quest, slot and creature: "
      <> string.inspect(uncounted_presses)
    }

  // A stop names its quest and slot and says why: the server holds the slot open, or the
  // slot has no action (no creature in its pane, no marker the server can place a unit at,
  // no creature that links it, a named action, or a virtual item no pane creature counts).
  let misnamed =
    list.filter(stops, fn(stop) {
      let #(slot, reason) = stop
      case reason {
        HeldObjective(quest_id:, slot: index) ->
          #(quest_id, index) != named(slot)
          || !set.contains(scripts.held, slot.objective.objective_id)
        UnhandledObjective(quest_id:, slot: index, type_number: number) ->
          #(quest_id, index) != named(slot)
          || number != type_number(tables:, slot:)
          || set.contains(scripts.held, slot.objective.objective_id)
        NoToolUnit(quest_id:, slot: index) ->
          #(quest_id, index) != named(slot)
          || !set.contains(scripts.rows.tools, slot.objective.objective_id)
        NoVirtualWay(quest_id:, slot: index, class:) ->
          #(quest_id, index) != named(slot)
          || !objective_kind.is_virtual_item(slot.objective.kind)
          || objective_link.is_linked(
            tables:,
            quest_id: slot.quest.id,
            index: slot.index,
          )
          || set.contains(scripts.held, slot.objective.objective_id)
          || set.contains(scripts.rows.tools, slot.objective.objective_id)
          || set.contains(
            scripts.rows.virtual_panes,
            slot.objective.objective_id,
          )
          || !virtual_stop_holds(tables:, slot:, class:)
        _ -> True
      }
    })
    |> list.map(fn(stop) {
      #(named(stop.0), quest_plan.describe(reason: stop.1))
    })
  assert misnamed == []
    as {
      "stops that do not name their own quest and slot, or whose reason does not hold, as quest, slot and reason: "
      <> string.inspect(misnamed)
    }
  assert list.any(stops, fn(stop) {
    case stop.1 {
      HeldObjective(..) -> True
      _ -> False
    }
  })
    as "some slot is one the server holds open"
  assert list.any(stops, fn(stop) {
    case stop.1 {
      NoVirtualWay(..) -> True
      _ -> False
    }
  })
    as "some slot is a virtual item no creature links that the server does not count"

  // Every held slot is a stop, never a wait or a work the server would not count.
  let held_but_played =
    list.filter(planned, fn(pair) {
      set.contains(scripts.held, { pair.0 }.objective.objective_id)
      && case pair.1 {
        Stop(HeldObjective(..)) -> False
        _ -> True
      }
    })
    |> list.map(fn(pair) { named(pair.0) })
  assert held_but_played == []
    as {
      "held slots the bot plays or waits for, as quest and slot: "
      <> string.inspect(held_but_played)
    }

  // A stop for a reason other than a held slot is a slot with no way to play it: it is no
  // stand-in (the settles credit those), and its place or its pane has nothing to go to.
  let stopped_with_a_way =
    list.filter(stops, fn(stop) {
      let #(slot, reason) = stop
      case reason {
        UnhandledObjective(..) -> has_a_way(tables:, scripts:, slot:)
        _ -> False
      }
    })
    |> list.map(fn(stop) { named(stop.0) })
  assert stopped_with_a_way == []
    as {
      "slots stopped for want of an action that have one, as quest and slot: "
      <> string.inspect(stopped_with_a_way)
    }
  Nil
}

/// Whether the stop a type 32 slot that no creature links is planned with is one its rows
/// allow. It is read from the reward pane, the creatures the pane lists, the spell effects
/// that name the slot and the quest's other such slots, and not from the rule that decides it
/// (`virtual_pane`): the stored spawns that rule also reads are not in the tables, so a stop
/// they decide is held only to what each such stop needs, a pane that lists a creature.
fn virtual_stop_holds(
  tables tables: table_store.Tables,
  slot slot: Slot,
  class class: virtual_pane.Stop,
) -> Bool {
  let pane_set = slot.objective.reward_pane != 0
  let lists_creature =
    target_group.listed_creatures(tables:, group: slot.objective.reward_pane)
    != []
  let cast =
    objective_action.by_effect(
      tables:,
      quest_id: slot.quest.id,
      index: slot.index,
    )
  let sibling =
    list.index_map(slot.quest.objectives, fn(objective, index) {
      index != slot.index
      && objective_kind.is_virtual_item(objective.kind)
      && !objective_link.is_linked(tables:, quest_id: slot.quest.id, index:)
    })
    |> list.any(fn(is_sibling) { is_sibling })
  case class {
    virtual_pane.NamedByCast -> cast
    virtual_pane.NoPane -> !cast && !pane_set
    virtual_pane.PaneListsNoCreature -> !cast && pane_set && !lists_creature
    virtual_pane.NoPaneCreatureStands
    | virtual_pane.NotFought
    | virtual_pane.PressedNotKilled -> !cast && lists_creature
    virtual_pane.QuestHasAStoppedSlot -> !cast && lists_creature && sibling
  }
}

/// Whether the slot has a way the server counts, by the rows alone: a stand-in the settles
/// credit, a place script with a marker or a stored place a unit can be placed at, a kill or click script
/// whose reward pane lists a creature, or a slot a creature links.
fn has_a_way(
  tables tables: table_store.Tables,
  scripts scripts: quest_plan.Scripts,
  slot slot: Slot,
) -> Bool {
  let class =
    objective.script_of(
      tables:,
      quest_id: slot.quest.id,
      index: slot.index,
      objective: slot.objective,
      arrival_objectives: scripts.arrivals,
      scripts: scripts.rows,
    )
  let listed =
    target_group.listed_creatures(tables:, group: slot.objective.reward_pane)
    != []
  case class {
    objective.StandInOnAccept | objective.StandInWithQuest -> True
    objective.UsedByCreature ->
      objective_link.creatures_linked(
        tables:,
        quest_id: slot.quest.id,
        index: slot.index,
      )
      != []
    objective.PlaceScript ->
      case
        quest_objective.get(
          tables:,
          id: QuestObjectiveId(slot.objective.objective_id),
        )
      {
        Ok(row) ->
          list.any(
            place_objective.places_of(
              tables:,
              stored: scripts.rows.stored_places,
              objective: row,
            ),
            fn(location) {
              case start_place.of_row(row: location) {
                Ok(_) -> True
                Error(Nil) -> False
              }
            },
          )
        Error(..) -> False
      }
    objective.KillScript | objective.ClickScript | objective.ToolScript ->
      listed
    objective.NamedAction | objective.Optional | objective.NotScripted ->
      case slot.objective.kind {
        objective_kind.CollectVirtualItem(..) ->
          objective_link.creatures_linked(
            tables:,
            quest_id: slot.quest.id,
            index: slot.index,
          )
          != []
        _ -> False
      }
  }
}

/// Whether a player standing where the bot presses a tool's button at the creature is within
/// the spell's limits by the server's own test (`activate.range_of`). The bot stands
/// `moving.tool_distance` from the creature's place; the player's radius is a
/// Human's (1.2, the same for the eight player races) and the creature's is the largest
/// hit radius among the displays of its group, since the one it stands with is the first
/// of them, a server choice: the widest is the worst case for the minimum range.
fn stands_in_reach(
  tables tables: table_store.Tables,
  creature creature: Int,
  limits limits: Limits,
) -> Bool {
  let assert Ok(row) = creature2.get(tables:, id: Creature2Id(creature))
    as "the creature is one of the tables"
  let target_radius =
    creature2_display_group_entry.all(tables)
    |> list.filter(fn(entry) {
      entry.creature2_display_group_id == row.creature2_display_group_id
    })
    |> list.filter_map(fn(entry) {
      creature2_display_info.get(
        tables:,
        id: Creature2DisplayInfoId(entry.creature2_display_info_id),
      )
      |> result.map(fn(display) { hit_radius.of_creature(display:) })
    })
    |> list.fold(0.0, float.max)
  let at = fn(x) {
    place_support.at(world_id: 3460, world_zone_id: 6009, x:, y: 0.0, z: 0.0)
  }
  activate.range_of(
    limits:,
    caster: activate.Body(
      place: at(moving.tool_distance(limits:)),
      radius: hit_radius.of_playing(tables:, race_id: RaceId(1)),
    ),
    target: activate.Body(place: at(0.0), radius: target_radius),
  )
  == activate.Within
}

pub fn a_tool_slot_is_pressed_at_the_nearest_unit_of_its_pane_until_its_count_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let sources = quest_plan_support.sources_over(tables:)
  let rows = sources.scripts.rows
  assert set.size(rows.tools) == 21
    as "the tool table the migrations seed holds the 21 rows"
  let slots =
    list.filter(required_slots(tables:), fn(slot) {
      set.contains(rows.tools, slot.objective.objective_id)
    })
  assert list.length(slots) == 20
    as "each type 5 row is a required slot of one quest; the checklist row 13987 is no scripted slot"
  // The two rows with no pane ask for no unit: they are the extractor robot's
  // (`the_bot_presses_the_extractor_button_at_its_marker_test`).
  let #(with_no_pane, slots) =
    list.partition(slots, fn(slot) { slot.objective.reward_pane == 0 })
  assert list.map(with_no_pane, fn(slot) { slot.objective.objective_id })
    == [9215, 9219]
    as "the rows with no pane"
  assert list.all(with_no_pane, fn(slot) {
    case
      quest_plan.slot_action(
        sources:,
        quest_id: slot.quest.id,
        slot: slot.index,
        objective: slot.objective,
        stored: 0,
      )
    {
      UseToolAlone(..) -> True
      _ -> False
    }
  })
    as "a row with no pane is a press with no target"
  let wrong =
    list.filter_map(slots, fn(slot) {
      let planned =
        quest_plan.slot_action(
          sources:,
          quest_id: slot.quest.id,
          slot: slot.index,
          objective: slot.objective,
          stored: 0,
        )
      let pane =
        target_group.listed_creatures(
          tables:,
          group: slot.objective.reward_pane,
        )
      case planned {
        UseTool(
          quest_id:,
          slot: index,
          spell4_id:,
          creatures:,
          cast_ms:,
          limits:,
          ..,
        ) -> {
          let assert Ok(spell) = spell4.get(tables:, id: Spell4Id(spell4_id))
            as "the tool's spell has a Spell4 row"
          let in_reach =
            limits == spell_plan.limits_of(row: spell)
            && list.all(creatures, fn(creature) {
              stands_in_reach(tables:, creature:, limits:)
            })
          let counted =
            list.all(creatures, fn(creature) {
              objective.counts(
                tables:,
                event: objective_event.Cast(
                  spell4_id: Spell4Id(spell4_id),
                  target: Some(CastTarget(
                    unit: quest_plan_support.unit_of(tables:, creature:),
                    ref: quest_support.unit_ref(unit_id: 1),
                    checklist_index: -1,
                  )),
                ),
                quest_id: slot.quest.id,
                index: slot.index,
                objective: slot.objective,
                scripts: rows,
              )
            })
          case
            #(quest_id, index) == named(slot)
            && creatures == pane
            && creatures != []
            && cast_ms == spell.cast_time
            && counted
            && in_reach
          {
            True -> Error(Nil)
            False -> Ok(#(named(slot), planned))
          }
        }
        _ -> Ok(#(named(slot), planned))
      }
    })
  assert wrong == []
    as {
      "tool slots not planned as the press of the pane's creatures by the spell the server counts, in the cast time and within the range limits of the spell, as quest, slot and action: "
      <> string.inspect(wrong)
    }

  // Quest 5041's objective 7367 counts 5 (a tool of Spell4 28447, castTime 1500, at the seven
  // creatures of TargetGroup 2049): each count short of it asks one more press, never a wait.
  let pane = [19_895, 19_897, 19_894, 20_781, 61_852, 61_854, 61_855]
  list.each([0, 1, 2, 3, 4], fn(pressed) {
    assert quest_plan.next(
        sources:,
        log: quest_plan_support.heard(
          frames: quest_plan_support.holding(quest: 5041, credits: [
            #(0, pressed),
          ]),
        ),
      )
      == UseTool(
        5041,
        0,
        28_447,
        pane,
        1500,
        Limits(min: 0.0, max: 20.0, vertical: -1.0),
        None,
      )
      as { int.to_string(pressed) <> " of 5 is asked one press more" }
  })
}

// A goal the client gives no marker: the bot walks to the place stored for it (migration
// 0199), 9088 at the landing 24938 and 12734 at its first wing, 25459.
pub fn the_bot_walks_to_a_place_goals_stored_place_test() -> Nil {
  use <- owned_test.run(30_000)
  let sources = quest_plan_support.sources()
  let stored_at = fn(id) {
    place_objective.StoredPlace(world_location2_id: id, reach: None)
  }
  let stored =
    dict.from_list([
      #(9088, [stored_at(24_938)]),
      #(12_734, [stored_at(25_459), stored_at(25_993)]),
    ])
  let sources =
    quest_plan.Sources(
      ..sources,
      scripts: quest_plan.Scripts(
        ..sources.scripts,
        rows: objective.ScriptRows(
          ..sources.scripts.rows,
          stored_places: stored,
        ),
      ),
    )
  // #(quest, the goal, the place)
  list.each([#(5992, 9088, 24_938), #(6880, 12_734, 25_459)], fn(row) {
    let #(quest_id, objective_id, place) = row
    let assert Ok(quest) =
      quest_row.quest_of(tables: sources.tables, id: quest_id)
    let assert [first, ..] = quest.objectives
    assert first.objective_id == objective_id
    assert quest_plan.slot_action(
        sources:,
        quest_id:,
        slot: 0,
        objective: first,
        stored: 0,
      )
      == quest_plan.Visit(
        quest_id:,
        slot: 0,
        place: quest_plan_support.place_of(place),
      )
  })
}

/// A goal a press of a spell counts: its quest and slot, the spell, and the creatures the press
/// is aimed at (`TargetGroup`, the goal's pane, or for 7782's checklist its own group 4906).
type PressedGoal {
  PressedGoal(quest: Int, slot: Int, spell4_id: Int, group: Int)
}

pub fn the_bot_presses_the_button_of_a_goal_a_spell_advances_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let sources = quest_plan_support.sources_over(tables:)
  // Rows 166903, 93960, 87410 and 59362 advance the first four; 41170 names quest 7782 and
  // its cast group is the checklist's group.
  list.each(
    [
      PressedGoal(quest: 7402, slot: 0, spell4_id: 39_619, group: 6776),
      PressedGoal(quest: 8000, slot: 0, spell4_id: 41_780, group: 4764),
      PressedGoal(quest: 6650, slot: 2, spell4_id: 39_690, group: 3627),
      PressedGoal(quest: 5825, slot: 0, spell4_id: 31_748, group: 3618),
      PressedGoal(quest: 7782, slot: 1, spell4_id: 41_170, group: 4906),
    ],
    fn(goal) {
      let objective =
        quest_support.objective_at(
          tables:,
          quest_id: goal.quest,
          index: goal.slot,
        )
      let assert Ok(spell) = spell4.get(tables:, id: Spell4Id(goal.spell4_id))
        as "the spell has a Spell4 row"
      assert quest_plan.slot_action(
          sources:,
          quest_id: goal.quest,
          slot: goal.slot,
          objective:,
          stored: 0,
        )
        == UseTool(
          quest_id: goal.quest,
          slot: goal.slot,
          spell4_id: goal.spell4_id,
          creatures: target_group.listed_creatures(tables:, group: goal.group),
          cast_ms: spell.cast_time,
          limits: spell_plan.limits_of(row: spell),
          wound: None,
        )
        as {
          "quest "
          <> int.to_string(goal.quest)
          <> "'s slot is the press of Spell4 "
          <> int.to_string(goal.spell4_id)
        }
    },
  )
}

pub fn the_bot_presses_the_extractor_button_at_its_marker_test() -> Nil {
  use <- owned_test.run(60_000)
  let sources = quest_plan_support.sources()
  // Spell4 31895 has castTime 1500, and the first marker of 9215 and 9219 is WorldLocation2
  // 19453.
  list.each([#(5887, 9215), #(5888, 9219)], fn(row) {
    let #(quest_id, objective_id) = row
    let objective =
      quest_support.objective_at(tables: sources.tables, quest_id:, index: 0)
    assert objective.objective_id == objective_id
    assert quest_plan.slot_action(
        sources:,
        quest_id:,
        slot: 0,
        objective:,
        stored: 0,
      )
      == quest_plan.UseToolAlone(
        quest_id:,
        slot: 0,
        spell4_id: 31_895,
        place: quest_plan_support.place_of(19_453),
        cast_ms: 1500,
      )
      as {
        "quest "
        <> int.to_string(quest_id)
        <> "'s first goal is the press with no target at its marker"
      }
  })
}

/// A kill goal of a creature the client holds Friendly, and what the bot does for it.
type FriendlyCase {
  FriendlyCase(
    why: String,
    sources: quest_plan.Sources,
    quest: Int,
    slot: Int,
    action: quest_plan.Action,
  )
}

pub fn the_bot_fights_a_friendly_kill_target_that_fights_on_sight_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let standing = fn(sources, creatures) {
    quest_plan_support.with_units(
      sources:,
      units: list.map(creatures, fn(creature) {
        quest_plan_support.unit_of(tables:, creature:)
      }),
    )
  }
  let exile = quest_plan_support.zone_sources_over(tables:, spawned: set.new())
  let dominion =
    quest_plan_support.dominion_zone_sources_over(tables:, spawned: set.new())
  // Creature2 26042 (the Silverscale Dreadnaught) is of faction 219, Friendly To All, has
  // flags 16388 (bit 0 clear), uiFlags 0 and no activate spell, and the kill goals 8936 and
  // 8938 name it (`combatant.fights_on_sight`). Creature2 24255 and 24452 are of faction 219
  // too and have the activate spell 35719, so they are pressed.
  let cases = [
    FriendlyCase(
      why: "the Exile's Dreadnaught fights on sight, so it is fought",
      sources: standing(exile, [26_042]),
      quest: 5895,
      slot: 1,
      action: quest_plan.Slay(5895, 1, [26_042]),
    ),
    FriendlyCase(
      why: "the Dominion's Dreadnaught fights on sight, so it is fought",
      sources: standing(dominion, [26_042]),
      quest: 5896,
      slot: 1,
      action: quest_plan.Slay(5896, 1, [26_042]),
    ),
    FriendlyCase(
      why: "a friendly creature with an activate spell does not fight on sight, so it is pressed",
      sources: standing(dominion, [24_255, 24_452]),
      quest: 5583,
      slot: 0,
      action: PressOneOf(5583, 0, [
        quest_plan.Way(24_255, 1000),
        quest_plan.Way(24_452, 1000),
      ]),
    ),
  ]
  list.each(cases, fn(row) {
    assert quest_plan_support.plan_at(
        sources: row.sources,
        quest: row.quest,
        slot: row.slot,
      )
      == row.action
      as row.why
  })
  // uiFlags bit 0x4000 makes the client refuse a unit as a target, so the Dreadnaught with it
  // is not fought.
  fixture_tables.changes(
    edits: [#("Creature2", 26_042, [#("uiFlags", Integer(16_384))])],
    body: fn(changed) {
      let assert Stop(NoChecklistWay(quest_id: 5895, slot: 1, ..)) =
        quest_plan_support.plan_at(
          sources: standing(
            quest_plan_support.zone_sources_over(
              tables: changed,
              spawned: set.new(),
            ),
            [26_042],
          ),
          quest: 5895,
          slot: 1,
        )
        as "a friendly creature the client refuses as a target is not fought"
      Nil
    },
  )
}

// The last goal of "I Shall Call Her..." (quests 7668 and 8058, slot 4) is a row of the
// kill table: the bot kills the standing creatures of its pane, TargetGroup 12709, of which
// 37962 is in group 12708 and 62182 only in the deeper 12719.
pub fn the_bot_kills_for_the_big_mama_goal_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let sources =
    quest_plan_support.with_units(
      sources: quest_plan_support.sources(),
      units: list.map([37_962, 62_182], fn(creature) {
        quest_plan_support.unit_of(tables:, creature:)
      }),
    )
  let pane = target_group.listed_creatures(tables:, group: 12_709)
  assert list.contains(pane, 37_962) && list.contains(pane, 62_182)
    as "the pane lists both creatures"
  list.each([#(7668, 14_232), #(8058, 14_583)], fn(row) {
    let #(quest_id, objective_id) = row
    let objective = quest_support.objective_at(tables:, quest_id:, index: 4)
    assert objective.objective_id == objective_id
    assert quest_plan.slot_action(
        sources:,
        quest_id:,
        slot: 4,
        objective:,
        stored: 0,
      )
      == Slay(quest_id:, slot: 4, creatures: pane)
      as {
        "quest "
        <> int.to_string(quest_id)
        <> "'s last goal is a kill of its pane"
      }
  })
}
