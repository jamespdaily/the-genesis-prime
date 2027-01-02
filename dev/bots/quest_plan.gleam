//// The tutorial bot's next action: a pure rule over the client's tables, the server's
//// choice tables and a log of what the server told, one unit of work at a time.
////
//// ```
//// frames ─ hear ─▶ Log (quests in the order told, state, progress, departure heard)
//// Log, Sources ─ next ─▶ Action ─ the bot's helper ─▶ frames ─ hear ─▶ judge ─▶ next
//// ```
////
//// - **Order of `next`.** With no zone family, the departure heard ends the run, before any
////   quest action (a quest Achieved after the landing is not turned in); with one
////   (`Sources.zone_family`) the plan goes on. Then the first quest in the
////   log that is Accepted (its first open slot) or Achieved (a turn-in), in the order told.
////   With none open, a log that is empty or ends in a Completed quest waits for the
////   server's grant, up to `awaiting_reads` further reads, then takes a candidate. With
////   doors the order is by world first (`nearest_first`).
//// - **Slots.** A slot is open when it is not optional (flag 0x20, `0x1405fbc40`),
////   reachable (`0x140553790`) and its progress is short of what it needs (`0x140551840`,
////   `0x1406113b0`); a checklist counts set bits. A kill, a visit, a talk or a press
////   is asked one at a time, so the caller stops at a credited boundary.
//// - **Candidates** are Quest2 rows of the log's faction (`questPlayerFactionEnum`, from the
////   first quest told) that are not in the log and name at least one `preq_quest` and
////   only completed ones; the lowest `preq_level`, then the lowest id, is taken. That
////   order is this bot's own choice, a guess: the client's tables give none. Its giver is
////   read from Creature2 `questIdGiven`. With a zone family the candidates are the quests
////   `offered` to the log instead, which reads the server's own checks of the row (any flag,
////   level, exclusions, item) and the spawns of the landing world, and none left is
////   `Finished`: a bot with no quest left at its level ends as `Finished`, the same as a
////   finished zone. The bot holds no items, so a quest that needs one is never taken.
//// - **Calls** (`mention_check`, `ring`). Past the landing a quest of Quest2 flags 0x400 is
////   offered only once its communicator call rang or holds now (`0x14043d3d0`, `0x14043d650`);
////   the log keeps a ring, as the client keeps the mention.
//// - **The exit.** A quest whose receivers stand only where the leg's exit lands is taken,
////   and its turn-in waits for the move (`finish`).
//// - **Taking** (`taking`). A quest with Quest2 flags bit 0 completes without being taken:
////   the client offers its turn-in from no log entry (`0x140553030`), so the bot takes no
////   accept step and turns it in at its receivers without reading its slots; with no
////   creature receiver it is set aside. Past the landing in a zone family, a quest with
////   creature receivers and none of them spawned in the landing world is set aside, flagged
////   or not, since the turn-in is offered in a receiver's own dialog. A flagged quest whose
////   Quest2 flags also need a mention is turned in without one, which the server refuses
////   (Quest2 7717, 8165, 8178, 9155 to 9158 and 9198): the bot does not mention it.
//// - **Set aside.** With a zone family, a `Stop` that names a quest (a slot the bot has no
////   action for, a quest with no giver, a departure with no terminal) is a `Pass` instead,
////   and the bot's own passes (a halt of a step that names its quest) are folded by `sent`
////   in the same way: `Log.aside` holds the quest, its slot and the words, once, in the
////   order set aside. `open_quest` and `candidate` skip a quest in it whatever its state, so
////   the plan goes on to the next quest it is offered. The plan sends no abandon, which is its
////   caller's to send. A stop that names no quest, or the quest of an earlier pass, still ends
////   the run, and a plan with no zone family keeps every stop.
//// - **Coming back.** A quest set aside for deaths, or for prey too dear, is no longer set
////   aside once the level reaches its `Quest2.conLevel` and is above the level it was lost at
////   (`returns`). One lost to deaths is then given up at its first death (`lost_to_deaths`).
//// - **Projectors and terminals.** A use or zone slot that a `projector_landing` row names
////   is a `Project`; a terminal is the one in the objective's TargetGroup whose landing
////   (`departures.landing`) is the bot's Veteran landing (`Sources.veteran_landing`): this bot's
////   choice, the terminal a character of its faction and race takes in retail. A type 23
////   group that lists anything but terminals is a press of its creatures.
//// - **Groups with no list.** A kill or talk group, or the reward pane of a virtual item, that
////   names a faction or a creature set lists no creature: the creatures are those of the
////   landing world's units the group holds (`Family.units`).
//// - **Cast goals.** A slot of type 11, 35 or 36 presses the button of its spell at a unit of
////   its reward pane; with no pane, the button with no target at the objective's marker, and
////   a stop for a goal with neither.
//// - **Zone goals.** A type 17 slot whose marker lies in the named zone, or in a zone under
////   it, is a walk to the marker and a report of the marker's own zone. A marker that is a
////   stored teleporter's pad (`Sources.teleporters`), with its landing in the same world and
////   in the named zone, is a walk onto it and a report of the landing's zone. A zone a
////   door's landing lies in has the landing as its place. Any other slot needs a ride.
//// - **Finish goals.** A type 24 slot waits on the quest it names: an open one is played
////   first, an offered one is taken and a completed one is waited for. For any other, the
////   quests before it (`preqQuest`) are searched, the nearest first and none twice, and the
////   first that is open or offered is played in its place; with none, the slot stops.
//// - **Presses.** A scripted slot that a spell effect advances is the press of the creature
////   of its pane whose spell holds that effect. A kill of creatures whose standing units are
////   all Friendly to the bot is their press, since the client refuses an attack on them. A
////   press is judged for a player who holds no effect (`first_column_of`).
//// - **Visibility.** A giver whose `prerequisiteIdVisibility` fails for the bot's log does not
////   stand (`visibility.hidden`), and a quest the log holds completed is not offered again.
//// - **The judgement** of an action reads the folded log only: the slot it was for gained
////   progress or its quest changed state, the departure came, or the awaited state or grant
////   came. A duplicate or another quest's update is no change; an unchanged action is read
////   again `awaiting_reads` times, then is exhausted.
////
//// Gaps: a slot kind with no action (`UnhandledObjective`), a quest with no giver, a
//// departure with no terminal or a zone goal that needs a ride is a
//// `Stop`; the spawns a creature stands at are the bot's to check. A press with no target that the server refuses
//// for want of one ends the slot: the bot guesses no target.

import bots/aside_kind
import bots/bot_frames
import bots/refusal_kind
import bots/route_bot/doors
import genesis_prime/character/ability/limited_action_set
import genesis_prime/character/item/equip_requirement.{type Wearer}
import genesis_prime/character/item/wearer
import genesis_prime/character/quest/collect_source
import genesis_prime/character/quest/communicator
import genesis_prime/character/quest/communicator_call
import genesis_prime/character/quest/objective
import genesis_prime/character/quest/objective_units
import genesis_prime/character/quest/place_objective
import genesis_prime/character/quest/quest as quest_rule
import genesis_prime/character/quest/quest_log
import genesis_prime/character/quest/quest_turn_in
import genesis_prime/character/quest/virtual_pane
import genesis_prime/character/reputation_standing
import genesis_prime/data/kind/objective_kind
import genesis_prime/data/message/enter_world
import genesis_prime/data/message/quest_objective_progress
import genesis_prime/data/message/quest_state
import genesis_prime/data/message/unit_create_player.{type UnitCreatePlayer}
import genesis_prime/data/table/communicator_messages.{type CommunicatorMessages}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  type ClassId, type PathSoldierActivateId, type PathSoldierEventId,
  type PrerequisiteId, type RaceId, ClassId, Creature2Id, Quest2Id,
  QuestObjectiveId, RaceId, Spell4BaseId, Spell4ConditionsId, Spell4Id,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/path_soldier_activate
import genesis_prime/data/table/quest2
import genesis_prime/data/table/quest2_reward
import genesis_prime/data/table/quest_objective
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_base
import genesis_prime/data/table/spell4_conditions
import genesis_prime/data/world/cave_pads
import genesis_prime/data/world/combatant
import genesis_prime/data/world/soldier_event
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/data/world/target_group
import genesis_prime/data/world/touch_goal
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store
import genesis_prime/shared/creature/creature_kind
import genesis_prime/shared/creature/creature_quest
import genesis_prime/shared/item/loadout.{type Loadout}
import genesis_prime/shared/player/departures
import genesis_prime/shared/player/top_zone
import genesis_prime/shared/quest/objective_link
import genesis_prime/shared/quest/place_count
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/quest/tool_link
import genesis_prime/shared/quest/visibility
import genesis_prime/shared/spell/activate
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/unit/faction_level
import genesis_prime/unit/movement/projector
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result
import gleam/set.{type Set}
import gleam/string
import tools/coverage/collect_class

/// What the planner reads besides the log: the client's tables, the projectors' landings,
/// the creature kinds the server chose (turrets are the kinds with a guard) and the Veteran
/// landing of the bot's faction and race, the place the bot's departure takes it to
/// (`departure`).
pub type Sources {
  Sources(
    tables: table_store.Tables,
    landings: projector.Landings,
    kinds: creature_kind.Kinds,
    veteran_landing: Place,
    /// The starting zone's quests the plan goes on to after the departure, none for the
    /// plan that ends at the departure.
    zone_family: Option(Family),
    /// The server's own sets that choose the rule of a type 5 slot.
    scripts: Scripts,
    /// The QuestObjective ids whose unit the server counts again (`objective_units.reused`).
    reused: Set(Int),
    /// The server's stored teleporter pads (`pad.select_teleporters`).
    teleporters: List(cave_pads.PlacePad),
    /// The Soldier holdouts the server's content load holds, from which the plan takes the
    /// creature whose press starts one: no client table names it.
    holdouts: List(soldier_event.Event),
    /// The doors the bot may go through.
    doors: doors.Doors,
    /// The area the bot stands in, none for the leg's ground.
    here: Option(doors.Area),
    /// The quests offered on a leg whatever their zone.
    story: Set(Int),
    /// The quests a run takes up, none for every quest.
    only: Option(Set(Int)),
    /// What the check reads of the bot at a press, by which a way of the plan is judged:
    /// `next` sets it from the log (`pressing_subject`). A caller of the plan's parts holds
    /// a player under no effect and with no log (`holding_no_effect`).
    presser: prerequisite.Subject,
  )
}

/// The sources with the doors this character may press at this log, and no other: a door
/// is pressed when an activate column of its creature passes and its activate link is not
/// closed (`objective_link.of`). A pad asks nothing. A log the server's reader refuses, or
/// sources with no zone family, press none.
pub fn opened(sources sources: Sources, log log: Log) -> Sources {
  use <- bool.guard(when: doors.is_empty(sources.doors), return: sources)
  let asked = {
    use family <- result.try(option.to_result(sources.zone_family, Nil))
    asker_of(sources:, family:, log:)
    |> result.map(fn(asker) { opened_to(sources:, family:, asker:) })
    |> result.replace_error(Nil)
  }
  result.lazy_unwrap(asked, fn() {
    Sources(
      ..sources,
      doors: doors.keeping(doors: sources.doors, open: fn(_) { False }),
    )
  })
}

/// `opened` over an asker built once for the log (`asker_of`).
fn opened_to(
  sources sources: Sources,
  family family: Family,
  asker asker: quest_rule.Asker,
) -> Sources {
  let tables = sources.tables
  let subject = subject_of(family:, asker:)
  let may_press = fn(creature) {
    let closed = {
      use row <- result.map(creature2.get(tables:, id: Creature2Id(creature)))
      objective_link.of(
        tables:,
        activations: activate.activations(tables:),
        subject:,
        quests: quest_log.view(log: asker.log),
        row:,
        checklist_index: 0,
      )
      == activate.ClosedLink
    }
    // A portal has no column to pass: it is open where the character is shown it.
    closed == Ok(False)
    && {
      result.is_ok(column_of(tables:, creature:, subject:))
      || {
        portal(tables:, creature:)
        && hidden_by(tables:, family:, asker:, creature:) == Ok(None)
      }
    }
  }
  Sources(
    ..sources,
    doors: doors.keeping(doors: sources.doors, open: may_press),
  )
}

/// What a check reads of the bot: its player, factions, quests and checker.
fn subject_of(
  family family: Family,
  asker asker: quest_rule.Asker,
) -> prerequisite.Subject {
  prerequisite.Subject(
    ..prerequisite.bare_subject(),
    player: Some(asker.player),
    factions: Some(family.factions),
    quests: Some(quest_log.view(log: asker.log)),
    checker: Some(asker.checker),
  )
}

/// The area the action is done in: its place's, or the first of the one the bot stands in,
/// the leg's ground and the doors' where one of its creatures stands, else the leg's ground.
/// A hand-in by communicator, an accept by a call and an action that does nothing are done
/// where the bot stands.
fn area_of_action(
  sources sources: Sources,
  family family: Family,
  action action: Action,
) -> doors.Area {
  let here = area_here(sources:, family:)
  let ground = doors.ground(family.world_id)
  let standing = fn(creatures: List(Int)) {
    [here, ground, ..doors.areas(doors: sources.doors)]
    |> list.find(fn(area) {
      let stands = case area == ground {
        True -> family.spawned
        False -> doors.stands_in(doors: sources.doors, area:)
      }
      list.any(creatures, set.contains(stands, _))
    })
    |> result.unwrap(ground)
  }
  case action {
    Visit(place:, ..) | VisitZone(place:, ..) | UseToolAlone(place:, ..) ->
      doors.area_at(rooms: doors.rooms_of(sources.doors), place:)
    Accept(givers:, ..) -> standing(givers)
    TurnIn(quest_id:, receivers:) ->
      case hands_in_by_call(tables: sources.tables, quest_id:) {
        True -> here
        False -> standing(receivers)
      }
    Hold(event:, ..) -> standing([event.starter.value])
    Talk(creatures:, ..) | UseTool(creatures:, ..) | Slay(creatures:, ..) ->
      standing(creatures)
    UseUnit(creature:, ..)
    | Press(creature:, ..)
    | Project(creature:, ..)
    | PassThrough(creature:, ..)
    | DestroyTurret(creature:, ..) -> standing([creature])
    PressOneOf(ways:, ..) -> standing(list.map(ways, fn(way) { way.creature }))
    Depart(terminal:, ..) -> standing([terminal])
    AcceptByCall(..) | AwaitUpdate(..) | Pass(..) | Finished | Stop(..) -> here
  }
}

/// The area the bot stands in.
fn area_here(sources sources: Sources, family family: Family) -> doors.Area {
  option.lazy_unwrap(sources.here, fn() { doors.ground(family.world_id) })
}

/// How far from the bot the action is done: where it stands, then on the leg's ground, then
/// elsewhere.
fn away_of(
  sources sources: Sources,
  family family: Family,
  action action: Action,
) -> Int {
  let area = area_of_action(sources:, family:, action:)
  case
    area == area_here(sources:, family:),
    area == doors.ground(family.world_id)
  {
    True, _ -> 0
    False, True -> 1
    False, False -> 2
  }
}

/// The items with the one done nearest first, each with its `away`, equals in the order
/// given.
fn ranked_by_distance(
  items: List(item),
  away away: fn(item) -> Int,
) -> List(#(Int, item)) {
  list.map(items, fn(item) { #(away(item), item) })
  |> list.sort(fn(left, right) { int.compare(left.0, right.0) })
}

/// Whether a unit of the creature stands for the bot: on the leg's ground, where the bot
/// stands, whether the door there is open or shut, or behind one of the doors.
fn stands_for_bot(
  sources sources: Sources,
  family family: Family,
) -> fn(Int) -> Bool {
  let own =
    sources.here
    |> option.map(doors.stands_in(doors: sources.doors, area: _))
    |> option.unwrap(set.new())
  let behind = doors.behind(doors: sources.doors)
  fn(creature) {
    set.contains(family.spawned, creature)
    || set.contains(own, creature)
    || set.contains(behind, creature)
  }
}

/// How the bot gets to where an action is done.
pub type Passage {
  /// It stands there.
  Here
  /// Through this door first, on the way to the area where it is done.
  By(door: doors.Door, to: doors.Area)
  /// No door leads there.
  NoWay(to: doors.Area)
}

/// How the bot gets from where it stands to where the action is done, through the doors
/// this character may press at this log.
pub fn passage(
  sources sources: Sources,
  log log: Log,
  action action: Action,
) -> Passage {
  passage_over(sources:, reach: opened(sources:, log:), log:, action:)
}

/// `passage` with `reach`, the sources whose doors are already those the character may press.
/// With no door stored there is no other area to get to: the action is done as if here. Doors
/// that are all shut are still judged.
fn passage_over(
  sources sources: Sources,
  reach reach: Sources,
  log log: Log,
  action action: Action,
) -> Passage {
  use <- bool.guard(when: doors.is_empty(sources.doors), return: Here)
  passage_through(reach:, log:, action:)
}

/// The way over these sources' doors. A character not past its landing takes no door.
fn passage_through(
  reach reach: Sources,
  log log: Log,
  action action: Action,
) -> Passage {
  case reach.zone_family {
    Some(family) if log.departed -> {
      let to = area_of_action(sources: reach, family:, action:)
      let here = area_here(sources: reach, family:)
      use <- bool.guard(when: to == here, return: Here)
      case doors.next_door(doors: reach.doors, from: here, to:) {
        Some(door) -> By(door:, to:)
        None -> NoWay(to:)
      }
    }
    Some(_) | None -> Here
  }
}

/// The action, or, where no door leads to its area, the pass that sets its quest aside by the
/// place: the bot walks to no other area's coordinates.
fn or_no_way(
  sources sources: Sources,
  reach reach: Sources,
  log log: Log,
  action action: Action,
) -> Action {
  case passage_over(sources:, reach:, log:, action:) {
    NoWay(to:) -> passing_by_place(action:, to:) |> option.unwrap(action)
    Here | By(..) -> action
  }
}

/// The pass that sets the action's quest aside because no door leads to the area; none for an
/// action that names no quest.
pub fn passing_by_place(
  action action: Action,
  to to: doors.Area,
) -> Option(Action) {
  passing(action:, kind: aside_kind.NeedsRide, reason: no_door_words(to:))
}

/// What is said of an area no door leads to.
pub fn no_door_words(to to: doors.Area) -> String {
  "no door leads to " <> doors.describe(area: to)
}

/// The sources as they are once the quest is held, as a door may open only then, or the area
/// no door leads to where a required slot of it is done. A story quest is judged on a leg with
/// no door too, and by its hand-in and a goal that needs a way: it is taken only on a leg that
/// has one, and otherwise waits for such a leg.
fn way_to(
  sources sources: Sources,
  log log: Log,
  quest_id quest_id: Int,
) -> Result(Sources, doors.Area) {
  let holding =
    opened(sources:, log: told_state(log:, quest_id:, state: Accepted))
  let story = set.contains(sources.story, quest_id)
  use <- bool.guard(
    when: !log.departed || !story && doors.is_empty(sources.doors),
    return: Ok(holding),
  )
  let without = case quest_row.quest_of(tables: sources.tables, id: quest_id) {
    Error(..) -> Error(Nil)
    Ok(quest) -> {
      let receiver = case story {
        True -> receiver_without_way(sources: holding, log:, quest_id:)
        False -> Error(Nil)
      }
      use <- result.lazy_or(receiver)
      use entry <- list.find_map(required_slots(quest:))
      slot_without_way(sources: holding, log:, quest_id:, entry:)
    }
  }
  case without {
    Ok(area) -> Error(area)
    Error(Nil) -> Ok(holding)
  }
}

/// The area of a receiver of the quest the bot cannot get to, when none stands for it and the
/// quest takes no call.
fn receiver_without_way(
  sources sources: Sources,
  log log: Log,
  quest_id quest_id: Int,
) -> Result(doors.Area, Nil) {
  let receivers = receivers_of(tables: sources.tables, quest_id:)
  case
    receiving(sources:, log:, receivers:) == Nowhere
    && !hands_in_by_call(tables: sources.tables, quest_id:)
  {
    True -> doors.area_with(doors: sources.doors, creatures: receivers)
    False -> Error(Nil)
  }
}

/// The area no door leads to where the slot is done. A story quest's zone goal that needs a
/// way is at its marker.
fn slot_without_way(
  sources sources: Sources,
  log log: Log,
  quest_id quest_id: Int,
  entry entry: #(Int, quest_row.Objective),
) -> Result(doors.Area, Nil) {
  let #(slot, objective) = entry
  let action = slot_action(sources:, quest_id:, slot:, objective:, stored: 0)
  case action, set.contains(sources.story, quest_id) {
    Stop(NeedsRide(..)), True ->
      first_marker(tables: sources.tables, objective_id: objective.objective_id)
      |> result.map(doors.area_at(
        rooms: doors.rooms_of(sources.doors),
        place: _,
      ))
    _, _ ->
      case passage_through(reach: sources, log:, action:) {
        NoWay(to:) -> Ok(to)
        Here | By(..) -> Error(Nil)
      }
  }
}

/// Whether the creature is a portal: its row names no activate spell, so the client uses it
/// (0xB3) and casts nothing; one that gives or receives a quest is talked to instead. The server's own test (`zone_exit.offers_press`) reads the
/// loaded exits too, which the bot's tables do not hold; a door is an exit already.
pub fn portal(
  tables tables: table_store.Tables,
  creature creature: Int,
) -> Bool {
  case creature2.get(tables:, id: Creature2Id(creature)) {
    Ok(row) -> names_no_activate_spell(row:)
    Error(Nil) -> False
  }
}

/// Whether no activate column of the creature's row holds a spell.
fn names_no_activate_spell(row row: creature2.Creature2) -> Bool {
  list.all(activate.creature_of(row:).columns, fn(column) {
    column.spell4_id == 0
  })
}

/// Whether the quest is taken by its call where the bot stands: past the landing, a quest
/// that needs a mention, none of whose givers stands for the bot.
fn by_call(
  sources sources: Sources,
  log log: Log,
  row row: quest2.Quest2,
  givers givers: List(Int),
) -> Bool {
  case sources.zone_family {
    Some(family) ->
      log.departed
      && needs_mention(row)
      && !list.any(givers, stands_for_bot(sources:, family:))
    None -> False
  }
}

/// The sets the server reads at its start that choose what completes a type 5 objective no
/// creature links (`objective.script_of`): the planner reads the same sets, so the class it
/// plays a slot by is the one the server counts it by.
pub type Scripts {
  Scripts(
    /// The place scripts (`arrival_objective`), done when the player stands at a marker.
    arrivals: Set(Int),
    /// The held objectives (`held_objective`), which the server leaves open.
    held: Set(Int),
    /// The kill and click scripts, done by killing or using a creature of the reward pane.
    rows: objective.ScriptRows,
  )
}

/// The starting zone the plan goes on in: the WorldZone ids of the landing zone and its
/// parents (`top_zone.chain_or_zone`, the zone first), the Creature2 ids that have a spawn in
/// the landing world, and the facts of the bot the server's checks read besides its level and
/// its log (its race, class, path, gender, the landing world and zone, its loadout and its
/// factions), from which `wearer_of` builds the wearer.
pub type Family {
  Family(
    zones: List(Int),
    spawned: Set(Int),
    /// The Creature2 ids that have a spawn in the world the leg's exit lands in, none for a
    /// leg with no exit.
    past_exit: Set(Int),
    /// The units the landing world's spawns are to a TargetGroup, each with its faction and
    /// its creature set.
    units: List(target_group.Unit),
    race_id: RaceId,
    class_id: ClassId,
    path: Int,
    gender: Int,
    /// The landing world and zone.
    world_id: Int,
    zone: Int,
    /// The loadout of the class and faction, whose bag the wearer's checker holds.
    loadout: Loadout,
    factions: prerequisite.Factions,
  )
}

/// Why a quest is not offered to the bot past the landing.
pub type Refusal {
  /// The quest's zone is outside the starting zone's family.
  OutsideFamily(quest_id: Int)
  /// No door this leg has leads to the area where the quest is given, done or handed in.
  NoDoor(quest_id: Int, to: doors.Area)
  /// The server's own `CanAcceptQuest` refuses the quest for the bot with this client code.
  Declined(quest_id: Int, code: Int)
  /// The server's `CanAcceptQuest` cannot decide the quest (a check it does not read, such as
  /// a reputation, a periodic draw or the item the bot does not hold): not offered.
  NotRead(quest_id: Int, gap: quest_rule.Gap)
  /// A table row the check needs is missing, or the bot's own log is one the client would
  /// refuse: the plan stops, since no decision was made.
  ChecksUnreadable(why: String)
  /// No creature that gives the quest stands in the landing world: none has a spawn there
  /// that the bot's log does not hide.
  GiverNotSpawned(quest_id: Int, givers: List(Int))
  /// Every creature that gives the quest and stands in the landing world is hidden from the
  /// bot: each with the Prerequisite of its `prerequisiteIdVisibility`, which fails.
  GiverHidden(quest_id: Int, hidden: List(#(Int, Int)))
}

/// How the server's check stands to every Quest2 quest for one log, each in one group, in the
/// table's order: outside the starting zone's family, held by the log (client code 2), refused
/// (`Refusal`), and offered (a quest the plan may take, whether or not it was set aside).
pub type Refusals {
  Refusals(
    outside: List(Int),
    held: List(Int),
    refused: List(Refusal),
    offered: List(Int),
  )
}

/// Past the landing, the log with each call that rings now kept as rung: a quest of Quest2
/// flags 0x400 the log holds no state of, that the bot could accept and whose call holds
/// (`call_rings`). A quest of any zone is kept, since a call heard in one leg may be of a
/// quest of the next. A check that cannot be made rings nothing; `offered` names it. It reads
/// every such quest of the tables, so a caller rings only when a call could start to hold
/// (`hear_ringing`).
pub fn ring(sources sources: Sources, log log: Log) -> Log {
  case sources.zone_family {
    Some(family) if log.departed -> ring_over(sources:, family:, log:)
    Some(_) | None -> log
  }
}

fn ring_over(
  sources sources: Sources,
  family family: Family,
  log log: Log,
) -> Log {
  let waiting =
    list.filter(quest2.all(sources.tables), fn(row) {
      needs_mention(row)
      && state_of(log:, quest_id: row.id) == None
      && !set.contains(log.rung, row.id)
    })
  case waiting {
    [] -> log
    _ ->
      asker_of(sources:, family:, log:)
      |> result.map(fn(asker) { rung_of(sources:, log:, asker:, waiting:) })
      |> result.unwrap(log)
  }
}

/// The log with each waiting quest the asker can take and whose call rings now.
fn rung_of(
  sources sources: Sources,
  log log: Log,
  asker asker: quest_rule.Asker,
  waiting waiting: List(quest2.Quest2),
) -> Log {
  let rung =
    list.filter(waiting, fn(row) {
      quest_rule.can_accept(
        tables: sources.tables,
        quest: row,
        asker:,
        mask: accept_checks,
      )
      == Ok(quest_rule.Acceptable)
      && call_rings(sources:, asker:, row:) == Ok(True)
    })
  Log(
    ..log,
    rung: list.fold(rung, log.rung, fn(rung, row) { set.insert(rung, row.id) }),
  )
}

fn needs_mention(row row: quest2.Quest2) -> Bool {
  quest_row.has_flag(flags: row.flags, flag: quest_rule.needs_mention_flag)
}

/// Past the landing, check 11 of `CanAcceptQuest` (`0x140552550`): a quest of Quest2 flags
/// 0x400 is accepted only while the client holds it Mentioned, which its communicator call
/// does, so it is refused with that code until the call rang or holds now.
fn mention_check(
  sources sources: Sources,
  log log: Log,
  asker asker: quest_rule.Asker,
  row row: quest2.Quest2,
) -> Result(Nil, Refusal) {
  use <- bool.guard(
    when: !log.departed
      || !needs_mention(row)
      || state_of(log:, quest_id: row.id) != None
      || set.contains(log.rung, row.id),
    return: Ok(Nil),
  )
  case call_rings(sources:, asker:, row:) {
    Ok(True) -> Ok(Nil)
    Ok(False) ->
      Error(Declined(quest_id: row.id, code: quest_rule.not_mentioned))
    Error(refusal) -> Error(refusal)
  }
}

/// Whether some CommunicatorMessages row that delivers the quest holds for the asker: the
/// row's creature gives the quest, the quest has Quest2 flag 4 (`0x14043d650`), and the
/// row's conditions hold (`call_verdict`). The call's delay and the client's queue are not
/// modelled.
fn call_rings(
  sources sources: Sources,
  asker asker: quest_rule.Asker,
  row row: quest2.Quest2,
) -> Result(Bool, Refusal) {
  let tables = sources.tables
  use <- bool.guard(
    when: !quest_row.has_flag(
      flags: row.flags,
      flag: quest_rule.communicator_flag,
    ),
    return: Ok(False),
  )
  let verdicts =
    communicator.delivering_rows(tables:, quest_id: row.id)
    |> list.filter(fn(call) {
      communicator_call.gives(
        tables:,
        creature_id: call.creature_id,
        quest: row,
      )
    })
    |> list.map(call_verdict(sources:, asker:, row:, call: _))
  use <- bool.guard(
    when: list.contains(verdicts, communicator.Holds),
    return: Ok(True),
  )
  list.try_fold(verdicts, False, fn(rings, verdict) {
    case verdict {
      communicator.NotRead(gap: communicator.PrerequisiteCondition(gap:, ..)) ->
        Error(NotRead(quest_id: row.id, gap:))
      communicator.Unloadable(error:) ->
        Error(ChecksUnreadable(
          why: "quest "
          <> int.to_string(row.id)
          <> ": "
          <> quest_rule.describe(error:),
        ))
      communicator.Holds | communicator.Fails(..) -> Ok(rings)
    }
  })
}

/// One call's conditions for the asker (`communicator.conditions`), with the bot's own
/// guess for its zone: the bot reports no sub-zone, so a call of a zone in the leg holds as
/// if the bot stood in it. A call the server starts (flags bit 0) that names no zone takes
/// its quest's, and with neither never rings.
fn call_verdict(
  sources sources: Sources,
  asker asker: quest_rule.Asker,
  row row: quest2.Quest2,
  call call: CommunicatorMessages,
) -> communicator.Verdict {
  let tables = sources.tables
  let server_starts =
    int.bitwise_and(call.flags, communicator.server_started_flag) != 0
  let zone = case server_starts {
    True -> communicator_call.zone_of(row: call, quest: row)
    False -> call.world_zone_id
  }
  let elsewhere = communicator.Fails(code: call_zone_code)
  case zone {
    0 if server_starts -> elsewhere
    0 -> communicator.conditions(row: call, asker:, tables:)
    _ -> {
      use <- bool.guard(when: !lies_in_leg(sources:, zone:), return: elsewhere)
      let player =
        prerequisite.Player(
          ..asker.player,
          zones: top_zone.chain_or_zone(tables:, world_zone_id: zone),
        )
      communicator.conditions(
        row: call,
        asker: quest_rule.Asker(..asker, player:),
        tables:,
      )
    }
  }
}

/// The client's code for a row whose zone is not the player's (`0x14043d3d0`).
const call_zone_code = 3

/// Whether the quest may be turned in through the communicator with no receiver by
/// (Quest2 flags 8, `communicator.by_receiver_flag`).
pub fn hands_in_by_call(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
) -> Bool {
  case quest2.get(tables:, id: Quest2Id(quest_id)) {
    Ok(row) ->
      quest_row.has_flag(flags: row.flags, flag: communicator.by_receiver_flag)
    Error(Nil) -> False
  }
}

/// Where a quest's receivers stand for the bot.
type Receiving {
  /// One stands in the leg's world, or the bot is not past its landing.
  StandsHere
  /// None stands in the leg's world, and one stands where the leg's exit lands.
  PastTheExit
  Nowhere
}

fn receiving(
  sources sources: Sources,
  log log: Log,
  receivers receivers: List(Int),
) -> Receiving {
  case sources.zone_family {
    Some(family) if log.departed -> {
      use <- bool.guard(
        when: list.any(receivers, stands_for_bot(sources:, family:)),
        return: StandsHere,
      )
      case list.any(receivers, set.contains(family.past_exit, _)) {
        True -> PastTheExit
        False -> Nowhere
      }
    }
    Some(_) | None -> StandsHere
  }
}

/// Whether past the landing none of these creatures stands in the leg's world.
pub fn none_stands_here(
  sources sources: Sources,
  log log: Log,
  creatures creatures: List(Int),
) -> Bool {
  let ground = Sources(..sources, doors: doors.none())
  receiving(sources: ground, log:, receivers: creatures) != StandsHere
}

/// The quests in the four groups: each Quest2 row is in exactly one, so this is the table's size
/// for a log the plan went on past the landing with.
pub fn counted(refusals refusals: Refusals) -> Int {
  list.length(refusals.outside)
  + list.length(refusals.held)
  + list.length(refusals.refused)
  + list.length(refusals.offered)
}

/// A log the plan has not gone on past the landing with: no quest in any group.
pub const no_refusals = Refusals(outside: [], held: [], refused: [], offered: [])

/// Whether the plan past the landing may take the quest: it is in the starting zone's family,
/// the server's own `CanAcceptQuest` (`quest.can_accept`) accepts it for the bot's level,
/// log and factions with every check of its mask but the ones for a full log and a mention
/// (the bot holds the items `holding_items` names), a creature that gives it has a spawn in
/// the landing world, and a quest that needs a mention has had its call ring
/// (`mention_check`). Without a zone family nothing is offered.
pub fn offered(
  sources sources: Sources,
  log log: Log,
  quest_id quest_id: Int,
) -> Result(Nil, Refusal) {
  offered_holding(sources:, log:, quest_id:) |> result.replace(Nil)
}

/// `offered`, with the sources as they are once the quest is held (`way_to`).
fn offered_holding(
  sources sources: Sources,
  log log: Log,
  quest_id quest_id: Int,
) -> Result(Sources, Refusal) {
  use family <- result.try(option.to_result(
    sources.zone_family,
    OutsideFamily(quest_id:),
  ))
  use asker <- result.try(
    asker_of(sources:, family:, log:)
    |> result.map_error(fn(refused) {
      ChecksUnreadable(why: quest_log.describe(refused:))
    }),
  )
  let reach = opened_to(sources:, family:, asker:)
  use Nil <- result.try(offered_to(
    sources: reach,
    family:,
    log:,
    asker:,
    quest_id:,
  ))
  way_to(sources:, log:, quest_id:)
  |> result.map_error(NoDoor(quest_id:, to: _))
}

/// `offered` over an asker built once for the log (`asker_of`), without the judgement of the
/// way to its goals (`way_to`).
fn offered_to(
  sources sources: Sources,
  family family: Family,
  log log: Log,
  asker asker: quest_rule.Asker,
  quest_id quest_id: Int,
) -> Result(Nil, Refusal) {
  use row <- result.try(
    quest2.get(tables: sources.tables, id: Quest2Id(quest_id))
    |> result.replace_error(OutsideFamily(quest_id:)),
  )
  use <- bool.guard(
    when: !list.contains(family.zones, row.world_zone_id)
      && !set.contains(sources.story, quest_id),
    return: Error(OutsideFamily(quest_id:)),
  )
  // A completed quest, a repeatable one too, is not taken again: the refusal of a held one.
  use <- bool.guard(
    when: state_of(log:, quest_id:) == Some(Completed),
    return: Error(Declined(quest_id:, code: already_held_code)),
  )
  // The log's items are the bot's own fact: a quest with an item the bot holds passes the
  // item check (bit 5), else the server's check answers that it does not read the count.
  let held_item = row.preq_item != 0 && set.contains(log.items, row.preq_item)
  let mask = case held_item {
    True -> int.bitwise_and(accept_checks, int.bitwise_not(0x20))
    False -> accept_checks
  }
  use Nil <- result.try(
    case
      quest_rule.can_accept(tables: sources.tables, quest: row, asker:, mask:)
    {
      Ok(quest_rule.Acceptable) -> Ok(Nil)
      Ok(quest_rule.Refused(code:)) -> Error(Declined(quest_id:, code:))
      Ok(quest_rule.NotRead(gap:)) -> Error(NotRead(quest_id:, gap:))
      Error(error) ->
        Error(ChecksUnreadable(
          why: "quest "
          <> int.to_string(quest_id)
          <> ": "
          <> quest_rule.describe(error:),
        ))
    },
  )
  let givers = givers_of(tables: sources.tables, quest_id:)
  let standing = list.filter(givers, stands_for_bot(sources:, family:))
  // Each giver is asked with no unit, so no list place: a type 94 condition on a quest the
  // log does not hold, as the one offered here is not, answers the same for every place.
  use checked <- result.try(
    list.try_map(standing, fn(giver) {
      hidden_by(tables: sources.tables, family:, asker:, creature: giver)
    }),
  )
  let hidden = option.values(checked)
  case standing, list.length(hidden) < list.length(standing) {
    _, True -> mention_check(sources:, log:, asker:, row:)
    // A quest whose call the bot has heard is taken with no giver near (`by_call`).
    [], False ->
      case
        set.contains(log.rung, quest_id)
        && by_call(sources:, log:, row:, givers:)
      {
        True -> Ok(Nil)
        False -> Error(without_giver(sources:, quest_id:, givers:))
      }
    _, False -> Error(GiverHidden(quest_id:, hidden:))
  }
}

/// Why a quest none of whose givers stands for the bot is not offered: a story quest's giver
/// that stands where no door leads is named by its place.
fn without_giver(
  sources sources: Sources,
  quest_id quest_id: Int,
  givers givers: List(Int),
) -> Refusal {
  case
    set.contains(sources.story, quest_id),
    doors.area_with(doors: sources.doors, creatures: givers)
  {
    True, Ok(to) -> NoDoor(quest_id:, to:)
    _, _ -> GiverNotSpawned(quest_id:, givers:)
  }
}

/// The creature and the Prerequisite that hides its unit from the bot, when the server hides
/// it: the creature's `prerequisiteIdVisibility` fails for the player, factions, quests and
/// achievements of the asker (`visibility.hidden`, which shows a unit whose check it does not
/// read).
fn hidden_by(
  tables tables: table_store.Tables,
  family family: Family,
  asker asker: quest_rule.Asker,
  creature creature: Int,
) -> Result(Option(#(Int, Int)), Refusal) {
  case visibility_prerequisite(tables:, creature:) {
    Ok(None) -> Ok(None)
    Ok(Some(found)) -> {
      let subject = subject_of(family:, asker:)
      case
        set.is_empty(visibility.hidden(
          gates: [visibility.of_no_unit(prerequisite: found)],
          subject:,
        ))
      {
        True -> Ok(None)
        False ->
          Ok(Some(#(creature, prerequisite.id(prerequisite: found).value)))
      }
    }
    Error(id) ->
      Error(ChecksUnreadable(
        why: "the visibility prerequisite "
        <> int.to_string(id.value)
        <> " of Creature2 "
        <> int.to_string(creature)
        <> " does not load",
      ))
  }
}

/// The creature's visibility prerequisite (`Creature2.prerequisiteIdVisibility`), none for a
/// creature with none or with no row; its id where it does not load.
fn visibility_prerequisite(
  tables tables: table_store.Tables,
  creature creature: Int,
) -> Result(Option(prerequisite.Prerequisite), PrerequisiteId) {
  let prerequisite_id =
    creature2.get(tables:, id: Creature2Id(creature))
    |> result.map(creature2.prerequisite_id_visibility)
  case prerequisite_id {
    Error(Nil) -> Ok(None)
    Ok(id) if id.value == 0 -> Ok(None)
    Ok(id) ->
      prerequisite.load(id:, lookups: prerequisite.lookups_of(tables:))
      |> result.map(Some)
      |> result.replace_error(id)
  }
}

/// Where each Quest2 quest stands to the log as it is, or the stop for the first check that
/// could not be made. A log the plan has not gone on past the landing with, or sources with no
/// zone family, has none: the plan reads no offer.
pub fn refused(
  sources sources: Sources,
  log log: Log,
) -> Result(Refusals, Reason) {
  case sources.zone_family {
    Some(family) if log.departed -> {
      let rows = quest2.all(sources.tables)
      use found <- result.map(refusals_over(sources:, family:, log:, rows:))
      without_way(sources:, log:, found:)
    }
    Some(_) | None -> Ok(no_refusals)
  }
}

/// The groups with each offered quest no door leads to moved to the refused.
fn without_way(
  sources sources: Sources,
  log log: Log,
  found found: Refusals,
) -> Refusals {
  let #(offered, no_way) =
    list.map(found.offered, fn(quest_id) {
      case way_to(sources:, log:, quest_id:) {
        Ok(_) -> Ok(quest_id)
        Error(to) -> Error(NoDoor(quest_id:, to:))
      }
    })
    |> result.partition
  Refusals(
    ..found,
    offered: list.reverse(offered),
    refused: list.append(found.refused, list.reverse(no_way)),
  )
}

/// Each quest of the rows in the group `offered_to` puts it in for the log, or the stop for the
/// first check that could not be made (a missing row): the asker is built once from the whole
/// log.
fn refusals_over(
  sources sources: Sources,
  family family: Family,
  log log: Log,
  rows rows: List(quest2.Quest2),
) -> Result(Refusals, Reason) {
  use asker <- result.try(
    asker_of(sources:, family:, log:)
    |> result.map_error(fn(refused) {
      UnreadableCheck(why: quest_log.describe(refused:))
    }),
  )
  let sources = opened_to(sources:, family:, asker:)
  use found <- result.map(
    list.try_fold(rows, no_refusals, fn(found, row) {
      case offered_to(sources:, family:, log:, asker:, quest_id: row.id) {
        Ok(Nil) -> Ok(Refusals(..found, offered: [row.id, ..found.offered]))
        Error(OutsideFamily(..)) ->
          Ok(Refusals(..found, outside: [row.id, ..found.outside]))
        Error(Declined(code:, ..) as refusal) ->
          case refusal_kind.of_code(code:) == Ok(refusal_kind.AlreadyHeld) {
            True -> Ok(Refusals(..found, held: [row.id, ..found.held]))
            False -> Ok(Refusals(..found, refused: [refusal, ..found.refused]))
          }
        Error(ChecksUnreadable(why:)) -> Error(UnreadableCheck(why:))
        Error(refusal) ->
          Ok(Refusals(..found, refused: [refusal, ..found.refused]))
      }
    }),
  )
  Refusals(
    outside: list.reverse(found.outside),
    held: list.reverse(found.held),
    refused: list.reverse(found.refused),
    offered: list.reverse(found.offered),
  )
}

/// The quests of the family the log is offered and the run takes up, or the stop for the first
/// check that could not be made (a missing row). A quest the run does not take up is not
/// checked.
fn offered_rows(
  sources sources: Sources,
  family family: Family,
  log log: Log,
) -> Result(List(quest2.Quest2), Reason) {
  let rows =
    list.filter(quest2.all(sources.tables), fn(row) {
      takes_up(sources:, id: row.id)
    })
  use found <- result.map(refusals_over(sources:, family:, log:, rows:))
  let offered = set.from_list(found.offered)
  list.filter(rows, fn(row) { set.contains(offered, row.id) })
}

/// The client's code for a quest the log holds, which `refusal_kind` reads as held.
const already_held_code = 2

/// Every check of `CanAcceptQuest` but the one for a full log (bit 13), which is not the
/// bot's concern, and the one for a mention (bit 9): a quest that needs a mention is
/// mentioned by the bot first (`Accept.mention`).
const accept_checks = 0xffff_ddff

/// What `can_accept` reads of the bot: its wearer's player and checker (`wearer_of`: level, race,
/// class, path, gender and place; the class's ability bag and the completed achievements, as the
/// connection's asker holds them), its factions (`Family`) and its log as the server's own rows
/// (each quest in the state the bot was told).
pub fn asker_of(
  sources sources: Sources,
  family family: Family,
  log log: Log,
) -> Result(quest_rule.Asker, quest_log.Refused) {
  use held <- result.map(quest_log_of(sources:, log:))
  let wearer = wearer_of(tables: sources.tables, family:, log:)
  quest_rule.Asker(
    player: wearer.player,
    factions: family.factions,
    log: held,
    standings: reputation_standing.none(),
    checker: wearer.checker,
  )
}

/// The bot's log as the server's own quest log: each quest in the state the bot was told,
/// with the progress of its slots and the objectives that progress has done.
fn quest_log_of(
  sources sources: Sources,
  log log: Log,
) -> Result(quest_log.QuestLog, quest_log.Refused) {
  let rows =
    list.filter_map(log.quests, fn(held) {
      case held.state {
        Completed -> Ok(store.CompletedRow(quest_id: held.quest_id, at: 0))
        Accepted -> Ok(active_row(sources:, held:, state: store.Accepted))
        Achieved -> Ok(active_row(sources:, held:, state: store.Achieved))
        OtherState(state:) ->
          store.quest_row(
            quest_id: held.quest_id,
            state:,
            completed_at: None,
            active: None,
          )
      }
    })
  quest_log.from_rows(rows:, tables: sources.tables)
}

/// A held quest as an active row of the saved log: one progress value for each of the quest's
/// objectives, as the client's reader requires, and the done bit of each objective whose
/// progress is what it needs.
fn active_row(
  sources sources: Sources,
  held held: Held,
  state state: store.ActiveState,
) -> store.QuestRow {
  let slots = case
    quest_row.quest_of(tables: sources.tables, id: held.quest_id)
  {
    Ok(quest) ->
      list.index_map(quest.objectives, fn(_, slot) {
        let stored = result.unwrap(dict.get(held.progress, slot), 0)
        #(stored, slot_done(quest:, slot:, stored:))
      })
    Error(..) -> []
  }
  store.ActiveRow(
    quest_id: held.quest_id,
    state:,
    active: store.ActiveQuest(
      placeholder_objective_id: 0,
      tracked: False,
      done_mask: list.index_fold(slots, 0, fn(mask, slot, index) {
        case slot.1 {
          True -> int.bitwise_or(mask, int.bitwise_shift_left(1, index))
          False -> mask
        }
      }),
      progress: list.map(slots, fn(slot) { slot.0 }),
      quest_ms_left: 0,
      objective_ms_left: list.map(slots, fn(_) { 0 }),
      kill_mask: [],
      used: [],
    ),
  )
}

/// The log of a character already in its zone: no departure is waited for.
pub fn in_the_zone(log log: Log) -> Log {
  Log(..log, departed: True)
}

/// The log of a bot at this level.
pub fn with_level(log log: Log, level level: Int) -> Log {
  Log(..log, level:)
}

/// The log of a bot that has completed these achievements.
pub fn with_achievements(
  log log: Log,
  achievements achievements: Set(Int),
) -> Log {
  Log(..log, achievements:)
}

/// The achievements the log's bot has completed.
pub fn achievements(log log: Log) -> Set(Int) {
  log.achievements
}

/// The level the log's bot has.
pub fn level(log log: Log) -> Int {
  log.level
}

/// The log of a bot that holds these items.
pub fn holding_items(log log: Log, items items: List(Int)) -> Log {
  Log(..log, items: set.from_list(items))
}

/// The state of a quest in the log (0x35C).
pub type QuestState {
  Accepted
  Achieved
  Completed
  OtherState(state: Int)
}

/// What the bot has heard of its quests: each quest in the order it was told, with its
/// state and the stored progress of its slots; the reads heard since the last action was
/// sent; the reads heard since a quest was last told or a wait for the grant was sent; and
/// whether the departure was sent and its arrival heard.
pub opaque type Log {
  Log(
    quests: List(Held),
    reads_since_sent: Int,
    reads_since_told: Int,
    departure_sent: Bool,
    departed: Bool,
    level: Int,
    items: Set(Int),
    /// The achievements the server told the bot it completed.
    achievements: Set(Int),
    aside: List(Aside),
    /// The level and the kind each quest was last lost at (`set_aside`), kept once it comes
    /// back.
    lost: Dict(Int, Lost),
    /// The quests whose communicator call the bot has heard ring (`ring`): the client
    /// keeps each as Mentioned after the row's conditions end.
    rung: Set(Int),
    /// The bot's own player, as the 0x262 of its entry gave it.
    character: Option(UnitCreatePlayer),
  )
}

/// A quest the bot set aside: the slot it could not play (none when the reason names no
/// slot), the kind of the reason and the reason in words.
pub type Aside {
  Aside(quest_id: Int, slot: Option(Int), kind: aside_kind.Kind, reason: String)
}

type Held {
  Held(quest_id: Int, state: QuestState, progress: Dict(Int, Int))
}

/// What a wait is for.
pub type Awaiting {
  /// A quest the server grants.
  Grant
  /// The next state of this quest.
  StateOf(quest_id: Int)
  /// The server's credit of this slot of a quest: a stand-in script (`objective.script_of`)
  /// is done by nothing the player does, so the bot reads until the server tells it.
  StandIn(quest_id: Int, slot: Int)
}

/// Why the plan ends in a stop.
pub type Reason {
  /// A quest the log would take next has no creature that gives it.
  NoGiver(quest_id: Int)
  /// A slot's objective is of a type with no action (`type_number` is the row's type).
  UnhandledObjective(quest_id: Int, slot: Int, type_number: Int)
  /// A collect slot's item has no source the server gives (`class` is the coverage measure's
  /// name for where its item would come from).
  NoCollectSource(quest_id: Int, slot: Int, class: String)
  /// A checklist slot has no creature the bot can press for the server to count (`class` says
  /// why).
  NoChecklistWay(quest_id: Int, slot: Int, class: ChecklistClass)
  /// A type 32 slot no creature links that a kill of a pane creature does not count (`class`
  /// says why, as the coverage measure names it).
  NoVirtualWay(quest_id: Int, slot: Int, class: virtual_pane.Stop)
  /// A type 5 slot the server holds open (`held_objective`): only an instance run or a PvP
  /// match could finish it, so no action of the bot does.
  HeldObjective(quest_id: Int, slot: Int)
  /// A tool slot (a row of `tool_objective`) whose reward pane lists no creature the bot can
  /// name a unit of, so no press can be aimed at a unit the server counts.
  NoToolUnit(quest_id: Int, slot: Int)
  /// The client's tables hold no row of this quest, or one of its objectives.
  UnknownQuest(quest_id: Int)
  /// No terminal of the departure's group lands at the bot's Veteran landing.
  NoTerminal(quest_id: Int)
  /// A quest that completes without being taken has no creature that receives it.
  NoReceiver(quest_id: Int)
  /// A quest's receivers (Creature2 `questIdReceive`) have no spawn in the landing world, so
  /// no one stands to receive it.
  NoReceiverStands(quest_id: Int, receivers: List(Int))
  /// Nothing is open, nothing was granted and no quest is eligible.
  NoNextQuest
  /// A zone goal whose marker does not lie in the zone: reaching it takes a ride.
  NeedsRide(quest_id: Int, slot: Int, in_leg: Bool)
  /// A zone goal that names no marker, so the tables give no place to walk to.
  NoZoneMarker(quest_id: Int, slot: Int)
  /// A slot that waits on another quest (`on`), which the bot neither holds nor is offered.
  WaitsOnQuest(quest_id: Int, slot: Int, on: Int)
  /// A kill or talk goal whose TargetGroup lists no creature, and no unit of the landing
  /// world is in it.
  NoGroupMember(quest_id: Int, slot: Int, group: Int)
  /// A cast goal with no reward pane and no marker: the tables name no place to press it.
  NoCastPlace(quest_id: Int, slot: Int)
  /// The server's accept checks could not be made for this quest: a table row is missing.
  UnreadableCheck(why: String)
}

/// Why a checklist objective's group gives the bot no creature to press.
pub type ChecklistClass {
  /// No creature of the group has an activate spell, a prerequisite on one or a quest link:
  /// the client offers no use of any unit, and no place counts them.
  NeverOffered
  /// The group lists no creature.
  NoCreatureInGroup
  /// The group's creatures are offered only through a quest link.
  LinkOnly
  /// A creature of the group has an activate spell with a prerequisite on the player, and no
  /// creature of the group has a column the bot can press: each such column fails for a player
  /// under no cast, holds a condition the server's check does not read, or is one the check
  /// passes to a spell with no Activate effect (`is_a_step`). The server counts a use of any
  /// unit of the group whatever spell it casts, so a creature whose first column is gated may
  /// still be counted when a later spell is not.
  GatedByPrerequisite
}

/// A creature whose unit's press a checklist counts, with the cast time of that press.
pub type Way {
  Way(creature: Int, cast_ms: Int)
}

/// How the starter of a holdout is asked to start it.
pub type Start {
  /// The use of its activate spell, whose cast takes `cast_ms`.
  ByPress(cast_ms: Int)
  /// A talk with it: its row names no activate spell.
  ByTalk
}

/// One unit of work. Each names its quest and, where it works on a slot, the slot.
pub type Action {
  /// A Soldier holdout is held until it is won (`soldier_hold`): its starter is asked to start
  /// it (`start`), and its waves are fought.
  Hold(quest_id: Int, slot: Int, event: soldier_event.Event, start: Start)
  /// Talk to a giver (mentioning first when the quest needs it) and accept.
  Accept(quest_id: Int, givers: List(Int), mention: Bool)
  /// Mention the quest and accept it where the bot stands, as a call gives it.
  AcceptByCall(quest_id: Int)
  /// Move to a place.
  Visit(quest_id: Int, slot: Int, place: Place)
  /// Talk to one unit of these creatures.
  Talk(quest_id: Int, slot: Int, creatures: List(Int))
  /// Use one unit of the creature, which has no activate spell.
  UseUnit(quest_id: Int, slot: Int, creature: Int)
  /// Press the creature's activate spell and wait its cast time.
  Press(quest_id: Int, slot: Int, creature: Int, cast_ms: Int)
  /// Press the nearest unit not yet pressed of any of these creatures and wait the cast time
  /// of that unit's creature.
  PressOneOf(quest_id: Int, slot: Int, ways: List(Way))
  /// Press the button of the tool's spell (Spell4 `spell4_id`) at the nearest unit not yet
  /// pressed of any of these creatures, and wait the cast time. `limits` are the spell's own
  /// range limits, which the bot stands inside. `wound` is the percent of its health the unit
  /// may have at most when the spell asks for a wounded target (`wound_percent`).
  UseTool(
    quest_id: Int,
    slot: Int,
    spell4_id: Int,
    creatures: List(Int),
    cast_ms: Int,
    limits: spell_plan.Limits,
    wound: Option(Int),
  )
  /// Press the button of the spell of a cast goal with no reward pane, with no target,
  /// standing at the objective's marker.
  UseToolAlone(
    quest_id: Int,
    slot: Int,
    spell4_id: Int,
    place: Place,
    cast_ms: Int,
  )
  /// Walk to the marker of a zone goal and report its zone (0x63A).
  VisitZone(quest_id: Int, slot: Int, place: Place, world_zone_id: Int)
  /// Press a projector and arrive at its landing.
  Project(quest_id: Int, slot: Int, creature: Int, place: Place, cast_ms: Int)
  /// Kill one unit of these creatures.
  Slay(quest_id: Int, slot: Int, creatures: List(Int))
  /// The walk through a unit of the creature of a touch goal
  /// (genesis_prime/data/world/touch_goal).
  PassThrough(quest_id: Int, slot: Int, creature: Int)
  /// Break the charge of one turret and destroy it; `kind` is its loaded record.
  DestroyTurret(
    quest_id: Int,
    slot: Int,
    creature: Int,
    kind: creature_kind.Kind,
  )
  /// Use the terminal and answer yes to its window of the spell base.
  Depart(quest_id: Int, slot: Int, terminal: Int, window_base: Int)
  /// Turn the quest in at one of its receivers.
  TurnIn(quest_id: Int, receivers: List(Int))
  /// Read again for what the server has yet to tell.
  AwaitUpdate(awaiting: Awaiting)
  /// Set the quest aside: it is neither worked on nor offered again, and the plan goes on to
  /// the next quest it is offered.
  Pass(quest_id: Int, slot: Option(Int), kind: aside_kind.Kind, reason: String)
  /// The run is over: the departure arrived.
  Finished
  /// The run cannot go on.
  Stop(reason: Reason)
}

/// How an action went, from the log before and after it.
pub type Judgement {
  /// The change it was for came.
  Brought
  /// None yet, and the bound is not reached: read again.
  ReadAgain
  /// None after `awaiting_reads` further reads.
  Exhausted
}

/// The reads after the first one that an action with no relevant change is given.
pub const awaiting_reads = 3

/// The log of a bot that has heard nothing.
pub fn new() -> Log {
  Log(
    quests: [],
    reads_since_sent: 0,
    reads_since_told: 0,
    departure_sent: False,
    departed: False,
    level: 1,
    items: set.new(),
    achievements: set.new(),
    aside: [],
    lost: dict.new(),
    rung: set.new(),
    character: None,
  )
}

/// The log of a bot that plays this player.
pub fn with_character(log log: Log, own own: UnitCreatePlayer) -> Log {
  Log(..log, character: Some(own))
}

/// The log after one read of these frames: a 0x35C sets its quest's state, a 0x361 a slot's
/// stored progress (of a quest told), and a 0xAD after a `Depart` was sent is the
/// departure's arrival.
pub fn hear(log log: Log, frames frames: List(Frame)) -> Log {
  counted_read(list.fold(frames, log, hear_frame))
}

/// The log with one more read counted.
fn counted_read(log log: Log) -> Log {
  Log(
    ..log,
    reads_since_sent: log.reads_since_sent + 1,
    reads_since_told: log.reads_since_told + 1,
  )
}

/// The log after one read of these frames (`hear`) by a bot at this level, with the calls
/// that ring kept (`ring`): after each frame that tells a quest's state or a slot's progress,
/// so a state that starts and ends within the read is heard, and after the read when it
/// changed the level or landed the departure.
pub fn hear_ringing(
  sources sources: Sources,
  log log: Log,
  frames frames: List(Frame),
  level level: Int,
) -> Log {
  let heard =
    list.fold(frames, log, fn(log, frame) {
      let heard = hear_frame(log:, frame:)
      case
        frame.message_id == quest_state.message_id
        || frame.message_id == quest_objective_progress.message_id
      {
        True -> ring(sources:, log: heard)
        False -> heard
      }
    })
    |> counted_read
    |> with_level(level:)
  case heard.level == log.level && heard.departed == log.departed {
    True -> heard
    False -> ring(sources:, log: heard)
  }
}

fn hear_frame(log log: Log, frame frame: Frame) -> Log {
  case frame.message_id {
    id if id == quest_state.message_id ->
      list.fold(
        bot_frames.decoded([frame], id, quest_state.decode),
        log,
        fn(log, told) {
          told_state(
            log:,
            quest_id: told.quest_id,
            state: state_of_number(told.state),
          )
        },
      )
    id if id == quest_objective_progress.message_id ->
      list.fold(
        bot_frames.decoded([frame], id, quest_objective_progress.decode),
        log,
        fn(log, told) {
          told_progress(
            log:,
            quest_id: told.quest_id,
            slot: told.objective_index,
            progress: told.progress,
          )
        },
      )
    id if id == enter_world.message_id ->
      Log(..log, departed: log.departed || log.departure_sent)
    _ -> log
  }
}

fn state_of_number(state state: Int) -> QuestState {
  case state {
    1 -> Accepted
    2 -> Achieved
    3 -> Completed
    other -> OtherState(state: other)
  }
}

/// The log with the held quest changed in its place; a quest it does not hold is left alone.
fn with_held(
  log log: Log,
  quest_id quest_id: Int,
  change change: fn(Held) -> Held,
) -> Log {
  Log(
    ..log,
    quests: list.map(log.quests, fn(held) {
      case held.quest_id == quest_id {
        True -> change(held)
        False -> held
      }
    }),
  )
}

/// A quest told in a state: set in its place when held, else added last.
fn told_state(
  log log: Log,
  quest_id quest_id: Int,
  state state: QuestState,
) -> Log {
  let log = Log(..log, reads_since_told: 0)
  case list.any(log.quests, fn(held) { held.quest_id == quest_id }) {
    True ->
      with_held(log:, quest_id:, change: fn(held) { Held(..held, state:) })
    False ->
      Log(
        ..log,
        quests: list.append(log.quests, [
          Held(quest_id:, state:, progress: dict.new()),
        ]),
      )
  }
}

/// A slot's progress told: kept for a quest the log holds, and ignored for another.
fn told_progress(
  log log: Log,
  quest_id quest_id: Int,
  slot slot: Int,
  progress progress: Int,
) -> Log {
  use held <- with_held(log:, quest_id:)
  Held(..held, progress: dict.insert(held.progress, slot, progress))
}

/// The log after the bot sent the action: the reads counted since then start again, and a
/// `Depart` makes the next 0xAD the departure's.
pub fn sent(log log: Log, action action: Action) -> Log {
  let log =
    Log(
      ..log,
      reads_since_sent: 0,
      reads_since_told: case action {
        AwaitUpdate(Grant) -> 0
        _ -> log.reads_since_told
      },
      departure_sent: log.departure_sent || is_departure(action:),
    )
  case action {
    Pass(quest_id:, slot:, kind:, reason:) ->
      set_aside(log:, aside: Aside(quest_id:, slot:, kind:, reason:))
    _ -> log
  }
}

/// A quest set aside against the bot's health, which a level raises.
type Lost {
  Lost(level: Int, kind: aside_kind.Kind)
}

/// The log with the quest set aside, unless it already is. One lost to deaths or to prey too
/// dear is kept with the level it was lost at, and one set aside for another reason is no
/// longer held as lost.
fn set_aside(log log: Log, aside aside: Aside) -> Log {
  use <- bool.guard(
    when: is_set_aside(log:, quest_id: aside.quest_id),
    return: log,
  )
  Log(..log, aside: list.append(log.aside, [aside]), lost: case aside.kind {
    aside_kind.RepeatedDeath | aside_kind.TooDear ->
      dict.insert(
        log.lost,
        aside.quest_id,
        Lost(level: log.level, kind: aside.kind),
      )
    _ -> dict.delete(log.lost, aside.quest_id)
  })
}

/// Whether the bot set the quest aside.
fn is_set_aside(log log: Log, quest_id quest_id: Int) -> Bool {
  list.any(log.aside, fn(set_aside) { set_aside.quest_id == quest_id })
}

fn is_departure(action action: Action) -> Bool {
  case action {
    Depart(..) -> True
    Accept(..)
    | AcceptByCall(..)
    | Visit(..)
    | Talk(..)
    | UseUnit(..)
    | Press(..)
    | PressOneOf(..)
    | UseTool(..)
    | UseToolAlone(..)
    | VisitZone(..)
    | Project(..)
    | Slay(..)
    | PassThrough(..)
    | DestroyTurret(..)
    | Hold(..)
    | TurnIn(..)
    | AwaitUpdate(..)
    | Pass(..)
    | Finished
    | Stop(..) -> False
  }
}

/// The lost quests that the log's level brings back, in the order they were set
/// aside: the level is at least the quest's `conLevel` and above the level it was lost at, so
/// a quest is never tried twice at one level.
pub fn returns(tables tables: table_store.Tables, log log: Log) -> List(Int) {
  use aside <- list.filter_map(log.aside)
  use Lost(level: lost_at, ..) <- result.try(dict.get(log.lost, aside.quest_id))
  use row <- result.try(
    quest2.get(tables:, id: Quest2Id(aside.quest_id))
    |> result.replace_error(Nil),
  )
  case log.level >= int.max(row.con_level, lost_at + 1) {
    True -> Ok(aside.quest_id)
    False -> Error(Nil)
  }
}

/// Whether this many deaths on a quest the log does not hold set aside give it up: `limit`
/// of them, and the first for one that was lost to deaths before and came back, so that a
/// return costs
/// one death at most.
pub fn lost_to_deaths(
  log log: Log,
  quest_id quest_id: Int,
  deaths deaths: Int,
  limit limit: Int,
) -> Bool {
  case dict.get(log.lost, quest_id) {
    Ok(Lost(kind: aside_kind.RepeatedDeath, ..)) -> deaths >= 1
    _ -> deaths >= limit
  }
}

/// The quest state (0x35C) of an abandoned quest.
const abandoned_state = 6

/// The log with the quest no longer set aside, so that the plan takes it up again. One the
/// server told Abandoned loses its stored progress, since the server counts a retaken quest
/// from nothing (`quest_log.hold`).
pub fn returned(log log: Log, quest_id quest_id: Int) -> Log {
  let log =
    Log(
      ..log,
      aside: list.filter(log.aside, fn(aside) { aside.quest_id != quest_id }),
    )
  case state_of(log:, quest_id:) {
    Some(OtherState(state:)) if state == abandoned_state -> {
      use held <- with_held(log:, quest_id:)
      Held(..held, progress: dict.new())
    }
    _ -> log
  }
}

/// The quests the bot set aside, in the order it set them aside.
pub fn aside(log log: Log) -> List(Aside) {
  log.aside
}

/// The quests of the log in the order they were told.
pub fn quest_ids(log log: Log) -> List(Int) {
  list.map(log.quests, fn(held) { held.quest_id })
}

/// The state of the quest in the log, none for a quest never told.
pub fn state_of(log log: Log, quest_id quest_id: Int) -> Option(QuestState) {
  list.find(log.quests, fn(held) { held.quest_id == quest_id })
  |> result.map(fn(held) { held.state })
  |> option.from_result
}

/// The stored progress of a quest's slot, 0 when none was told.
pub fn progress_of(
  log log: Log,
  quest_id quest_id: Int,
  slot slot: Int,
) -> Int {
  list.find(log.quests, fn(held) { held.quest_id == quest_id })
  |> result.try(fn(held) { dict.get(held.progress, slot) })
  |> result.unwrap(or: 0)
}

/// Whether the arrival of the departure was heard.
pub fn departed(log log: Log) -> Bool {
  log.departed
}

/// Whether the reads since the last action sent are past the bound.
fn exhausted(log log: Log) -> Bool {
  log.reads_since_sent > awaiting_reads
}

/// Whether the reads since a quest was last told, or the wait for the grant was sent, are
/// past the bound: the wait for the next quest has its own count, since the action before it
/// may have been credited late in its own.
fn grant_exhausted(log log: Log) -> Bool {
  log.reads_since_told > awaiting_reads
}

/// The next action, in the order of the module's doc.
pub fn next(sources sources: Sources, log log: Log) -> Action {
  use <- bool.guard(
    when: log.departed && option.is_none(sources.zone_family),
    return: Finished,
  )
  // What a way is judged by, read once for the plan: a terminal's column may ask for the
  // count its quest holds, which only a check with the quest log can judge.
  let sources = Sources(..sources, presser: pressing_subject(sources:, log:))
  // The doors the character may press, opened once for the plan. `taking` opens from
  // `sources` again, for the quest it would then hold.
  let reach = opened(sources:, log:)
  let open = fn(held) { open_quest(sources:, reach:, log:, held:) }
  let action = case sources.zone_family, doors.is_empty(sources.doors) {
    Some(family), False ->
      nearest_first(
        sources:,
        reach:,
        family:,
        log:,
        held: list.filter_map(log.quests, open),
      )
    _, _ ->
      list.find_map(log.quests, open)
      |> result.lazy_unwrap(fn() {
        after_the_open_quests(sources:, reach:, log:)
      })
  }
  case action {
    Stop(reason:) if log.departed -> passing_a_stop(log:, reason:)
    _ -> action
  }
}

/// With doors, the order is by world: where the bot stands, then the leg's ground, then
/// another world, and in each a held quest before a new one. `held` holds the actions of the
/// open quests in the log's order. A new quest is taken ahead of them only where it is done
/// nearer than every one of them.
fn nearest_first(
  sources sources: Sources,
  reach reach: Sources,
  family family: Family,
  log log: Log,
  held held: List(Action),
) -> Action {
  let away = away_of(sources: reach, family:, action: _)
  case ranked_by_distance(held, away:) {
    [] -> after_the_open_quests(sources:, reach:, log:)
    [#(0, nearest), ..] -> nearest
    [#(held_away, nearest), ..] ->
      case new_quest(sources:, reach:, log:) {
        Finished | Stop(..) | AwaitUpdate(..) -> nearest
        new ->
          case away(new) < held_away {
            True -> new
            False -> nearest
          }
      }
  }
}

/// The action for a quest that is Accepted or Achieved and not set aside; none for another
/// state.
fn open_quest(
  sources sources: Sources,
  reach reach: Sources,
  log log: Log,
  held held: Held,
) -> Result(Action, Nil) {
  use <- bool.guard(
    when: is_set_aside(log:, quest_id: held.quest_id),
    return: Error(Nil),
  )
  let action = case held.state {
    Accepted -> work_on(sources:, reach:, log:, held:)
    Achieved -> finish(sources:, log:, quest_id: held.quest_id)
    Completed | OtherState(..) -> Error(Nil)
  }
  result.map(action, or_no_way(sources:, reach:, log:, action: _))
}

/// Past the landing, a stop that names a quest and a slot or none is the pass that sets that
/// quest aside, with the stop's kind and words, so the plan goes on to the next quest it is
/// offered. A stop that names no quest, or one already set aside (which would pass it again),
/// stands.
pub fn passing_a_stop(log log: Log, reason reason: Reason) -> Action {
  case set_aside_at(reason:) {
    Some(#(quest_id, slot, kind)) ->
      case is_set_aside(log:, quest_id:) {
        True -> Stop(reason)
        False -> Pass(quest_id:, slot:, kind:, reason: describe(reason:))
      }
    None -> Stop(reason)
  }
}

/// The quest, the slot (none when the reason names none) and the kind a pass records for the
/// quest the reason sets aside; none for a reason that names no quest.
fn set_aside_at(
  reason reason: Reason,
) -> Option(#(Int, Option(Int), aside_kind.Kind)) {
  case reason {
    NoGiver(quest_id:) -> Some(#(quest_id, None, aside_kind.NoGiver))
    UnknownQuest(quest_id:) -> Some(#(quest_id, None, aside_kind.UnknownQuest))
    NoTerminal(quest_id:) -> Some(#(quest_id, None, aside_kind.NoTerminal))
    NoReceiver(quest_id:) -> Some(#(quest_id, None, aside_kind.NoReceiver))
    NoReceiverStands(quest_id:, ..) ->
      Some(#(quest_id, None, aside_kind.NoSpawnRow))
    UnhandledObjective(quest_id:, slot:, ..) ->
      Some(#(quest_id, Some(slot), aside_kind.UnhandledObjective))
    HeldObjective(quest_id:, slot:) ->
      Some(#(quest_id, Some(slot), aside_kind.HeldObjective))
    NoToolUnit(quest_id:, slot:) ->
      Some(#(quest_id, Some(slot), aside_kind.NoToolUnit))
    NoCollectSource(quest_id:, slot:, ..) ->
      Some(#(quest_id, Some(slot), aside_kind.NoCollectSource))
    NoVirtualWay(quest_id:, slot:, ..) ->
      Some(#(quest_id, Some(slot), aside_kind.NoVirtualWay))
    NoChecklistWay(quest_id:, slot:, ..) ->
      Some(#(quest_id, Some(slot), aside_kind.NoChecklistWay))
    NeedsRide(quest_id:, slot:, ..) ->
      Some(#(quest_id, Some(slot), aside_kind.NeedsRide))
    NoZoneMarker(quest_id:, slot:) ->
      Some(#(quest_id, Some(slot), aside_kind.NoZoneMarker))
    WaitsOnQuest(quest_id:, slot:, ..) ->
      Some(#(quest_id, Some(slot), aside_kind.WaitsOnQuest))
    NoGroupMember(quest_id:, slot:, ..) ->
      Some(#(quest_id, Some(slot), aside_kind.NoSpawnRow))
    NoCastPlace(quest_id:, slot:) ->
      Some(#(quest_id, Some(slot), aside_kind.NoCastPlace))
    NoNextQuest | UnreadableCheck(..) -> None
  }
}

/// The kind a pass records for the quest the reason sets aside; none for a reason that names
/// no quest, which stays a stop.
pub fn set_aside_kind(reason reason: Reason) -> Option(aside_kind.Kind) {
  option.map(set_aside_at(reason:), fn(at) { at.2 })
}

/// The quest an action works on and the slot it works at (none for an action on the quest as
/// a whole); none for an action that names no quest, and for a pass, which already sets one
/// aside.
pub fn named(action action: Action) -> Option(#(Int, Option(Int))) {
  case action {
    Visit(quest_id:, slot:, ..)
    | Talk(quest_id:, slot:, ..)
    | UseUnit(quest_id:, slot:, ..)
    | Press(quest_id:, slot:, ..)
    | PressOneOf(quest_id:, slot:, ..)
    | UseTool(quest_id:, slot:, ..)
    | UseToolAlone(quest_id:, slot:, ..)
    | VisitZone(quest_id:, slot:, ..)
    | Project(quest_id:, slot:, ..)
    | Slay(quest_id:, slot:, ..)
    | PassThrough(quest_id:, slot:, ..)
    | DestroyTurret(quest_id:, slot:, ..)
    | Depart(quest_id:, slot:, ..)
    | Hold(quest_id:, slot:, ..)
    | AwaitUpdate(StandIn(quest_id:, slot:)) -> Some(#(quest_id, Some(slot)))
    Accept(quest_id:, ..)
    | AcceptByCall(quest_id:)
    | TurnIn(quest_id:, ..)
    | AwaitUpdate(StateOf(quest_id:)) -> Some(#(quest_id, None))
    AwaitUpdate(Grant) | Pass(..) | Finished | Stop(..) -> None
  }
}

/// The pass that sets the action's quest aside for this kind and these words, at the action's
/// slot; none for an action that names no quest.
pub fn passing(
  action action: Action,
  kind kind: aside_kind.Kind,
  reason reason: String,
) -> Option(Action) {
  option.map(named(action:), fn(at) {
    Pass(quest_id: at.0, slot: at.1, kind:, reason:)
  })
}

/// The words of a virtual-item stop as the plan prints them. The plan knows the creature sets
/// of the landing world's units alone, so a pane with no listed creature may still be one the
/// server counts.
fn virtual_stop_words(stop stop: virtual_pane.Stop) -> String {
  case stop {
    virtual_pane.PaneListsNoCreature ->
      "its reward pane lists no creature (it tests a faction, a race or a creature set none of the bot's world's units carries)"
    _ -> virtual_pane.label(stop:)
  }
}

/// The words of the reason a plan ends in a stop, which a pass records for the quest it sets
/// aside.
pub fn describe(reason reason: Reason) -> String {
  case reason {
    UnreadableCheck(why:) -> "the accept checks cannot be made: " <> why
    NoGiver(quest_id:) -> "no creature gives quest " <> int.to_string(quest_id)
    NoReceiver(quest_id:) ->
      "quest "
      <> int.to_string(quest_id)
      <> " completes without being taken and no creature receives it"
    NoReceiverStands(receivers:, ..) ->
      "no spawn row of Creature2 "
      <> string.join(list.map(receivers, int.to_string), " or ")
    UnhandledObjective(quest_id:, slot:, type_number:) ->
      "quest "
      <> int.to_string(quest_id)
      <> " slot "
      <> int.to_string(slot)
      <> " is an objective of type "
      <> int.to_string(type_number)
      <> ", which the bot has no action for"
    HeldObjective(quest_id:, slot:) ->
      "quest "
      <> int.to_string(quest_id)
      <> " slot "
      <> int.to_string(slot)
      <> " is a type 5 objective the server holds open: only an instance run or a match could finish it"
    NoToolUnit(quest_id:, slot:) ->
      "quest "
      <> int.to_string(quest_id)
      <> " slot "
      <> int.to_string(slot)
      <> " is a tool objective whose reward pane lists no creature the bot can aim the tool at"
    NoCollectSource(quest_id:, slot:, class:) ->
      "quest "
      <> int.to_string(quest_id)
      <> " slot "
      <> int.to_string(slot)
      <> " collects an item the server gives no source for: "
      <> class
    NoVirtualWay(quest_id:, slot:, class:) ->
      "quest "
      <> int.to_string(quest_id)
      <> " slot "
      <> int.to_string(slot)
      <> " is a type 32 objective no creature links, and "
      <> virtual_stop_words(stop: class)
    UnknownQuest(quest_id:) ->
      "the tables hold no row of quest "
      <> int.to_string(quest_id)
      <> " or of one of its objectives"
    NoTerminal(quest_id:) ->
      "no terminal of the departure of quest "
      <> int.to_string(quest_id)
      <> " lands where its receiver is"
    NoChecklistWay(quest_id:, slot:, class:) ->
      "quest "
      <> int.to_string(quest_id)
      <> " slot "
      <> int.to_string(slot)
      <> case class {
        NeverOffered ->
          " is a checklist and the client offers no use of any creature of its group"
        NoCreatureInGroup -> " is a checklist and its group lists no creature"
        LinkOnly ->
          " is a checklist and its creatures are offered only through a quest link"
        GatedByPrerequisite ->
          " is a checklist and a creature it counts has an activate spell with a prerequisite of the player that the bot cannot pass for a player under no cast, or passes only to a spell with no Activate effect"
      }
    NeedsRide(quest_id:, slot:, in_leg:) ->
      "quest "
      <> int.to_string(quest_id)
      <> " slot "
      <> int.to_string(slot)
      <> " is a zone objective whose marker does not lie in its zone in this world: it needs a ride; the zone lies "
      <> case in_leg {
        True -> "in the leg"
        False -> "outside the leg"
      }
    NoZoneMarker(quest_id:, slot:) ->
      "quest "
      <> int.to_string(quest_id)
      <> " slot "
      <> int.to_string(slot)
      <> " is a zone objective with no marker: the tables name no place to walk to"
    WaitsOnQuest(quest_id:, slot:, on:) ->
      "quest "
      <> int.to_string(quest_id)
      <> " slot "
      <> int.to_string(slot)
      <> " waits on quest "
      <> int.to_string(on)
      <> ", which the bot neither holds nor is offered"
    NoGroupMember(quest_id:, slot:, group:) ->
      "quest "
      <> int.to_string(quest_id)
      <> " slot "
      <> int.to_string(slot)
      <> " names TargetGroup "
      <> int.to_string(group)
      <> ", and no unit of the landing world is in it"
    NoCastPlace(quest_id:, slot:) ->
      "quest "
      <> int.to_string(quest_id)
      <> " slot "
      <> int.to_string(slot)
      <> " is a cast goal with no reward pane and no marker: there is no place to press it"
    NoNextQuest -> "no quest is open, granted or eligible"
  }
}

/// Whether every required slot of the quest is a stand-in script (`objective.script_of`) the
/// server credits by its own guess, none of them held open, and at least one slot is
/// required: the quest finishes by no work of the bot's, and the bot's measure counts such a
/// finish apart from a played one.
pub fn stood_in(sources sources: Sources, quest_id quest_id: Int) -> Bool {
  case quest_row.quest_of(tables: sources.tables, id: quest_id) {
    Error(..) -> False
    Ok(quest) ->
      case required_slots(quest:) {
        [] -> False
        required ->
          list.all(required, fn(entry) {
            stands_in(sources:, quest_id:, slot: entry.0, row: entry.1)
          })
      }
  }
}

/// The action for the first open slot of an accepted quest that is not a stand-in and does
/// not wait on another quest: a stand-in is done by the server and no work of the bot's
/// brings it, and a finish goal is done by another quest, so the bot works on the other slots
/// first and waits for these once only they are open. With none open and reachable, the
/// turn-in when every required slot is done, which is the state the client reads as Achieved
/// (`0x1405fbc40`) whether or not the server tells it, and the wait for its state when a
/// required slot is open but not yet reachable. None while the quest it waits on is open in
/// the log, so that one is played.
fn work_on(
  sources sources: Sources,
  reach reach: Sources,
  log log: Log,
  held held: Held,
) -> Result(Action, Nil) {
  case quest_row.quest_of(tables: sources.tables, id: held.quest_id) {
    Error(..) -> Ok(Stop(UnknownQuest(quest_id: held.quest_id)))
    Ok(quest) -> {
      let stored = fn(slot) { result.unwrap(dict.get(held.progress, slot), 0) }
      let done = fn(slot) { slot_done(quest:, slot:, stored: stored(slot)) }
      let open =
        list.index_map(quest.objectives, fn(objective, slot) {
          #(slot, objective)
        })
        |> list.filter(fn(entry) {
          let #(slot, objective) = entry
          !is_optional(objective:)
          && !done(slot)
          && quest_row.reachable_when(quest:, index: slot, done:)
        })
      let to_play =
        list.find(open, fn(entry) {
          let #(slot, row) = entry
          option.is_none(finish_goal(row))
          && !stands_in(sources:, quest_id: held.quest_id, slot:, row:)
        })
      let to_play =
        result.map(to_play, fn(entry) {
          let action_of = fn(entry: #(Int, quest_row.Objective)) {
            slot_action(
              sources: reach,
              quest_id: held.quest_id,
              slot: entry.0,
              objective: entry.1,
              stored: stored(entry.0),
            )
          }
          shown_by(
            sources:,
            log:,
            quest:,
            needed: action_of(entry),
            done:,
            action_of:,
          )
          |> result.unwrap(or: entry)
        })
      case result.lazy_or(to_play, fn() { list.first(open) }) {
        Ok(#(slot, objective)) -> {
          let action =
            slot_action(
              sources: reach,
              quest_id: held.quest_id,
              slot:,
              objective:,
              stored: stored(slot),
            )
          case finish_goal(objective) {
            None -> Ok(action)
            Some(on) ->
              case named_quest(sources:, log:, quest_id: on) {
                Underway -> Error(Nil)
                Over -> Ok(AwaitUpdate(StandIn(quest_id: held.quest_id, slot:)))
                Takeable(row:, holding:) ->
                  Ok(take_held(sources:, holding:, log:, row:))
                Unavailable -> Ok(action)
              }
          }
        }
        Error(Nil) ->
          case quest_row.every_objective_is_done(quest:, done:) {
            True -> finish(sources:, log:, quest_id: held.quest_id)
            False -> Ok(AwaitUpdate(StateOf(quest_id: held.quest_id)))
          }
      }
    }
  }
}

/// The optional goal to work on before a goal whose units the server hides from the bot at
/// every list place (`any_shown`): the first that is open, that the bot has a press for, and
/// whose counts would show one of them. None where a unit of the needed press may be shown, or
/// where no optional goal of the quest shows one.
fn shown_by(
  sources sources: Sources,
  log log: Log,
  quest quest: quest_row.Quest,
  needed needed: Action,
  done done: fn(Int) -> Bool,
  action_of action_of: fn(#(Int, quest_row.Objective)) -> Action,
) -> Result(#(Int, quest_row.Objective), Nil) {
  let gates =
    gates_of(tables: sources.tables, creatures: pressed_creatures(needed))
  use <- bool.guard(
    when: gates == [] || any_shown(gates:, subject: sources.presser),
    return: Error(Nil),
  )
  list.index_map(quest.objectives, fn(objective, slot) { #(slot, objective) })
  |> list.find(fn(entry) {
    let #(slot, objective) = entry
    is_optional(objective:)
    && !done(slot)
    && quest_row.reachable_when(quest:, index: slot, done:)
    && pressed_creatures(action_of(entry)) != []
    && any_shown(
      gates:,
      subject: pressing_subject(
        sources:,
        // The log as if the slot had counted every list place.
        log: told_progress(
          log:,
          quest_id: quest.id,
          slot:,
          progress: int.bitwise_shift_left(1, quest_row.mask_bits) - 1,
        ),
      ),
    )
  })
}

/// The creatures a press names, none for another action.
fn pressed_creatures(action: Action) -> List(Int) {
  case action {
    Press(creature:, ..) -> [creature]
    PressOneOf(ways:, ..) -> list.map(ways, fn(way) { way.creature })
    _ -> []
  }
}

/// The visibility prerequisites of the creatures, each with a key for every list place; none
/// when one of the creatures has no such prerequisite, or one that reads no list place, since
/// no count of a goal is then what shows it.
fn gates_of(
  tables tables: table_store.Tables,
  creatures creatures: List(Int),
) -> List(visibility.Gate) {
  list.try_map(creatures, fn(creature) {
    use found <- result.try(
      visibility_prerequisite(tables:, creature:)
      |> result.replace_error(Nil)
      |> result.try(option.to_result(_, Nil)),
    )
    use <- bool.guard(
      when: !prerequisite.reads_creature(prerequisite: found),
      return: Error(Nil),
    )
    Ok(visibility.Gate(
      prerequisite: found,
      keys: int.range(
        from: 0,
        to: quest_row.mask_bits,
        with: [],
        run: fn(keys, checklist_index) {
          [visibility.key(prerequisite: found, checklist_index:), ..keys]
        },
      ),
    ))
  })
  |> result.unwrap(or: [])
}

/// Whether the server shows the subject a unit behind one of the gates at any list place.
fn any_shown(
  gates gates: List(visibility.Gate),
  subject subject: prerequisite.Subject,
) -> Bool {
  let hidden = visibility.hidden(gates:, subject:)
  list.any(gates, fn(gate) {
    list.any(gate.keys, fn(key) { !set.contains(hidden, key) })
  })
}

/// The quest a finish goal names, none for a slot of another kind.
fn finish_goal(objective: quest_row.Objective) -> Option(Int) {
  case objective.kind {
    objective_kind.FinishQuest(quest2_id:) -> Some(quest2_id.value)
    _ -> None
  }
}

/// Where the quest a finish goal names, or one before it, stands for the bot.
type Named {
  /// Open in the log and not set aside.
  Underway
  /// Completed.
  Over
  /// Offered to the bot and not set aside, with the sources as they are once it is held.
  Takeable(row: quest2.Quest2, holding: Sources)
  /// None of those: the goal waits for what the bot cannot do.
  Unavailable
}

/// Where the quest a finish goal names stands, or else the first quest before it that is
/// open or offered (`sought_before`).
fn named_quest(
  sources sources: Sources,
  log log: Log,
  quest_id quest_id: Int,
) -> Named {
  case standing_of(sources:, log:, quest_id:) {
    Unavailable ->
      sought_before(
        sources:,
        log:,
        waiting: sought_behind(sources:, log:, quest_id:),
        seen: set.from_list([quest_id]),
      )
    found -> found
  }
}

/// The first of the `waiting` quests, and then of the quests before them in turn, that is
/// open or offered. A completed one has nothing left behind it, and none is looked at twice,
/// so quests that wait on each other end the search.
fn sought_before(
  sources sources: Sources,
  log log: Log,
  waiting waiting: List(Int),
  seen seen: Set(Int),
) -> Named {
  case waiting {
    [] -> Unavailable
    [quest_id, ..rest] -> {
      use <- bool.lazy_guard(set.contains(seen, quest_id), fn() {
        sought_before(sources:, log:, waiting: rest, seen:)
      })
      let seen = set.insert(seen, quest_id)
      case standing_of(sources:, log:, quest_id:) {
        Over -> sought_before(sources:, log:, waiting: rest, seen:)
        Unavailable ->
          sought_before(
            sources:,
            log:,
            waiting: list.append(rest, sought_behind(sources:, log:, quest_id:)),
            seen:,
          )
        Underway as found | Takeable(..) as found -> found
      }
    }
  }
}

/// The quests to search behind a quest that is not available: none for one the bot set
/// aside, which it does not take up again.
fn sought_behind(
  sources sources: Sources,
  log log: Log,
  quest_id quest_id: Int,
) -> List(Int) {
  use <- bool.guard(is_set_aside(log:, quest_id:), [])
  quest2.get(tables: sources.tables, id: Quest2Id(quest_id))
  |> result.map(quests_before)
  |> result.unwrap(or: [])
}

/// The quests the row names as its prerequisites (`preqQuest`).
fn quests_before(row: quest2.Quest2) -> List(Int) {
  list.filter(
    [row.preq_quest0, row.preq_quest01, row.preq_quest02],
    fn(quest_id) { quest_id != 0 },
  )
}

/// Where the quest itself stands for the bot.
fn standing_of(
  sources sources: Sources,
  log log: Log,
  quest_id quest_id: Int,
) -> Named {
  let aside = is_set_aside(log:, quest_id:)
  case state_of(log:, quest_id:) {
    Some(Completed) -> Over
    Some(Accepted) | Some(Achieved) if !aside -> Underway
    Some(Accepted) | Some(Achieved) | Some(OtherState(..)) | None -> {
      use <- bool.guard(
        when: aside || !takes_up(sources:, id: quest_id),
        return: Unavailable,
      )
      let takeable = {
        use holding <- result.try(
          offered_holding(sources:, log:, quest_id:)
          |> result.replace_error(Nil),
        )
        quest2.get(tables: sources.tables, id: Quest2Id(quest_id))
        |> result.map(Takeable(row: _, holding:))
      }
      result.unwrap(takeable, Unavailable)
    }
  }
}

/// The quest's objectives that are not optional, each with its slot.
fn required_slots(
  quest quest: quest_row.Quest,
) -> List(#(Int, quest_row.Objective)) {
  list.index_map(quest.objectives, fn(objective, slot) { #(slot, objective) })
  |> list.filter(fn(entry) { !is_optional(objective: entry.1) })
}

fn is_optional(objective objective: quest_row.Objective) -> Bool {
  quest_row.has_flag(flags: objective.flags, flag: quest_row.optional_flag)
}

/// Whether the slot's stored progress is what it needs (`0x1406113b0`, `0x140551840`).
fn slot_done(
  quest quest: quest_row.Quest,
  slot slot: Int,
  stored stored: Int,
) -> Bool {
  case list.drop(quest.objectives, slot) {
    [objective, ..] ->
      quest_row.in_log_progress(objective:, stored:)
      >= quest_row.needed(objective:)
    [] -> False
  }
}

/// The turn-in of an achieved quest at the creatures that receive it, or the wait for its
/// completion when none does; none for a quest that waits for the exit's move, since its
/// receivers stand only where the leg's exit lands and no communicator call takes it.
fn finish(
  sources sources: Sources,
  log log: Log,
  quest_id quest_id: Int,
) -> Result(Action, Nil) {
  case receivers_of(tables: sources.tables, quest_id:) {
    [] -> Ok(AwaitUpdate(StateOf(quest_id:)))
    receivers ->
      case
        receiving(sources:, log:, receivers:) == PastTheExit
        && !hands_in_by_call(tables: sources.tables, quest_id:)
      {
        True -> Error(Nil)
        False -> Ok(TurnIn(quest_id:, receivers:))
      }
  }
}

/// With no quest open: wait for the grant when the log is empty or ends in a completed
/// quest and the wait is not out, else take the next candidate. An empty log in a zone
/// family's zone has no quest that would grant one: it takes the zone's candidate at once.
fn after_the_open_quests(
  sources sources: Sources,
  reach reach: Sources,
  log log: Log,
) -> Action {
  let waiting = case list.last(log.quests) {
    Error(Nil) -> option.is_none(sources.zone_family) || !log.departed
    Ok(last) -> last.state == Completed
  }
  use <- bool.guard(
    when: waiting && !grant_exhausted(log:),
    return: AwaitUpdate(Grant),
  )
  case log.quests {
    [] if waiting -> Stop(NoNextQuest)
    _ -> new_quest(sources:, reach:, log:)
  }
}

/// The take of the next candidate for the log.
fn new_quest(
  sources sources: Sources,
  reach reach: Sources,
  log log: Log,
) -> Action {
  case log.quests {
    // The faction's number is read only outside a zone family's zone.
    [] -> candidate(sources:, reach:, log:, faction_enum: 0)
    [first, ..] ->
      case quest2.get(tables: sources.tables, id: Quest2Id(first.quest_id)) {
        Error(Nil) -> Stop(UnknownQuest(quest_id: first.quest_id))
        Ok(row) ->
          candidate(
            sources:,
            reach:,
            log:,
            faction_enum: row.quest_player_faction_enum,
          )
      }
  }
}

/// The action that takes the quest of this row. Past the landing in a zone family, a quest
/// with creature receivers and none of them spawned in the leg's world is a stop, flagged
/// or not: the client offers a turn-in in a receiver's own dialog (`0x140553030`, a unit
/// dialog), so one must stand. A quest that is taken goes on where one stands where the
/// leg's exit lands, or with Quest2 flags 8 is handed in through the communicator. A quest that completes without being taken (Quest2 flags bit
/// 0) is otherwise turned in at its receivers without reading its slots, since the client
/// offers its turn-in from no log entry; with no creature receiver it is a stop. Any other
/// quest is accepted at its givers. A flagged quest that also needs a mention is turned in
/// without one (the offer mask `accept_checks` leaves bit 9 out, the server's auto-complete
/// check keeps it), which the server refuses.
pub fn taking(
  sources sources: Sources,
  log log: Log,
  row row: quest2.Quest2,
) -> Action {
  // A door may open only with the quest held.
  let holding =
    opened(sources:, log: told_state(log:, quest_id: row.id, state: Accepted))
  take_held(sources:, holding:, log:, row:)
}

/// `taking` over `holding`, the sources as they are once the quest is held, which its goals
/// and receivers are judged over. The giver is judged over the doors as they are now.
fn take_held(
  sources sources: Sources,
  holding holding: Sources,
  log log: Log,
  row row: quest2.Quest2,
) -> Action {
  let receivers = receivers_of(tables: sources.tables, quest_id: row.id)
  let flagged =
    quest_row.has_flag(flags: row.flags, flag: quest_turn_in.auto_complete_flag)
  let unreceivable = case receiving(sources: holding, log:, receivers:) {
    StandsHere -> False
    PastTheExit -> flagged
    Nowhere ->
      flagged || !hands_in_by_call(tables: sources.tables, quest_id: row.id)
  }
  case flagged, receivers {
    _, [_, ..] if unreceivable ->
      Stop(NoReceiverStands(quest_id: row.id, receivers:))
    True, [] -> Stop(NoReceiver(quest_id: row.id))
    True, _ -> TurnIn(quest_id: row.id, receivers:)
    False, _ ->
      case unplayable(sources: holding, log:, quest_id: row.id) {
        Some(stop) -> stop
        None ->
          case givers_of(tables: sources.tables, quest_id: row.id) {
            [] -> Stop(NoGiver(quest_id: row.id))
            givers ->
              take_of(sources: opened(sources:, log:), log:, row:, givers:)
          }
      }
  }
}

/// The accept of the quest: by its call where the bot stands (`by_call`), else at a giver.
fn take_of(
  sources sources: Sources,
  log log: Log,
  row row: quest2.Quest2,
  givers givers: List(Int),
) -> Action {
  case by_call(sources:, log:, row:, givers:) {
    True -> AcceptByCall(quest_id: row.id)
    False -> Accept(quest_id: row.id, givers:, mention: needs_mention(row))
  }
}

/// The accept of the eligible quest with the lowest level, then id, where a quest received
/// only past the leg's exit comes after every other one, since its goal may be that exit.
/// Eligible with no zone family is a quest of the faction, not in the log, whose
/// prerequisites are all completed quests, and at least one; once the departure came and
/// there is a zone family, a quest `offered` for the log. A quest with no way to its goals
/// (`way_to`) is not eligible. None eligible is a stop, or past the landing with a zone
/// family the end of the zone's quests. The quest taken is `taking`'s.
fn candidate(
  sources sources: Sources,
  reach reach: Sources,
  log log: Log,
  faction_enum faction_enum: Int,
) -> Action {
  let in_the_zone = option.is_some(sources.zone_family) && log.departed
  let offered = case sources.zone_family, in_the_zone {
    Some(family), True -> offered_rows(sources:, family:, log:)
    _, _ -> Ok(completed_successors(sources:, log:, faction_enum:))
  }
  use eligible <- result_or_stop(offered)
  let eligible =
    eligible
    |> list.filter(fn(row) { !is_set_aside(log:, quest_id: row.id) })
    |> list.sort(fn(left, right) {
      case int.compare(left.preq_level, right.preq_level) {
        order.Eq -> int.compare(left.id, right.id)
        other -> other
      }
    })
    |> nearest_givers(reach:, log:)
  let #(leading_out, others) =
    list.partition(eligible, fn(row) {
      let receivers = receivers_of(tables: sources.tables, quest_id: row.id)
      receiving(sources:, log:, receivers:) == PastTheExit
    })
  let taken =
    list.find_map(list.append(others, leading_out), fn(row) {
      way_to(sources:, log:, quest_id: row.id)
      |> result.map(fn(holding) { #(row, holding) })
    })
  case taken, in_the_zone {
    Ok(#(row, holding)), _ -> take_held(sources:, holding:, log:, row:)
    Error(Nil), True -> Finished
    Error(Nil), False -> Stop(NoNextQuest)
  }
}

/// Whether the run takes up the quest (`Sources.only`).
fn takes_up(sources sources: Sources, id id: Int) -> Bool {
  case sources.only {
    None -> True
    Some(only) -> set.contains(only, id)
  }
}

/// With doors, the quests by how far their accepts are (`away_of`), each group in the order
/// given.
fn nearest_givers(
  rows: List(quest2.Quest2),
  reach reach: Sources,
  log log: Log,
) -> List(quest2.Quest2) {
  case reach.zone_family, doors.is_empty(reach.doors) {
    Some(family), False ->
      ranked_by_distance(rows, away: fn(row) {
        let givers = givers_of(tables: reach.tables, quest_id: row.id)
        let take = take_of(sources: reach, log:, row:, givers:)
        away_of(sources: reach, family:, action: take)
      })
      |> list.map(fn(ranked) { ranked.1 })
    _, _ -> rows
  }
}

/// The quests of the faction that are not in the log and name at least one prerequisite
/// quest, every one completed.
fn completed_successors(
  sources sources: Sources,
  log log: Log,
  faction_enum faction_enum: Int,
) -> List(quest2.Quest2) {
  let completed =
    list.filter(log.quests, fn(held) { held.state == Completed })
    |> list.map(fn(held) { held.quest_id })
  list.filter(quest2.all(sources.tables), fn(row) {
    let prerequisites = quests_before(row)
    row.quest_player_faction_enum == faction_enum
    && takes_up(sources:, id: row.id)
    && !list.contains(quest_ids(log:), row.id)
    && prerequisites != []
    && list.all(prerequisites, list.contains(completed, _))
  })
}

/// The stop of the first required slot of the quest that has no action, none when each has.
/// A finish goal is one only when the quest it names is set aside: the named quest may be
/// offered only while this one is held, so whether it is offered is judged once this one is
/// held and nothing else of it is open (`work_on`).
fn unplayable(
  sources sources: Sources,
  log log: Log,
  quest_id quest_id: Int,
) -> Option(Action) {
  case quest_row.quest_of(tables: sources.tables, id: quest_id) {
    Error(..) -> Some(Stop(UnknownQuest(quest_id:)))
    Ok(quest) ->
      required_slots(quest:)
      |> list.find_map(fn(entry) {
        case
          slot_action(
            sources:,
            quest_id:,
            slot: entry.0,
            objective: entry.1,
            stored: 0,
          )
        {
          Stop(WaitsOnQuest(on:, ..)) as stop ->
            case is_set_aside(log:, quest_id: on) {
              True -> Ok(stop)
              False -> Error(Nil)
            }
          Stop(..) as stop -> Ok(stop)
          Accept(..)
          | AcceptByCall(..)
          | Visit(..)
          | Talk(..)
          | UseUnit(..)
          | Press(..)
          | PressOneOf(..)
          | UseTool(..)
          | UseToolAlone(..)
          | VisitZone(..)
          | Project(..)
          | Slay(..)
          | PassThrough(..)
          | DestroyTurret(..)
          | Hold(..)
          | Depart(..)
          | TurnIn(..)
          | AwaitUpdate(..)
          | Pass(..)
          | Finished -> Error(Nil)
        }
      })
      |> option.from_result
  }
}

/// The creatures that receive the quest (Creature2 `questIdReceive`), in id order.
fn receivers_of(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
) -> List(Int) {
  creatures_listing(
    tables:,
    quest_id:,
    listed: creature_quest.received_quest_ids,
  )
}

/// The creatures that give the quest (Creature2 `questIdGiven`), in id order.
fn givers_of(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
) -> List(Int) {
  creatures_listing(tables:, quest_id:, listed: creature_quest.given_quest_ids)
}

/// The creatures whose `listed` quest ids hold the quest, in id order.
fn creatures_listing(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
  listed listed: fn(creature2.Creature2) -> List(Int),
) -> List(Int) {
  list.filter(creature2.all(tables), fn(row) {
    list.contains(listed(row), quest_id)
  })
  |> list.map(fn(row) { { creature2.id(row) }.value })
}

/// The action of a slot by its objective's kind, or the stop that names a kind with none.
pub fn slot_action(
  sources sources: Sources,
  quest_id quest_id: Int,
  slot slot: Int,
  objective objective: quest_row.Objective,
  stored stored: Int,
) -> Action {
  let tables = sources.tables
  let unhandled =
    Stop(UnhandledObjective(
      quest_id:,
      slot:,
      type_number: type_number_of(tables:, objective_id: objective.objective_id),
    ))
  // A goal nothing can count is the server's to finish, whatever its kind.
  use <- bool.guard(
    when: stands_in(sources:, quest_id:, slot:, row: objective),
    return: AwaitUpdate(StandIn(quest_id:, slot:)),
  )
  case objective.kind {
    objective_kind.ReachPlace ->
      first_place(
        tables:,
        stored_places: sources.scripts.rows.stored_places,
        objective_id: objective.objective_id,
      )
      |> result.map(Visit(quest_id:, slot:, place: _))
      |> result.unwrap(or: unhandled)
    objective_kind.ChecklistUse(..) | objective_kind.ServerGroupChecklist(..) ->
      case set.contains(sources.scripts.rows.tools, objective.objective_id) {
        True ->
          tool_press(tables:, quest_id:, slot:, row: objective, unhandled:)
        False ->
          checklist_action(
            tables:,
            subject: sources.presser,
            quest_id:,
            slot:,
            objective:,
            stored:,
          )
      }
    objective_kind.UseCreature(creature2_id:) ->
      case
        projector.projector_for(
          landings: sources.landings,
          objective_id: objective.objective_id,
        )
      {
        Ok(projection) -> project(tables:, quest_id:, slot:, projection:)
        Error(Nil) ->
          case objective_kind.is_use_of_no_creature(objective.kind) {
            False ->
              use_or_press(
                tables:,
                quest_id:,
                slot:,
                creature: creature2_id.value,
              )
            // The first creature the server counts: one that links the slot, else one of
            // its reward pane.
            True ->
              case
                objective_units.units_of(
                  tables:,
                  quest_id:,
                  index: slot,
                  objective:,
                )
              {
                objective_units.Listed([creature, ..]) ->
                  use_or_press(
                    tables:,
                    quest_id:,
                    slot:,
                    creature: creature.value,
                  )
                objective_units.Listed([])
                | objective_units.Unlisted
                | objective_units.NoUnitEvent -> unhandled
              }
          }
      }
    objective_kind.VisitZone(world_zone_id:) ->
      case
        projector.projector_for(
          landings: sources.landings,
          objective_id: objective.objective_id,
        )
      {
        Ok(projection) -> project(tables:, quest_id:, slot:, projection:)
        Error(Nil) ->
          zone_visit(
            sources:,
            quest_id:,
            slot:,
            objective_id: objective.objective_id,
            named: world_zone_id.value,
          )
      }
    objective_kind.Scripted ->
      scripted_action(sources:, quest_id:, slot:, row: objective, unhandled:)
    objective_kind.CollectVirtualItem(..) ->
      virtual_item(sources:, quest_id:, slot:, objective:, unhandled:)
    objective_kind.TalkTo(creature2_id:) ->
      Talk(quest_id:, slot:, creatures: [creature2_id.value])
    objective_kind.ChecklistTalk(target_group_id:) ->
      talk_group(sources:, quest_id:, slot:, group: target_group_id.value)
    objective_kind.KillCreature(creature2_id:) ->
      kill(
        sources:,
        quest_id:,
        slot:,
        creatures: [creature2_id.value],
        unhandled:,
      )
    objective_kind.KillGroup(target_group_id:) ->
      kill(
        sources:,
        quest_id:,
        slot:,
        creatures: group_creatures(
          tables:,
          group: target_group_id.value,
          units: landing_units(sources),
        ),
        unhandled: Stop(NoGroupMember(
          quest_id:,
          slot:,
          group: target_group_id.value,
        )),
      )
    objective_kind.UseGroup(..) ->
      use_group(tables:, sources:, quest_id:, slot:, objective:)
    objective_kind.CollectItem(..) ->
      collect(sources:, quest_id:, slot:, objective:)
    objective_kind.CastSpell(spell4_id:) ->
      cast_goal(
        tables:,
        quest_id:,
        slot:,
        objective:,
        spell4_id: spell4_id.value,
        unhandled:,
      )
    objective_kind.ChecklistActivate(path_soldier_activate_id:) ->
      cage(
        tables:,
        subject: sources.presser,
        quest_id:,
        slot:,
        objective:,
        path_soldier_activate_id:,
        unhandled:,
      )
    objective_kind.FinishQuest(quest2_id:) ->
      Stop(WaitsOnQuest(quest_id:, slot:, on: quest2_id.value))
    objective_kind.ServerChecklist ->
      checklist_action(
        tables:,
        subject: sources.presser,
        quest_id:,
        slot:,
        objective:,
        stored:,
      )
    objective_kind.Unconditional
    | objective_kind.KillByCluster(..)
    | objective_kind.Placeholder
    | objective_kind.CraftItem(..)
    | objective_kind.ObtainSchematic(..)
    | objective_kind.KillByDifficulty(..)
    | objective_kind.LearnTradeskills
    | objective_kind.Unread(..) -> unhandled
    objective_kind.SoldierEvent(path_soldier_event_id:) ->
      holdout(
        sources:,
        quest_id:,
        slot:,
        event_id: path_soldier_event_id,
        unhandled:,
      )
  }
}

/// The hold of a Soldier holdout the server runs; `unhandled` for an event its load holds no
/// rows of, and for one whose starter the bot has no way to ask (`start_of`).
fn holdout(
  sources sources: Sources,
  quest_id quest_id: Int,
  slot slot: Int,
  event_id event_id: PathSoldierEventId,
  unhandled unhandled: Action,
) -> Action {
  {
    use event <- result.try(
      list.find(sources.holdouts, fn(event) { event.id == event_id }),
    )
    use start <- result.map(start_of(
      tables: sources.tables,
      creature: event.starter.value,
    ))
    Hold(quest_id:, slot:, event:, start:)
  }
  |> result.unwrap(or: unhandled)
}

/// How the bot asks a starter to start its holdout: by its activate spell, else by a talk
/// when its row names none and gives or receives a quest, the creature the client talks to.
/// It sends any other with no spell 0xB3, which starts no holdout.
fn start_of(
  tables tables: table_store.Tables,
  creature creature: Int,
) -> Result(Start, Nil) {
  case
    activation_cast_ms(tables:, creature:, subject: prerequisite.bare_subject())
  {
    Ok(cast_ms) -> Ok(ByPress(cast_ms:))
    Error(Nil) -> {
      use row <- result.try(creature2.get(tables:, id: Creature2Id(creature)))
      case
        names_no_activate_spell(row:)
        && creature_quest.gives_or_receives_quest(row)
      {
        True -> Ok(ByTalk)
        False -> Error(Nil)
      }
    }
  }
}

/// The action of a type 32 slot: the move through its creature for a touch goal
/// (`ScriptRows.touches`), else the use of the creature that links it; for a slot no
/// creature links, the kill of a creature of its reward pane when the server counts that
/// (`ScriptRows.virtual_panes`), else the stop that names why it does not.
fn virtual_item(
  sources sources: Sources,
  quest_id quest_id: Int,
  slot slot: Int,
  objective objective: quest_row.Objective,
  unhandled unhandled: Action,
) -> Action {
  let tables = sources.tables
  let touched =
    touch_goal.creatures_of(
      goals: sources.scripts.rows.touches,
      objective_id: objective.objective_id,
    )
  case touched, objective_link.is_linked(tables:, quest_id:, index: slot) {
    [creature, ..], _ -> PassThrough(quest_id:, slot:, creature: creature.value)
    [], True ->
      linked_use(
        tables:,
        subject: sources.presser,
        quest_id:,
        slot:,
        unhandled:,
      )
    [], False -> {
      let no_way =
        Stop(NoVirtualWay(
          quest_id:,
          slot:,
          class: virtual_pane.stop_of(tables:, quest_id:, index: slot),
        ))
      case
        set.contains(sources.scripts.rows.virtual_panes, objective.objective_id)
      {
        True ->
          kill(
            sources:,
            quest_id:,
            slot:,
            creatures: group_creatures(
              tables:,
              group: objective.reward_pane,
              units: landing_units(sources),
            ),
            unhandled: no_way,
          )
        False -> no_way
      }
    }
  }
}

/// The press of the creatures a quest link names for the slot that have an activate spell,
/// when several do; else the use of the first it names, and the stop with none.
fn linked_use(
  tables tables: table_store.Tables,
  subject subject: prerequisite.Subject,
  quest_id quest_id: Int,
  slot slot: Int,
  unhandled unhandled: Action,
) -> Action {
  let linked =
    objective_link.creatures_linked(tables:, quest_id:, index: slot)
    |> list.map(fn(creature) { creature.value })
  case linked {
    [creature, ..] ->
      case list.filter_map(linked, way_of(tables:, creature: _, subject:)) {
        [_, _, ..] as ways -> PressOneOf(quest_id:, slot:, ways:)
        [] | [_] -> use_or_press(tables:, quest_id:, slot:, creature:)
      }
    [] -> unhandled
  }
}

/// The class of script the server gives the slot (`objective.script_of`), read from the
/// server's own sets.
fn script_class(
  sources sources: Sources,
  quest_id quest_id: Int,
  slot slot: Int,
  row row: quest_row.Objective,
) -> objective.Script {
  objective.script_of(
    tables: sources.tables,
    quest_id:,
    index: slot,
    objective: row,
    arrival_objectives: sources.scripts.arrivals,
    scripts: sources.scripts.rows,
  )
}

/// Whether the slot is a stand-in script the server credits by its own guess, and not one
/// it holds open: no action of the bot completes it, so the bot reads until the server
/// credits it.
fn stands_in(
  sources sources: Sources,
  quest_id quest_id: Int,
  slot slot: Int,
  row row: quest_row.Objective,
) -> Bool {
  use <- bool.guard(
    when: set.contains(sources.scripts.held, row.objective_id),
    return: False,
  )
  case script_class(sources:, quest_id:, slot:, row:) {
    objective.StandInOnAccept | objective.StandInWithQuest -> True
    objective.NotScripted
    | objective.UsedByCreature
    | objective.Optional
    | objective.NamedAction
    | objective.PlaceScript
    | objective.KillScript
    | objective.ClickScript
    | objective.ToolScript -> False
  }
}

/// The action of a type 5 slot by the class of script the server gives it
/// (`objective.script_of`, from the server's own sets, so the plan plays the slot by the
/// rule that counts it): a held slot is a stop; a use of the creature that links it; the
/// visit of its first place for a place script; the kill or the use of a creature of its reward
/// pane for a kill or a click script; the press of the tool at a pane unit for a tool script.
/// A stand-in has its wait before this is asked (`slot_action`). A
/// slot the server completes by a named action (a spell effect or an item) has no action
/// the bot takes, so it is the stop of an unhandled objective.
fn scripted_action(
  sources sources: Sources,
  quest_id quest_id: Int,
  slot slot: Int,
  row row: quest_row.Objective,
  unhandled unhandled: Action,
) -> Action {
  let tables = sources.tables
  use <- bool.guard(
    when: set.contains(sources.scripts.held, row.objective_id),
    return: Stop(HeldObjective(quest_id:, slot:)),
  )
  let pane = target_group.listed_creatures(tables:, group: row.reward_pane)
  case script_class(sources:, quest_id:, slot:, row:) {
    objective.UsedByCreature ->
      linked_use(
        tables:,
        subject: sources.presser,
        quest_id:,
        slot:,
        unhandled:,
      )
    objective.PlaceScript ->
      first_place(
        tables:,
        stored_places: sources.scripts.rows.stored_places,
        objective_id: row.objective_id,
      )
      |> result.map(Visit(quest_id:, slot:, place: _))
      |> result.unwrap(or: unhandled)
    objective.KillScript ->
      kill(sources:, quest_id:, slot:, creatures: pane, unhandled:)
    objective.ClickScript ->
      case pane {
        [creature, ..] -> use_or_press(tables:, quest_id:, slot:, creature:)
        [] -> unhandled
      }
    objective.ToolScript ->
      tool_press(tables:, quest_id:, slot:, row:, unhandled:)
    objective.NamedAction ->
      effect_press(
        tables:,
        subject: sources.presser,
        quest_id:,
        slot:,
        creatures: pane,
        unhandled:,
      )
    objective.Optional
    | objective.NotScripted
    | objective.StandInOnAccept
    | objective.StandInWithQuest -> unhandled
  }
}

/// The press of the creatures of these the bot can press (`way_of`) whose activate spell
/// advances the slot (`advances`); `unhandled` with none, as for a slot that an item or
/// another unit's spell names.
fn effect_press(
  tables tables: table_store.Tables,
  subject subject: prerequisite.Subject,
  quest_id quest_id: Int,
  slot slot: Int,
  creatures creatures: List(Int),
  unhandled unhandled: Action,
) -> Action {
  let ways =
    creatures
    |> list.filter(advances(tables:, creature: _, quest_id:, slot:))
    |> list.filter_map(way_of(tables:, creature: _, subject:))
  case ways {
    [] -> unhandled
    [_, ..] -> PressOneOf(quest_id:, slot:, ways:)
  }
}

/// Whether the spell the creature casts for the bot holds a QuestAdvanceObjective effect
/// (`Spell4Effects.effectType.42`) of the quest's slot.
fn advances(
  tables tables: table_store.Tables,
  creature creature: Int,
  quest_id quest_id: Int,
  slot slot: Int,
) -> Bool {
  {
    use #(_, column) <- result.try(first_column_of(tables:, creature:))
    use planned <- result.map(activate.planned_of(
      activations: activate.activations(tables:),
      spell4_id: column.spell4_id,
    ))
    case planned {
      activate.Planned(spell:, ..) ->
        list.any(spell.effects, fn(effect) {
          case spell_plan.as_quest_advance(effect.kind) {
            Ok(advance) ->
              advance.quest_id == quest_id && advance.objective_index == slot
            Error(Nil) -> False
          }
        })
      activate.NoSpell4Row | activate.CannotBePlanned(..) -> False
    }
  }
  |> result.unwrap(False)
}

/// The press of a tool slot: the button of the spell the slot is linked to
/// (`tool_link.link_of`) at a unit of the group it counts (`tool_link.counted_group`,
/// `button_press`), or with no such group the press with no target (`press_alone`). A slot
/// with no link is the stop of an unhandled objective.
fn tool_press(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
  slot slot: Int,
  row row: quest_row.Objective,
  unhandled unhandled: Action,
) -> Action {
  let group = tool_link.counted_group(objective: row)
  tool_link.link_of(tables:, quest_id:, index: slot, objective: row)
  |> result.map(fn(link) {
    case group {
      0 ->
        press_alone(
          tables:,
          quest_id:,
          slot:,
          objective: row,
          spell4_id: link.spell4_id,
          unhandled:,
        )
      _ ->
        button_press(
          tables:,
          quest_id:,
          slot:,
          spell4_id: link.spell4_id,
          creatures: target_group.listed_creatures(tables:, group:),
          unhandled:,
        )
    }
  })
  |> result.unwrap(or: unhandled)
}

/// The press of the spell's button at a unit of these creatures, with the spell's cast time
/// and range; the stop that names the slot when there is no creature to aim at, and
/// `unhandled` for a spell with no Spell4 row.
fn button_press(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
  slot slot: Int,
  spell4_id spell4_id: Int,
  creatures creatures: List(Int),
  unhandled unhandled: Action,
) -> Action {
  case spell4.get(tables:, id: Spell4Id(spell4_id)), creatures {
    Error(Nil), _ -> unhandled
    Ok(_), [] -> Stop(NoToolUnit(quest_id:, slot:))
    Ok(spell), _ ->
      UseTool(
        quest_id:,
        slot:,
        spell4_id:,
        creatures:,
        cast_ms: spell.cast_time,
        limits: spell_plan.limits_of(row: spell),
        wound: wound_percent(tables:, spell:),
      )
  }
}

/// The percent of its health a target of the spell may have at most, by the spell's
/// TargetCast (`prerequisite.health_at_most`); none for a spell that asks no wound.
fn wound_percent(
  tables tables: table_store.Tables,
  spell spell: spell4.Spell4,
) -> Option(Int) {
  prerequisite.load(
    id: spell4.prerequisite_id_target_cast(spell),
    lookups: prerequisite.lookups_of(tables:),
  )
  |> result.map(prerequisite.health_at_most)
  |> result.unwrap(None)
}

/// The action of a cast goal (type 11, 35 or 36): the press of its spell at a unit of its
/// reward pane, or with no pane at a creature of the spell's cast group, or with neither the
/// press with no target at its marker, and the stop that says so for a goal with no marker. A goal whose spell the tables lack is `unhandled`.
fn cast_goal(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
  slot slot: Int,
  objective objective: quest_row.Objective,
  spell4_id spell4_id: Int,
  unhandled unhandled: Action,
) -> Action {
  // With no pane, a spell whose base has a cast group is aimed at a creature of it.
  let pane = case objective.reward_pane {
    0 -> tool_link.cast_group_of(tables:, spell4_id:) |> result.unwrap(0)
    pane -> pane
  }
  case target_group.listed_creatures(tables:, group: pane) {
    [] if objective.reward_pane == 0 ->
      press_alone(tables:, quest_id:, slot:, objective:, spell4_id:, unhandled:)
    creatures ->
      button_press(
        tables:,
        quest_id:,
        slot:,
        spell4_id:,
        creatures:,
        unhandled:,
      )
  }
}

/// The press of the spell's button with no target at the objective's first marker, and the
/// stop that says so for a goal with no marker; `unhandled` for a spell with no Spell4 row.
fn press_alone(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
  slot slot: Int,
  objective objective: quest_row.Objective,
  spell4_id spell4_id: Int,
  unhandled unhandled: Action,
) -> Action {
  spell4.get(tables:, id: Spell4Id(spell4_id))
  |> result.map(fn(spell) {
    first_marker(tables:, objective_id: objective.objective_id)
    |> result.map(UseToolAlone(
      quest_id:,
      slot:,
      spell4_id:,
      place: _,
      cast_ms: spell.cast_time,
    ))
    |> result.unwrap(or: Stop(NoCastPlace(quest_id:, slot:)))
  })
  |> result.unwrap(or: unhandled)
}

/// Whether the spell's target conditions ask for a target out of combat
/// (`spell_plan.target_combat_of`), so the server refuses its press on a unit that fights.
/// A spell or a condition row the tables lack asks for nothing.
pub fn needs_calm_target(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
) -> Bool {
  needs_calm(tables:, spell4_id:, of: fn(spell) {
    spell.spell4_conditions_id_target
  })
}

/// Whether the press of the creature's activate spell is refused while the player is in a
/// fight: its caster conditions ask for a caster out of combat (`0x1403afb10`, cast result 59).
pub fn activation_needs_calm_caster(
  tables tables: table_store.Tables,
  creature creature: Int,
  subject subject: prerequisite.Subject,
) -> Bool {
  {
    use #(_, spell4_id) <- result.map(activation_of(
      tables:,
      creature:,
      subject:,
    ))
    needs_calm(tables:, spell4_id:, of: fn(spell) {
      spell.spell4_conditions_id_caster
    })
  }
  |> result.unwrap(False)
}

/// Whether a condition row of the spell asks for a unit out of combat.
fn needs_calm(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
  of row_of: fn(spell4.Spell4) -> Int,
) -> Bool {
  {
    use spell <- result.try(spell4.get(tables:, id: Spell4Id(spell4_id)))
    use conditions <- result.map(spell4_conditions.get(
      tables:,
      id: Spell4ConditionsId(row_of(spell)),
    ))
    spell_plan.target_combat_of(
      mask: conditions.condition_mask,
      value: conditions.condition_value,
    )
    == spell_plan.OutOfCombatOnly
  }
  |> result.unwrap(False)
}

/// The action of a cage goal (type 27 or 28): the press of the creature its
/// PathSoldierActivate row names, when the objective counts a bit a unit.
fn cage(
  tables tables: table_store.Tables,
  subject subject: prerequisite.Subject,
  quest_id quest_id: Int,
  slot slot: Int,
  objective objective: quest_row.Objective,
  path_soldier_activate_id path_soldier_activate_id: PathSoldierActivateId,
  unhandled unhandled: Action,
) -> Action {
  case
    objective.checklist,
    path_soldier_activate.get(tables:, id: path_soldier_activate_id)
  {
    True, Ok(row) ->
      press_or_stop(tables:, subject:, quest_id:, slot:, listed: [
        row.creature2_id,
      ])
    _, _ -> unhandled
  }
}

/// The action of a type 23 slot, over the units the server counts a use of
/// (`objective_units.units_of`, which holds a departures choice to its own terminal): the
/// departure for a group of terminals, else the press of one of its creatures.
fn use_group(
  tables tables: table_store.Tables,
  sources sources: Sources,
  quest_id quest_id: Int,
  slot slot: Int,
  objective objective: quest_row.Objective,
) -> Action {
  let listed = case
    objective_units.units_of(tables:, quest_id:, index: slot, objective:)
  {
    objective_units.Listed(creatures) ->
      list.map(creatures, fn(creature) { creature.value })
    objective_units.Unlisted | objective_units.NoUnitEvent -> []
  }
  let terminals =
    listed != []
    && list.all(listed, fn(creature) {
      departures.is_terminal(creature_id: Creature2Id(creature))
    })
  case terminals {
    True -> departure(sources:, quest_id:, slot:, terminals: listed)
    False ->
      press_or_stop(
        tables:,
        subject: sources.presser,
        quest_id:,
        slot:,
        listed:,
      )
  }
}

/// The creatures a kill or talk group or a virtual item's pane asks for: those it lists, and for a group that lists
/// none (it names a faction or a creature set) those of `units` it holds, in id order.
fn group_creatures(
  tables tables: table_store.Tables,
  group group: Int,
  units units: List(target_group.Unit),
) -> List(Int) {
  case target_group.listed_creatures(tables:, group:) {
    [] -> {
      let tree = target_group.load(group:, rows: target_group.rows_of(tables:))
      list.filter(units, target_group.holds(tree, _))
      |> list.map(fn(unit) { unit.creature_id.value })
      |> list.unique
      |> list.sort(int.compare)
    }
    listed -> listed
  }
}

/// The units of the landing world, none without a zone family.
fn landing_units(sources: Sources) -> List(target_group.Unit) {
  option.map(sources.zone_family, fn(family) { family.units })
  |> option.unwrap(or: [])
}

/// The talk to a creature of the group.
fn talk_group(
  sources sources: Sources,
  quest_id quest_id: Int,
  slot slot: Int,
  group group: Int,
) -> Action {
  case
    group_creatures(
      tables: sources.tables,
      group:,
      units: landing_units(sources),
    )
  {
    [] -> Stop(NoGroupMember(quest_id:, slot:, group:))
    creatures -> Talk(quest_id:, slot:, creatures:)
  }
}

/// The walk to the marker of a zone goal and the report of the zone the bot then stands in,
/// when the marker is in the bot's world and the named zone is that zone or one of its
/// parents: the landing's zone of a teleporter on the marker (`landing_zones`), else the
/// marker's own. A named zone that a door's landing lies in has the landing as its place, and
/// a bot that stands in its world waits for the count. Any other goal needs a ride, and a
/// goal with no marker is a stop of its own. The bot never reports a zone it has not walked,
/// ridden or gone through a door into.
fn zone_visit(
  sources sources: Sources,
  quest_id quest_id: Int,
  slot slot: Int,
  objective_id objective_id: Int,
  named named: Int,
) -> Action {
  let tables = sources.tables
  case first_marker(tables:, objective_id:) {
    Error(Nil) -> Stop(NoZoneMarker(quest_id:, slot:))
    Ok(place) -> {
      let in_the_world =
        option.map(sources.zone_family, fn(family) { family.world_id })
        == Some(start_place.world_id(place))
      let reached =
        list.append(landing_zones(sources:, pad: place), [
          start_place.world_zone_id(place),
        ])
        |> list.find(fn(zone) {
          list.contains(
            top_zone.chain_or_zone(tables:, world_zone_id: zone),
            named,
          )
        })
      case in_the_world, reached {
        True, Ok(world_zone_id) ->
          VisitZone(quest_id:, slot:, place:, world_zone_id:)
        _, _ ->
          case door_into(sources:, named:) {
            // The landing is the goal's place; a bot that stands in its world waits for
            // the count.
            Ok(landing) ->
              case
                sources.here
                == Some(doors.area_at(
                  rooms: doors.rooms_of(sources.doors),
                  place: landing,
                ))
              {
                True -> AwaitUpdate(StandIn(quest_id:, slot:))
                False ->
                  VisitZone(
                    quest_id:,
                    slot:,
                    place: landing,
                    world_zone_id: start_place.world_zone_id(landing),
                  )
              }
            Error(Nil) ->
              Stop(NeedsRide(
                quest_id:,
                slot:,
                in_leg: lies_in_leg(sources:, zone: named),
              ))
          }
      }
    }
  }
}

/// The landing of a door that lies in the named zone or a zone under it.
fn door_into(sources sources: Sources, named named: Int) -> Result(Place, Nil) {
  doors.into(doors: sources.doors)
  |> list.map(fn(door) { door.landing })
  |> list.find(fn(landing) {
    top_zone.chain_or_zone(
      tables: sources.tables,
      world_zone_id: start_place.world_zone_id(landing),
    )
    |> list.contains(named)
  })
}

/// The zones the teleporters on the place land in, in the same world: a landing in another
/// world is a change of map, which a visit does not make.
fn landing_zones(sources sources: Sources, pad pad: Place) -> List(Int) {
  list.filter_map(sources.teleporters, fn(teleporter) {
    let lands_here =
      teleporter.pad == pad
      && start_place.world_id(teleporter.landing) == start_place.world_id(pad)
    case lands_here {
      True -> Ok(start_place.world_zone_id(teleporter.landing))
      False -> Error(Nil)
    }
  })
}

/// Whether the zone lies in the zone tree of the bot's leg: it has the top zone of the
/// family's zone.
fn lies_in_leg(sources sources: Sources, zone zone: Int) -> Bool {
  let top = top_zone.of(top_zone.top_zones(sources.tables), _)
  case sources.zone_family {
    None -> False
    Some(family) -> result.is_ok(top(zone)) && top(zone) == top(family.zone)
  }
}

/// The action of a checklist slot: the visit of the first place not counted when the server
/// counts a visit for the objective (`place_count.counted_group`); else, over the units of a
/// TargetGroup (type 14, or type 10 with data), the press of the group's creatures the server
/// counts a press of, or the stop naming why the group has none (`press_or_stop`).
pub fn checklist_action(
  tables tables: table_store.Tables,
  subject subject: prerequisite.Subject,
  quest_id quest_id: Int,
  slot slot: Int,
  objective objective: quest_row.Objective,
  stored stored: Int,
) -> Action {
  let planned = {
    use row <- result.try(quest_objective.get(
      tables:,
      id: QuestObjectiveId(objective.objective_id),
    ))
    case place_count.is_place_counted(tables:, objective: row) {
      True ->
        uncounted_place(
          tables:,
          objective_id: objective.objective_id,
          counted: quest_row.set_bits(of: stored),
        )
        |> result.map(Visit(quest_id:, slot:, place: _))
      False -> {
        use group <- result.map(objective_kind.used_checklist_group(
          objective.kind,
        ))
        press_or_stop(
          tables:,
          subject:,
          quest_id:,
          slot:,
          listed: target_group.listed_creatures(tables:, group: group.value),
        )
      }
    }
  }
  result.unwrap(
    planned,
    or: Stop(UnhandledObjective(
      quest_id:,
      slot:,
      type_number: type_number_of(tables:, objective_id: objective.objective_id),
    )),
  )
}

/// The press of the creatures a goal lists that the server counts a press of, each
/// with its own cast time: those whose column is one a player under no cast, holding the
/// quests of `subject`, is given
/// (`way_of`). With none, the stop that says why.
fn press_or_stop(
  tables tables: table_store.Tables,
  subject subject: prerequisite.Subject,
  quest_id quest_id: Int,
  slot slot: Int,
  listed listed: List(Int),
) -> Action {
  case list.filter_map(listed, way_of(tables:, creature: _, subject:)) {
    [_, ..] as ways -> PressOneOf(quest_id:, slot:, ways:)
    [] ->
      Stop(NoChecklistWay(
        quest_id:,
        slot:,
        class: class_without_way(tables:, listed:),
      ))
  }
}

/// Why none of the creatures a group lists can be pressed: the group lists none; a creature of
/// it has an activate spell with a prerequisite on the player; a creature of it is offered
/// through a quest link; or none is offered at all. A creature with no row counts as none of the
/// three.
fn class_without_way(
  tables tables: table_store.Tables,
  listed listed: List(Int),
) -> ChecklistClass {
  let rows =
    list.filter_map(listed, fn(creature) {
      creature2.get(tables:, id: Creature2Id(creature))
    })
  let gated = fn(row) {
    list.any(activate.creature_of(row:).columns, fn(column) {
      column.spell4_id != 0 && column.prerequisite_id != 0
    })
  }
  use <- bool.guard(when: listed == [], return: NoCreatureInGroup)
  use <- bool.guard(when: list.any(rows, gated), return: GatedByPrerequisite)
  case list.any(rows, fn(row) { objective_link.has_link(row:) }) {
    True -> LinkOnly
    False -> NeverOffered
  }
}

/// The press of one creature a checklist counts: the first column of the creature that the
/// server's check does not fail for `subject` (`column_of`), when its prerequisite is 0 or the
/// check passes it and the column is a step (`is_a_step`), with the cast time of that press;
/// none for a creature with no such column, a column whose prerequisite the check cannot judge (`NotRead`), a
/// column that is no step or no Spell4 row to give its cast time.
pub fn way_of(
  tables tables: table_store.Tables,
  creature creature: Int,
  subject subject: prerequisite.Subject,
) -> Result(Way, Nil) {
  use #(activation, column) <- result.try(column_of(
    tables:,
    creature:,
    subject:,
  ))
  use <- bool.guard(
    when: verdict_of(tables:, column:, subject:) != prerequisite.Passes,
    return: Error(Nil),
  )
  use <- bool.guard(when: !is_a_step(tables:, column:), return: Error(Nil))
  use cast_ms <- result.map(cast_ms_of(
    tables:,
    activation:,
    spell4_id: column.spell4_id,
  ))
  Way(creature:, cast_ms:)
}

/// The action of a collect slot: the use of a creature a row links to it, else the kill of a
/// creature of its reward pane, the two things the server gives its item for
/// (`collect_source`); the stop that names the class of an objective with neither, as the
/// coverage measure names it.
fn collect(
  sources sources: Sources,
  quest_id quest_id: Int,
  slot slot: Int,
  objective objective: quest_row.Objective,
) -> Action {
  let tables = sources.tables
  case collect_source.source_of(tables:, quest_id:, index: slot, objective:) {
    collect_source.Linked(creatures: [creature, ..]) ->
      use_or_press(tables:, quest_id:, slot:, creature: creature.value)
    collect_source.Pane(group:) ->
      kill(
        sources:,
        quest_id:,
        slot:,
        creatures: target_group.listed_creatures(tables:, group:),
        unhandled: no_source(tables:, quest_id:, slot:, objective:),
      )
    collect_source.Linked(creatures: []) | collect_source.NoCreature ->
      no_source(tables:, quest_id:, slot:, objective:)
  }
}

fn no_source(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
  slot slot: Int,
  objective objective: quest_row.Objective,
) -> Action {
  Stop(NoCollectSource(
    quest_id:,
    slot:,
    class: collect_class.label(class: collect_class.class_of(
      tables:,
      quest_id:,
      index: slot,
      objective:,
    )),
  ))
}

/// The QuestObjective row's type number, 0 for a row the tables lack.
fn type_number_of(
  tables tables: table_store.Tables,
  objective_id objective_id: Int,
) -> Int {
  quest_objective.get(tables:, id: QuestObjectiveId(objective_id))
  |> result.map(fn(row) { row.type_ })
  |> result.unwrap(or: 0)
}

/// The place of the first marker the objective names that the server can place a unit at.
fn first_marker(
  tables tables: table_store.Tables,
  objective_id objective_id: Int,
) -> Result(Place, Nil) {
  first_place(tables:, stored_places: dict.new(), objective_id:)
}

/// The first of the objective's places (`place_objective.places_of`) that the server can place
/// a unit at: a marker, and for a goal with none a stored place.
fn first_place(
  tables tables: table_store.Tables,
  stored_places stored_places: Dict(Int, List(place_objective.StoredPlace)),
  objective_id objective_id: Int,
) -> Result(Place, Nil) {
  use row <- result.try(quest_objective.get(
    tables:,
    id: QuestObjectiveId(objective_id),
  ))
  place_objective.places_of(tables:, stored: stored_places, objective: row)
  |> list.find_map(fn(location) { start_place.of_row(row: location) })
}

/// The place of a checklist objective after the ones counted, in the order of its
/// QuestDirection's entries: the bot visits them in that order, a bit each.
fn uncounted_place(
  tables tables: table_store.Tables,
  objective_id objective_id: Int,
  counted counted: Int,
) -> Result(Place, Nil) {
  use row <- result.try(quest_objective.get(
    tables:,
    id: QuestObjectiveId(objective_id),
  ))
  place_count.places(tables:, objective: row)
  |> list.drop(counted)
  |> list.first
  |> result.try(fn(location) { start_place.of_row(row: location) })
}

/// The press of a creature that has an activate spell, else the use of its unit.
fn use_or_press(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
  slot slot: Int,
  creature creature: Int,
) -> Action {
  case
    activation_cast_ms(tables:, creature:, subject: prerequisite.bare_subject())
  {
    Ok(cast_ms) -> Press(quest_id:, slot:, creature:, cast_ms:)
    Error(Nil) -> UseUnit(quest_id:, slot:, creature:)
  }
}

/// Whether a column the server's check passes is a step the checklist counts. A column with no
/// prerequisite is the creature's own press. A column a prerequisite passes is one branch of a
/// creature that holds several, and is a step only when its spell holds an Activate effect
/// (Spell4Effects.effectType 7, `activate.Planned.effects`), as the spell of every such column
/// the client's type 10 and 14 checklists reach does but the "Fail" spells of the patients of
/// the quest 4760 checklist, which hold RavelSignal effects only. A spell the plans cannot
/// plan holds no known Activate effect.
fn is_a_step(
  tables tables: table_store.Tables,
  column column: activate.Column,
) -> Bool {
  use <- bool.guard(when: column.prerequisite_id == 0, return: True)
  case
    activate.planned_of(
      activations: activate.activations(tables:),
      spell4_id: column.spell4_id,
    )
  {
    Ok(activate.Planned(effects: [_, ..], ..)) -> True
    Ok(activate.Planned(..))
    | Ok(activate.NoSpell4Row)
    | Ok(activate.CannotBePlanned(..))
    | Error(Nil) -> False
  }
}

/// The creature's activation and its first activate column that holds a spell and is not one
/// the server's check fails for a player under no effect (`verdict_of`); a column the check
/// cannot judge is kept. None for a creature with no such column.
pub fn first_column_of(
  tables tables: table_store.Tables,
  creature creature: Int,
) -> Result(#(activate.Creature, activate.Column), Nil) {
  column_of(tables:, creature:, subject: holding_no_effect())
}

/// `first_column_of` for the player the check runs for.
fn column_of(
  tables tables: table_store.Tables,
  creature creature: Int,
  subject subject: prerequisite.Subject,
) -> Result(#(activate.Creature, activate.Column), Nil) {
  use row <- result.try(creature2.get(tables:, id: Creature2Id(creature)))
  let activation = activate.creature_of(row:)
  use column <- result.map(
    list.find(activation.columns, fn(column) {
      column.spell4_id != 0
      && verdict_of(tables:, column:, subject:) != prerequisite.Fails
    }),
  )
  #(activation, column)
}

/// What the server's prerequisite check says of an activate column for this player: a column
/// with no prerequisite passes.
fn verdict_of(
  tables tables: table_store.Tables,
  column column: activate.Column,
  subject subject: prerequisite.Subject,
) -> prerequisite.Verdict {
  activate.column_verdict(
    column:,
    check: activate.checker(
      activations: activate.activations(tables:),
      subject:,
    ),
  )
}

/// What the check reads of a player the plan has no log of: it holds no effect (type 102).
pub fn holding_no_effect() -> prerequisite.Subject {
  prerequisite.Subject(..prerequisite.bare_subject(), effects_held: Some([]))
}

/// What the check reads of the bot at its press: it holds no effect (type 102), and its
/// quests are the ones it was told (types 6 and 68); a log the server's reader refuses leaves
/// the quest conditions unjudged.
pub fn pressing_subject(
  sources sources: Sources,
  log log: Log,
) -> prerequisite.Subject {
  prerequisite.Subject(
    ..holding_no_effect(),
    quests: quest_log_of(sources:, log:)
      |> result.map(quest_log.view)
      |> option.from_result,
  )
}

/// The creature's activation and the Spell4 it casts for the player the check runs for: the
/// first activate column that holds a spell and the check does not fail (`column_of`); none
/// for a creature with no activate spell.
fn activation_of(
  tables tables: table_store.Tables,
  creature creature: Int,
  subject subject: prerequisite.Subject,
) -> Result(#(activate.Creature, Int), Nil) {
  use #(activation, column) <- result.map(column_of(
    tables:,
    creature:,
    subject:,
  ))
  #(activation, column.spell4_id)
}

/// The Spell4 the press of the creature casts for the player the check runs for; none for a
/// creature with no activate spell.
pub fn activation_spell(
  tables tables: table_store.Tables,
  creature creature: Int,
  subject subject: prerequisite.Subject,
) -> Result(Int, Nil) {
  activation_of(tables:, creature:, subject:)
  |> result.map(fn(found) { found.1 })
}

/// The cast time of the creature's activate cast for the player the check runs for: its own
/// `activateSpellCastTime` when not 0, else the spell's `castTime` (`0x1407a1680`,
/// `0x14054e340`); none for a creature with no activate spell.
pub fn activation_cast_ms(
  tables tables: table_store.Tables,
  creature creature: Int,
  subject subject: prerequisite.Subject,
) -> Result(Int, Nil) {
  use #(activation, spell4_id) <- result.try(activation_of(
    tables:,
    creature:,
    subject:,
  ))
  cast_ms_of(tables:, activation:, spell4_id:)
}

/// The cast time of an activate cast of `spell4_id` at a creature: the creature's own
/// `activateSpellCastTime` when not 0, else the spell's `castTime`.
fn cast_ms_of(
  tables tables: table_store.Tables,
  activation activation: activate.Creature,
  spell4_id spell4_id: Int,
) -> Result(Int, Nil) {
  case activate.cast_time_for(creature: activation, spell4_id:) {
    0 ->
      spell4.get(tables:, id: Spell4Id(spell4_id))
      |> result.map(fn(spell) { spell.cast_time })
    cast_ms -> Ok(cast_ms)
  }
}

/// Why the cooldown of a creature's activate spell is not known.
pub type CooldownError {
  /// The creature has no activate spell.
  NoActivateSpell(creature: Int)
  /// The spell's tables do not give its global cooldown.
  Unreadable(error: spell_plan.PlanError)
}

/// The words of the reason a cooldown is not known.
pub fn describe_cooldown(error error: CooldownError) -> String {
  case error {
    NoActivateSpell(creature:) ->
      "the creature " <> int.to_string(creature) <> " has no activate spell"
    Unreadable(error:) ->
      "the activate spell's global cooldown is not read: "
      <> spell_plan.describe(error:)
  }
}

/// How long the creature's activate spell holds the next press back: the cooldown its
/// global cooldown row starts (`spell_cooldown_ms`).
pub fn activation_cooldown_ms(
  tables tables: table_store.Tables,
  creature creature: Int,
  subject subject: prerequisite.Subject,
) -> Result(Int, CooldownError) {
  use #(_, spell4_id) <- result.try(result.replace_error(
    activation_of(tables:, creature:, subject:),
    NoActivateSpell(creature:),
  ))
  spell_cooldown_ms(tables:, spell4_id:)
}

/// How long after its go the unit the creature's activate spell is pressed on dies
/// (`activate.Dies`), 0 for a spell that destroys none. The server counts the kill then.
pub fn activation_death_ms(
  tables tables: table_store.Tables,
  creature creature: Int,
  subject subject: prerequisite.Subject,
) -> Int {
  {
    use #(_, spell4_id) <- result.try(activation_of(
      tables:,
      creature:,
      subject:,
    ))
    use planned <- result.map(activate.planned_of(
      activations: activate.activations(tables:),
      spell4_id:,
    ))
    case planned {
      activate.Planned(despawns:, ..) ->
        list.fold(despawns, 0, fn(longest, despawn) {
          case despawn.end {
            activate.Dies -> int.max(longest, despawn.delay_ms)
            activate.Leaves -> longest
          }
        })
      activate.NoSpell4Row | activate.CannotBePlanned(..) -> 0
    }
  }
  |> result.unwrap(0)
}

/// The cooldown the spell's global cooldown row starts (`spell_plan.global_cooldown_of`), 0
/// when it starts none.
pub fn spell_cooldown_ms(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
) -> Result(Int, CooldownError) {
  use spell <- result.try(
    spell4.get(tables:, id: Spell4Id(spell4_id))
    |> result.replace_error(
      Unreadable(spell_plan.NoRow(table: "Spell4", id: spell4_id)),
    ),
  )
  spell_plan.global_cooldown_of(tables:, row: spell)
  |> result.map(fn(cooldown) { option.unwrap(cooldown.starts_for_ms, or: 0) })
  |> result.map_error(Unreadable)
}

/// How long the bot waits before a press of the spell, so that no earlier press of it still
/// holds it: the longer of the global cooldown (`cooldown_ms`) and the spell's own cooldown
/// (Spell4 `spellCoolDown`).
pub fn spell_wait_ms(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
  cooldown_ms cooldown_ms: Int,
) -> Int {
  spell4.get(tables:, id: Spell4Id(spell4_id))
  |> result.map(fn(spell) { int.max(cooldown_ms, spell.spell_cool_down) })
  |> result.unwrap(or: cooldown_ms)
}

/// How long the bot waits before a press of the creature: its spell's wait (`spell_wait_ms`)
/// and, for a press that opens an interaction, at least the time the client lets pass before
/// it opens the next one.
pub fn activation_wait_ms(
  tables tables: table_store.Tables,
  creature creature: Int,
  subject subject: prerequisite.Subject,
  cooldown_ms cooldown_ms: Int,
) -> Int {
  let spell_ms = case activation_of(tables:, creature:, subject:) {
    Ok(#(_, spell4_id)) -> spell_wait_ms(tables:, spell4_id:, cooldown_ms:)
    Error(Nil) -> cooldown_ms
  }
  case interaction_base(tables:, creature:) {
    Ok(_) -> int.max(spell_ms, interaction_gap_ms)
    Error(Nil) -> spell_ms
  }
}

/// The client opens no new interaction of interactionType 1 to 3 or 7 this soon after the last
/// one ended (`0x14039ce20`). The bot waits it for every type, as it reads no type.
const interaction_gap_ms = 1000

/// The press of a projector the objective names, to its landing.
fn project(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
  slot slot: Int,
  projection projection: projector.Projection,
) -> Action {
  let cast_ms =
    activation_cast_ms(
      tables:,
      creature: projection.creature_id,
      subject: prerequisite.bare_subject(),
    )
    |> result.unwrap(or: 0)
  Project(
    quest_id:,
    slot:,
    creature: projection.creature_id,
    place: projection.place,
    cast_ms:,
  )
}

/// A kill of one unit of the creatures: a turret fight for the first that has a guard
/// among the kinds, the press of creatures whose standing units are all Friendly to the bot
/// (`stand_friendly`), else a plain kill; the stop when no creature is named.
fn kill(
  sources sources: Sources,
  quest_id quest_id: Int,
  slot slot: Int,
  creatures creatures: List(Int),
  unhandled unhandled: Action,
) -> Action {
  let guarded =
    list.find_map(creatures, fn(creature) {
      let kind =
        creature_kind.kind_of(kinds: sources.kinds, creature2_id: creature)
      case kind.guard {
        Some(..) -> Ok(#(creature, kind))
        None -> Error(Nil)
      }
    })
  case guarded, creatures {
    Ok(#(creature, kind)), _ ->
      DestroyTurret(quest_id:, slot:, creature:, kind:)
    Error(Nil), [] -> unhandled
    Error(Nil), [_, ..] ->
      case stand_friendly(sources:, creatures:) {
        True ->
          press_or_stop(
            tables: sources.tables,
            subject: sources.presser,
            quest_id:,
            slot:,
            listed: creatures,
          )
        False -> Slay(quest_id:, slot:, creatures:)
      }
  }
}

/// Whether units of the creatures stand in the landing world and each is Friendly to the
/// bot's faction, so the client refuses an attack on it (`faction_level.friendly_to`). The
/// faction is the one the unit's spawn gives it (`Family.units`), which may differ from its
/// creature's row. A unit that fights on sight (`fights_the_bot`) is not one the client
/// refuses. Without a zone family, or with no such unit, the creatures are fought.
fn stand_friendly(
  sources sources: Sources,
  creatures creatures: List(Int),
) -> Bool {
  case sources.zone_family {
    None -> False
    Some(family) -> {
      let levels = faction_level.of(tables: sources.tables)
      let standing =
        list.filter(family.units, fn(unit) {
          list.contains(creatures, unit.creature_id.value)
        })
      standing != []
      && list.all(standing, fn(unit) {
        faction_level.friendly_to(
          levels:,
          player: family.factions.current,
          unit: unit.faction_id.value,
        )
      })
      && !fights_the_bot(sources:, standing:)
    }
  }
}

/// Whether a unit of these is one the server makes Hostile whatever its faction says
/// (`combatant.fights_on_sight`) and the client lets a player target
/// (`combatant.refused_as_target`). A unit that stands with another faction than its row's
/// has a chosen one, which keeps that faction's reach.
fn fights_the_bot(
  sources sources: Sources,
  standing standing: List(target_group.Unit),
) -> Bool {
  let kill_named =
    combatant.kill_named(
      tables: sources.tables,
      kills: sources.scripts.rows.kills,
    )
  list.any(standing, fn(unit) {
    case creature2.get(tables: sources.tables, id: unit.creature_id) {
      Ok(creature) ->
        combatant.fights_on_sight(
          kill_named:,
          has_override: unit.faction_id.value != creature.faction_id,
          creature:,
        )
        && !combatant.refused_as_target(creature:)
      Error(Nil) -> False
    }
  })
}

/// The use of the terminal of these whose landing is the bot's Veteran landing
/// (`Sources.veteran_landing`: the Veteran start of its faction and race, so it leaves by the
/// terminal a character of its race takes in retail; `departures` knows each terminal's
/// landing and the client offers every terminal to every race), with the base of the spell
/// its window opens for.
fn departure(
  sources sources: Sources,
  quest_id quest_id: Int,
  slot slot: Int,
  terminals terminals: List(Int),
) -> Action {
  let tables = sources.tables
  let found = {
    use log <- result.try(
      quest_log.from_rows(rows: [store.CompletedRow(quest_id:, at: 0)], tables:)
      |> result.replace_error(Nil),
    )
    let view = quest_log.view(log:)
    use terminal <- result.try(
      list.find(terminals, fn(creature) {
        departures.landing(
          tables:,
          quests: view,
          creature_id: Creature2Id(creature),
        )
        == Ok(sources.veteran_landing)
      }),
    )
    use window_base <- result.map(window_base(tables:, creature: terminal))
    Depart(quest_id:, slot:, terminal:, window_base:)
  }
  result.unwrap(found, or: Stop(NoTerminal(quest_id:)))
}

/// The base of the spell the creature's activate window opens for (Spell4
/// `spell4BaseIdBaseSpell` of its activate spell).
fn window_base(
  tables tables: table_store.Tables,
  creature creature: Int,
) -> Result(Int, Nil) {
  use #(_, spell4_id) <- result.try(activation_of(
    tables:,
    creature:,
    subject: prerequisite.bare_subject(),
  ))
  base_of(tables:, spell4_id:)
}

/// The spell's Spell4Base (Spell4 `spell4BaseIdBaseSpell`).
fn base_of(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
) -> Result(Int, Nil) {
  spell4.get(tables:, id: Spell4Id(spell4_id))
  |> result.map(fn(spell) { spell.spell4_base_id_base_spell })
}

/// The base of the spell the press of a unit of the creature casts, where the client opens
/// an interaction for that cast and answers it with 0x805 (`opcode.0x7fd.csi`): the base
/// `window_base` gives, when its castMethod is 5 and its clientSideInteractionId is not 0.
/// None for every other press, which the client leaves unanswered. The client also starts
/// none for an id with no ClientSideInteraction row; no castMethod 5 base of its tables
/// names a missing one, and the server does not load that table.
pub fn interaction_base(
  tables tables: table_store.Tables,
  creature creature: Int,
) -> Result(Int, Nil) {
  use base_id <- result.try(window_base(tables:, creature:))
  interaction_of(tables:, base_id:)
}

/// `interaction_base` of the spell the server casts for the bot's press: the column is picked
/// for what the bot holds and what it was told of its quests (`pressing_subject`).
pub fn cast_interaction_base(
  sources sources: Sources,
  log log: Log,
  creature creature: Int,
) -> Result(Int, Nil) {
  let tables = sources.tables
  use #(_, spell4_id) <- result.try(activation_of(
    tables:,
    creature:,
    subject: pressing_subject(sources:, log:),
  ))
  spell_interaction_base(tables:, spell4_id:)
}

/// `interaction_base` of a cast of the spell, as the press of its button casts it.
pub fn spell_interaction_base(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
) -> Result(Int, Nil) {
  use base_id <- result.try(base_of(tables:, spell4_id:))
  interaction_of(tables:, base_id:)
}

/// The base, when the client opens an interaction for a cast of it.
fn interaction_of(
  tables tables: table_store.Tables,
  base_id base_id: Int,
) -> Result(Int, Nil) {
  use base <- result.try(spell4_base.get(tables:, id: Spell4BaseId(base_id)))
  case
    base.cast_method == client_side_interaction_cast_method
    && base.client_side_interaction_id != 0
  {
    True -> Ok(base.id)
    False -> Error(Nil)
  }
}

/// `Spell.CodeEnumCastMethod.ClientSideInteraction`, as Spell4Base.castMethod holds it.
const client_side_interaction_cast_method = 5

/// Whether the action brought the change it was for, from the log before it and after
/// the read that followed: the slot it worked on gained progress or its quest changed
/// state; the quest told its next state; the departure came; or the grant came. A
/// duplicate 0x361 or another quest's news is none. Without it the action is read
/// again until `awaiting_reads` further reads have passed, then it is exhausted.
pub fn judge(
  action action: Action,
  before before: Log,
  after after: Log,
) -> Judgement {
  use <- bool.guard(when: brought(action:, before:, after:), return: Brought)
  case exhausted(log: after) {
    True -> Exhausted
    False -> ReadAgain
  }
}

fn brought(
  action action: Action,
  before before: Log,
  after after: Log,
) -> Bool {
  let state_changed = fn(quest_id) {
    state_of(log: before, quest_id:) != state_of(log: after, quest_id:)
  }
  let progressed = fn(quest_id, slot) {
    progress_of(log: after, quest_id:, slot:)
    > progress_of(log: before, quest_id:, slot:)
    || state_changed(quest_id)
  }
  case action {
    Visit(quest_id:, slot:, ..)
    | Talk(quest_id:, slot:, ..)
    | UseUnit(quest_id:, slot:, ..)
    | Press(quest_id:, slot:, ..)
    | PressOneOf(quest_id:, slot:, ..)
    | UseTool(quest_id:, slot:, ..)
    | UseToolAlone(quest_id:, slot:, ..)
    | VisitZone(quest_id:, slot:, ..)
    | Project(quest_id:, slot:, ..)
    | Slay(quest_id:, slot:, ..)
    | PassThrough(quest_id:, slot:, ..)
    | DestroyTurret(quest_id:, slot:, ..)
    | Hold(quest_id:, slot:, ..) -> progressed(quest_id, slot)
    Accept(quest_id:, ..) | AcceptByCall(quest_id:) | TurnIn(quest_id:, ..) ->
      state_changed(quest_id)
    AwaitUpdate(StateOf(quest_id:)) -> state_changed(quest_id)
    AwaitUpdate(StandIn(quest_id:, slot:)) -> progressed(quest_id, slot)
    AwaitUpdate(Grant) -> list.length(after.quests) > list.length(before.quests)
    Depart(..) -> after.departed
    Pass(..) | Finished | Stop(..) -> True
  }
}

/// The wearer of a bot at the level of its log in the family: the one `wearer.of` builds from
/// the bot's facts, as the connection builds it from the character's. The bot holds no item,
/// no residence and no tradeskill, so its checker holds the class's ability bag and the
/// achievements the log has as completed. The log keeps no progress words, so a check of one
/// achievement's bit fails.
pub fn wearer_of(
  tables tables: table_store.Tables,
  family family: Family,
  log log: Log,
) -> Wearer {
  wearer.of(
    open_sets: limited_action_set.open_sets_of(opened: []),
    tables:,
    faction_id: family.factions.current,
    level: log.level,
    race_id: family.race_id,
    class_id: family.class_id,
    path: family.path,
    gender: family.gender,
    world_id: family.world_id,
    zone: family.zone,
    items: [],
    tradeskills: [],
    achievements: list.map(set.to_list(log.achievements), completed_entry),
    loadout: family.loadout,
    materials: [],
  )
}

/// A completed achievement as the checker reads one, its completion time any but 0.
fn completed_entry(achievement_id: Int) -> store.HeldAchievement {
  store.HeldAchievement(
    achievement_id:,
    word_a: 0,
    word_b: 0,
    completed_filetime: 1,
  )
}

/// The reward choices the server offers the bot at its level for the quest's choice rows, by
/// the server's own rule (`quest_turn_in.offered_choices`), for its wearer (`wearer`); the
/// rows as given while it has none.
pub fn offered_choices(
  sources sources: Sources,
  log log: Log,
  choices choices: List(quest2_reward.Quest2Reward),
) -> List(quest2_reward.Quest2Reward) {
  case wearer(sources:, log:) {
    None -> choices
    Some(wearer) ->
      quest_turn_in.offered_choices(tables: sources.tables, choices:, wearer:)
  }
}

/// The wearer of the zone family's player, or with none of the bot's own (`with_character`);
/// none while the log holds no player either, or one of a class and faction the tables hold no
/// loadout for, which the server's load refuses.
pub fn wearer(sources sources: Sources, log log: Log) -> Option(Wearer) {
  let family = case sources.zone_family {
    Some(family) -> Some(family)
    None ->
      option.to_result(log.character, Nil)
      |> result.try(family_of(tables: sources.tables, own: _))
      |> option.from_result
  }
  option.map(family, wearer_of(tables: sources.tables, family: _, log:))
}

/// The facts of the player outside any zone's family: its race, class, gender and factions,
/// and the loadout of its class and faction, which decide what it may equip.
fn family_of(
  tables tables: table_store.Tables,
  own own: UnitCreatePlayer,
) -> Result(Family, Nil) {
  let class_id = ClassId(own.class_id)
  use held_loadout <- result.map(loadout.of(
    tables:,
    class_id:,
    faction_id: own.tail.faction_id,
  ))
  Family(
    zones: [],
    spawned: set.new(),
    past_exit: set.new(),
    units: [],
    race_id: RaceId(own.race_id),
    class_id:,
    path: 0,
    gender: own.gender,
    world_id: 0,
    zone: 0,
    loadout: held_loadout,
    factions: prerequisite.Factions(
      current: own.tail.faction_id,
      base: own.tail.base_faction_id,
    ),
  )
}

/// The rows of an offered-rows result, or the stop that names why none could be asked.
fn result_or_stop(
  offered: Result(List(quest2.Quest2), Reason),
  then then: fn(List(quest2.Quest2)) -> Action,
) -> Action {
  case offered {
    Ok(rows) -> then(rows)
    Error(reason) -> Stop(reason)
  }
}
