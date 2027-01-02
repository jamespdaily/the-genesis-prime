//// What a route run prints, gathered from the frames the bot heard and the notes the route
//// made.
////
//// ```
//// worker ── Heard(frames) · Stood(stand-in) · LegEnded ──▶ collected ─▶ Gathered ─▶ render
////        ── its ending, or a crash, or the wall limit ───▶            ─▶ Ending
//// ```
////
//// - The level with no stand-in is the level held when the first stand-in was used; a run
////   that began with a typed level has none.
//// - Experience is each 0x1ac at the level held when it arrived, by its source kind.
//// - What a quest is worth is what the server pays a player of the quest's own level.
//// - The collector keeps what it was told, so a worker that crashes or runs past the limit
////   still gives its report.
//// - `result_line` is the run as one line, for `scripts/workflow/level_table.py`. Its part of
////   a level is the experience past XpPerLevel `minXpForLevel` of the level the server told
////   (`experience.entering`), the experience being that of the level the run began at and
////   every gain since.

import bots/aside_kind
import bots/bag_keeping
import bots/bot_frames
import bots/bot_worker
import bots/fight_plan
import bots/game_client
import bots/quest_plan
import bots/refusal_kind
import bots/route_bot
import bots/route_bot/bot_state
import bots/route_bot/stops
import bots/telegraph_step
import genesis_prime/character/experience as character_experience
import genesis_prime/character/quest/quest_turn_in
import genesis_prime/data/message/experience_gained.{type ExperienceGained}
import genesis_prime/data/message/quest_state.{type QuestState}
import genesis_prime/data/table/id.{Quest2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/runtime
import gleam/dict.{type Dict}
import gleam/erlang/process.{type Subject}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result
import gleam/set.{type Set}
import gleam/string
import tools/coverage/creature_set_reach

pub type Tag {
  Bot
  Server
  NotSettled
}

/// Something the bot did that a player could not.
pub type StandIn {
  Walked(from_zone: Int, to_zone: Int, metres: Float)
  Granted(credits: Int)
  TypedLevel(level: Int)
  MarkedDone(quests: List(Int))
  Geared(items: Int)
  Placed(zone: Int)
}

/// What stopped the run.
pub type Ending {
  RuleStopped(reason: route_bot.Reason)
  BotStopped(stop: stops.Stop)
  Stuck(words: String)
  Overdue(limit_ms: Int)
  ServerFailed(words: String)
  BotCrashed(words: String)
}

/// How the bot left a zone that has an exit, or that it did not.
pub type ZoneLeft {
  ByExit(creature: Int, to_zone: Int)
  ByFare(to_zone: Int, exit: Unused)
  NotLeft(exit: Unused)
}

/// What the exit was for a bot that did not leave by it.
pub type Unused {
  /// The achievement that opens it was not earned.
  Shut(achievement: Int)
  /// Pressed, and it did not move the bot.
  Tried
  /// Open: the bot had a quest left in the zone, or its run ended first.
  Open
}

/// What the run tells the collector, in order.
pub type Note {
  Heard(frames: List(Frame), aside: List(quest_plan.Aside))
  Stood(stand_in: StandIn)
  /// The bot's unit died doing this, at this level, struck by units of these creatures.
  Fell(died: bot_state.Died, level: Int, strikers: List(Int))
  /// The bot left the creature out of its fights.
  LeftAlone(creature_id: Int, why: fight_plan.LeftOut)
  /// What came of one warned strike of the spell, or of a spell that gave no warning.
  Telegraph(spell4_id: Int, came: telegraph_step.Came)
  /// The bot fought this long, and its casts and the casts on it did this damage.
  Fought(ms: Int, dealt: Int, taken: Int)
  /// The bot put the item on, or the server refused to with this code.
  Equipped(item2_id: Int, refused: Option(Int))
  /// The bot passed over a unit of the creature as too dear at this level.
  PassedOver(creature_id: Int, level: Int)
  /// The server accepted the save of this level's bar with these tiers and AMPs.
  KitSaved(level: Int, kit: fight_plan.Kit)
  StartZone(zone: Int, left: ZoneLeft)
  /// The bot waited this long for a unit of one of these creatures to respawn.
  Waited(creature_ids: List(Int), ms: Int)
  LegEnded(
    zone: Int,
    moved_on: Bool,
    refusals: Result(quest_plan.Refusals, quest_plan.Reason),
    aside: List(quest_plan.Aside),
  )
}

/// Which level is the one with no stand-in.
type Unaided {
  /// No stand-in yet: the level reached.
  SoFar
  /// The level held and the experience gained when the first stand-in was used.
  UpTo(level: Int, earned: Int)
  /// The run began with a typed level, so there is none.
  FromTypedLevel
}

type Leg {
  Leg(
    zone: Int,
    moved_on: Bool,
    refusals: Result(quest_plan.Refusals, quest_plan.Reason),
  )
}

/// What has been told so far. The lists are newest first.
pub opaque type Gathered {
  Gathered(
    own: Set(Int),
    level: Int,
    reached: Int,
    unaided: Unaided,
    experience: Dict(#(Int, Int), Int),
    done: Set(Int),
    marked: Set(Int),
    aside: List(quest_plan.Aside),
    stand_ins: List(StandIn),
    waits: List(#(List(Int), Int)),
    deaths: List(#(bot_state.Died, Int, List(Int))),
    left_alone: List(#(Int, fight_plan.LeftOut)),
    /// The creatures a unit of which was passed over as too dear, each with the level.
    passed_over: Set(#(Int, Int)),
    /// What came of the warned strikes of each spell.
    telegraphs: Dict(Int, Strikes),
    /// The time in the turns of fights, and the damage dealt and taken.
    fought: Fight,
    /// The items put on and those the server refused, with the code.
    equipped: List(#(Int, Option(Int))),
    /// The accepted saves of the bar, each with its level.
    kits: List(#(Int, fight_plan.Kit)),
    start_zones: List(#(Int, ZoneLeft)),
    legs: List(Leg),
    peak_bytes: Int,
  )
}

/// The warned strikes of one spell: those the bot had time to leave that did not strike it
/// and that did, those it had no time to leave, and the casts that gave no warning.
pub type Strikes {
  Strikes(left: Int, hit: Int, no_time: Int, unread: Int)
}

/// The time the bot spent in the turns of its fights, and the damage of its casts and of the
/// casts on it.
pub type Fight {
  Fight(ms: Int, dealt: Int, taken: Int)
}

const no_strikes = Strikes(left: 0, hit: 0, no_time: 0, unread: 0)

/// Experience of one source kind (0x1ac) gained at one level.
pub type Earned {
  Earned(level: Int, kind: Int, experience: Int)
}

/// A quest set aside, with its own experience and that of the quests behind it.
pub type SetAside {
  SetAside(quest_id: Int, tag: Tag, words: String, own: Int, behind: Int)
}

/// The quests never offered for one reason, with their experience.
pub type NeverOffered {
  NeverOffered(reason: String, quests: List(Int), experience: Int)
}

/// The source kind (0x1ac) of experience from a kill.
const kill_kind = 2

/// The quest state (0x35c) of a completed quest.
const completed = 3

pub fn new() -> Gathered {
  Gathered(
    own: set.new(),
    level: 1,
    reached: 1,
    unaided: SoFar,
    experience: dict.new(),
    done: set.new(),
    marked: set.new(),
    aside: [],
    stand_ins: [],
    waits: [],
    deaths: [],
    left_alone: [],
    passed_over: set.new(),
    telegraphs: dict.new(),
    fought: Fight(ms: 0, dealt: 0, taken: 0),
    equipped: [],
    kits: [],
    start_zones: [],
    legs: [],
    peak_bytes: 0,
  )
}

pub fn noted(gathered gathered: Gathered, note note: Note) -> Gathered {
  case note {
    Heard(frames:, aside:) ->
      list.fold(frames, with_aside(gathered, aside), heard_frame)
    Stood(stand_in:) -> stood(gathered, stand_in)
    Fell(died:, level:, strikers:) ->
      Gathered(..gathered, deaths: [#(died, level, strikers), ..gathered.deaths])
    LeftAlone(creature_id:, why:) -> {
      let left = list.key_set(gathered.left_alone, creature_id, why)
      Gathered(..gathered, left_alone: left)
    }
    Waited(creature_ids:, ms:) ->
      Gathered(..gathered, waits: [#(creature_ids, ms), ..gathered.waits])
    Telegraph(spell4_id:, came:) ->
      Gathered(
        ..gathered,
        telegraphs: dict.upsert(gathered.telegraphs, spell4_id, fn(held) {
          counted(option.unwrap(held, no_strikes), came)
        }),
      )
    Fought(ms:, dealt:, taken:) -> {
      let held = gathered.fought
      Gathered(
        ..gathered,
        fought: Fight(
          ms: held.ms + ms,
          dealt: held.dealt + dealt,
          taken: held.taken + taken,
        ),
      )
    }
    PassedOver(creature_id:, level:) -> {
      let passed_over = set.insert(gathered.passed_over, #(creature_id, level))
      Gathered(..gathered, passed_over:)
    }
    Equipped(item2_id:, refused:) ->
      Gathered(..gathered, equipped: [#(item2_id, refused), ..gathered.equipped])
    KitSaved(level:, kit:) ->
      Gathered(..gathered, kits: [#(level, kit), ..gathered.kits])
    StartZone(zone:, left:) ->
      Gathered(..gathered, start_zones: [#(zone, left), ..gathered.start_zones])
    LegEnded(zone:, moved_on:, refusals:, aside:) -> {
      let gathered = with_aside(gathered, aside)
      Gathered(..gathered, legs: [
        Leg(zone:, moved_on:, refusals:),
        ..gathered.legs
      ])
    }
  }
}

fn counted(strikes: Strikes, came: telegraph_step.Came) -> Strikes {
  case came {
    telegraph_step.LeftIt -> Strikes(..strikes, left: strikes.left + 1)
    telegraph_step.HitIt -> Strikes(..strikes, hit: strikes.hit + 1)
    telegraph_step.NoTimeFor -> Strikes(..strikes, no_time: strikes.no_time + 1)
    telegraph_step.NotRead -> Strikes(..strikes, unread: strikes.unread + 1)
  }
}

/// The quests set aside so far: a later word of a quest takes the place of an earlier one, and
/// a list that no longer holds it takes nothing away.
fn with_aside(gathered: Gathered, aside: List(quest_plan.Aside)) -> Gathered {
  let told = set.from_list(list.map(aside, fn(set) { set.quest_id }))
  let kept =
    list.filter(gathered.aside, fn(set) { !set.contains(told, set.quest_id) })
  Gathered(..gathered, aside: list.append(kept, aside))
}

/// One frame, in the order read: what it creates, pays, completes or tells of the level.
fn heard_frame(gathered: Gathered, frame: Frame) -> Gathered {
  let one = [frame]
  let gathered = case game_client.player_created_in(frames: one) {
    Ok(player) ->
      Gathered(..gathered, own: set.insert(gathered.own, player.unit_id))
    Error(Nil) -> gathered
  }
  let gathered =
    bot_frames.decoded(
      one,
      experience_gained.message_id,
      experience_gained.decode,
    )
    |> list.fold(gathered, earned)
  let gathered =
    bot_frames.decoded(one, quest_state.message_id, quest_state.decode)
    |> list.fold(gathered, told_state)
  game_client.levels_in(frames: one, units: set.to_list(gathered.own))
  |> list.fold(gathered, fn(gathered, level) {
    Gathered(..gathered, level:, reached: int.max(gathered.reached, level))
  })
}

fn earned(gathered: Gathered, gained: ExperienceGained) -> Gathered {
  let from = #(gathered.level, gained.source_kind)
  Gathered(
    ..gathered,
    experience: dict.upsert(gathered.experience, from, fn(sum) {
      option.unwrap(sum, 0) + gained.experience
    }),
  )
}

fn told_state(gathered: Gathered, told: QuestState) -> Gathered {
  case
    told.state == completed && !set.contains(gathered.marked, told.quest_id)
  {
    True -> Gathered(..gathered, done: set.insert(gathered.done, told.quest_id))
    False -> gathered
  }
}

fn stood(gathered: Gathered, stand_in: StandIn) -> Gathered {
  let gathered = case stand_in, gathered.unaided {
    TypedLevel(level:), _ ->
      Gathered(..gathered, level:, reached: level, unaided: FromTypedLevel)
    _, SoFar ->
      Gathered(
        ..gathered,
        unaided: UpTo(level: gathered.reached, earned: total_earned(gathered)),
      )
    _, _ -> gathered
  }
  let marked = case stand_in {
    MarkedDone(quests:) -> set.union(gathered.marked, set.from_list(quests))
    _ -> gathered.marked
  }
  Gathered(..gathered, marked:, stand_ins: [stand_in, ..gathered.stand_ins])
}

/// The level held when the first stand-in was used (the level reached when none was), none
/// for a run that began with a typed level.
pub fn headline(gathered gathered: Gathered) -> Option(Int) {
  case gathered.unaided {
    SoFar -> Some(gathered.reached)
    UpTo(level:, ..) -> Some(level)
    FromTypedLevel -> None
  }
}

pub fn reached(gathered gathered: Gathered) -> Int {
  gathered.reached
}

/// By level, then by source kind.
pub fn experience(gathered gathered: Gathered) -> List(Earned) {
  gathered.experience
  |> dict.to_list
  |> list.map(fn(entry) {
    let #(#(level, kind), experience) = entry
    Earned(level:, kind:, experience:)
  })
  |> list.sort(fn(a, b) {
    int.compare(a.level, b.level)
    |> order.break_tie(int.compare(a.kind, b.kind))
  })
}

/// The share of the level's experience that came from kills, in whole percent.
pub fn kill_share(gathered gathered: Gathered, level level: Int) -> Int {
  let of_level =
    list.filter(experience(gathered), fn(earned) { earned.level == level })
  share_of_kills(of_level)
}

fn total_earned(gathered: Gathered) -> Int {
  sum_of(experience(gathered))
}

fn sum_of(earned: List(Earned)) -> Int {
  int.sum(list.map(earned, fn(one) { one.experience }))
}

/// The share that came from kills, in whole percent; 0 of no experience.
fn share_of_kills(of: List(Earned)) -> Int {
  let kills = list.filter(of, fn(earned) { earned.kind == kill_kind })
  int.divide(sum_of(kills) * 100, sum_of(of)) |> result.unwrap(0)
}

/// The quest's override when it has one, else what its own level and difficulty give; 0 for a
/// quest with a row of that missing.
fn worth(tables: table_store.Tables, quest_id: Int) -> Int {
  let paid = {
    use row <- result.try(
      quest2.get(tables:, id: Quest2Id(quest_id))
      |> result.replace_error(Nil),
    )
    use by_level <- result.map(quest_turn_in.experience_of(
      con_level: row.con_level,
      difficulty_id: quest2.quest2_difficulty_id(row),
      level: row.con_level,
      tables:,
    ))
    case row.reward_xp_override {
      0 -> by_level
      override -> override
    }
  }
  result.unwrap(paid, 0)
}

fn total(tables: table_store.Tables, quests: List(Int)) -> Int {
  list.fold(quests, 0, fn(sum, quest) { sum + worth(tables, quest) })
}

/// The quests that name each quest as a prerequisite.
fn followers(tables: table_store.Tables) -> Dict(Int, List(Int)) {
  use followers, row <- list.fold(quest2.all(tables), dict.new())
  use followers, before <- list.fold(
    list.unique([row.preq_quest0, row.preq_quest01, row.preq_quest02]),
    followers,
  )
  case before {
    0 -> followers
    _ ->
      dict.upsert(followers, before, fn(after) {
        [row.id, ..option.unwrap(after, [])]
      })
  }
}

/// Every quest behind the quest, however far.
fn behind(followers: Dict(Int, List(Int)), quest_id: Int) -> Set(Int) {
  behind_of(followers, [quest_id], set.new()) |> set.delete(quest_id)
}

fn behind_of(
  followers: Dict(Int, List(Int)),
  quests: List(Int),
  found: Set(Int),
) -> Set(Int) {
  case quests {
    [] -> found
    [quest, ..rest] -> {
      let new =
        dict.get(followers, quest)
        |> result.unwrap([])
        |> list.filter(fn(after) { !set.contains(found, after) })
      behind_of(
        followers,
        list.append(new, rest),
        list.fold(new, found, set.insert),
      )
    }
  }
}

pub fn set_aside(
  tables tables: table_store.Tables,
  aside aside: List(quest_plan.Aside),
) -> List(SetAside) {
  let followers = followers(tables)
  list.map(aside, fn(set) {
    SetAside(
      quest_id: set.quest_id,
      tag: kind_tag(set.kind),
      words: set.reason,
      own: worth(tables, set.quest_id),
      behind: total(tables, set.to_list(behind(followers, set.quest_id))),
    )
  })
}

/// The client's codes of `CanAcceptQuest` the report names.
const level_code = 3

const prerequisite_quest_code = 8

const prerequisite_row_code = 12

/// The leg's refused quests by reason, in the order the reasons first come; with `moved_on`,
/// the offered quests not set aside are the ones left behind.
pub fn never_offered(
  tables tables: table_store.Tables,
  refusals refusals: quest_plan.Refusals,
  aside aside: List(quest_plan.Aside),
  moved_on moved_on: Bool,
) -> List(NeverOffered) {
  let followers = followers(tables)
  let held_back =
    list.map(aside, fn(set) { #(set.quest_id, behind(followers, set.quest_id)) })
  let refused =
    list.filter_map(refusals.refused, fn(refusal) {
      case refusal {
        quest_plan.Declined(quest_id:, code:) if code == level_code ->
          Ok(#("level too low", quest_id))
        quest_plan.Declined(quest_id:, code:)
          if code == prerequisite_quest_code
        -> {
          let blocker =
            list.find(held_back, fn(held) { set.contains(held.1, quest_id) })
          case blocker {
            Ok(#(blocker, _)) ->
              Ok(#(
                "behind set-aside quest " <> int.to_string(blocker),
                quest_id,
              ))
            Error(Nil) -> Ok(#("prerequisite quest missing", quest_id))
          }
        }
        quest_plan.Declined(quest_id:, code:) if code == prerequisite_row_code ->
          Ok(#("Prerequisite row", quest_id))
        quest_plan.Declined(quest_id:, code:) ->
          case refusal_kind.of_code(code:) {
            Ok(refusal_kind.NotMentioned) ->
              Ok(#("its call has not rung", quest_id))
            _ ->
              Ok(#("refused with client code " <> int.to_string(code), quest_id))
          }
        quest_plan.GiverNotSpawned(quest_id:, ..) ->
          Ok(#("giver not spawned", quest_id))
        quest_plan.GiverHidden(quest_id:, hidden:) ->
          Ok(#(hidden_words(hidden), quest_id))
        quest_plan.NotRead(quest_id:, ..) ->
          Ok(#("the server's check cannot decide it", quest_id))
        quest_plan.NoDoor(quest_id:, to:) ->
          Ok(#(quest_plan.no_door_words(to:), quest_id))
        quest_plan.OutsideFamily(..) | quest_plan.ChecksUnreadable(..) ->
          Error(Nil)
      }
    })
  let left = case moved_on {
    False -> []
    True -> {
      let set_aside = set.from_list(list.map(aside, fn(set) { set.quest_id }))
      list.filter(refusals.offered, fn(quest) {
        !set.contains(set_aside, quest)
      })
      |> list.map(fn(quest) { #("not needed", quest) })
    }
  }
  let all = list.append(refused, left)
  list.map(list.unique(list.map(all, fn(one) { one.0 })), fn(reason) {
    let quests = list.key_filter(all, reason)
    NeverOffered(reason:, quests:, experience: total(tables, quests))
  })
}

/// The reason of a quest whose givers stand and are hidden from the bot.
fn hidden_words(hidden: List(#(Int, Int))) -> String {
  "giver "
  <> string.join(
    list.map(hidden, fn(one) {
      "Creature2 "
      <> int.to_string(one.0)
      <> " hidden by Prerequisite "
      <> int.to_string(one.1)
    }),
    ", ",
  )
}

fn kind_tag(kind: aside_kind.Kind) -> Tag {
  case kind {
    aside_kind.NoGiver
    | aside_kind.NoSpawnRow
    | aside_kind.NoTerminal
    | aside_kind.NoReceiver
    | aside_kind.UnknownQuest
    | aside_kind.NeedsRide
    | aside_kind.EventNotStarted -> Server
    aside_kind.UnhandledObjective
    | aside_kind.NoToolUnit
    | aside_kind.GroupCreature
    | aside_kind.NothingToFight
    | aside_kind.RepeatedDeath
    | aside_kind.TooDear
    | aside_kind.BagsFull -> Bot
    aside_kind.NoUnitStands
    | aside_kind.UnitsFighting
    | aside_kind.StuckAfterTheLanding
    | aside_kind.HeldObjective
    | aside_kind.NoCollectSource
    | aside_kind.NoChecklistWay
    | aside_kind.NoVirtualWay
    | aside_kind.WaitsOnQuest
    | aside_kind.NoCastPlace
    | aside_kind.NoZoneMarker
    | aside_kind.EventLost
    | aside_kind.EventWonUncounted -> NotSettled
  }
}

/// Whose fault a stop is, none for a stop that is the route's end.
pub fn tag(ending ending: Ending) -> Option(Tag) {
  case ending {
    RuleStopped(reason:) ->
      case reason {
        route_bot.Reached | route_bot.LegDone(..) -> None
        route_bot.QuestBound(..)
        | route_bot.MinuteBound(..)
        | route_bot.FareShort(..) -> Some(Bot)
        route_bot.LevelShort(why:) -> Some(hunt_tag(why))
      }
    BotStopped(stop:) -> Some(stop_tag(stop))
    Stuck(..) -> Some(NotSettled)
    Overdue(..) | BotCrashed(..) -> Some(Bot)
    ServerFailed(..) -> Some(Server)
  }
}

fn hunt_tag(why: route_bot.NoHunt) -> Tag {
  case why {
    route_bot.KillBound(..)
    | route_bot.HuntOver(end: bot_state.DiedTooOften)
    | route_bot.HuntOver(end: bot_state.CouldNotFight(..)) -> Bot
    route_bot.NoPrey | route_bot.HuntOver(end: bot_state.NoPreyStands) ->
      NotSettled
  }
}

fn stop_tag(stop: stops.Stop) -> Tag {
  case stop {
    stops.NoFightingAbility(..)
    | stops.PressRefused(..)
    | stops.PressRefusedDead(..)
    | stops.NoChoiceOffered(..)
    | stops.ChoiceRefused(..)
    | stops.RepeatedDeath(..)
    | stops.GroupCreature(..)
    | stops.NoCreatureToFight(..)
    | stops.TooDear(..)
    | stops.BarRefused(..)
    | stops.TurretFlowNotOnARealClock(..) -> Bot
    stops.MissingSpawn(..)
    | stops.QuestGranted(..)
    | stops.EventNotStarted(..) -> Server
    stops.NoUnitStands(..)
    | stops.UnitsStayedFighting(..)
    | stops.StuckAfterTheLanding(..)
    | stops.RideRefused(..)
    | stops.ChargeNotBroken(..)
    | stops.EventLost(..)
    | stops.EventWonUncounted(..)
    | stops.HeldTooLong(..) -> NotSettled
    stops.ServerRefused(code:, ..) -> kind_tag(bag_keeping.kind(code:))
    stops.Unplayable(reason:) ->
      quest_plan.set_aside_kind(reason:)
      |> option.map(kind_tag)
      |> option.unwrap(NotSettled)
  }
}

/// What the worker of a run sends its collector.
pub opaque type Event {
  Told(note: Note)
  Ended(ending: Ending)
  Gone(reason: String)
}

/// The clock the wall limit is read by, and how the next event is waited for.
pub type Hooks {
  Hooks(
    now_ms: fn() -> Int,
    receive: fn(process.Selector(Event), Option(Int)) -> Result(Event, Nil),
  )
}

/// The BEAM's own clock and mailbox.
pub fn real_hooks() -> Hooks {
  Hooks(now_ms: runtime.monotonic_ms, receive: bot_worker.received)
}

type Collecting {
  Collecting(gathered: Gathered, ending: Option(Ending))
}

/// Runs `work` in a worker of its own, which tells what it does, and gives what was told and
/// how the run ended: the work's own ending, or that of a crash or of the wall limit.
pub fn collected(
  hooks hooks: Hooks,
  limit_ms limit_ms: Int,
  work work: fn(fn(Note) -> Nil) -> Ending,
) -> #(Gathered, Ending) {
  let events = process.new_subject()
  let started = hooks.now_ms()
  let #(worker, monitor) =
    bot_worker.spawn_monitored(fn() { played(events, work) })
  let selector =
    process.new_selector()
    |> process.select(events)
    |> process.select_specific_monitor(monitor, fn(down) {
      Gone(reason: runtime.describe_exit(runtime.down_reason(down)))
    })
  bot_worker.collect(
    collector: bot_worker.Collector(
      worker:,
      deadline: started + limit_ms,
      now_ms: hooks.now_ms,
      receive: hooks.receive(selector, _),
    ),
    state: Collecting(gathered: new(), ending: None),
    step: fn(state, event) { collecting(state, event, limit_ms) },
  )
}

fn played(events: Subject(Event), work: fn(fn(Note) -> Nil) -> Ending) -> Nil {
  let tell = fn(note) { process.send(events, Told(note:)) }
  let ending = case bot_worker.guarded(fn() { work(tell) }) {
    Ok(ending) -> ending
    Error(failure) -> ServerFailed(words: string.inspect(failure))
  }
  process.send(events, Ended(ending:))
}

/// One event of the worker. The first ending stands: the worker's own, or the limit's.
fn collecting(
  state: Collecting,
  event: Result(Event, Nil),
  limit_ms: Int,
) -> bot_worker.Step(Collecting, #(Gathered, Ending)) {
  let on = fn(state) {
    bot_worker.Step(state:, stop_worker: False, verdict: None)
  }
  let ended = fn(ending) { option.or(state.ending, Some(ending)) }
  case event {
    Ok(Told(note:)) -> {
      let gathered = noted(state.gathered, note)
      let peak_bytes = int.max(gathered.peak_bytes, total_memory())
      on(Collecting(..state, gathered: Gathered(..gathered, peak_bytes:)))
    }
    Ok(Ended(ending:)) -> on(Collecting(..state, ending: ended(ending)))
    Ok(Gone(reason:)) -> {
      let ending = option.unwrap(state.ending, BotCrashed(words: reason))
      bot_worker.Step(
        state:,
        stop_worker: False,
        verdict: Some(#(state.gathered, ending)),
      )
    }
    Error(Nil) ->
      bot_worker.Step(
        state: Collecting(..state, ending: ended(Overdue(limit_ms:))),
        stop_worker: True,
        verdict: None,
      )
  }
}

@external(erlang, "terrain_walk_ffi", "total_bytes")
fn total_memory() -> Int

/// The run as one line of nine fields with a tab between two: the level with no stand-in (a
/// dash for a run that began with a typed level), the level reached, both with their part in
/// hundredths, `yes` for a run that reached its leg's end or the top level and `no` for any
/// other, the experience short of the top level, the quests done, the deaths, the share of
/// experience from kills in whole percent, the minutes of `ms` and what stopped the run.
/// `Error(Nil)` for a level with no XpPerLevel row.
pub fn result_line(
  tables tables: table_store.Tables,
  gathered gathered: Gathered,
  ending ending: Ending,
  ms ms: Int,
) -> Result(String, Nil) {
  let least = fn(level) {
    character_experience.entering(tables:, level:, saved: None)
  }
  let began =
    list.find_map(gathered.stand_ins, fn(stand_in) {
      case stand_in {
        TypedLevel(level:) -> Ok(level)
        _ -> Error(Nil)
      }
    })
    |> result.unwrap(1)
  use began_with <- result.try(least(began))
  use top <- result.try(least(route_bot.top_level))
  let total = began_with + total_earned(gathered)
  use unaided <- result.try(case gathered.unaided {
    SoFar -> with_part(least, gathered.reached, total)
    UpTo(level:, earned:) -> with_part(least, level, began_with + earned)
    FromTypedLevel -> Ok("-")
  })
  use reached <- result.map(with_part(least, gathered.reached, total))
  let done = case ending {
    RuleStopped(reason: route_bot.Reached)
    | RuleStopped(reason: route_bot.LegDone(..)) -> "yes"
    _ -> "no"
  }
  [
    unaided,
    reached,
    done,
    int.to_string(int.max(top - total, 0)),
    int.to_string(set.size(gathered.done)),
    int.to_string(list.length(gathered.deaths)),
    int.to_string(share_of_kills(experience(gathered))),
    int.to_string({ ms + 30_000 } / 60_000),
    stopped_words(ending)
      |> string.replace("\n", " ")
      |> string.replace("\t", " "),
  ]
  |> string.join("\t")
}

/// The level with the part of it that `total` experience has passed, as `49.85`: hundredths of
/// the way from its least experience to the next level's, never the next level itself.
fn with_part(
  least: fn(Int) -> Result(Int, Nil),
  level: Int,
  total: Int,
) -> Result(String, Nil) {
  use part <- result.map(case level >= route_bot.top_level {
    True -> Ok(0)
    False -> {
      use floor <- result.try(least(level))
      use next <- result.map(least(level + 1))
      let span = next - floor
      int.clamp({ { total - floor } * 100 + span / 2 } / span, min: 0, max: 99)
    }
  })
  int.to_string(level)
  <> "."
  <> string.pad_start(int.to_string(part), to: 2, with: "0")
}

/// What stopped the run, with whose fault it is.
fn stopped_words(ending: Ending) -> String {
  ending_words(ending)
  <> case tag(ending) {
    Some(tag) -> " [" <> tag_words(tag) <> "]"
    None -> ""
  }
}

/// The report in words.
pub fn render(
  tables tables: table_store.Tables,
  gathered gathered: Gathered,
  ending ending: Ending,
) -> String {
  let unaided = case headline(gathered) {
    Some(level) -> int.to_string(level)
    None -> "none (the run began with a typed level)"
  }
  [
    [
      "Level with no stand-in: " <> unaided,
      "Level with stand-ins: " <> int.to_string(gathered.reached),
      "Stopped: " <> stopped_words(ending),
      "Quests done: " <> int.to_string(set.size(gathered.done)),
      "Peak memory: "
        <> int.to_string(gathered.peak_bytes / 1_048_576)
        <> " MiB",
      "Inside a zone the bot moves in one frame: it walks no way and meets no creature on it.",
    ],
    start_zone_section(gathered),
    section("Stand-ins", stand_in_lines(gathered)),
    section("Respawn waits", wait_lines(gathered)),
    section("Deaths", death_lines(gathered)),
    section("Creatures left out", left_alone_lines(gathered)),
    section("Prey passed over as too dear", passed_over_lines(gathered)),
    section("Telegraphs by spell", telegraph_lines(gathered)),
    section("Fights", fought_lines(gathered.fought)),
    section("Tiers and AMPs saved", kit_lines(gathered)),
    gear_section(gathered),
    section("Experience by level and source", experience_lines(gathered)),
    section("Quests set aside", aside_lines(tables, gathered)),
    list.flat_map(list.reverse(gathered.legs), leg_lines(tables, gathered, _)),
  ]
  |> list.flatten
  |> string.join("\n")
}

/// One line for each wait for a removed unit to respawn, in the order waited.
fn wait_lines(gathered: Gathered) -> List(String) {
  list.map(list.reverse(gathered.waits), fn(wait) {
    let #(creature_ids, ms) = wait
    int.to_string(ms)
    <> " ms for Creature2 "
    <> string.join(list.map(creature_ids, int.to_string), " or ")
  })
}

/// One line for each death of the bot's unit, in the order died.
fn death_lines(gathered: Gathered) -> List(String) {
  list.map(list.reverse(gathered.deaths), fn(death) {
    let #(died, level, strikers) = death
    let doing = case died {
      bot_state.OnStep(quest_id: Some(quest_id)) ->
        "on quest " <> int.to_string(quest_id)
      bot_state.OnStep(quest_id: None) -> "on a step of no quest"
      bot_state.Hunting(..) -> "hunting"
      bot_state.AtExit -> "at the exit"
    }
    let by = case strikers {
      [] -> "no unit the bot read of"
      _ -> "Creature2 " <> string.join(list.map(strikers, int.to_string), ", ")
    }
    doing <> " at level " <> int.to_string(level) <> ", struck by " <> by
  })
}

/// One line for each creature left out of a slay.
fn left_alone_lines(gathered: Gathered) -> List(String) {
  list.map(gathered.left_alone, fn(left) {
    "Creature2 "
    <> int.to_string(left.0)
    <> ": "
    <> fight_plan.left_words(why: left.1)
    <> " it"
  })
}

/// One line for each creature and level at which a unit of it was passed over.
fn passed_over_lines(gathered: Gathered) -> List(String) {
  set.to_list(gathered.passed_over)
  |> list.sort(fn(left, right) {
    int.compare(left.1, right.1)
    |> order.break_tie(int.compare(left.0, right.0))
  })
  |> list.map(fn(passed) {
    "Creature2 "
    <> int.to_string(passed.0)
    <> " at level "
    <> int.to_string(passed.1)
  })
}

/// One line for each accepted save of the bar: its level, each ability's tier above 1 by
/// Spell4Base id, and the AMPs by EldanAugmentation id.
fn kit_lines(gathered: Gathered) -> List(String) {
  list.map(list.reverse(gathered.kits), fn(saved) {
    let #(level, kit) = saved
    let tiers =
      list.map(kit.tiers, fn(pick) {
        int.to_string(pick.0) <> " at " <> int.to_string(pick.1)
      })
    let amps = list.map(kit.amps, int.to_string)
    "level "
    <> int.to_string(level)
    <> ": tiers "
    <> string.join(tiers, ", ")
    <> "; AMPs "
    <> string.join(amps, ", ")
  })
}

/// One line for each spell that warned or could not be read, and one for all of them.
fn telegraph_lines(gathered: Gathered) -> List(String) {
  let spells =
    dict.to_list(gathered.telegraphs)
    |> list.sort(fn(left, right) { int.compare(left.0, right.0) })
  let lines =
    list.map(spells, fn(spell) {
      let #(spell4_id, strikes) = spell
      "Spell4 "
      <> int.to_string(spell4_id)
      <> ": "
      <> case strikes {
        Strikes(left: 0, hit: 0, no_time: 0, unread: 1) -> "not read, 1 cast"
        Strikes(left: 0, hit: 0, no_time: 0, unread:) ->
          "not read, " <> int.to_string(unread) <> " casts"
        _ -> strike_words(strikes)
      }
    })
  let all =
    list.fold(spells, no_strikes, fn(all, spell) {
      Strikes(
        left: all.left + { spell.1 }.left,
        hit: all.hit + { spell.1 }.hit,
        no_time: all.no_time + { spell.1 }.no_time,
        unread: 0,
      )
    })
  case lines {
    [] -> []
    _ -> list.append(lines, ["all spells: " <> strike_words(all)])
  }
}

fn strike_words(strikes: Strikes) -> String {
  "left "
  <> int.to_string(strikes.left)
  <> ", hit "
  <> int.to_string(strikes.hit)
  <> ", no time "
  <> int.to_string(strikes.no_time)
}

/// The time and damage of the fights, each damage also a fight minute.
fn fought_lines(fought: Fight) -> List(String) {
  let a_minute = fn(damage: Int) {
    int.to_string(damage)
    <> ", "
    <> int.to_string(int.divide(damage * 60_000, fought.ms) |> result.unwrap(0))
    <> " a fight minute"
  }
  case fought {
    Fight(ms: 0, dealt: 0, taken: 0) -> []
    _ -> [
      "time in the turns of fights: " <> int.to_string(fought.ms) <> " ms",
      "damage dealt: " <> a_minute(fought.dealt),
      "damage taken: " <> a_minute(fought.taken),
    ]
  }
}

fn section(title: String, lines: List(String)) -> List(String) {
  let lines = case lines {
    [] -> ["none"]
    _ -> lines
  }
  ["", title <> ":", ..list.map(lines, fn(line) { "  " <> line })]
}

/// One line for each start zone, how the bot left it; no section for a run with none.
fn start_zone_section(gathered: Gathered) -> List(String) {
  let lines =
    list.map(list.reverse(gathered.start_zones), fn(told) {
      let #(zone, left) = told
      "zone "
      <> int.to_string(zone)
      <> ": "
      <> case left {
        ByExit(creature:, to_zone:) ->
          "left by its exit (Creature2 "
          <> int.to_string(creature)
          <> ") to zone "
          <> int.to_string(to_zone)
        ByFare(to_zone:, exit:) ->
          "left by a fare to zone "
          <> int.to_string(to_zone)
          <> "; "
          <> unused_words(exit)
        NotLeft(exit:) -> "not left; " <> unused_words(exit)
      }
    })
  section_if_any("Start zones", lines)
}

fn unused_words(exit: Unused) -> String {
  case exit {
    Shut(achievement:) ->
      "its exit was shut, achievement "
      <> int.to_string(achievement)
      <> " not earned"
    Tried -> "its exit was pressed and did not move the bot"
    Open -> "its exit was open and not used"
  }
}

/// One line for each item put on or refused, in order; no section for a run with none.
fn gear_section(gathered: Gathered) -> List(String) {
  let lines =
    list.map(list.reverse(gathered.equipped), fn(told) {
      let #(item2_id, refused) = told
      "Item2 "
      <> int.to_string(item2_id)
      <> case refused {
        None -> " put on"
        Some(code) -> " refused with code " <> int.to_string(code)
      }
    })
  section_if_any("Gear", lines)
}

/// `section`, or no section at all for no lines.
fn section_if_any(title: String, lines: List(String)) -> List(String) {
  case lines {
    [] -> []
    _ -> section(title, lines)
  }
}

/// The stand-ins in the order used, the walks summed into one line each.
fn stand_in_lines(gathered: Gathered) -> List(String) {
  list.map(list.reverse(gathered.stand_ins), fn(stand_in) {
    case stand_in {
      Walked(from_zone:, to_zone:, metres:) ->
        "moved in one frame from zone "
        <> int.to_string(from_zone)
        <> " to zone "
        <> int.to_string(to_zone)
        <> ", "
        <> int.to_string(float.round(metres))
        <> " m"
      Granted(credits:) -> "credits granted: " <> int.to_string(credits)
      TypedLevel(level:) -> "level typed: " <> int.to_string(level)
      MarkedDone(quests: []) -> "quests marked done: none"
      MarkedDone(quests:) ->
        "quests marked done: " <> creature_set_reach.numbers(quests)
      Geared(items:) -> "gear worn: " <> int.to_string(items) <> " items"
      Placed(zone:) -> "placed in zone " <> int.to_string(zone)
    }
  })
}

fn experience_lines(gathered: Gathered) -> List(String) {
  let earned = experience(gathered)
  list.map(list.unique(list.map(earned, fn(e) { e.level })), fn(level) {
    let sources =
      list.filter(earned, fn(e) { e.level == level })
      |> list.map(fn(e) {
        source_words(e.kind) <> " " <> int.to_string(e.experience)
      })
    "level "
    <> int.to_string(level)
    <> ": "
    <> string.join(sources, ", ")
    <> " (kills "
    <> int.to_string(kill_share(gathered, level:))
    <> "%)"
  })
}

fn source_words(kind: Int) -> String {
  case kind {
    2 -> "kills"
    3 -> "quests"
    17 -> "events"
    _ -> "source kind " <> int.to_string(kind)
  }
}

/// The quests set aside that the bot did not complete later.
fn still_aside(gathered: Gathered) -> List(quest_plan.Aside) {
  list.filter(gathered.aside, fn(set) {
    !set.contains(gathered.done, set.quest_id)
  })
}

fn aside_lines(tables: table_store.Tables, gathered: Gathered) -> List(String) {
  list.map(set_aside(tables:, aside: still_aside(gathered)), fn(set) {
    "quest "
    <> int.to_string(set.quest_id)
    <> " ["
    <> tag_words(set.tag)
    <> "] own "
    <> int.to_string(set.own)
    <> " XP, behind it "
    <> int.to_string(set.behind)
    <> " XP: "
    <> set.words
  })
}

fn leg_lines(
  tables: table_store.Tables,
  gathered: Gathered,
  leg: Leg,
) -> List(String) {
  let title = "Quests never offered in zone " <> int.to_string(leg.zone)
  let lines = case leg.refusals {
    Error(reason) -> [
      "the plan could not say: " <> quest_plan.describe(reason:),
    ]
    Ok(refusals) ->
      never_offered(
        tables:,
        refusals:,
        aside: still_aside(gathered),
        moved_on: leg.moved_on,
      )
      |> list.map(fn(group) {
        group.reason
        <> ": "
        <> int.to_string(list.length(group.quests))
        <> " quests, "
        <> int.to_string(group.experience)
        <> " XP ("
        <> creature_set_reach.numbers(group.quests)
        <> ")"
      })
  }
  section(title, lines)
}

fn tag_words(tag: Tag) -> String {
  case tag {
    Bot -> "bot"
    Server -> "server"
    NotSettled -> "not settled"
  }
}

fn ending_words(ending: Ending) -> String {
  case ending {
    RuleStopped(reason:) -> reason_words(reason)
    BotStopped(stop:) -> stops.describe(stop:)
    Stuck(words:) -> "stuck at " <> words
    Overdue(limit_ms:) ->
      "the bot was still running after " <> int.to_string(limit_ms) <> " ms"
    ServerFailed(words:) -> "the connection to the server failed: " <> words
    BotCrashed(words:) -> "the bot crashed: " <> words
  }
}

fn reason_words(reason: route_bot.Reason) -> String {
  case reason {
    route_bot.Reached -> "the top level was reached"
    route_bot.QuestBound(quests:) ->
      "the bound of " <> int.to_string(quests) <> " quests"
    route_bot.MinuteBound(minutes:) ->
      "the bound of " <> int.to_string(minutes) <> " minutes"
    route_bot.LegDone(next_level:) ->
      "the leg's end: the next leg begins at level "
      <> int.to_string(next_level)
    route_bot.FareShort(fare:, credits:, kills:) ->
      "the fare of "
      <> int.to_string(fare)
      <> " credits, with "
      <> int.to_string(credits)
      <> " held after "
      <> int.to_string(kills)
      <> " kills"
    route_bot.LevelShort(why:) ->
      "short of the level to go on, and the hunt ended: " <> hunt_words(why)
  }
}

fn hunt_words(why: route_bot.NoHunt) -> String {
  case why {
    route_bot.NoPrey -> "no creature of the level has a spawn here"
    route_bot.KillBound(bound:, kills:) ->
      "the bound of "
      <> int.to_string(bound)
      <> " kills, with "
      <> int.to_string(kills)
      <> " made"
    route_bot.HuntOver(end: bot_state.NoPreyStands) -> "no prey stands"
    route_bot.HuntOver(end: bot_state.DiedTooOften) -> "the bot died too often"
    route_bot.HuntOver(end: bot_state.CouldNotFight(words:)) ->
      "the bot could not fight: " <> words
  }
}
