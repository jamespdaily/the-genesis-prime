//// The public events a map runs: who takes part in each, how far its objectives are and
//// which creatures it brings. A rule of the map: it takes what happened to the map's players
//// and to the events' creatures, and answers what to do (`Effect`): tell a player, bring a
//// creature, use a stored one, remove one.
////
//// An event runs in one of two ways.
////
//// ```
//// open world:  its start ─▶ run ─▶ won or failed ─▶ rest ─▶ a new run
////              no participant for a while ─▶ the run is dropped
//// dungeon:     the first ready player ─▶ run ─▶ success ─▶ done, until the copy is fresh
//// ```
////
//// A dungeon's run has creatures of its own walk (`genesis_prime/map/event_walk`): a walk
//// sets out when its goal opens, a goal may be done by a walk or wait for one, and the map is
//// told the path each walker is on (`walks`). A walk that keeps with the group is looked at once
//// a second (`ticking`), when the map says where the living stand (`Ticked`). A **window**
//// lets a creature stand from one goal's opening to another's, and an ambusher stands from the
//// walker's arrival at its ambush.
////
//// An **open-world run** is one of a record (genesis_prime/data/world/public_event), which
//// says what starts it: an area, a WorldZone or a clock. Its goals open step by step. A goal
//// counts the units of the record that are slain, or, where the record holds none, the
//// creatures of its group a participant kills (event 401). A unit the event **brought** counts
//// once whoever struck it, since it does not come back; a **stored** unit counts only when a
//// participant shares in its kill, and stays in the world after the run. A unit is named by
//// its `Key`, so word of a creature of an earlier run changes nothing.
////
//// An open-world run's end also says how each participant **stands**: the points the kills
//// owed to it made, which leave with it, and the medal they earn by the event's reward type
//// (genesis_prime/data/world/event_medal). Whoever takes part as an event is won is paid for
//// it, however little it did (a guess).
////
//// A dungeon's **points** are the sum of `medalPointValue` of its succeeded goals, the same
//// for every participant. Each is told them when they rise and after a join, and the end of
//// an event with limits gives each the medal they earn (`opcode.0x137`, `opcode.0xd6`).
////
//// When an event starts, how it is joined and left, when it fails and when it ends are the
//// server's choices, marked as guesses where each is fixed: the client's rows give an event's
//// objectives, counts and times, and nothing of how the server runs them.
////
//// A **dungeon's run**, an expedition's too, is one that genesis_prime/data/world/dungeon_event
//// has a record of. Everyone in the map takes part, wherever they stand, and the run goes on
//// with nobody inside (guesses). The goals of one step are all open at once, finish in any
//// order, and the next step opens when all are done. A **bonus goal** stands beside the steps:
//// it opens when what its record names happens, and no step waits for it. A goal that is done
//// stays done until the run is new. The run counts units; only the news turns them into what
//// the client reads:
////
//// ```
//// goal            what counts                                    the client is told
//// kill, script    the units the copy holds as dead (`Dead`),     the count, or the number left
////                 each by its weight where the goal has weights
//// kill, a squad   every stored unit of its TargetGroup, dead    0, then 1
////                 together (`is_squad`)
//// use, types 3, 4 the stored units used or talked to while it    the count, or a mask of their
//// 5, 17 and 22    was open (`UsedUnit`), each once               checklist indexes (type 4)
//// arrive, types   the players standing in one of its areas       the count and the number needed
//// 5, 6, 9 and 25
//// watched spells  the hits on players (`Hit`), and the boss    0 and then 1, or failed
////                 goal's success
//// ```
////
//// A kill made before its goal opens counts when the goal opens (this project's own guess),
//// but a goal with a time counts only the deaths after its opening; a use made before it
//// does not. A unit of a goal that spends its units, a cargo crate, leaves
//// every player's sight once its use is counted, and stays away until the run is new, after the
//// event's end too. An arrival goal needs its row's count of players, and every
//// participant where the row's count is 0 (bezgelor's rules, as is the circle of at least
//// 5), but one of types 5 and 9 needs one player (`0x1405f7a10`); it is judged again when a
//// player enters or leaves its areas, joins or leaves the map. Its areas are the circle of its
//// marker and the further area its record gives. A door stands open once every goal that
//// opens it has succeeded, or once the unit that opens it was used.
////
//// A dungeon's **challenge** is a bonus goal that can be lost. Its row's `failureTimeMs`, where
//// it has one, runs from its opening. A goal that watches spells (`Unhit`) is lost to a blow of
//// one of them on any player at any time of the run (`Hit`), and won when its boss's goal
//// succeeds; of a spell that is a field (Spell4Base `castMethod` 3) only a cast's first pulse
//// counts, as the text of PublicEventObjective 2385 says of Plague Splatter. A goal that
//// opens at a place opens once a player stands within its circle, height aside. A goal that
//// failed stays failed until the run is new, and no wipe stops a time (both guesses).

import genesis_prime/data/gap
import genesis_prime/data/message/public_event_leave_reason.{LeftArea}
import genesis_prime/data/message/public_event_objective_status.{
  type PublicEventObjectiveStatus, Active, Failed, Inactive, Other, Succeeded,
}
import genesis_prime/data/table/id.{
  type Creature2Id, type PublicEventId, type PublicEventObjectiveId,
  type Spell4Id,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/public_event_objective
import genesis_prime/data/world/dungeon_event.{type DungeonEvent}
import genesis_prime/data/world/event_medal.{NoMedal, Reward, Script, Showing}
import genesis_prime/data/world/public_event.{
  type Event, type Objective, type Record, type Start, type UnitRecord, Area,
  Brought, Clock, Exterminate, KillOwnUnits, KillTargetGroup, Objective,
  OtherObjective, Stored as StoredUnit, StoredElseBrought, TimedWin, Zone,
}
import genesis_prime/data/world/spawn_id.{type SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/data/world/target_group
import genesis_prime/map/event_walk
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/creature/static_object.{
  type DoorStand, DoorClosed, DoorOpen,
}
import genesis_prime/shared/public_event/news.{
  type News, type ObjectiveNews, type Standing, type Who, End,
  Ended as EventEnded, Joined, Left, ObjectiveChanged, ObjectiveNews,
  Participant, PointsChanged, Snapshot, Standing,
}
import genesis_prime/shared/public_event/records
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/unit/player_faction.{type PlayerFaction}
import gleam/bool
import gleam/dict.{type Dict}
import gleam/float
import gleam/function
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/pair
import gleam/result
import gleam/set.{type Set}

/// Flags of an objective, read as bezgelor reads them (guesses): the event does not need it
/// (0x04), its success ends the event (0x10).
const optional = 0x04

const wins = 0x10

/// `publicEventObjectiveTypeSpecificFlags` bit 2 of a kill of the event's own units: the client
/// always takes the server's required count for it (`0x1405f7a10`) and draws a bar.
const server_counts = 0x02

/// The least radius of an arrival goal's circle (bezgelor's).
const least_arrival_radius = 5.0

/// A participant leaves beyond this many radii of the circle (a guess, bezgelor's).
const leave_radii = 1.25

/// How long a run with no participant is kept (a guess, bezgelor's).
const empty_ms = 180_000

/// How often a walker that keeps with the group is looked at (this project's choice).
const look_ms = 1000

/// How a player's unit left the map.
pub type Removal {
  /// Its client goes on: it goes to a camp or a Holocrypt and is told what it left.
  Camped
  /// Its client is gone.
  Ended
}

/// The name of one unit of one run of an event.
pub type Key {
  Key(event_id: PublicEventId, run: Int, unit: Int)
}

/// What happens to the map's events.
pub type Input {
  /// The map started: the clocks are set.
  Began
  /// A player's client is ready in the map: once for each stay.
  Loaded(player: UnitAddress, place: Place, faction: PlayerFaction, who: Who)
  /// A `Loaded` player moved.
  Moved(player: UnitAddress, place: Place)
  /// A player left the map.
  Removed(player: UnitAddress, why: Removal)
  /// The kill of `unit`, a creature a player hit; `key` names it when it is an event's unit.
  /// The players `by` share in it, having hit it or being owed it in full, and `owed` are
  /// those owed it in full (genesis_prime/shared/combat/kill_share).
  Killed(
    by: List(UnitAddress),
    owed: List(UnitAddress),
    unit: target_group.Unit,
    key: Option(Key),
  )
  /// An event's unit was killed and no player had a part in it.
  UnitSlain(key: Key)
  /// An event's creature ended without being killed.
  UnitLost(key: Key)
  /// An event's creature did not start.
  UnitNotStarted(key: Key)
  /// The spawns that stay dead in a dungeon's copy changed: the unit of each one.
  Dead(units: List(target_group.Unit))
  /// A creature's strike of the spell landed a blow on a player, at its go `go`.
  Hit(spell4_id: Spell4Id, go: Int)
  /// A use of the stored unit at `spawn` finished; `index` is the unit's checklist index.
  UsedUnit(spawn: SpawnId, unit: target_group.Unit, index: Int)
  /// A dungeon's copy became fresh.
  Reset
  /// A deadline passed (`next_deadline`), with where each `Loaded` player stands when
  /// `standing_wanted` asks for them.
  Due(standing: List(#(UnitAddress, Place)))
  /// The deadline that passed is a walk's tick (`ticking`), with `standing` as `Due` has it
  /// and where each living `Loaded` player stands.
  Ticked(standing: List(#(UnitAddress, Place)), living: List(Place))
}

/// What the map is to do.
pub type Effect {
  Tell(to: UnitAddress, news: News)
  /// Bring the unit's creature, in the WorldZone `world_zone_id`.
  SpawnUnit(key: Key, unit: UnitRecord, world_zone_id: Int)
  /// Use the stored creature of the unit while the run lasts.
  UseStored(key: Key)
  /// The run has no more use for the unit: take a brought creature away, let a stored one be.
  RemoveUnit(key: Key)
  /// A run was dropped because it cannot go on.
  RunDropped(event_id: PublicEventId, why: String)
}

/// A kind of unit a map stores, and how many of its stored spawns make it.
pub type Stored {
  Stored(unit: target_group.Unit, spawns: Int)
}

/// The events of one map that can run, each loaded player, and the stored units that are
/// killed.
pub opaque type State {
  State(
    events: List(Tracked),
    players: Dict(UnitAddress, Stay),
    down: Set(#(PublicEventId, Int)),
  )
}

/// A loaded player: the team its faction takes part for, and who it is.
type Stay {
  Stay(team: Int, who: Who)
}

type Tracked {
  Tracked(
    event: Event,
    rules: Rules,
    run: Run,
    /// The end of a rest whose `Due` is still to come: it joins whoever stands there.
    gather_ms: Option(Int),
    /// The next time of a clock's start.
    clock_ms: Option(Int),
    /// How many runs have started, which numbers the next.
    runs: Int,
  )
}

/// How an event runs.
type Rules {
  OpenWorld(record: Record, plans: List(Plan), found: Set(Int))
  /// Its steps in order, each with its goals, its bonus goals, `goals`, which is all of both,
  /// its timer bonus and its medals' limits where it has them, its doors and the goals whose
  /// stored units are held back until they open.
  DungeonRun(
    steps: List(List(Goal)),
    bonus: List(Bonus),
    goals: List(Goal),
    timer: Option(Timer),
    medals: Option(dungeon_event.Medals),
    doors: List(dungeon_event.Door),
    held: List(PublicEventObjectiveId),
    walks: List(dungeon_event.Walk),
    windows: List(dungeon_event.Window),
    waits: List(dungeon_event.Wait),
    /// The way of each walker's walk (`walking`).
    ways: Dict(Creature2Id, spawn.Way),
    /// The world's stored creatures and objects, which an ambush counts its dead against.
    stored: List(Stored),
  )
}

/// A dungeon's timer bonus, which fails once the run has lasted `within_ms`.
type Timer {
  Timer(objective: Objective, within_ms: Int)
}

/// One goal of an open-world event, with the count it needs.
type Plan {
  Plan(
    objective: Objective,
    counts: Counts,
    shows: Shows,
    step: Int,
    needed: Bool,
    may_fail: Bool,
  )
}

/// What counts for a goal.
type Counts {
  /// The slain among the record's units of these numbers; a timed win has none.
  RecordUnits(numbers: List(Int))
  /// The world's creatures of the group that a participant kills, for a kill of a group
  /// with no unit of the record (event 401).
  WorldCreatures(targets: target_group.Tree)
}

/// What a goal sends the client's tracker.
type Shows {
  /// The count alone.
  CountAlone
  /// The count and the total, for a kill of the event's own units with no count in its row.
  CountOfTotal
  /// The number left, as the client reads an Exterminate with no count ("Remaining").
  Remaining
  /// The number left and the total, which the client draws as a bar.
  Bar
  /// A mask of the checklist indexes of the used units the function takes
  /// (`0x14007b2d0`).
  Checklist(counts: fn(target_group.Unit) -> Bool)
}

/// A goal beside the steps of a dungeon's event, with what opens it and, where a place does,
/// the circle of that place.
type Bonus {
  Bonus(
    goal: Goal,
    opens: dungeon_event.BonusOpening,
    circle: Option(public_event.Circle),
  )
}

/// A goal of a dungeon's event: its objective, with the count it needs, what counts for it
/// and what it sends.
type Goal {
  Goal(objective: Objective, by: By, shows: Shows)
}

/// What counts for a dungeon's goal.
type By {
  /// The copy's dead units, each worth what the function gives it: 0 for a unit that does
  /// not count.
  Slain(worth: fn(target_group.Unit) -> Int)
  /// A squad (`is_squad`) of `size` stored units, those the function takes: it counts 1 once
  /// all of them are dead, and 0 before.
  Squad(holds: fn(target_group.Unit) -> Bool, size: Int)
  /// The uses of the stored units that the function takes; a `spent` unit leaves sight once
  /// its use is counted.
  Uses(counts: fn(target_group.Unit) -> Bool, spent: Bool)
  /// The participants who stand in any of the areas, the marker's circle first; with `all`,
  /// it needs each of them.
  Stand(areas: List(dungeon_event.ArrivalArea(Set(Int))), all: Bool)
  /// The walk of `creature` has come to `mark`.
  Reached(creature: Creature2Id, mark: dungeon_event.Mark)
  /// No blow of the `spells` on a player, judged once the goal `boss` has succeeded.
  Untouched(spells: List(Watched), boss: PublicEventObjectiveId)
}

/// A spell a goal watches, and whether only a cast's first pulse counts.
type Watched {
  Watched(spell4_id: Spell4Id, first_go_only: Bool)
}

type Run {
  Idle
  Running(Live)
  Resting(until_ms: Int)
  /// A dungeon's event that succeeded, with the spawns its goals had spent and where its
  /// walks had come to.
  Done(spent: Set(SpawnId), walked: Dict(Creature2Id, creature_path.Path))
}

/// A run under way, the `runs`th of its event.
type Live {
  Live(
    started_ms: Int,
    /// In the order they joined.
    participants: List(UnitAddress),
    objectives: List(Progress),
    /// The units asked for, by their number.
    units: Dict(Int, UnitState),
    /// The points of each participant that a kill has been owed to.
    points: Dict(UnitAddress, Int),
    /// Since when nobody has taken part.
    empty_since: Option(Int),
    /// A dungeon's dead units, as the copy last told them.
    dead: List(target_group.Unit),
    /// The stored units used in a dungeon's run, each with its checklist index.
    used: Dict(SpawnId, #(target_group.Unit, Int)),
    /// The participants inside an area of each arrival goal of a dungeon's run.
    inside: Dict(PublicEventObjectiveId, Set(UnitAddress)),
    /// The goals of a dungeon's run that open at a place a player has stood in.
    entered: Set(PublicEventObjectiveId),
    /// The watched spells that have hit a player in a dungeon's run.
    hits: Set(Spell4Id),
    /// The walks of a dungeon's run that have set out.
    walks: Dict(Creature2Id, event_walk.State),
    /// When the walks are next looked at for who is close, `None` while none keeps with the
    /// group or nobody takes part.
    tick_ms: Option(Int),
  )
}

type UnitState {
  UnitState(
    slain: Bool,
    /// Whether a brought creature has been asked for again after it was lost.
    lost: Bool,
    /// Whether it is a stored creature.
    borrowed: Bool,
  )
}

type Progress {
  Progress(
    objective: Objective,
    status: PublicEventObjectiveStatus,
    count: Int,
    opened_ms: Int,
    /// What the dead were worth as a goal with a time opened, which it does not count.
    dead_before: Int,
  )
}

/// Whether the events read the world's stored creatures: only a dungeon's event is checked
/// against them.
pub fn reads_stored(
  tables tables: table_store.Tables,
  events events: List(Event),
) -> Bool {
  list.any(events, fn(event) {
    result.is_ok(dungeon_event.of_event(tables:, event_id: event.id))
  })
}

/// The state of a map whose world has these events. An open-world event runs when it has a
/// record and the map stores every stored creature the record needs (`found`, by event and
/// unit number). A dungeon's event runs when `stored`, the world's creatures and objects,
/// can finish it.
pub fn new(
  tables tables: table_store.Tables,
  events events: List(Event),
  records records: List(Record),
  stored stored: List(Stored),
  found found: Set(#(PublicEventId, Int)),
) -> State {
  State(
    events: list.filter_map(events, fn(event) {
      use rules <- result.map(rules_of(
        tables:,
        event:,
        records:,
        stored:,
        found:,
      ))
      Tracked(
        event:,
        rules:,
        run: Idle,
        gather_ms: None,
        clock_ms: None,
        runs: 0,
      )
    }),
    players: dict.new(),
    down: set.new(),
  )
}

/// How the event runs in the map, `Error(Nil)` for one that does not.
fn rules_of(
  tables tables: table_store.Tables,
  event event: Event,
  records records: List(Record),
  stored stored: List(Stored),
  found found: Set(#(PublicEventId, Int)),
) -> Result(Rules, Nil) {
  case dungeon_event.of_event(tables:, event_id: event.id) {
    Ok(record) -> dungeon_rules(tables:, event:, record:, stored:)
    Error(Nil) -> {
      use record <- result.try(
        list.find(records, fn(record) { record.event_id == event.id }),
      )
      let held =
        list.filter_map(record.units, fn(unit) {
          case set.contains(found, #(event.id, unit.number)) {
            True -> Ok(unit.number)
            False -> Error(Nil)
          }
        })
        |> set.from_list
      let missing =
        list.any(record.units, fn(unit) {
          unit.origin == StoredUnit && !set.contains(held, unit.number)
        })
      use <- bool.guard(when: missing, return: Error(Nil))
      Ok(OpenWorld(record:, plans: plans(tables:, event:, record:), found: held))
    }
  }
}

fn plans(
  tables tables: table_store.Tables,
  event event: Event,
  record record: Record,
) -> List(Plan) {
  use objective <- list.filter_map(event.objectives)
  use goal <- result.map(
    list.find(record.goals, fn(goal) { goal.objective_id == objective.id }),
  )
  let counted = public_event.counting(tables:, objective:, units: record.units)
  let needed = case objective.needed {
    0 ->
      case objective.objective_type {
        TimedWin -> 1
        KillTargetGroup(..) | KillOwnUnits | Exterminate | OtherObjective(..) ->
          list.length(counted)
      }
    needed -> needed
  }
  let counts = case objective.objective_type, counted {
    KillTargetGroup(targets:), [] -> WorldCreatures(targets:)
    KillTargetGroup(..), [_, ..]
    | KillOwnUnits, _
    | Exterminate, _
    | TimedWin, _
    | OtherObjective(..), _
    -> RecordUnits(numbers: counted)
  }
  Plan(
    objective: Objective(..objective, needed:),
    counts:,
    shows: shown_as(objective),
    step: goal.step,
    needed: goal.needed,
    may_fail: goal.may_fail,
  )
}

/// What a goal of the row `objective` sends the client's tracker.
fn shown_as(objective: Objective) -> Shows {
  let bar = int.bitwise_and(objective.type_flags, server_counts) != 0
  case objective.objective_type {
    KillOwnUnits | Exterminate if bar -> Bar
    Exterminate if objective.needed == 0 -> Remaining
    KillOwnUnits if objective.needed == 0 -> CountOfTotal
    KillOwnUnits
    | Exterminate
    | KillTargetGroup(..)
    | TimedWin
    | OtherObjective(..) -> CountAlone
  }
}

/// A dungeon's event runs when, for each goal of its steps of kills and uses, the stored
/// spawns are worth at least what the goal needs: a dungeon's dead do not come back. A bonus goal with
/// too few is left out of the run, which goes on without it. A row its
/// record names that the event lacks crashes the map's start; the content load refuses such a
/// row (`dungeon_rows.select`).
fn dungeon_rules(
  tables tables: table_store.Tables,
  event event: Event,
  record record: DungeonEvent,
  stored stored: List(Stored),
) -> Result(Rules, Nil) {
  let row = fn(id) {
    case list.find(event.objectives, fn(objective) { objective.id == id }) {
      Ok(objective) -> objective
      Error(Nil) -> panic as "the row a dungeon's event names is one of its rows"
    }
  }
  let built = fn(named: dungeon_event.Goal) {
    goal(tables:, objective: row(named.objective), named:, stored:)
  }
  let steps = list.map(record.steps, list.map(_, built))
  let enough = fn(goal: Goal) {
    case goal.by {
      Slain(worth:) -> spawns_worth(stored, worth) >= goal.objective.needed
      Uses(counts:, ..) ->
        spawns_counting(stored, counts) >= goal.objective.needed
      Squad(size:, ..) -> size > 0
      Stand(..) | Reached(..) | Untouched(..) -> True
    }
  }
  let bonus =
    list.map(record.bonus, fn(beside) {
      Bonus(
        goal: built(beside.goal),
        opens: beside.opens,
        circle: opening_circle(tables, beside.opens),
      )
    })
    |> list.filter(fn(beside) { enough(beside.goal) })
  case list.all(list.flatten(steps), enough) {
    True ->
      Ok(DungeonRun(
        steps:,
        bonus:,
        goals: list.append(
          list.flatten(steps),
          list.map(bonus, fn(beside) { beside.goal }),
        ),
        timer: option.map(record.timer, fn(timer) {
          Timer(
            objective: Objective(..row(timer.objective), needed: 1),
            within_ms: timer.within_ms,
          )
        }),
        medals: record.medals,
        doors: record.doors,
        held: record.held,
        walks: record.walks,
        windows: record.windows,
        waits: record.waits,
        ways: dict.new(),
        stored:,
      ))
    False -> Error(Nil)
  }
}

fn spawns_counting(
  stored: List(Stored),
  counts: fn(target_group.Unit) -> Bool,
) -> Int {
  spawns_worth(stored, one_each(_, counts))
}

/// What the stored spawns are worth together.
fn spawns_worth(
  stored: List(Stored),
  worth: fn(target_group.Unit) -> Int,
) -> Int {
  list.map(stored, fn(kind) { kind.spawns * worth(kind.unit) })
  |> int.sum
}

/// The worth of a unit of a goal that gives no weights: 1 when the function takes it.
fn one_each(
  unit: target_group.Unit,
  counts: fn(target_group.Unit) -> Bool,
) -> Int {
  case counts(unit) {
    True -> 1
    False -> 0
  }
}

/// A goal that names its creatures counts their deaths, each by its weight, up to its row's
/// count, and needs one where the row has none: the worth of all of those stored, for a kill
/// the client shows as the number left. A goal of uses needs its row's count of the units of its row's TargetGroup, or of
/// those it names. A squad's goal (`is_squad`) needs every stored unit of its TargetGroup.
fn goal(
  tables tables: table_store.Tables,
  objective objective: Objective,
  named named: dungeon_event.Goal,
  stored stored: List(Stored),
) -> Goal {
  let at_least_one =
    Objective(..objective, needed: int.max(objective.needed, 1))
  case named {
    dungeon_event.Named(creatures:, ..) -> {
      let worth = weight_of(creatures, _)
      let all_stored =
        objective.objective_type == Exterminate && objective.needed == 0
      let needed = case all_stored {
        True -> int.max(spawns_worth(stored, worth), 1)
        False -> at_least_one.needed
      }
      Goal(
        objective: Objective(..objective, needed:),
        by: Slain(worth:),
        shows: shown_as(objective),
      )
    }
    dungeon_event.Counted(..) -> {
      let holds = fn(unit) {
        case objective.objective_type {
          KillTargetGroup(targets:) -> target_group.holds(targets, unit)
          KillOwnUnits | Exterminate | TimedWin | OtherObjective(..) -> False
        }
      }
      let row = table_row(tables, objective.id)
      let by = case
        is_squad(
          type_number: row.public_event_objective_type_enum,
          count: objective.needed,
        )
      {
        True -> Squad(holds:, size: spawns_counting(stored, holds))
        False -> Slain(worth: one_each(_, holds))
      }
      Goal(objective:, by:, shows: CountAlone)
    }
    dungeon_event.Used(..) -> {
      let targets =
        target_group.load(
          group: table_row(tables, objective.id).object_id,
          rows: target_group.rows_of(tables:),
        )
      uses_goal(at_least_one, target_group.holds(targets, _), spent: False)
    }
    dungeon_event.UsedOf(creatures:, spent:, ..) ->
      uses_goal(at_least_one, one_of(creatures), spent:)
    dungeon_event.Unhit(spells:, boss:, ..) -> {
      let watched =
        list.map(spells, fn(spell4_id) {
          Watched(
            spell4_id:,
            first_go_only: spell_plan.cast_method_of(tables:, spell4_id:)
              == Ok(spell_plan.ChanneledField),
          )
        })
      Goal(
        objective: at_least_one,
        by: Untouched(spells: watched, boss:),
        shows: CountAlone,
      )
    }
    dungeon_event.Walked(creature:, mark:, ..) ->
      Goal(
        objective: at_least_one,
        by: Reached(creature:, mark:),
        shows: CountAlone,
      )
    dungeon_event.Arrived(place:, further:, ..) -> {
      // The client reads no needed count for these types (`0x1405f7a10`), and their rows' count
      // is 0: one participant does the goal. A volume of count 0 needs every one.
      let one_does = case objective.objective_type {
        OtherObjective(type_number:) ->
          list.contains(one_participant_types, type_number)
        KillTargetGroup(..) | KillOwnUnits | Exterminate | TimedWin -> False
      }
      let location =
        dungeon_event.arrival_location(
          row: table_row(tables, objective.id),
          place:,
        )
      let spot = public_event.anchor(tables:, place: location)
      let marker =
        dungeon_event.InCircle(circle: public_event.Circle(
          x: spot.x,
          z: spot.z,
          radius: float.max(spot.radius, least_arrival_radius),
        ))
      let further =
        option.map(further, fn(area) {
          case area {
            dungeon_event.InCircle(circle:) -> dungeon_event.InCircle(circle:)
            dungeon_event.InZone(id) ->
              dungeon_event.InZone(records.zones_in(tables:, world_zone_id: id))
          }
        })
      let areas = case further {
        Some(area) -> [marker, area]
        None -> [marker]
      }
      let objective = case one_does {
        True -> at_least_one
        False -> objective
      }
      Goal(
        objective:,
        by: Stand(areas:, all: objective.needed == 0),
        shows: CountOfTotal,
      )
    }
  }
}

/// The circle of a goal that opens at a place, `None` for any other opening.
fn opening_circle(
  tables: table_store.Tables,
  opens: dungeon_event.BonusOpening,
) -> Option(public_event.Circle) {
  case opens {
    dungeon_event.WithEvent
    | dungeon_event.WithGoal(..)
    | dungeon_event.AfterGoal(..) -> None
    dungeon_event.AtPlace(spot:, radius:) -> {
      let #(x, z) = case spot {
        dungeon_event.AtLocation(place:) -> {
          let anchor = public_event.anchor(tables:, place:)
          #(anchor.x, anchor.z)
        }
        dungeon_event.AtGround(x:, z:) -> #(x, z)
      }
      Some(public_event.Circle(x:, z:, radius:))
    }
  }
}

/// What one death of the unit counts for among these creatures, 0 for a unit of none.
fn weight_of(
  creatures: List(dungeon_event.Weighed),
  unit: target_group.Unit,
) -> Int {
  list.find(creatures, fn(one) { one.creature == unit.creature_id })
  |> result.map(fn(one) { one.weight })
  |> result.unwrap(0)
}

/// Whether the unit is one of these creatures.
fn one_of(creatures: List(Creature2Id)) -> fn(target_group.Unit) -> Bool {
  fn(unit: target_group.Unit) { list.contains(creatures, unit.creature_id) }
}

/// A goal of uses of the units the function takes, which tells a mask of their checklist
/// indexes where its row is of type 4.
fn uses_goal(
  objective: Objective,
  counts: fn(target_group.Unit) -> Bool,
  spent spent: Bool,
) -> Goal {
  let masked =
    objective.objective_type
    == OtherObjective(type_number: dungeon_event.activate_checklist)
  Goal(objective:, by: Uses(counts:, spent:), shows: case masked {
    True -> Checklist(counts:)
    False -> CountAlone
  })
}

fn table_row(
  tables: table_store.Tables,
  id: PublicEventObjectiveId,
) -> public_event_objective.PublicEventObjective {
  case public_event_objective.get(tables:, id:) {
    Ok(row) -> row
    Error(Nil) -> panic as "the row a dungeon's event names is in the tables"
  }
}

/// The state with the ways of the walkers' walks, from the world's spawns
/// (`spawn.WorldSpawns`).
pub fn walking(
  state state: State,
  ways ways: Dict(Creature2Id, spawn.Way),
) -> State {
  let events =
    list.map(state.events, fn(tracked) {
      case tracked.rules {
        DungeonRun(..) as rules ->
          Tracked(..tracked, rules: DungeonRun(..rules, ways:))
        OpenWorld(..) -> tracked
      }
    })
  State(..state, events:)
}

/// Whether a goal of a dungeon's event watches the spell, so a hit of it is for the events.
pub fn watches(state state: State, spell4_id spell4_id: Spell4Id) -> Bool {
  list.any(state.events, fn(tracked) {
    case tracked.rules {
      OpenWorld(..) -> False
      DungeonRun(goals:, ..) -> spoils(goals, spell4_id, 0)
    }
  })
}

/// Whether a blow of the spell at its go `go` loses a goal.
fn spoils(goals: List(Goal), spell4_id: Spell4Id, go: Int) -> Bool {
  list.any(goals, fn(goal) {
    case goal.by {
      Untouched(spells:, ..) ->
        list.any(spells, fn(watched) {
          watched.spell4_id == spell4_id
          && { go == 0 || !watched.first_go_only }
        })
      Slain(..) | Squad(..) | Uses(..) | Stand(..) | Reached(..) -> False
    }
  })
}

/// The path each walker is on, for each that has set out.
pub fn walks(state state: State) -> Dict(Creature2Id, creature_path.Path) {
  list.fold(state.events, dict.new(), fn(found, tracked) {
    case tracked.run {
      Running(live) -> dict.merge(found, paths(live))
      Done(walked:, ..) -> dict.merge(found, walked)
      Idle | Resting(..) -> found
    }
  })
}

fn paths(live: Live) -> Dict(Creature2Id, creature_path.Path) {
  dict.map_values(live.walks, fn(_, walk) { event_walk.path(walk) })
}

/// Whether the deadline passed at `now_ms` is a walk's tick.
pub fn ticking(state state: State, now_ms now_ms: Int) -> Bool {
  list.any(state.events, fn(tracked) { reached(tick_of(tracked), now_ms) })
}

fn tick_of(tracked: Tracked) -> Option(Int) {
  case tracked.run {
    Running(live) -> live.tick_ms
    Idle | Resting(..) | Done(..) -> None
  }
}

/// Whether no event of the map can run, so no input does anything.
pub fn is_empty(state: State) -> Bool {
  state.events == []
}

/// How each door of the dungeon events that run here stands, by its creature and the prop
/// its rule names: worked out from the event's run and never stored, so it cannot disagree
/// with it.
pub fn doors(
  state state: State,
) -> Dict(#(Creature2Id, Option(Int)), DoorStand) {
  list.flat_map(state.events, fn(tracked) {
    case tracked.rules {
      OpenWorld(..) -> []
      DungeonRun(doors:, ..) ->
        list.map(doors, fn(door) {
          let standing = case door {
            dungeon_event.Door(opened_by:, ..)
            | dungeon_event.PropDoor(
                opens: dungeon_event.AfterGoals(opened_by),
                ..,
              ) -> stand(tracked.run, opened_by)
            dungeon_event.PropDoor(opens: dungeon_event.AfterUse(used:), ..) ->
              used_stand(tracked.run, used)
          }
          #(#(door.creature, dungeon_event.prop_of(door)), standing)
        })
    }
  })
  |> dict.from_list
}

/// How the unit of the creature that claims the prop `prop` stands, among `doors`: by the
/// rule of its prop, else the rule of its creature. `Error(Nil)` for a unit with no rule.
pub fn door_stand(
  doors doors: Dict(#(Creature2Id, Option(Int)), DoorStand),
  creature creature: Creature2Id,
  prop prop: Int,
) -> Result(DoorStand, Nil) {
  dict.get(doors, #(creature, Some(prop)))
  |> result.lazy_or(fn() { dict.get(doors, #(creature, None)) })
}

/// Whether some run here holds any unit back.
pub fn holds_any(state: State) -> Bool {
  list.any(state.events, fn(tracked) {
    case tracked.rules {
      DungeonRun(goals:, held:, windows:, ways:, ..) ->
        held != []
        || windows != []
        || ambushes(ways) != []
        || list.any(goals, spends_units)
      OpenWorld(..) -> False
    }
  })
}

/// Whether some goal of a run here holds the unit back, until it opens or once it is spent.
pub fn holdable(state state: State, unit unit: target_group.Unit) -> Bool {
  list.any(state.events, fn(tracked) {
    held_goals(tracked, unit) != []
    || spends(tracked, unit)
    || walk_holds(tracked, unit)
  })
}

/// Whether the unit of the stored spawn `spawn` is held back now: it counts for a goal that
/// holds its units and is not open yet, its use was counted and spent it, its window is shut or
/// no walker has come to its ambush.
pub fn held(
  state state: State,
  unit unit: target_group.Unit,
  spawn spawn: SpawnId,
) -> Bool {
  list.any(state.events, fn(tracked) {
    let unopened =
      list.any(held_goals(tracked, unit), fn(goal) {
        case tracked.run {
          Idle | Resting(..) -> True
          Running(live) -> is_at(live, goal.objective.id, Inactive)
          Done(..) -> False
        }
      })
    unopened
    || kept_away(tracked, unit)
    || case tracked.run {
      Running(live) -> dict.has_key(live.used, spawn) && spends(tracked, unit)
      Done(spent:, ..) -> set.contains(spent, spawn)
      Idle | Resting(..) -> False
    }
  })
}

/// Whether a window or an ambush of the event names the unit's creature.
fn walk_holds(tracked: Tracked, unit: target_group.Unit) -> Bool {
  case tracked.rules {
    OpenWorld(..) -> False
    DungeonRun(windows:, ways:, ..) ->
      list.any(windows, fn(window) { window.creature == unit.creature_id })
      || list.any(ambushes(ways), fn(ambush) {
        list.contains(ambush.1, unit.creature_id)
      })
  }
}

/// Whether the unit's window is shut now, or its ambush still ahead of its walker.
fn kept_away(tracked: Tracked, unit: target_group.Unit) -> Bool {
  case tracked.rules {
    OpenWorld(..) -> False
    DungeonRun(windows:, ways:, ..) ->
      list.any(windows, fn(window) {
        window.creature == unit.creature_id && !window_open(window, tracked.run)
      })
      || list.any(ambushes(ways), fn(ambush) {
        let #(walker, creatures) = ambush
        list.contains(creatures, unit.creature_id)
        && !come_to(tracked.run, walker, creatures)
      })
  }
}

fn window_open(window: dungeon_event.Window, run: Run) -> Bool {
  case run {
    Idle | Resting(..) -> window.from == None
    Running(live) -> {
      let opened = fn(id) { opening_holds(dungeon_event.WithGoal(id), live) }
      option.map(window.from, opened) |> option.unwrap(True)
      && !{ option.map(window.until, opened) |> option.unwrap(False) }
    }
    Done(..) -> window.until == None
  }
}

/// Each ambush of the walks: the walker and the creatures that lie in wait for it.
fn ambushes(
  ways: Dict(Creature2Id, spawn.Way),
) -> List(#(Creature2Id, List(Creature2Id))) {
  use walker <- list.flat_map(dict.to_list(ways))
  use leg <- list.filter_map({ walker.1 }.legs)
  case leg {
    spawn.Ambush(creatures:, ..) -> Ok(#(walker.0, creatures))
    spawn.Along(..) | spawn.Pause(..) -> Error(Nil)
  }
}

fn come_to(
  run: Run,
  walker: Creature2Id,
  creatures: List(Creature2Id),
) -> Bool {
  case run {
    Running(live) ->
      dict.get(live.walks, walker)
      |> result.map(event_walk.ambushed(_, creatures))
      |> result.unwrap(False)
    Done(..) -> True
    Idle | Resting(..) -> False
  }
}

fn spends_units(goal: Goal) -> Bool {
  case goal.by {
    Uses(spent:, ..) -> spent
    Slain(..) | Squad(..) | Stand(..) | Reached(..) | Untouched(..) -> False
  }
}

/// Whether a goal of the event spends the unit: its use takes it out of sight.
fn spends(tracked: Tracked, unit: target_group.Unit) -> Bool {
  case tracked.rules {
    OpenWorld(..) -> False
    DungeonRun(goals:, ..) ->
      list.any(goals, fn(goal) {
        case goal.by {
          Uses(counts:, spent: True) -> counts(unit)
          Uses(spent: False, ..)
          | Slain(..)
          | Squad(..)
          | Stand(..)
          | Reached(..)
          | Untouched(..) -> False
        }
      })
  }
}

/// The goals of the event that hold the unit back until they open.
fn held_goals(tracked: Tracked, unit: target_group.Unit) -> List(Goal) {
  case tracked.rules {
    OpenWorld(..) -> []
    DungeonRun(goals:, held:, ..) ->
      list.filter(goals, fn(goal) {
        list.contains(held, goal.objective.id)
        && case goal.by {
          Slain(worth:) -> worth(unit) > 0
          Squad(holds:, ..) -> holds(unit)
          Uses(counts:, ..) -> counts(unit)
          Stand(..) | Reached(..) | Untouched(..) -> False
        }
      })
  }
}

/// How a door stands that the use of a unit of the creature `used` opens.
fn used_stand(run: Run, used: Creature2Id) -> DoorStand {
  case run {
    Done(..) -> DoorOpen
    Running(live) ->
      case
        list.any(dict.values(live.used), fn(one) {
          { one.0 }.creature_id == used
        })
      {
        True -> DoorOpen
        False -> DoorClosed
      }
    Idle | Resting(..) -> DoorClosed
  }
}

/// How a door stands that the step of the goals `opened_by` opens, in a dungeon's run: open
/// once each of them has succeeded, which in a run that is done every goal has, and from the
/// start for a door with none.
fn stand(run: Run, opened_by: List(PublicEventObjectiveId)) -> DoorStand {
  case opened_by, run {
    [], _ | _, Done(..) -> DoorOpen
    _, Running(live) ->
      case list.all(opened_by, is_at(live, _, Succeeded)) {
        True -> DoorOpen
        False -> DoorClosed
      }
    _, Idle | _, Resting(_) -> DoorClosed
  }
}

/// Apply one input at `now_ms`, after every deadline due by then, and answer what the map is
/// to do, in order.
pub fn step(
  state state: State,
  input input: Input,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let state = noted(state, input)
  let stepped =
    list.map(state.events, fn(tracked) {
      let #(tracked, due) = settle(state, tracked, now_ms)
      let #(tracked, done) = apply(state, tracked, input, now_ms)
      #(tracked, list.append(due, done))
    })
  // A player that left is loaded again before it takes part again.
  let players = case input {
    Removed(player:, ..) -> dict.delete(state.players, player)
    Began
    | Loaded(..)
    | Moved(..)
    | Killed(..)
    | UnitSlain(..)
    | UnitLost(..)
    | UnitNotStarted(..)
    | Dead(..)
    | UsedUnit(..)
    | Hit(..)
    | Reset
    | Due(..)
    | Ticked(..) -> state.players
  }
  #(
    State(..state, players:, events: list.map(stepped, pair.first)),
    list.flat_map(stepped, pair.second),
  )
}

/// Note that the stored creature of a record's unit was killed (`down`), or stands again or
/// waits to be seen. An event that uses it does not start while it is killed.
pub fn stored(
  state state: State,
  event_id event_id: PublicEventId,
  unit unit: Int,
  down down: Bool,
) -> State {
  let held = case down {
    True -> set.insert(state.down, #(event_id, unit))
    False -> set.delete(state.down, #(event_id, unit))
  }
  State(..state, down: held)
}

/// The player the input loads, held for every event.
fn noted(state: State, input: Input) -> State {
  case input {
    Loaded(player:, faction:, who:, ..) -> {
      let team = case faction {
        player_faction.Exile -> public_event.exile_team
        player_faction.Dominion -> public_event.dominion_team
      }
      State(
        ..state,
        players: dict.insert(state.players, player, Stay(team:, who:)),
      )
    }
    Began
    | Moved(..)
    | Removed(..)
    | Killed(..)
    | UnitSlain(..)
    | UnitLost(..)
    | UnitNotStarted(..)
    | Dead(..)
    | UsedUnit(..)
    | Hit(..)
    | Reset
    | Due(..)
    | Ticked(..) -> state
  }
}

/// The earliest time at which the state changes by itself, `None` for no such time.
pub fn next_deadline(state: State) -> Option(Int) {
  state.events
  |> list.flat_map(fn(tracked) {
    option.values([
      next_change(tracked),
      tick_of(tracked),
      tracked.gather_ms,
      tracked.clock_ms,
    ])
  })
  |> earliest
}

/// Whether a `Due` at `now_ms` needs the places of the map's players: an event's rest has
/// ended and whoever stands in it has not joined yet, or a clock has struck.
pub fn standing_wanted(state state: State, now_ms now_ms: Int) -> Bool {
  list.any(state.events, fn(tracked) {
    reached(tracked.gather_ms, now_ms) || reached(tracked.clock_ms, now_ms)
  })
}

fn reached(time: Option(Int), now_ms: Int) -> Bool {
  case time {
    Some(at_ms) -> at_ms <= now_ms
    None -> False
  }
}

fn earliest(times: List(Int)) -> Option(Int) {
  list.reduce(times, int.min) |> option.from_result
}

/// The event and the objectives of the unit `key` names, to mark it with: `Error(Nil)` for a
/// key of no running unit and for one the run holds as slain, whose next death counts for
/// nothing.
pub fn marks(
  state state: State,
  key key: Key,
) -> Result(#(PublicEventId, List(PublicEventObjectiveId)), Nil) {
  use tracked <- result.try(
    list.find(state.events, fn(tracked) { tracked.event.id == key.event_id }),
  )
  case tracked.rules {
    DungeonRun(..) -> Error(Nil)
    OpenWorld(plans:, ..) -> {
      use #(_, held) <- result.try(held_unit(tracked, key))
      use <- bool.guard(when: held.slain, return: Error(Nil))
      Ok(#(
        key.event_id,
        list.filter_map(plans, fn(plan) {
          case plan.counts {
            RecordUnits(numbers:) ->
              case list.contains(numbers, key.unit) {
                True -> Ok(plan.objective.id)
                False -> Error(Nil)
              }
            WorldCreatures(..) -> Error(Nil)
          }
        }),
      ))
    }
  }
}

fn next_change(tracked: Tracked) -> Option(Int) {
  case tracked.run {
    Idle | Done(..) -> None
    Resting(until_ms:) -> Some(until_ms)
    Running(live) ->
      case tracked.rules {
        // A dungeon's run changes by itself at its limit, as a challenge's time ends
        // and as its walks go on.
        DungeonRun(timer:, bonus:, ..) ->
          [
            limit_at(live, timer),
            ..list.append(
              list.map(live.objectives, bonus_due_at(bonus, _)),
              list.map(dict.values(live.walks), event_walk.next_change),
            )
          ]
          |> option.values
          |> earliest
        OpenWorld(..) ->
          [
            dropped_at(live),
            fails_at(tracked, live),
            ..list.map(live.objectives, due_at)
          ]
          |> option.values
          |> earliest
      }
  }
}

/// When the goal, still open, fails by its time, for one of a dungeon run's bonus goals.
fn bonus_due_at(bonus: List(Bonus), progress: Progress) -> Option(Int) {
  use at_ms <- option.then(due_at(progress))
  case
    list.any(bonus, fn(beside) {
      beside.goal.objective.id == progress.objective.id
    })
  {
    True -> Some(at_ms)
    False -> None
  }
}

/// When a dungeon's timer bonus, still open, fails.
fn limit_at(live: Live, timer: Option(Timer)) -> Option(Int) {
  use timer <- option.then(timer)
  case is_at(live, timer.objective.id, Active) {
    True -> Some(live.started_ms + timer.within_ms)
    False -> None
  }
}

/// Whether the progress is that of the run's timer bonus.
fn is_timer(timer: Option(Timer), progress: Progress) -> Bool {
  case timer {
    Some(timer) -> timer.objective.id == progress.objective.id
    None -> False
  }
}

/// Whether the run's objective `id` has this status.
fn is_at(
  live: Live,
  id: PublicEventObjectiveId,
  status: PublicEventObjectiveStatus,
) -> Bool {
  list.any(live.objectives, fn(progress) {
    progress.objective.id == id && progress.status == status
  })
}

fn dropped_at(live: Live) -> Option(Int) {
  option.map(live.empty_since, int.add(_, empty_ms))
}

/// When the run fails by its event's failure time.
fn fails_at(tracked: Tracked, live: Live) -> Option(Int) {
  case tracked.event.failure_time_ms {
    0 -> None
    failure_time_ms -> Some(live.started_ms + failure_time_ms)
  }
}

/// When an open objective with a time is due: a timed win succeeds and any other fails.
fn due_at(progress: Progress) -> Option(Int) {
  case progress.status == Active, progress.objective.failure_time_ms {
    True, time if time > 0 -> Some(progress.opened_ms + time)
    _, _ -> None
  }
}

/// Every change of the run's own that is due by `now_ms`, in time order.
fn settle(
  state: State,
  tracked: Tracked,
  now_ms: Int,
) -> #(Tracked, List(Effect)) {
  case next_change(tracked) {
    Some(at_ms) if at_ms <= now_ms -> {
      let #(tracked, done) = change(state, tracked, at_ms)
      let #(tracked, later) = settle(state, tracked, now_ms)
      #(tracked, list.append(done, later))
    }
    Some(_) | None -> #(tracked, [])
  }
}

/// The change due at `at_ms`: the rest ends, the empty run is dropped, the event fails, an
/// objective's time is up, a dungeon's timer bonus fails, or a walk's leg ends.
fn change(
  state: State,
  tracked: Tracked,
  at_ms: Int,
) -> #(Tracked, List(Effect)) {
  case tracked.run {
    Idle | Done(..) -> #(tracked, [])
    Resting(..) -> #(Tracked(..tracked, run: Idle), [])
    Running(live) ->
      case tracked.rules {
        DungeonRun(timer:, bonus:, ..) -> {
          let walks =
            dict.map_values(live.walks, fn(_, walk) {
              event_walk.changed(state: walk, at_ms:)
            })
          let fails = reached(limit_at(live, timer), at_ms)
          let overdue =
            list.filter(live.objectives, fn(progress) {
              reached(bonus_due_at(bonus, progress), at_ms)
            })
          advance(state, tracked, Live(..live, walks:), at_ms, fn(progress) {
            case
              { fails && is_timer(timer, progress) }
              || list.contains(overdue, progress)
            {
              True -> Progress(..progress, status: Failed)
              False -> progress
            }
          })
        }
        OpenWorld(..) -> {
          use <- bool.lazy_guard(
            when: reached(dropped_at(live), at_ms),
            return: fn() {
              #(Tracked(..tracked, run: Idle), removed(tracked, live))
            },
          )
          use <- bool.lazy_guard(
            when: reached(fails_at(tracked, live), at_ms),
            return: fn() { end(state, tracked, live, at_ms, False, []) },
          )
          advance(state, tracked, live, at_ms, fn(progress) {
            case reached(due_at(progress), at_ms) {
              True ->
                case progress.objective.objective_type {
                  TimedWin -> at_count(progress, progress.objective.needed)
                  KillTargetGroup(..)
                  | KillOwnUnits
                  | Exterminate
                  | OtherObjective(..) -> Progress(..progress, status: Failed)
                }
              False -> progress
            }
          })
        }
      }
  }
}

fn apply(
  state: State,
  tracked: Tracked,
  input: Input,
  now_ms: Int,
) -> #(Tracked, List(Effect)) {
  case input, tracked.rules {
    Began, OpenWorld(record:, ..) ->
      case record.start {
        Clock(first_after_ms:, ..) -> #(
          Tracked(..tracked, clock_ms: Some(now_ms + first_after_ms)),
          [],
        )
        Area(..) | Zone(..) -> #(tracked, [])
      }
    Began, DungeonRun(..) -> #(tracked, [])
    Loaded(player:, place:, ..), _ ->
      arrive(state, tracked, player, place, now_ms)
    Removed(player:, why:), _ -> {
      let #(tracked, told) = remove(tracked, player, why, now_ms)
      let #(tracked, judged) = stands(state, tracked, player, None, now_ms)
      #(tracked, list.append(told, judged))
    }
    Ticked(standing:, living:), _ -> {
      let #(tracked, due) = apply(state, tracked, Due(standing:), now_ms)
      let #(tracked, looked) = looked_at(state, tracked, living, now_ms)
      #(tracked, list.append(due, looked))
    }
    Due(standing:), _ -> {
      let #(tracked, struck) = strike(state, tracked, standing, now_ms)
      let #(tracked, gathered) = gather(state, tracked, standing, now_ms)
      #(tracked, list.append(struck, gathered))
    }
    Moved(player:, place:), OpenWorld(record:, ..) ->
      move(state, tracked, record, player, place, now_ms)
    Killed(by:, owed:, unit:, key:), OpenWorld(plans:, ..) ->
      kill(state, tracked, plans, by, owed, unit, key, now_ms)
    UnitSlain(key:), OpenWorld(..) -> slain(state, tracked, key, now_ms)
    UnitLost(key:), OpenWorld(record:, ..) -> lost(tracked, record, key, now_ms)
    UnitNotStarted(key:), OpenWorld(..) ->
      case run_of(tracked, key) {
        Ok(live) -> drop(tracked, live, "a creature did not start", now_ms)
        Error(Nil) -> #(tracked, [])
      }
    Dead(units:), DungeonRun(..) ->
      case tracked.run {
        Running(live) ->
          advance(
            state,
            tracked,
            Live(..live, dead: units),
            now_ms,
            function.identity,
          )
        Idle | Resting(..) | Done(..) -> #(tracked, [])
      }
    UsedUnit(spawn:, unit:, index:), DungeonRun(goals:, doors:, ..) ->
      case tracked.run {
        Running(live) -> {
          use <- bool.guard(
            when: dict.has_key(live.used, spawn)
              || !use_noted(goals:, doors:, live:, unit:),
            return: #(tracked, []),
          )
          let used = dict.insert(live.used, spawn, #(unit, index))
          advance(
            state,
            tracked,
            Live(..live, used:),
            now_ms,
            function.identity,
          )
        }
        Idle | Resting(..) | Done(..) -> #(tracked, [])
      }
    Moved(player:, place:), DungeonRun(goals:, bonus:, ..) ->
      case tracked.run {
        Running(live) -> {
          let inside = placed(goals, live.inside, player, Some(place))
          let entered = entered_places(bonus, live.entered, Some(place))
          // Every move of a player comes here, and most cross no area's edge.
          use <- bool.guard(
            when: inside == live.inside && entered == live.entered,
            return: #(tracked, []),
          )
          let live = Live(..live, inside:, entered:)
          advance(state, tracked, live, now_ms, function.identity)
        }
        Idle | Resting(..) | Done(..) -> #(tracked, [])
      }
    Hit(spell4_id:, go:), DungeonRun(goals:, ..) ->
      case tracked.run {
        Running(live) -> {
          use <- bool.guard(
            when: set.contains(live.hits, spell4_id)
              || !spoils(goals, spell4_id, go),
            return: #(tracked, []),
          )
          let hits = set.insert(live.hits, spell4_id)
          advance(
            state,
            tracked,
            Live(..live, hits:),
            now_ms,
            function.identity,
          )
        }
        Idle | Resting(..) | Done(..) -> #(tracked, [])
      }
    Reset, DungeonRun(..) -> #(Tracked(..tracked, run: Idle), [])
    // A dungeon counts its dead, not kills, and nobody leaves it by walking.
    Killed(..), DungeonRun(..)
    | UnitSlain(..), DungeonRun(..)
    | UnitLost(..), DungeonRun(..)
    | UnitNotStarted(..), DungeonRun(..)
    | UsedUnit(..), OpenWorld(..)
    | Dead(..), OpenWorld(..)
    | Hit(..), OpenWorld(..)
    | Reset, OpenWorld(..)
    -> #(tracked, [])
  }
}

/// Whether a use of the unit is one the run keeps: an open goal counts it, or a door opens
/// at it.
fn use_noted(
  goals goals: List(Goal),
  doors doors: List(dungeon_event.Door),
  live live: Live,
  unit unit: target_group.Unit,
) -> Bool {
  let opens_a_door =
    list.any(doors, fn(door) {
      case door {
        dungeon_event.PropDoor(opens: dungeon_event.AfterUse(used:), ..) ->
          used == unit.creature_id
        dungeon_event.PropDoor(..) | dungeon_event.Door(..) -> False
      }
    })
  opens_a_door
  || list.any(goals, fn(goal) {
    case goal.by {
      Uses(counts:, ..) ->
        is_at(live, goal.objective.id, Active) && counts(unit)
      Slain(..) | Squad(..) | Stand(..) | Reached(..) | Untouched(..) -> False
    }
  })
}

/// A dungeon's run whose tick is due: each walk takes where the living stand.
fn looked_at(
  state: State,
  tracked: Tracked,
  living: List(Place),
  now_ms: Int,
) -> #(Tracked, List(Effect)) {
  case tracked.run {
    Running(live) -> {
      use <- bool.guard(
        when: !reached(live.tick_ms, now_ms),
        return: #(tracked, []),
      )
      let walks =
        dict.map_values(live.walks, fn(_, walk) {
          event_walk.accompanied(state: walk, living:, now_ms:)
        })
      let live = Live(..live, walks:, tick_ms: None)
      advance(state, tracked, live, now_ms, function.identity)
    }
    Idle | Resting(..) | Done(..) -> #(tracked, [])
  }
}

/// The run with each ambush ended whose creatures the copy holds as all dead.
fn ambushes_cleared(live: Live, stored: List(Stored), at_ms: Int) -> Live {
  let dead = fn(creatures) {
    let counts = one_of(creatures)
    all_dead(live, counts, spawns_counting(stored, counts))
  }
  let walks =
    dict.map_values(live.walks, fn(_, walk) {
      event_walk.cleared(state: walk, dead:, now_ms: at_ms)
    })
  Live(..live, walks:)
}

/// Whether as many units the function takes are dead as the `stored` there are of them.
fn all_dead(
  live: Live,
  counts: fn(target_group.Unit) -> Bool,
  stored: Int,
) -> Bool {
  list.count(live.dead, counts) >= stored
}

/// The run with each walk set out whose goal is open, the walks that keep with the group
/// stopped when nobody takes part, and their next tick.
fn walks_kept(
  named: List(dungeon_event.Walk),
  ways: Dict(Creature2Id, spawn.Way),
  live: Live,
  at_ms: Int,
) -> Live {
  let walks =
    list.fold(named, live.walks, fn(walks, walk) {
      let sets_out =
        !dict.has_key(walks, walk.creature)
        && opening_holds(dungeon_event.WithGoal(walk.opens), live)
      case sets_out, dict.get(ways, walk.creature) {
        True, Ok(way) -> {
          case event_walk.start(company: walk.company, way:, now_ms: at_ms) {
            Ok(started) -> dict.insert(walks, walk.creature, started)
            Error(Nil) -> panic as "a walk's legs begin with a way"
          }
        }
        _, _ -> walks
      }
    })
  case live.participants {
    [] -> {
      let walks =
        dict.map_values(walks, fn(_, walk) {
          event_walk.accompanied(state: walk, living: [], now_ms: at_ms)
        })
      Live(..live, walks:, tick_ms: None)
    }
    [_, ..] -> {
      let tick_ms = case
        list.any(dict.values(walks), event_walk.wants_company)
      {
        True -> Some(option.unwrap(live.tick_ms, at_ms + look_ms))
        False -> None
      }
      Live(..live, walks:, tick_ms:)
    }
  }
}

/// Whether the walk of `creature` has set out and come to `mark`.
fn has_come(
  live: Live,
  creature: Creature2Id,
  mark: dungeon_event.Mark,
) -> Bool {
  dict.get(live.walks, creature)
  |> result.map(event_walk.reached(_, mark))
  |> result.unwrap(False)
}

/// A dungeon's run judged again once `player` has joined at `place`, or has left the map
/// (`None`): either changes who takes part, and so what an arrival goal needs.
fn stands(
  state: State,
  tracked: Tracked,
  player: UnitAddress,
  place: Option(Place),
  now_ms: Int,
) -> #(Tracked, List(Effect)) {
  case tracked.rules, tracked.run {
    DungeonRun(goals:, bonus:, ..), Running(live) ->
      advance(
        state,
        tracked,
        Live(
          ..live,
          inside: placed(goals, live.inside, player, place),
          entered: entered_places(bonus, live.entered, place),
        ),
        now_ms,
        function.identity,
      )
    DungeonRun(..), Idle
    | DungeonRun(..), Resting(..)
    | DungeonRun(..), Done(..)
    | OpenWorld(..), _
    -> #(tracked, [])
  }
}

/// Who is inside an area of each arrival goal once `player` stands at `place`.
fn placed(
  goals: List(Goal),
  inside: Dict(PublicEventObjectiveId, Set(UnitAddress)),
  player: UnitAddress,
  place: Option(Place),
) -> Dict(PublicEventObjectiveId, Set(UnitAddress)) {
  use inside, goal <- list.fold(goals, inside)
  case goal.by {
    Slain(..) | Squad(..) | Uses(..) | Reached(..) | Untouched(..) -> inside
    Stand(areas:, ..) -> {
      let held = inside_of(inside, goal.objective.id)
      let is_in = case place {
        Some(place) -> list.any(areas, in_area(_, place))
        None -> False
      }
      let now = case is_in {
        True -> set.insert(held, player)
        False -> set.delete(held, player)
      }
      case now == held {
        True -> inside
        False -> dict.insert(inside, goal.objective.id, now)
      }
    }
  }
}

/// The goals whose place has been stood in, once a player stands at `place`.
fn entered_places(
  bonus: List(Bonus),
  entered: Set(PublicEventObjectiveId),
  place: Option(Place),
) -> Set(PublicEventObjectiveId) {
  use entered, beside <- list.fold(bonus, entered)
  case beside.circle, place {
    Some(circle), Some(place) ->
      case in_area(dungeon_event.InCircle(circle:), place) {
        True -> set.insert(entered, beside.goal.objective.id)
        False -> entered
      }
    _, _ -> entered
  }
}

fn inside_of(
  inside: Dict(PublicEventObjectiveId, Set(UnitAddress)),
  id: PublicEventObjectiveId,
) -> Set(UnitAddress) {
  dict.get(inside, id) |> result.lazy_unwrap(set.new)
}

/// A dungeon's objectives as what the run holds makes them: a step opens when every goal of
/// every step before it has succeeded, but a goal that waits for a walk opens once the walk
/// has come to its mark; then each bonus goal whose opening holds, in the record's order and
/// on the objectives the one before left. Each open goal counts what the
/// run holds for it, and a goal that succeeded stays done. The timer bonus, still open,
/// succeeds with the last step.
fn judged(
  steps steps: List(List(Goal)),
  bonus bonus: List(Bonus),
  timer timer: Option(Timer),
  waits waits: List(dungeon_event.Wait),
  live live: Live,
  at_ms at_ms: Int,
) -> List(Progress) {
  let #(objectives, met) =
    list.fold(steps, #(live.objectives, True), fn(taken, step) {
      let #(objectives, reached) = taken
      use <- bool.guard(when: !reached, return: taken)
      let objectives = counted_anew(objectives, step, waits, live, at_ms)
      let live = Live(..live, objectives:)
      let met =
        list.all(step, fn(goal) { is_at(live, goal.objective.id, Succeeded) })
      #(objectives, met)
    })
  let objectives =
    list.fold(bonus, objectives, fn(objectives, beside) {
      let live = Live(..live, objectives:)
      let entered = set.contains(live.entered, beside.goal.objective.id)
      case entered || opening_holds(beside.opens, live) {
        True -> counted_anew(objectives, [beside.goal], waits, live, at_ms)
        False -> objectives
      }
    })
  use progress <- list.map(objectives)
  case met && is_timer(timer, progress) && progress.status == Active {
    True -> at_count(progress, 1)
    False -> progress
  }
}

/// Each objective of these goals that has neither succeeded nor failed, with what the run
/// holds for it now.
fn counted_anew(
  objectives: List(Progress),
  goals: List(Goal),
  waits: List(dungeon_event.Wait),
  live: Live,
  at_ms: Int,
) -> List(Progress) {
  list.map(objectives, fn(progress) {
    case goal_of(goals, progress.objective.id) {
      Ok(goal) if progress.status != Succeeded && progress.status != Failed -> {
        let waiting =
          progress.status == Inactive
          && list.any(waits, fn(wait) {
            wait.objective == goal.objective.id
            && !has_come(live, wait.creature, wait.mark)
          })
        case waiting {
          True -> progress
          False -> judged_goal(goal, live, progress, at_ms)
        }
      }
      Ok(_) | Error(Nil) -> progress
    }
  })
}

/// Whether the goals that open a bonus goal or a window have. A goal that names one the run
/// leaves out stays closed, and a place's opening is the run's `entered`.
fn opening_holds(opens: dungeon_event.BonusOpening, live: Live) -> Bool {
  case opens {
    dungeon_event.WithEvent -> True
    dungeon_event.WithGoal(id) ->
      list.any(live.objectives, fn(progress) {
        progress.objective.id == id && progress.status != Inactive
      })
    dungeon_event.AfterGoal(id) -> is_at(live, id, Succeeded)
    dungeon_event.AtPlace(..) -> False
  }
}

fn goal_of(goals: List(Goal), id: PublicEventObjectiveId) -> Result(Goal, Nil) {
  list.find(goals, fn(goal) { goal.objective.id == id })
}

fn judged_goal(
  goal: Goal,
  live: Live,
  progress: Progress,
  at_ms: Int,
) -> Progress {
  let dead_worth = case goal.by {
    Slain(worth:) -> int.sum(list.map(live.dead, worth))
    Squad(..) | Uses(..) | Stand(..) | Reached(..) | Untouched(..) -> 0
  }
  // A goal with a time counts only what dies after its opening.
  let dead_before = case
    progress.status == Inactive && goal.objective.failure_time_ms > 0
  {
    True -> dead_worth
    False -> progress.dead_before
  }
  let #(needed, count) = case goal.by {
    Slain(..) -> #(goal.objective.needed, dead_worth - dead_before)
    Uses(counts:, ..) -> #(
      goal.objective.needed,
      list.length(used_by(live, counts)),
    )
    Squad(holds:, size:) -> #(
      goal.objective.needed,
      case all_dead(live, holds, size) {
        True -> goal.objective.needed
        False -> 0
      },
    )
    Stand(all:, ..) -> {
      let needed = case all {
        True -> int.max(list.length(live.participants), 1)
        False -> goal.objective.needed
      }
      #(needed, set.size(inside_of(live.inside, goal.objective.id)))
    }
    Reached(creature:, mark:) ->
      all_or_none(goal.objective.needed, has_come(live, creature, mark))
    Untouched(boss:, ..) ->
      all_or_none(goal.objective.needed, is_at(live, boss, Succeeded))
  }
  let objective = Objective(..progress.objective, needed:)
  let counted =
    open_at(Progress(..progress, objective:, dead_before:), count, at_ms)
  case goal.by {
    Untouched(spells:, ..) ->
      case
        list.any(spells, fn(watched) {
          set.contains(live.hits, watched.spell4_id)
        })
      {
        True -> Progress(..counted, status: Failed, count: 0)
        False -> counted
      }
    Slain(..) | Squad(..) | Uses(..) | Stand(..) | Reached(..) -> counted
  }
}

/// The needed count of a goal that is done or not, with its count.
fn all_or_none(needed: Int, done: Bool) -> #(Int, Int) {
  case done {
    True -> #(needed, needed)
    False -> #(needed, 0)
  }
}

/// The checklist index of each used unit that the function takes.
fn used_by(live: Live, counts: fn(target_group.Unit) -> Bool) -> List(Int) {
  list.filter_map(dict.values(live.used), fn(one) {
    case counts(one.0) {
      True -> Ok(one.1)
      False -> Error(Nil)
    }
  })
}

/// A client that has just loaded may hold a tracker entry from before, so one near the event
/// that does not join is told to drop it.
fn arrive(
  state: State,
  tracked: Tracked,
  player: UnitAddress,
  place: Place,
  now_ms: Int,
) -> #(Tracked, List(Effect)) {
  // A dungeon's event takes in everyone; one that is done is told to drop it.
  let reaches = fn(radii) {
    case tracked.rules {
      DungeonRun(..) -> True
      OpenWorld(record:, ..) -> within(record.start, place, radii:)
    }
  }
  let joined = case reaches(1.0) {
    True ->
      join(state, tracked, player, now_ms)
      |> result.map(fn(joined) {
        let #(tracked, told) = joined
        let #(tracked, judged) =
          stands(state, tracked, player, Some(place), now_ms)
        #(tracked, list.append(told, judged))
      })
    False -> Error(Nil)
  }
  result.lazy_unwrap(joined, fn() {
    case reaches(leave_radii) {
      True -> #(tracked, [Tell(player, leave(tracked))])
      False -> #(tracked, [])
    }
  })
}

fn move(
  state: State,
  tracked: Tracked,
  record: Record,
  player: UnitAddress,
  place: Place,
  now_ms: Int,
) -> #(Tracked, List(Effect)) {
  case run_with(tracked, player) {
    Ok(live) ->
      case within(record.start, place, radii: leave_radii) {
        True -> #(tracked, [])
        False -> #(without(tracked, live, player, now_ms), [
          Tell(player, leave(tracked)),
        ])
      }
    Error(Nil) ->
      case within(record.start, place, radii: 1.0) {
        True ->
          join(state, tracked, player, now_ms) |> result.unwrap(#(tracked, []))
        False -> #(tracked, [])
      }
  }
}

fn remove(
  tracked: Tracked,
  player: UnitAddress,
  why: Removal,
  now_ms: Int,
) -> #(Tracked, List(Effect)) {
  case run_with(tracked, player) {
    Ok(live) -> {
      let told = case why {
        Camped -> [Tell(player, leave(tracked))]
        Ended -> []
      }
      #(without(tracked, live, player, now_ms), told)
    }
    Error(Nil) -> #(tracked, [])
  }
}

/// A clock that has struck: the next time is set, and with a player on the map an idle event
/// starts, whoever stands in it or not.
fn strike(
  state: State,
  tracked: Tracked,
  standing: List(#(UnitAddress, Place)),
  now_ms: Int,
) -> #(Tracked, List(Effect)) {
  case tracked.rules, tracked.clock_ms {
    OpenWorld(record:, ..), Some(at_ms) if at_ms <= now_ms ->
      case record.start {
        Area(..) | Zone(..) -> #(tracked, [])
        Clock(every_ms:, ..) -> {
          let missed = { now_ms - at_ms } / every_ms + 1
          let tracked =
            Tracked(..tracked, clock_ms: Some(at_ms + missed * every_ms))
          let starts =
            tracked.run == Idle && standing != [] && startable(state, tracked)
          case starts {
            True -> {
              let #(tracked, live, asked) = begin(state, tracked, [], now_ms)
              let tracked = Tracked(..tracked, run: Running(live))
              move_all(state, tracked, record, standing, now_ms, asked)
            }
            False -> #(tracked, [])
          }
        }
      }
    OpenWorld(..), _ | DungeonRun(..), _ -> #(tracked, [])
  }
}

/// Each of the players `standing` on the map moves to where it stands, so those in the
/// event join it; `done` is what was asked before them.
fn move_all(
  state: State,
  tracked: Tracked,
  record: Record,
  standing: List(#(UnitAddress, Place)),
  now_ms: Int,
  done: List(Effect),
) -> #(Tracked, List(Effect)) {
  list.fold(standing, #(tracked, done), fn(taken, stands) {
    let #(tracked, done) = taken
    let #(tracked, more) =
      move(state, tracked, record, stands.0, stands.1, now_ms)
    #(tracked, list.append(done, more))
  })
}

/// A kill in an open-world run, taken in one step, so the kill that ends a run is in the end
/// it makes. It scores on a unit the run holds, or on a creature an open goal counts in the
/// world, and then each participant in `owed` earns a kill's points (that everyone the kill
/// is owed to earns them is a guess). The run's unit is slain: a brought one whoever struck
/// it, since it does not come back, a stored one only when a participant is in `by`. A goal
/// of the world's creatures counts it when a participant is in `by`. A kill that scores on
/// neither, and one of a unit the run already holds as slain, changes nothing.
fn kill(
  state: State,
  tracked: Tracked,
  plans: List(Plan),
  by: List(UnitAddress),
  owed: List(UnitAddress),
  unit: target_group.Unit,
  key: Option(Key),
  now_ms: Int,
) -> #(Tracked, List(Effect)) {
  let held = case key {
    Some(key) ->
      held_unit(tracked, key)
      |> result.map(fn(found) { #(key.unit, found.1) })
    None -> Error(Nil)
  }
  case tracked.run, held {
    Idle, _ | Resting(..), _ | Done(..), _ -> #(tracked, [])
    Running(..), Ok(#(_, UnitState(slain: True, ..))) -> #(tracked, [])
    Running(live), _ -> {
      let taken = list.any(by, list.contains(live.participants, _))
      let scores =
        result.is_ok(held)
        || list.any(live.objectives, counts_in_the_world(plans, _, unit))
      use <- bool.guard(when: !scores, return: #(tracked, []))
      let live = scored(live, owed)
      let live = case held {
        Ok(#(number, held)) if !held.borrowed || taken ->
          mark_slain(live, number, held)
        Ok(_) | Error(Nil) -> live
      }
      advance(state, tracked, live, now_ms, fn(progress) {
        case taken && counts_in_the_world(plans, progress, unit) {
          True -> at_count(progress, progress.count + 1)
          False -> progress
        }
      })
    }
  }
}

/// Whether the goal is open, counts the world's creatures, and this is one of them.
fn counts_in_the_world(
  plans: List(Plan),
  progress: Progress,
  unit: target_group.Unit,
) -> Bool {
  case plan_of(plans, progress) {
    Ok(Plan(counts: WorldCreatures(targets:), ..)) ->
      progress.status == Active && target_group.holds(targets, unit)
    Ok(Plan(counts: RecordUnits(..), ..)) | Error(Nil) -> False
  }
}

/// The run with one kill's points more for each of `owed` that takes part.
fn scored(live: Live, owed: List(UnitAddress)) -> Live {
  let points =
    list.filter(owed, list.contains(live.participants, _))
    |> list.fold(live.points, fn(points, player) {
      dict.insert(
        points,
        player,
        points_of(live, player) + event_medal.points_a_kill,
      )
    })
  Live(..live, points:)
}

fn points_of(live: Live, player: UnitAddress) -> Int {
  dict.get(live.points, player) |> result.unwrap(0)
}

/// A kill no player had a part in: a brought unit counts all the same, once, since it does
/// not come back.
fn slain(
  state: State,
  tracked: Tracked,
  key: Key,
  now_ms: Int,
) -> #(Tracked, List(Effect)) {
  case held_unit(tracked, key) {
    Ok(#(live, held)) if !held.borrowed && !held.slain ->
      advance(
        state,
        tracked,
        mark_slain(live, key.unit, held),
        now_ms,
        fn(progress) { progress },
      )
    Ok(_) | Error(Nil) -> #(tracked, [])
  }
}

/// The run the key is of, with what it holds of the key's unit.
fn held_unit(tracked: Tracked, key: Key) -> Result(#(Live, UnitState), Nil) {
  use live <- result.try(run_of(tracked, key))
  use held <- result.map(dict.get(live.units, key.unit))
  #(live, held)
}

fn mark_slain(live: Live, number: Int, held: UnitState) -> Live {
  Live(
    ..live,
    units: dict.insert(live.units, number, UnitState(..held, slain: True)),
  )
}

/// A brought creature that ended without being killed is brought once more; a second loss
/// drops the run.
fn lost(
  tracked: Tracked,
  record: Record,
  key: Key,
  now_ms: Int,
) -> #(Tracked, List(Effect)) {
  case held_unit(tracked, key) {
    Ok(#(live, held)) if !held.borrowed && !held.slain ->
      case
        held.lost,
        list.find(record.units, fn(unit) { unit.number == key.unit })
      {
        False, Ok(unit) -> {
          let units =
            dict.insert(live.units, key.unit, UnitState(..held, lost: True))
          #(Tracked(..tracked, run: Running(Live(..live, units:))), [
            SpawnUnit(key, unit, tracked.event.world_zone_id),
          ])
        }
        _, _ -> drop(tracked, live, "a creature was lost twice", now_ms)
      }
    Ok(_) | Error(Nil) -> #(tracked, [])
  }
}

/// A run that cannot go on: its participants are told to drop it, its units are removed and
/// the event rests.
fn drop(
  tracked: Tracked,
  live: Live,
  why: String,
  now_ms: Int,
) -> #(Tracked, List(Effect)) {
  let told =
    list.map(live.participants, fn(player) { Tell(player, leave(tracked)) })
  #(
    rested(tracked, live, now_ms),
    list.flatten([
      [RunDropped(tracked.event.id, why)],
      told,
      removed(tracked, live),
    ]),
  )
}

fn rested(tracked: Tracked, live: Live, at_ms: Int) -> Tracked {
  case tracked.rules {
    DungeonRun(..) -> {
      let spent =
        dict.filter(live.used, fn(_, one) { spends(tracked, one.0) })
        |> dict.keys
        |> set.from_list
      Tracked(..tracked, run: Done(spent:, walked: paths(live)))
    }
    OpenWorld(record:, ..) -> {
      let until_ms = at_ms + record.rest_ms
      Tracked(..tracked, run: Resting(until_ms:), gather_ms: Some(until_ms))
    }
  }
}

/// Every unit of the run, to be let go of.
fn removed(tracked: Tracked, live: Live) -> List(Effect) {
  dict.keys(live.units)
  |> list.sort(int.compare)
  |> list.map(fn(unit) { RemoveUnit(Key(tracked.event.id, tracked.runs, unit)) })
}

/// The objective with `count` of what it needs, and no more.
fn at_count(progress: Progress, count: Int) -> Progress {
  let needed = progress.objective.needed
  let count = int.min(count, needed)
  let status = case count == needed {
    True -> Succeeded
    False -> Active
  }
  Progress(..progress, status:, count:)
}

/// The step with `count` of what it needs, open from `at_ms` if it was not yet.
fn open_at(progress: Progress, count: Int, at_ms: Int) -> Progress {
  let opened_ms = case progress.status {
    Inactive -> at_ms
    Active | Succeeded | Failed | Other(_) -> progress.opened_ms
  }
  at_count(Progress(..progress, opened_ms:), count)
}

/// The end of a rest: each player standing in the event moves into it.
fn gather(
  state: State,
  tracked: Tracked,
  standing: List(#(UnitAddress, Place)),
  now_ms: Int,
) -> #(Tracked, List(Effect)) {
  case tracked.rules {
    OpenWorld(record:, ..) -> {
      use <- bool.guard(
        when: !reached(tracked.gather_ms, now_ms),
        return: #(tracked, []),
      )
      let tracked = Tracked(..tracked, gather_ms: None)
      move_all(state, tracked, record, standing, now_ms, [])
    }
    // Only an open-world event rests, so no dungeon's run has a gather to make.
    DungeonRun(..) -> #(tracked, [])
  }
}

/// Whether the place is in the start: within that many radii of the circle on the ground
/// (height does not count), or in one of the zones.
fn within(start: Start, place: Place, radii radii: Float) -> Bool {
  case start {
    Zone(zones:, ..) -> set.contains(zones, start_place.world_zone_id(place))
    Area(circle:) | Clock(circle:, ..) ->
      public_event.inside(
        circle,
        x: start_place.x(place),
        z: start_place.z(place),
        radii:,
      )
  }
}

/// Whether the place is in an arrival goal's area.
fn in_area(area: dungeon_event.ArrivalArea(Set(Int)), place: Place) -> Bool {
  case area {
    dungeon_event.InCircle(circle:) -> within(Area(circle:), place, radii: 1.0)
    dungeon_event.InZone(zones) ->
      set.contains(zones, start_place.world_zone_id(place))
  }
}

/// The run the player takes part in.
fn run_with(tracked: Tracked, player: UnitAddress) -> Result(Live, Nil) {
  case tracked.run {
    Running(live) ->
      case list.contains(live.participants, player) {
        True -> Ok(live)
        False -> Error(Nil)
      }
    _ -> Error(Nil)
  }
}

/// The run the key is of.
fn run_of(tracked: Tracked, key: Key) -> Result(Live, Nil) {
  case tracked.run {
    Running(live)
      if tracked.runs == key.run && tracked.event.id == key.event_id
    -> Ok(live)
    _ -> Error(Nil)
  }
}

/// What tells a player it takes no part in the event. A dungeon's run that is done has had
/// every goal succeed, as `stand` reads it, and a player who arrives at one learns that from
/// this alone, for its lift (genesis_prime/data/world/dungeon).
fn leave(tracked: Tracked) -> News {
  let done = case tracked.run, tracked.rules {
    Done(..), DungeonRun(steps:, ..) ->
      list.map(list.flatten(steps), fn(goal) { goal.objective.id })
    Done(..), OpenWorld(..) | Idle, _ | Running(..), _ | Resting(..), _ -> []
  }
  Left(event_id: tracked.event.id, reason: LeftArea, done:)
}

/// Whether the event may start: every stored creature it needs stands.
fn startable(state: State, tracked: Tracked) -> Bool {
  case tracked.rules {
    DungeonRun(..) -> True
    OpenWorld(record:, ..) ->
      !list.any(record.units, fn(unit) {
        unit.origin == StoredUnit
        && set.contains(state.down, #(tracked.event.id, unit.number))
      })
  }
}

/// The player joins the run, or starts one: `Error` while the event rests or is done, waits
/// for its clock or for a stored creature. It is told to drop the event and then how the run
/// stands, its team's open and succeeded objectives.
fn join(
  state: State,
  tracked: Tracked,
  player: UnitAddress,
  now_ms: Int,
) -> Result(#(Tracked, List(Effect)), Nil) {
  use #(tracked, live, asked) <- result.map(case tracked.run {
    Idle ->
      case tracked.rules {
        // A clock's event is started by its clock alone.
        OpenWorld(record: public_event.Record(start: Clock(..), ..), ..) ->
          Error(Nil)
        OpenWorld(..) | DungeonRun(..) ->
          case startable(state, tracked) {
            True -> Ok(begin(state, tracked, [player], now_ms))
            False -> Error(Nil)
          }
      }
    Running(live) -> {
      let live =
        Live(
          ..live,
          participants: list.append(live.participants, [player]),
          empty_since: None,
        )
      Ok(#(tracked, live, []))
    }
    Resting(..) | Done(..) -> Error(Nil)
  })
  let team = team_of(state, tracked, player)
  let snapshot =
    Snapshot(
      event_id: tracked.event.id,
      team_id: team,
      elapsed_ms: now_ms - live.started_ms,
      objectives: list.filter(live.objectives, fn(progress) {
        progress.status != Inactive && progress.objective.team == team
      })
        |> list.map(objective_news(tracked, live, _, now_ms)),
      places: case tracked.event.anchor {
        Some(anchor) -> [anchor.world_location]
        None -> []
      },
    )
  // The join clears the client's own stats (`0x1405f2ae0`), so 0 points need no message.
  let points = dungeon_points(tracked, live.objectives)
  #(
    Tracked(..tracked, run: Running(live)),
    list.flatten([
      asked,
      [Tell(player, leave(tracked)), Tell(player, Joined(snapshot:))],
      case points > 0 {
        True -> points_told(tracked, [player], points)
        False -> []
      },
    ]),
  )
}

/// The points a dungeon's run has made: each succeeded goal's. 0 in the open world, whose
/// participants each have their own.
fn dungeon_points(tracked: Tracked, objectives: List(Progress)) -> Int {
  case tracked.rules {
    OpenWorld(..) -> 0
    DungeonRun(..) ->
      list.filter(objectives, fn(progress) { progress.status == Succeeded })
      |> list.map(fn(progress) { progress.objective.points })
      |> int.sum
  }
}

/// Each of these players told the event's points.
fn points_told(
  tracked: Tracked,
  players: List(UnitAddress),
  points: Int,
) -> List(Effect) {
  list.map(players, Tell(_, PointsChanged(event_id: tracked.event.id, points:)))
}

/// The team the player takes part for: its faction's in an event whose objectives have teams.
fn team_of(state: State, tracked: Tracked, player: UnitAddress) -> Int {
  let teamed =
    list.any(tracked.event.objectives, fn(objective) {
      list.contains(public_event.faction_teams, objective.team)
    })
  case teamed, dict.get(state.players, player) {
    True, Ok(Stay(team:, ..)) -> team
    _, _ -> public_event.public_team
  }
}

/// A new run of the event with these participants, and the units its open goals ask for.
fn begin(
  state: State,
  tracked: Tracked,
  participants: List(UnitAddress),
  now_ms: Int,
) -> #(Tracked, Live, List(Effect)) {
  let tracked = Tracked(..tracked, runs: tracked.runs + 1)
  let live =
    Live(
      started_ms: now_ms,
      participants:,
      objectives: opening(tracked, now_ms),
      units: dict.new(),
      points: dict.new(),
      empty_since: empty_since(participants, now_ms),
      dead: [],
      used: dict.new(),
      inside: dict.new(),
      entered: set.new(),
      hits: set.new(),
      walks: dict.new(),
      tick_ms: None,
    )
  let live = case tracked.rules {
    DungeonRun(steps:, bonus:, timer:, waits:, walks:, ways:, ..) -> {
      let objectives =
        judged(steps:, bonus:, timer:, waits:, live:, at_ms: now_ms)
      walks_kept(walks, ways, Live(..live, objectives:), now_ms)
    }
    OpenWorld(..) -> live
  }
  let #(live, asked) = ask(state, tracked, live, live.objectives)
  #(tracked, live, asked)
}

/// A new run's objectives: in the open world the first steps' are open; in a dungeon the
/// timer bonus is, and `judged` opens the first step and the bonus goals due with it.
fn opening(tracked: Tracked, now_ms: Int) -> List(Progress) {
  let as_it_opens = fn(objective, status) {
    Progress(objective:, status:, count: 0, opened_ms: now_ms, dead_before: 0)
  }
  case tracked.rules {
    OpenWorld(plans:, ..) ->
      list.map(plans, fn(plan) { as_it_opens(plan.objective, Inactive) })
      |> opened(plans, _, now_ms)
    DungeonRun(steps:, bonus:, timer:, ..) -> {
      let closed = fn(goal: Goal) { as_it_opens(goal.objective, Inactive) }
      list.flatten([
        list.map(list.flatten(steps), closed),
        option.map(timer, fn(timer) { as_it_opens(timer.objective, Active) })
          |> option.map(list.wrap)
          |> option.unwrap([]),
        list.map(bonus, fn(beside) { closed(beside.goal) }),
      ])
    }
  }
}

/// Each closed goal whose every needed goal of an earlier step has succeeded, opened.
fn opened(
  plans: List(Plan),
  objectives: List(Progress),
  at_ms: Int,
) -> List(Progress) {
  list.map(objectives, fn(progress) {
    case progress.status, plan_of(plans, progress) {
      Inactive, Ok(plan) -> {
        let waits =
          list.any(plans, fn(earlier) {
            earlier.needed
            && earlier.step < plan.step
            && !list.any(objectives, fn(other) {
              other.objective.id == earlier.objective.id
              && other.status == Succeeded
            })
          })
        case waits {
          True -> progress
          False -> Progress(..progress, status: Active, opened_ms: at_ms)
        }
      }
      Inactive, Error(Nil)
      | Active, _
      | Succeeded, _
      | Failed, _
      | public_event_objective_status.Other(..), _
      -> progress
    }
  })
}

fn plan_of(plans: List(Plan), progress: Progress) -> Result(Plan, Nil) {
  list.find(plans, fn(plan) { plan.objective.id == progress.objective.id })
}

/// Each open goal with the count of its slain units.
fn recounted(
  plans: List(Plan),
  units: Dict(Int, UnitState),
  objectives: List(Progress),
) -> List(Progress) {
  list.map(objectives, fn(progress) {
    case progress.status, plan_of(plans, progress) {
      Active, Ok(Plan(counts: RecordUnits([_, ..] as counted), ..)) -> {
        let slain =
          list.count(counted, fn(number) {
            case dict.get(units, number) {
              Ok(held) -> held.slain
              Error(Nil) -> False
            }
          })
        at_count(progress, slain)
      }
      Active, Ok(Plan(counts: RecordUnits([]), ..))
      | Active, Ok(Plan(counts: WorldCreatures(..), ..))
      | Active, Error(Nil)
      | Inactive, _
      | Succeeded, _
      | Failed, _
      | public_event_objective_status.Other(..), _
      -> progress
    }
  })
}

/// The units of the goals of `goals` that are open and have not been asked for.
fn ask(
  state: State,
  tracked: Tracked,
  live: Live,
  goals: List(Progress),
) -> #(Live, List(Effect)) {
  case tracked.rules {
    DungeonRun(..) -> #(live, [])
    OpenWorld(record:, found:, ..) -> {
      let wanted =
        list.filter(record.units, fn(unit) {
          !dict.has_key(live.units, unit.number)
          && list.any(goals, fn(progress) {
            progress.status == Active
            && progress.objective.id == unit.objective_id
          })
        })
      let #(units, effects) =
        list.map_fold(wanted, live.units, fn(units, unit) {
          let key = Key(tracked.event.id, tracked.runs, unit.number)
          let borrowed = case unit.origin {
            Brought -> False
            StoredUnit -> True
            StoredElseBrought ->
              set.contains(found, unit.number)
              && !set.contains(state.down, #(tracked.event.id, unit.number))
          }
          let effect = case borrowed {
            True -> UseStored(key)
            False -> SpawnUnit(key, unit, tracked.event.world_zone_id)
          }
          let held = UnitState(slain: False, lost: False, borrowed:)
          #(dict.insert(units, unit.number, held), effect)
        })
      #(Live(..live, units:), effects)
    }
  }
}

/// The run goes on without the player.
fn without(
  tracked: Tracked,
  live: Live,
  player: UnitAddress,
  now_ms: Int,
) -> Tracked {
  let participants =
    list.filter(live.participants, fn(other) { other != player })
  let empty_since = empty_since(participants, now_ms)
  let points = dict.delete(live.points, player)
  Tracked(
    ..tracked,
    run: Running(Live(..live, participants:, points:, empty_since:)),
  )
}

/// Since when nobody has taken part: `now_ms` for a run with no participant.
fn empty_since(participants: List(UnitAddress), now_ms: Int) -> Option(Int) {
  case participants {
    [] -> Some(now_ms)
    [_, ..] -> None
  }
}

/// Take each objective's progress as `changed` answers it, open what that opens and count the
/// slain units, tell each participant of each of its team's that differs and then of a dungeon's
/// points where they rose, and end the event when that wins or fails it.
fn advance(
  state: State,
  tracked: Tracked,
  live: Live,
  at_ms: Int,
  changed: fn(Progress) -> Progress,
) -> #(Tracked, List(Effect)) {
  let before = live.objectives
  let objectives = list.map(before, changed)
  let live = case tracked.rules {
    DungeonRun(steps:, bonus:, timer:, waits:, walks:, ways:, stored:, ..) -> {
      let live = ambushes_cleared(Live(..live, objectives:), stored, at_ms)
      let objectives = judged(steps:, bonus:, timer:, waits:, live:, at_ms:)
      walks_kept(walks, ways, Live(..live, objectives:), at_ms)
    }
    OpenWorld(plans:, ..) -> {
      let objectives =
        recounted(plans, live.units, objectives)
        |> opened(plans, _, at_ms)
        |> recounted(plans, live.units, _)
        |> opened(plans, _, at_ms)
      Live(..live, objectives:)
    }
  }
  let objectives = live.objectives
  let changes =
    list.filter(objectives, fn(progress) { !list.contains(before, progress) })
  let failed =
    list.any(changes, fn(progress) {
      case tracked.rules {
        OpenWorld(plans:, ..) ->
          progress.status == Failed
          && result.map(plan_of(plans, progress), fn(plan) { !plan.may_fail })
          == Ok(True)
        DungeonRun(..) -> False
      }
    })
  let told =
    list.flat_map(live.participants, fn(player) {
      let team = team_of(state, tracked, player)
      list.filter_map(changes, fn(progress) {
        case progress.objective.team == team {
          True ->
            Ok(Tell(
              player,
              ObjectiveChanged(objective: objective_news(
                tracked,
                live,
                progress,
                at_ms,
              )),
            ))
          False -> Error(Nil)
        }
      })
    })
  // The points go before the end, which ends the event for the client.
  let points = dungeon_points(tracked, objectives)
  let told = case points > dungeon_points(tracked, before) {
    True -> list.append(told, points_told(tracked, live.participants, points))
    False -> told
  }
  case failed, changes != [] && won(tracked, objectives) {
    True, _ -> end(state, tracked, live, at_ms, False, told)
    False, True -> end(state, tracked, live, at_ms, True, told)
    False, False -> {
      let #(live, asked) = ask(state, tracked, live, changes)
      #(Tracked(..tracked, run: Running(live)), list.append(told, asked))
    }
  }
}

/// The run's end, won or not: each participant is told after what `told` says, every unit
/// is let go of and the event rests.
fn end(
  state: State,
  tracked: Tracked,
  live: Live,
  at_ms: Int,
  won: Bool,
  told: List(Effect),
) -> #(Tracked, List(Effect)) {
  let standing = standing_at(state, tracked, live, at_ms, won)
  let ended =
    list.map(live.participants, fn(player) {
      let team = team_of(state, tracked, player)
      Tell(
        player,
        EventEnded(end: End(
          event_id: tracked.event.id,
          won:,
          elapsed_ms: at_ms - live.started_ms,
          objectives: list.filter_map(live.objectives, fn(progress) {
            case progress.objective.team == team {
              True -> Ok(#(progress.objective.id, progress.status))
              False -> Error(Nil)
            }
          }),
          standing: standing(player),
        )),
      )
    })
  #(
    rested(tracked, live, at_ms),
    list.flatten([told, ended, removed(tracked, live)]),
  )
}

/// How each participant of a run that ends at `at_ms` stands, `None` in a dungeon's whose
/// event has no medals. A failed run earns no medal.
fn standing_at(
  state: State,
  tracked: Tracked,
  live: Live,
  at_ms: Int,
  won: Bool,
) -> fn(UnitAddress) -> Option(Standing) {
  case tracked.rules {
    DungeonRun(medals: None, ..) -> fn(_player) { None }
    DungeonRun(medals: Some(limits), ..) -> {
      let points = dungeon_points(tracked, live.objectives)
      let tier =
        event_medal.points_tier(
          won:,
          points:,
          bronze: limits.bronze,
          silver: limits.silver,
          gold: limits.gold,
        )
      let standing =
        Standing(
          reward: Reward(kind: Script, tier:),
          own_points: points,
          participants: [],
        )
      fn(_player) { Some(standing) }
    }
    OpenWorld(record:, ..) -> {
      // A participant no `Loaded` named, which only a `Due` for a player that left makes,
      // is no one the results can name, so it has no entry.
      let participants =
        list.filter_map(live.participants, fn(player) {
          use stay <- result.map(dict.get(state.players, player))
          Participant(
            who: stay.who,
            team_id: team_of(state, tracked, player),
            points: points_of(live, player),
          )
        })
      let players = list.length(participants)
      let total_points =
        int.sum(list.map(participants, fn(taken) { taken.points }))
      let all_succeeded = needed_succeeded(tracked, live.objectives)
      fn(player) {
        let points = points_of(live, player)
        let showing =
          Showing(
            elapsed_ms: at_ms - live.started_ms,
            limit_ms: tracked.event.failure_time_ms,
            points:,
            total_points:,
            players:,
            all_succeeded:,
          )
        let tier = case won {
          True -> event_medal.tier(kind: record.reward, showing:)
          False -> NoMedal
        }
        Some(Standing(
          reward: Reward(kind: record.reward, tier:),
          own_points: points,
          participants:,
        ))
      }
    }
  }
}

/// An objective whose success ends the event has succeeded; with no such objective, every
/// one the event needs has.
fn won(tracked: Tracked, objectives: List(Progress)) -> Bool {
  case list.filter(objectives, fn(progress) { has(progress.objective, wins) }) {
    [] -> needed_succeeded(tracked, objectives)
    winning -> list.any(winning, fn(progress) { progress.status == Succeeded })
  }
}

/// Whether every objective the event needs has succeeded.
fn needed_succeeded(tracked: Tracked, objectives: List(Progress)) -> Bool {
  list.all(objectives, fn(progress) {
    let waited = case tracked.rules {
      OpenWorld(plans:, ..) ->
        result.map(plan_of(plans, progress), fn(plan) { plan.needed })
        != Ok(False)
      DungeonRun(..) -> True
    }
    !waited || has(progress.objective, optional) || progress.status == Succeeded
  })
}

fn has(objective: Objective, flag: Int) -> Bool {
  int.bitwise_and(objective.flags, flag) != 0
}

/// The objective as it is told, with the count and the total its goal shows (`Shows`).
fn objective_news(
  tracked: Tracked,
  live: Live,
  progress: Progress,
  now_ms: Int,
) -> ObjectiveNews {
  let needed = progress.objective.needed
  let left = needed - progress.count
  let shows = case tracked.rules {
    DungeonRun(goals:, ..) ->
      goal_of(goals, progress.objective.id)
      |> result.map(fn(goal) { goal.shows })
    OpenWorld(plans:, ..) ->
      plan_of(plans, progress)
      |> result.map(fn(plan) { plan.shows })
  }
  let #(count, dynamic_required) = case result.unwrap(shows, CountAlone) {
    CountAlone -> #(progress.count, 0)
    CountOfTotal -> #(progress.count, needed)
    Remaining -> #(left, 0)
    Bar -> #(left, needed)
    Checklist(counts:) -> #(mask(used_by(live, counts)), 0)
  }
  ObjectiveNews(
    id: progress.objective.id,
    status: progress.status,
    count:,
    needed:,
    // A dungeon's ratio is of the units counted; an open-world goal's of the count sent.
    counted: case tracked.rules {
      DungeonRun(..) -> progress.count
      OpenWorld(..) -> count
    },
    dynamic_required:,
    elapsed_ms: now_ms - progress.opened_ms,
    place: progress.objective.world_location,
  )
}

/// Bit n for each index n.
fn mask(indexes: List(Int)) -> Int {
  use mask, index <- list.fold(indexes, 0)
  int.bitwise_or(mask, int.bitwise_shift_left(1, index))
}

/// The arrival goals one participant does: 5, Script, and 9.
const one_participant_types = [5, 9]

/// `publicEventObjectiveTypeEnum` 14, KillClusterTargetGroup.
const kill_cluster = 14

/// Whether a kill goal of this type and row count asks for one whole squad, its
/// TargetGroup's units, and not for one death: PublicEventObjective 1869 and 1871 are of
/// type 14 with count 1, over groups of three and of two.
pub fn is_squad(type_number type_number: Int, count count: Int) -> Bool {
  type_number == kill_cluster && count == 1
}

/// The `publicEventObjectiveTypeEnum` values the rule runs: 3, 4, 5, 6, 9, 17, 22 and 25 only
/// as a goal or the timer bonus of a dungeon's record. For type 22, VirtualCollect, the client
/// shows the goal's count, in its tracker and in its bag's list of virtual items, and no
/// message names a virtual item (`0x1405f6560`).
pub fn handled_types() -> List(Int) {
  [0, 1, 3, 4, 5, 6, 8, 9, 13, 14, 15, 17, 20, 22, 25]
}

/// The kinds of objective the rule does not run, each with the name the client registers for
/// it and why it is not run.
pub fn unrun_types() -> List(#(Int, String, String)) {
  let talk = "a player's talk ticks no checklist of an event"
  let place = "a place or zone a player stands in counts for no event"
  let scripted = "a script of the server's counts it, and none is written"
  [
    #(2, "CollectItem", "an item gathered counts for no event"),
    #(7, "InteractDepot", "a player's use of a depot counts for no event"),
    #(10, "KillOtherTeam", "a match of two teams is not run"),
    #(11, "ControlPointDefend", place),
    #(12, "DefendObjectiveUnits", "no creature is defended"),
    #(16, "KillClusterEventObjectiveUnit", "no record uses it"),
    #(18, "TalkToChecklist", talk),
    #(19, "Turnstile", place),
    #(21, "ResourcePool", scripted),
    #(23, "ContestedArea", place),
    #(24, "State", scripted),
    #(26, "GatherResource", "gathering counts for no event"),
    #(27, "CapturePointDefend", place),
    #(28, "no registered name", "its depot rows are not run"),
    #(30, "CapturePoint", place),
    #(31, "BombDeployment", "bombs are not run"),
    #(32, "VictoryPool", scripted),
    #(34, "HardMode", scripted),
  ]
}

/// What the rule does not do. The client's windows ask for a live scoreboard of no world
/// event (`lua.PublicEvent.RequestScoreboard.callers`), and the results window names each
/// participant only from the units the client was sent (`0x1405f1540`).
pub fn gaps() -> List(gap.Entry) {
  list.map(
    list.append(
      [
        "an open-world event runs only with a record of its start and creatures, so every other event never starts",
        "an open-world event's objective of type 3, 4, 5, 6 or 17, a use, a talk or a place a player stands in, is not run",
        "of the events of dungeons, raids, shiphands, expeditions and other non-open-world types, only those of the built dungeons and expeditions start",
        "a sub-event of a parent event, a live event's event and an objective with a parent are not run",
        "what a timed win's end starts, such as a new wave, is not run",
        "the countdowns to the return of the boss of The Ascendant (objective 949) and of Aggregor the Dust Eater (objective 2656) are not run, since no boss's return is",
        "the boss of event 540 stands behind doors of its cave that no walk of the client's model passes, so a player may not reach the boss",
        "the six creatures of event 265 stand in the entrance chamber of its cave, a guess, since rocks close the way to the hall in the client's files",
        "the exit pad of event 542 stands 1.8 under the floor of its cave, at the client's own marker, so it may not be seen",
        "there are no votes or live scoreboard, and an open-world event's end lists no team and no stat but each player's contribution, so the results window shows 0 for damage and healing",
        "a kill gives the same points to every player it is owed to, whatever damage or healing each did",
        "an event's join tells the client reward type 0, whatever the event's type; none of the client's own windows reads it during an event (`opcode.0x112`)",
        "a participant's path in the results is the one it entered the map with, also after a path change; the results window shows no path",
        "a player whose unit another was never sent shows as Loading... in that player's results window",
        "a win pays no item, and a pay whose character stops or whose save fails is lost",
        "a bar goal's ratio is the number of units left over the total, not a unit's own health",
        "the goal of Maker Ward's event that a script counts (\"Use the Strain Cauterizer\") is not sent to anyone",
        "a run's progress is lost when its map stops or crashes",
        "a player still loading when a dungeon's event ends is not told that it ended",
      ],
      list.map(unrun_types(), fn(type_of) {
        "an objective of type "
        <> int.to_string(type_of.0)
        <> " ("
        <> type_of.1
        <> ") is not run: "
        <> type_of.2
      }),
    ),
    fn(missing) { gap.Entry(area: "Public events", missing:) },
  )
}
