//// A scripted client that plays a new character through the training simulation by the
//// client's tables: `quest_plan.next` names one unit of work at a time over the quests the
//// server told, this module carries it out and reads what the server wrote. It ends at the
//// landing in the Northern Wilds, or where the caller's `until` holds.
//// The path ends early only at a `Stop`, a limit that the server's own frames, the loaded
//// spawns or the plan name: the quest the entry granted, a loadout with no ability to
//// kill or none to interrupt with, the result of a refused press, a stun that did not break a
//// turret's charge, a creature with no spawn row, a quest or slot the tables give no action
//// for. Past the landing, a stop that names what its quest needs (a creature with no spawn
//// row or no unit standing, a step that cannot go on, a quest or slot with no action) does
//// not end the run: the quest is set aside with the stop's words and the run goes on with
//// the next quest it is offered (`sets_quest_aside`); only a stop that names the bot's unit,
//// loadout or fight ends it. Before the landing a step that cannot go on gives the `Stuck`
//// that names it, and a step that waits on a frame that never comes is named to the test
//// that owns the process (`open_wait`); neither is a stop.
////
//// ```
//// frames ─ quest_plan.hear ─▶ Log ─ quest_plan.next ─▶ Action
////   ▲                                                    │ one unit of work (a helper below)
////   └── settled read ─ judge (read again, at most `awaiting_reads` more) ◀──┘
//// ```
////
//// The bot sends what the client sends and nothing the server did not cause: it moves
//// only to a place or to a unit it sees, answers each 0x636 with 0x635, and reports a
//// zone (0x63A) and its terrain (0xF2) after a projector's move. Time moves only by the
//// `advance` of its `Env`, which the caller gives, so a step waits on the server's
//// frames and never on a fixed time. Each step is named by its quest number.
////
//// Past the landing, a bot whose unit dies answers the server's offer (`death_answer`) and
//// plays the step again; its third death on one quest ends the run (`death_limit`).
////
//// A route (`play_route`) asks its caller before each step what to do (`Turn`): the plan's
//// next action, one kill of a creature, a move to another zone, or the end. It differs from
//// the tutorial's play in these ways:
////
//// - a third death on a quest sets the quest aside and goes on, until a higher level brings
////   it back (`quest_plan.returns`), and its next death then sets it aside again; deaths in a
////   hunt are counted for each level, where the third ends that level's hunt;
//// - a quest set aside is abandoned, and the items a hunt's loot or a turn-in adds to the
////   bags are deleted, quest items apart, so that neither the quest log nor the bags fill
////   (`bag_keeping`);
//// - past the landing, what fights the bot beside a unit whose press is refused in a fight
////   is killed before the press (`press_clearing`);
//// - the fight plan is made again at each level;
//// - between actions the frames read so far are dropped, and what the bot goes on reading of
////   them is kept (`Kept`), so that a long run holds no more frames than one action reads.

import bots/aside_kind
import bots/bag_keeping
import bots/bot_frames
import bots/death_answer
import bots/fight_bot
import bots/fight_plan
import bots/game_client.{type Game}
import bots/item_bot
import bots/press_clearing
import bots/quest_bot
import bots/quest_plan
import bots/silence.{type Silence}
import bots/socket_failure
import bots/soldier_hold
import genesis_prime/character/ability/limited_action_set
import genesis_prime/character/quest/quest as quest_rule
import genesis_prime/character/quest/quest_turn_in
import genesis_prime/data/gap
import genesis_prime/data/kind/spline_kind
import genesis_prime/data/message/ability_tiers
import genesis_prime/data/message/action_set
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/client_control_granted
import genesis_prime/data/message/combat_log_immunity
import genesis_prime/data/message/enter_world
import genesis_prime/data/message/float32
import genesis_prime/data/message/half_float
import genesis_prime/data/message/innate_index_set
import genesis_prime/data/message/interaction_result.{type InteractionResult}
import genesis_prime/data/message/item_added
import genesis_prime/data/message/leave_ride_request
import genesis_prime/data/message/movement_kind_5.{type MovementKind5}
import genesis_prime/data/message/quest_abandon.{QuestAbandon}
import genesis_prime/data/message/quest_objective_progress.{
  type QuestObjectiveProgress,
}
import genesis_prime/data/message/quest_state
import genesis_prime/data/message/rapid_transport_request.{RapidTransportRequest}
import genesis_prime/data/message/resurrection_window.{type ResurrectionWindow}
import genesis_prime/data/message/soldier_event_result.{type SoldierEventResult}
import genesis_prime/data/message/terrain_loaded.{TerrainLoaded}
import genesis_prime/data/message/unit_create_player.{type UnitCreatePlayer}
import genesis_prime/data/message/unit_create_static
import genesis_prime/data/message/unit_destroyed
import genesis_prime/data/message/unit_float_stat_changed
import genesis_prime/data/message/unit_movement
import genesis_prime/data/message/unit_stat_value
import genesis_prime/data/table/class
import genesis_prime/data/table/id.{
  type PathSoldierEventId, Quest2Id, Spell4Id, Spline2Id,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spline2
import genesis_prime/data/world/soldier_event
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/creature/creature_kind
import genesis_prime/shared/creature/creature_route
import genesis_prime/shared/creature/creature_route_book
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/spell/class_resource
import genesis_prime/shared/spell/rapid_transport
import genesis_prime/shared/spell/spell_plan.{type Limits}
import genesis_prime/shared/unit/faction_level
import genesis_prime/shared/unit/player_faction
import genesis_prime/shared/unit/sight
import genesis_prime/shared/unit/unit_fields
import genesis_prime/shared/unit/unit_id_range
import gleam/bool
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/pair
import gleam/result
import gleam/set.{type Set}
import gleam/string
import tools/open_wait

/// What the caller gives the bot to move the world on.
pub type Env {
  Env(
    /// Moves the clock the server's timers run on by that many milliseconds.
    advance: fn(Int) -> Nil,
    /// The monotonic time in milliseconds on the clock `advance` moves.
    now: fn() -> Int,
    /// The rows the bot chooses its fighting abilities by: the plans and areas the server
    /// holds, and its aggro ring.
    rows: fight_plan.Rows,
    /// Returns when the creature of that unit has taken all it was sent, so a timer its
    /// last step started is on the clock.
    settled: fn(Int) -> Nil,
    /// Reads every frame the server has written once its processes have taken all they
    /// were sent (`quest_bot.Reading`), which a connection's own pong does not wait for.
    reading: quest_bot.Reading,
    /// The Creature2 ids the loaded spawn rows hold, or None where the caller cannot say.
    spawns: Option(Set(Int)),
    /// Where each creature's loaded spawns stand in the world the bot lands in (x, y, z):
    /// past the landing the bot goes to them when no unit of the creature stands within
    /// its sight.
    places: Dict(Int, List(#(Float, Float, Float))),
    /// The tables, projector landings and creature kinds the plan reads.
    sources: quest_plan.Sources,
    /// Whether a read that held no answer is the end of the server's writing (`Final`) or
    /// only the answer not yet come (`Open`).
    silence: Silence,
    /// Called with the frames of each read the bot takes in, and the quests it has set aside
    /// so far.
    heard: fn(List(Frame), List(quest_plan.Aside)) -> Nil,
    /// Called when the bot waited this many milliseconds for a unit of one of these
    /// creatures to respawn.
    respawn_waited: fn(List(Int), Int) -> Nil,
  )
}

/// The path played to its end: every frame the server wrote, in the order read,
/// beginning with the entry's, the stop that ended it (none for a plan that finished), the
/// quests the bot set aside on the way, and where each Quest2 quest stands to the final log (the
/// stop of the check that could not be made, when the final log's checks cannot be).
pub type Played {
  Played(
    frames: List(Frame),
    stopped: Option(Stop),
    aside: List(quest_plan.Aside),
    refusals: Result(quest_plan.Refusals, quest_plan.Reason),
  )
}

/// A run that could not go on and is no stop: the step it was in, why, and every frame the
/// server wrote up to it.
pub type Stuck {
  Stuck(step: String, reason: String, frames: List(Frame))
}

/// Why the script ends before its landing, each with the evidence that names it.
pub type Stop {
  /// The entry granted this quest, the first of the other faction's chain.
  QuestGranted(quest_id: Int)
  /// The loadout holds no ability to kill with, or none to interrupt with, by the rows.
  NoFightingAbility(error: fight_plan.PlanError)
  /// The server answered the press with this client cast id with a 0x7fc of these results.
  PressRefused(client_cast_id: Int, results: List(Int))
  /// A press refused as `PressRefused` is, after the server marked the bot's own unit dead
  /// (0x88c) and the bot sent no choice for it: before the landing the bot answers no death,
  /// and past it the server made no offer to answer (`answer_the_death`). `killer` is the
  /// unit that cast the last damage on the bot and its Creature2, when the frames say.
  PressRefusedDead(
    client_cast_id: Int,
    results: List(Int),
    killer: Option(Killer),
  )
  /// The creature has no row among the loaded spawns.
  MissingSpawn(creature_id: Int)
  /// The press of the interrupter was answered, a go of its cast or of a Proxy child it
  /// started named the turret, its cast ran its whole life, and the turret's charge was not
  /// broken: `struck` is every unit those gos named.
  ChargeNotBroken(client_cast_id: Int, struck: List(Int))
  /// The plan ends in a stop: a quest or slot the tables give no action for.
  Unplayable(reason: quest_plan.Reason)
  /// Past the landing, no unit of these creatures stood within sight of any of the nearest of
  /// their spawn rows' places the bot went to.
  NoUnitStands(creature_ids: List(Int))
  /// A spell that asks for a calm target had none: the units of these creatures the bot found
  /// were in a fight at each of its looks (`find_calm`).
  UnitsStayedFighting(creature_ids: List(Int))
  /// After the landing, the step could not go on and names no evidence: the step and why.
  StuckAfterTheLanding(step: String, reason: String)
  /// The server refused the step's accept or hand-in with a generic error (0x106) of this
  /// code.
  ServerRefused(step: String, code: Int)
  /// The bot's unit died this many times on this quest (the limit is a guess that a bot
  /// dying three times at one place will not get through); `killer` is as in
  /// `PressRefusedDead`.
  RepeatedDeath(quest_id: Option(Int), deaths: Int, killer: Option(Killer))
  /// The server offered no choice the bot takes: `choices` is the offered byte of its 0x1b3.
  NoChoiceOffered(choices: Int)
  /// The bot sent this choice of the offered byte and its unit stayed dead: the server wrote
  /// no 0x88c with the dead bit clear in the `frame_count` frames it wrote after it (a refused
  /// 0x15a gets no answer frame).
  ChoiceRefused(choice: Int, offered: Int, frame_count: Int)
  /// The plan reached the turret of this Creature2 while the bot reads an absence as pending
  /// (`silence.Open`, a real socket): the turret flow moves the server's clock and waits on its
  /// processes, which a real socket cannot do, so the bot sent no press for it.
  TurretFlowNotOnARealClock(creature_id: Int)
  /// The quest needs a creature whose difficulty row is made for this many players.
  GroupCreature(creature_id: Int, players: Int)
  /// A route's ride by the rapid transport node did not happen, with what the bot's own
  /// checks of the ride read.
  RideRefused(node_id: Int, why: String)
  /// The server answered the Save of the route's bar with this result of its 0x019D, neither
  /// accepted nor refused for a fight.
  BarRefused(result: Int)
  /// The bot lost this Soldier holdout `soldier_hold.most_losses` times: the 0x67c result of
  /// each loss, in order, a death as FailDeath.
  EventLost(event_id: Int, results: List(Int))
  /// No use of this starter brought the 0x67b of its Soldier holdout.
  EventNotStarted(event_id: Int, starter: Int)
  /// This Soldier holdout was won and its goal did not count: the win went to a closed goal.
  EventWonUncounted(event_id: Int)
}

/// Why a route's hunt at a level, or in a leg, ends.
pub type HuntEnd {
  /// No unit of the prey stood at any place the bot went to, a respawn's wait apart.
  NoPreyStands
  /// The bot's unit died too often hunting at this level.
  DiedTooOften
  /// The fight could not go on.
  CouldNotFight(words: String)
}

/// Where a route stands between two actions. `leg` counts the zones it has moved on to.
pub type Standing {
  Standing(
    level: Int,
    credits: Int,
    has_quest: Bool,
    quests_ended: Int,
    kills_in_leg: Int,
    kills_at_level: Int,
    hunt_over: Option(HuntEnd),
    leg: Int,
    world: Int,
    at: #(Float, Float, Float),
    /// The achievements the server told the bot it completed.
    achievements: Set(Int),
    /// Whether this zone's exit was pressed and did not move the bot.
    exit_tried: Bool,
  )
}

/// The zone a route moves on to, and what is loaded for it.
pub type Onward {
  Onward(
    zone: Int,
    sources: quest_plan.Sources,
    spawns: Option(Set(Int)),
    places: Dict(Int, List(#(Float, Float, Float))),
  )
}

/// What a route has the bot do next.
pub type Turn {
  /// The plan's next action.
  PlayQuest
  /// One kill of a creature of these.
  HuntOne(creatures: List(Int))
  /// A rapid transport to the node, and on in its zone.
  RideTo(node_id: Int, onward: Onward)
  /// One move to the place, and on in its zone.
  WalkTo(place: #(Float, Float, Float), onward: Onward)
  /// A yes at the exit of this Creature2, which moves the bot to the next zone.
  LeaveBy(creature: Int)
  /// The dev command that sets the credits to `total`.
  AskCredits(total: Int)
  EndRoute
}

/// The caller of a route: `turn` decides each step, `left` is told the quests never
/// offered and those set aside when the bot moves on from a zone, and `moved` is asked, of a
/// World the server moved the bot to, for the zone to go on in: none for a move that leaves
/// the bot in its zone's quests.
pub type Route {
  Route(
    turn: fn(Standing) -> Turn,
    moved: fn(Int) -> Option(Onward),
    left: fn(
      Result(quest_plan.Refusals, quest_plan.Reason),
      List(quest_plan.Aside),
    ) -> Nil,
  )
}

/// How a route's character begins.
pub type Begin {
  /// Made new, at the entry of its start zone: the quest the entry is to grant.
  FromCreation(route_start: Int)
  /// Made ready for one leg, past any landing, at this level.
  Prepared(level: Int)
}

/// The stop a creature of this strength is to a player alone, or none.
pub fn group_stop(
  creature_id creature_id: Int,
  strength strength: fight_plan.Strength,
) -> Option(Stop) {
  case strength {
    fight_plan.Solo -> None
    fight_plan.Group(players:) -> Some(GroupCreature(creature_id:, players:))
  }
}

/// The stop the unit is to the bot alone, by the client's Creature2 row of what it was
/// created as and that row's difficulty; none for a unit with no such rows.
fn group_stop_of(bot bot: Bot, unit_id unit_id: Int) -> Option(Stop) {
  let difficulty = {
    use creature_id <- result.try(dict.get(bot.units.creatures, unit_id))
    fight_plan.creature_rows(
      tables: bot.env.sources.tables,
      creature: creature_id,
    )
    |> result.map(fn(rows) { #(creature_id, rows.1) })
  }
  case difficulty {
    Ok(#(creature_id, row)) ->
      group_stop(
        creature_id:,
        strength: fight_plan.strength_of(difficulty: row),
      )
    Error(Nil) -> None
  }
}

/// The unit whose cast last struck the bot and the Creature2 the bot saw it created as.
pub type Killer {
  Killer(unit_id: Int, creature_id: Option(Int))
}

/// The words a stop is recorded and printed in.
pub fn describe(stop stop: Stop) -> String {
  case stop {
    QuestGranted(quest_id:) ->
      "the entry granted quest " <> int.to_string(quest_id)
    NoFightingAbility(error:) -> fight_plan.describe(error:)
    PressRefused(client_cast_id:, results:) ->
      "press "
      <> int.to_string(client_cast_id)
      <> " refused with result "
      <> string.join(list.map(results, int.to_string), " ")
    PressRefusedDead(client_cast_id:, results:, killer:) ->
      describe(stop: PressRefused(client_cast_id:, results:))
      <> ", the bot's unit was dead and the bot sent no choice for it, "
      <> struck_by(killer:)
    MissingSpawn(creature_id:) ->
      "no spawn row of Creature2 " <> int.to_string(creature_id)
    ChargeNotBroken(client_cast_id:, struck:) ->
      "press "
      <> int.to_string(client_cast_id)
      <> " went on units ["
      <> string.join(list.map(struck, int.to_string), " ")
      <> "] and the turret's charge was not broken"
    Unplayable(reason:) -> quest_plan.describe(reason:)
    NoUnitStands(creature_ids:) ->
      "no unit of Creature2 "
      <> string.join(list.map(creature_ids, int.to_string), " or ")
      <> " stands within sight of its spawn rows"
    UnitsStayedFighting(creature_ids:) ->
      "each unit of Creature2 "
      <> string.join(list.map(creature_ids, int.to_string), " or ")
      <> " the bot found was still in a fight after "
      <> int.to_string(calm_waits)
      <> " waits of "
      <> int.to_string(calm_wait_ms)
      <> " ms"
    StuckAfterTheLanding(step:, reason:) ->
      "stuck at " <> step <> ": " <> reason
    ServerRefused(step:, code:) ->
      describe(stop: StuckAfterTheLanding(
        step:,
        reason: bag_keeping.words(code:),
      ))
    RepeatedDeath(quest_id:, deaths:, killer:) ->
      "the bot's unit died "
      <> int.to_string(deaths)
      <> case deaths {
        1 -> " time "
        _ -> " times "
      }
      <> case quest_id {
        Some(quest_id) -> "on quest " <> int.to_string(quest_id)
        None -> "in steps that name no quest"
      }
      <> ", "
      <> struck_by(killer:)
    NoChoiceOffered(choices:) ->
      "the server's offer to the dead bot holds neither Wake Here nor Holocrypt: offered byte "
      <> int.to_string(choices)
    ChoiceRefused(choice:, offered:, frame_count:) ->
      "the bot chose "
      <> int.to_string(choice)
      <> " of the offered byte "
      <> int.to_string(offered)
      <> " and its unit stayed dead: the server wrote "
      <> int.to_string(frame_count)
      <> " frames after the choice and none marked the unit alive"
    TurretFlowNotOnARealClock(creature_id:) ->
      "turret flow not played on a real clock: the bot reached the turret Creature2 "
      <> int.to_string(creature_id)
      <> " and sent no press"
    GroupCreature(creature_id:, players:) ->
      "Creature2 "
      <> int.to_string(creature_id)
      <> " is made for "
      <> int.to_string(players)
      <> " players and the bot plays alone"
    RideRefused(node_id:, why:) ->
      "the ride to taxi node " <> int.to_string(node_id) <> ": " <> why
    BarRefused(result:) ->
      "the server refused the save of the bar with result "
      <> int.to_string(result)
    EventLost(event_id:, results:) ->
      "the bot lost Soldier event "
      <> int.to_string(event_id)
      <> " "
      <> int.to_string(list.length(results))
      <> " times, with the 0x67c results "
      <> string.join(list.map(results, int.to_string), " ")
    EventNotStarted(event_id:, starter:) ->
      "no use of Creature2 "
      <> int.to_string(starter)
      <> " started Soldier event "
      <> int.to_string(event_id)
      <> ": no 0x67b in "
      <> int.to_string(soldier_hold.answer_wait_ms)
      <> " ms"
    EventWonUncounted(event_id:) ->
      "Soldier event "
      <> int.to_string(event_id)
      <> " was won and its goal did not count"
  }
}

/// The words for the unit that last struck the bot's unit, when the frames say.
fn struck_by(killer killer: Option(Killer)) -> String {
  case killer {
    Some(Killer(unit_id:, creature_id:)) ->
      "last struck by unit "
      <> int.to_string(unit_id)
      <> case creature_id {
        Some(creature_id) -> " of Creature2 " <> int.to_string(creature_id)
        None -> " of no Creature2 seen"
      }
    None -> "with no strike on it in the frames"
  }
}

/// The kind a halt of this stop, past the landing, sets its quest aside under, so the run goes
/// on (the stop names what a quest needs); none for a stop that ends the run (it names the
/// bot's unit, loadout, fight or clock: every later turret step would meet the same stop), and
/// for a plan's stop that names no quest. A plan's stop has
/// the kind of its own reason (`quest_plan.set_aside_kind`); a creature with no spawn row is the
/// kind of a receiver with none, which is the same symptom.
pub fn sets_quest_aside(stop stop: Stop) -> Option(aside_kind.Kind) {
  case stop {
    MissingSpawn(..) -> Some(aside_kind.NoSpawnRow)
    NoUnitStands(..) -> Some(aside_kind.NoUnitStands)
    UnitsStayedFighting(..) -> Some(aside_kind.UnitsFighting)
    StuckAfterTheLanding(..) -> Some(aside_kind.StuckAfterTheLanding)
    ServerRefused(code:, ..) -> Some(bag_keeping.kind(code:))
    Unplayable(reason:) -> quest_plan.set_aside_kind(reason:)
    QuestGranted(..)
    | NoFightingAbility(..)
    | PressRefused(..)
    | PressRefusedDead(..)
    | RepeatedDeath(..)
    | NoChoiceOffered(..)
    | ChoiceRefused(..)
    | ChargeNotBroken(..)
    | TurretFlowNotOnARealClock(..)
    | RideRefused(..)
    | BarRefused(..) -> None
    GroupCreature(..) -> Some(aside_kind.GroupCreature)
    EventLost(..) -> Some(aside_kind.EventLost)
    EventNotStarted(..) -> Some(aside_kind.EventNotStarted)
    EventWonUncounted(..) -> Some(aside_kind.EventWonUncounted)
  }
}

/// What the row bot leaves unplayed, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Row bot",
      missing: "the turret flow is not played over a real socket: a bot that treats a quiet window as pending ends at its first turret step with a stop and sends no press",
    ),
    gap.Entry(
      area: "Route bot",
      missing: "an attacker of a Soldier holdout that stands farther from its starter than 40 m and the distance of the bot's strike is not struck, and one that moves farther out during its fight is followed past 40 m",
    ),
    gap.Entry(
      area: "Route bot",
      missing: "an ability of the cast method ChargeRelease or PressHold is never pressed on a route, since each needs a second press the bot does not send",
    ),
  ]
}

/// The presses of the killer that fit in an opening of `opening_ms`, and the time they use
/// from the interrupt: the first goes at the interrupter's linger, each next one a wait
/// later, the last one's go within the opening; one press is made even when none fits.
pub fn opening_presses(
  opening_ms opening_ms: Int,
  interrupter interrupter: fight_plan.Press,
  killer killer: fight_plan.Press,
) -> #(Int, Int) {
  let presses =
    int.max(
      1,
      { opening_ms - interrupter.linger_ms - killer.lands_ms }
        / killer.wait_ms
        + 1,
    )
  #(
    presses,
    interrupter.linger_ms + { presses - 1 } * killer.wait_ms + killer.lands_ms,
  )
}

/// What the frames since an interrupting press show of the turret's charge.
pub type ChargeVerdict {
  /// The server refused the press.
  InterruptRefused
  /// The charge finished, the next phase started, the guard came off and the state landed.
  Broken
  /// The charge broke, and the press strikes damage, but the turret wrote no 'Immune' log.
  ImmunityMissing
  /// The charge stands and a go of the press named the turret: the stun landed and did not
  /// break it. `struck` is every unit those gos named.
  StunnedUnbroken(struck: List(Int))
  /// The charge stands and no go of the press named the turret.
  NotStunned(struck: List(Int))
}

/// The verdict on the frames the server wrote after the press with this client cast id.
pub fn charge_verdict(
  frames frames: List(Frame),
  client_cast_id client_cast_id: Int,
  charge_cast charge_cast: Int,
  guard_cast guard_cast: Int,
  opening_spell4_id opening_spell4_id: Int,
  turret turret: Int,
  strikes_damage strikes_damage: Bool,
) -> ChargeVerdict {
  let events = game_client.casts_in(frames:)
  let broken =
    list.contains(events, game_client.CastFinished(cast_id: charge_cast))
    && game_client.starts_of(events:, spell4_id: opening_spell4_id) != []
    && list.contains(
      game_client.targets_removed_in(frames:),
      #(guard_cast, [turret]),
    )
    && list.any(frames, fn(frame) { frame.message_id == 0x087F })
  case fight_bot.refusals_in(frames:, cast_id: client_cast_id) != [], broken {
    True, _ -> InterruptRefused
    False, True ->
      case strikes_damage && !immunity_shown(frames:, turret:) {
        True -> ImmunityMissing
        False -> Broken
      }
    False, False -> {
      let struck =
        press_go_targets(
          frames:,
          events:,
          press: press_answer(frames:, client_cast_id:),
        )
      case list.contains(struck, turret) {
        True -> StunnedUnbroken(struck:)
        False -> NotStunned(struck:)
      }
    }
  }
}

/// The units named by the gos of the confirmed press's own cast and of the casts its Proxy
/// children start, which name the press's spell as their root (0x7ff): the turret's casts
/// and every other unit's are none of the press's.
fn press_go_targets(
  frames frames: List(Frame),
  events events: List(game_client.CastEvent),
  press press: PressAnswer,
) -> List(Int) {
  case press {
    PressConfirmed(server_cast_id:) -> {
      let spell4_ids =
        list.filter_map(events, fn(event) {
          case event {
            game_client.CastStarted(cast_id:, spell4_id:, ..)
              if cast_id == server_cast_id
            -> Ok(spell4_id)
            _ -> Error(Nil)
          }
        })
      let children =
        list.filter_map(events, fn(event) {
          case event {
            game_client.CastStarted(cast_id:, root_spell4_id:, ..) ->
              case list.contains(spell4_ids, root_spell4_id) {
                True -> Ok(cast_id)
                False -> Error(Nil)
              }
            _ -> Error(Nil)
          }
        })
      let casts = [server_cast_id, ..children]
      list.filter(game_client.go_targets_in(frames:), fn(go) {
        list.contains(casts, go.0)
      })
      |> list.flat_map(fn(go) { go.1 })
    }
    PressRefusedWith(..) | PressUnanswered -> []
  }
}

/// Whether a 0x247 shows the turret immune to a hit (combat log entry type 18).
fn immunity_shown(frames frames: List(Frame), turret turret: Int) -> Bool {
  list.any(frames, fn(frame) {
    frame.message_id == 0x0247
    && result.map(
      combat_log_immunity.read(bit_stream.new_reader(frame.body)),
      fn(read) {
        let #(immunity, _) = read
        immunity.target_unit_id == turret
      },
    )
    |> result.unwrap(or: False)
  })
}

/// How the server answered one press: its confirmation (0x7fd), the results of its refusal
/// (0x7fc) matched by the client cast id, or neither.
pub type PressAnswer {
  PressConfirmed(server_cast_id: Int)
  PressRefusedWith(results: List(Int))
  PressUnanswered
}

/// The server's answer to the press with this client cast id among the frames.
pub fn press_answer(
  frames frames: List(Frame),
  client_cast_id client_cast_id: Int,
) -> PressAnswer {
  let confirmed =
    list.filter_map(game_client.casts_in(frames:), fn(event) {
      case event {
        game_client.CastConfirmed(client_cast_id: id, server_cast_id:)
          if id == client_cast_id
        -> Ok(server_cast_id)
        _ -> Error(Nil)
      }
    })
  case confirmed, fight_bot.refusals_in(frames:, cast_id: client_cast_id) {
    [server_cast_id, ..], _ -> PressConfirmed(server_cast_id:)
    [], [_, ..] as results -> PressRefusedWith(results:)
    [], [] -> PressUnanswered
  }
}

/// Where a creature's units come from: the stored spawn rows of the world data, or the
/// placement the server makes for a quest objective that no stored row serves.
type Source {
  StoredSpawn
  PlacedByObjective
}

/// The stop of a search for units of these creatures: the first creature that has no row
/// among the spawns the caller knows. None when a row exists or the spawns are not known,
/// and the search then waits for the unit.
pub fn missing_spawn(
  spawns spawns: Option(Set(Int)),
  creatures creatures: List(Int),
) -> Option(Stop) {
  case spawns {
    None -> None
    Some(spawned) ->
      case list.any(creatures, set.contains(spawned, _)) {
        True -> None
        False ->
          option.from_result(list.first(creatures))
          |> option.map(fn(creature_id) { MissingSpawn(creature_id:) })
      }
  }
}

/// The reason of a stop on an accept: the server answered the press with no quest state, as it
/// does for an accept it refuses (a refusal is no frame the client reads).
pub fn gave_no_quest_state(quest_id quest_id: Int) -> String {
  "the accept of quest " <> int.to_string(quest_id) <> " gave no quest state"
}

/// Why a step cannot go on, with the bot as it stood, holding every frame the step read: it
/// is stuck for a reason that names no evidence (a failure of the run before the landing),
/// or it reached a stop the script's limits name. Past the landing, a halt that names its
/// quest sets that quest aside and the run goes on from the bot; any other halt ends the
/// run.
type Halt {
  Blocked(bot: Bot, reason: String)
  Stopped(bot: Bot, stop: Stop)
}

/// A position as the client reports it: x, y, z.
type Point =
  #(Float, Float, Float)

/// The distance from a unit at which the bot stands to use it, talk to it or turn in
/// to it: well inside the activate range, which is measured edge to edge less both
/// hit radii.
const use_distance = 1.0

/// How far beyond a Sim-Turret the bot prefers to stand: inside its aggro range of 10, so it
/// charges. A press that does not reach so far is made from the nearest distance it reaches.
const turret_distance = 8.0

/// What the bot has heard of the units around it, kept for the whole session.
pub type Units {
  Units(
    /// The Creature2 of each unit the bot has seen created.
    creatures: Dict(Int, Int),
    /// Where each unit the client holds stands.
    others: game_client.Others,
    /// The units the bot has used up: a unit counts once for an objective.
    spent: Set(Int),
    /// The units that are dead, whichever read the news came in: marked so (0x88c) or created
    /// so (0x262).
    dead: Set(Int),
    /// How many times each unit died while the bot held it alive (0x88c). A unit created dead
    /// died before, and a respawn keeps its unit id, so one unit may die more than once.
    deaths: Dict(Int, Int),
    /// The units the last 0x89a of each says are in a fight, whichever read the news came in.
    fighting: Set(Int),
    /// The faction each unit's 0x262 gave it, the bot's own unit among them.
    factions: Dict(Int, Int),
  )
}

/// Nothing heard of any unit.
pub fn no_units() -> Units {
  Units(
    creatures: dict.new(),
    others: dict.new(),
    spent: set.new(),
    dead: set.new(),
    deaths: dict.new(),
    fighting: set.new(),
    factions: dict.new(),
  )
}

/// Everything the bot keeps between steps.
pub opaque type Bot {
  Bot(
    game: Game,
    env: Env,
    have: BitArray,
    /// The frames read, the latest chunk first.
    chunks: List(List(Frame)),
    units: Units,
    at: Point,
    zone: Int,
    clock: Int,
    /// How far the map's time is ahead of `Env.now`: the most any message read on this map
    /// shows, since one is only ever read after the time it carries. The paths of the units
    /// are timed on the map's.
    map_ahead_ms: Int,
    cast_id: Int,
    own: Int,
    /// The maximum health the player's creation holds (property 7 of its 0x262): what a rest
    /// waits for. A level gained since can only raise it, and a rest then ends at the old one.
    max_health: Int,
    /// What the fights press, chosen from the entry's loadout by `preflight` or
    /// `planned_if_any`, or why there is nothing to press.
    plan: Result(fight_plan.Plan, String),
    /// How long the previous press holds the next press back, until a wait ends it: one rule
    /// for both presses. `pressed` sets it to the cooldown of its own activation spell (the
    /// global cooldown, 1500 ms), and `slay` waits the larger of that and the plan's killer
    /// wait (1250 ms for the Medic, `fight_plan_test`): a press within the previous press's
    /// cooldown is held and answers nothing, so a slay after an activation press needs the
    /// longer of the two.
    held_ms: Int,
    /// What the server told of the quests: every frame read since the entry, in reads.
    log: quest_plan.Log,
    /// Whether the departure's landing was entered: a step that cannot go on after it sets its
    /// quest aside, before it the run fails.
    landed: Bool,
    /// How many 0xAD the bot has entered the world of: one more than this read is a world the
    /// server moved it to (`followed`).
    worlds: Int,
    /// The World of the entry, or of the departure's landing: none for frames that name none.
    /// A move to another one leaves the receivers behind (`turns_in_by_call`).
    world: Option(Int),
    /// The resurrection offer (0x1b3) the server made for the bot's current death: the last
    /// 0x1b3 read when its dead bit is set, none once one with the bit clear follows it or
    /// the bot has answered it.
    offer: Option(ResurrectionWindow),
    /// How many times the bot's unit died, counted by what it was doing: the answers it has
    /// given plus the death in hand.
    deaths: Dict(Died, Int),
    /// The route the bot goes by, none for a play of the tutorial or of one quest.
    going: Option(Going),
    /// The level the fight plan was last made at.
    planned_level: Int,
    /// The units used up for each slot of each quest: a unit used for one objective still
    /// counts for another, and still takes a turn-in.
    used: Dict(#(Int, Option(Int)), Set(Int)),
    /// The used units whose respawn the bot has waited for: each is waited for once.
    waited: Set(Int),
    /// The quest and slot the action being carried out works on, none for a hunt.
    working: Option(#(Int, Option(Int))),
    /// How many chunks had been read when the step sent its accept or hand-in, none for a
    /// step that has sent neither.
    asked: Option(Int),
    /// The leg's zone, while the last report names a zone the bot visited for a goal.
    visiting_from: Option(Int),
    /// The World of the last 0xAD read, none when none was.
    now_world: Option(Int),
    /// The last 0x636 read.
    control: Option(client_control_granted.ClientControlGranted),
    /// The health in the last 0x92f of the bot's own unit, none before one.
    health: Option(Int),
    /// The credits the server last told (0x919, or the entry's 0x25E).
    credits: Int,
    kept: Kept,
    /// The float stats of the bot's own unit, by stat id, from its creation and each 0x935:
    /// Focus (1) and the resource slots.
    pools: Dict(Int, Float),
    /// The bar the server last accepted on a route, none before one.
    bar: Option(Barred),
    /// When each Spell4Base the bot pressed, in a route's fight or to interrupt, is ready
    /// again, by `Env.now`.
    ready_ms: Dict(Int, Int),
    /// How many free strikes in a row the server has refused.
    strikes_refused: Int,
    /// The creatures a slay found standing nowhere, and until when (`fight_plan.emptied`).
    empty: Dict(Int, Int),
    /// What the server last told of each Soldier holdout (`soldier_hold.heard`).
    holdouts: Dict(PathSoldierEventId, soldier_hold.Told),
    /// The starter of the holdout whose attacker the bot fights, so that it stands again
    /// toward it (`soldier_hold.stand_toward`).
    holding: Option(Point),
  )
}

/// A saved bar and the level its open slots were filled at.
type Barred {
  Barred(level: Int, abilities: List(fight_plan.Slotted))
}

/// What a bot's deaths are counted by: the quest of the step it died in (none for a step that
/// names no quest), or the level it was hunting at.
type Died {
  OnStep(quest_id: Option(Int))
  Hunting(level: Int)
  /// At the exit of a start zone.
  AtExit
}

/// What the bot goes on reading of the frames it dropped: the messages its loadout is read
/// from, each unit's creation and its newest moves, and who last struck the bot.
type Kept {
  Kept(
    loadout: List(Frame),
    moves: Dict(Int, #(Frame, List(Frame))),
    killer: Option(Killer),
  )
}

/// Where a route stands: the zones moved on to, the kills made in this one and at one level,
/// the level and reason a hunt ended, the hunts that failed running, whether this zone's exit
/// was tried, the quests completed before the route and the quests abandoned.
type Going {
  Going(
    route: Route,
    leg: Int,
    kills_in_leg: Int,
    level_kills: #(Int, Int),
    hunt_over: Option(#(Int, HuntEnd)),
    failed_hunts: Int,
    exit_tried: Bool,
    completed_before: Int,
    abandoned: Set(Int),
  )
}

/// Plays the path from the world entry (`entry`, the frames up to its 0x1BC and the
/// 0x35C after it, with the bytes beyond them in `have`) by the plan until it finishes at the
/// landing in the Northern Wilds (or, with a zone family in the plan's sources, at the end of
/// the starting zone's quests, after entering the landing as the first world was entered) or
/// `until` holds of what the server told, and gives every frame the server wrote, or the step
/// it stopped at, and the quests it set aside. Past the landing a step that cannot go on sets
/// its quest aside, and one that names the bot is a stop of the run. `route_start` is the quest
/// the caller expects the entry to grant, and `start_zone` the zone the character enters in.
pub fn play(
  game game: Game,
  have have: BitArray,
  entry entry: List(Frame),
  env env: Env,
  route_start route_start: Int,
  start_zone start_zone: Int,
  until until: fn(quest_plan.Log) -> Bool,
) -> Result(Played, Stuck) {
  let bot = at_the_entry(game:, have:, entry:, env:, start_zone:)
  use bot <- step(bot, "enter the simulation", entered)
  use bot <- step(bot, "the quest and the ability the entry gave", preflight(
    _,
    route_start:,
  ))
  go(bot:, until:)
}

/// Plays one quest alone from the entry of a character already made fit for it: the bot
/// answers the entry, lets `prepare` act on the connection (it sends what the quest asks of
/// the player, and the bot reads the answers), then takes the quest as `quest_plan.taking`
/// says (an accept at its givers, or the turn-in of a quest that completes untaken) and
/// plays its slots and its turn-in until `until` holds of what the server told. The bot is
/// past any landing, so a step that cannot go on ends the run with the stop that names it.
/// It gives every frame the server wrote, or the step it stopped at.
pub fn play_quest(
  game game: Game,
  have have: BitArray,
  entry entry: List(Frame),
  env env: Env,
  start_zone start_zone: Int,
  row row: quest2.Quest2,
  prepare prepare: fn(Game) -> Nil,
  until until: fn(quest_plan.Log) -> Bool,
) -> Result(Played, Stuck) {
  let bot = at_the_entry(game:, have:, entry:, env:, start_zone:)
  use bot <- step(bot, "enter the simulation", entered)
  use bot <- step(bot, "the ability of the entry", planned_if_any)
  use bot <- step(bot, "the preparation of the player", fn(bot) {
    prepare(bot.game)
    let began = list.length(bot.chunks)
    Ok(heard_since(bot: settle(bot), began:))
  })
  let bot = Bot(..bot, landed: True)
  let action = quest_plan.taking(sources: bot.env.sources, log: bot.log, row:)
  case action {
    quest_plan.Stop(reason:) -> Ok(played_at(bot:, stop: Unplayable(reason:)))
    _ ->
      step(bot, name_of(action:), carry_out_or_set_aside(_, action:), go(
        _,
        until:,
      ))
  }
}

/// Plays only the search for a unit of one of the creatures, from the entry: the run
/// stops at `missing_spawn` when no creature has a loaded row, else it waits for a unit.
/// It gives every frame the server wrote, or the step it stopped at.
pub fn play_search(
  game game: Game,
  have have: BitArray,
  entry entry: List(Frame),
  env env: Env,
  start_zone start_zone: Int,
  creatures creatures: List(Int),
) -> Result(Played, Stuck) {
  let bot = at_the_entry(game:, have:, entry:, env:, start_zone:)
  use bot <- step(bot, "the search for a unit", fn(bot) {
    use #(bot, _, _) <- result.try(find(bot, creatures, StoredSpawn))
    Ok(bot)
  })
  Ok(played(bot))
}

/// Plays only the press on a unit of the creature as the plan's press makes it, from the
/// entry. It gives every frame the server wrote, or the step it stopped at.
pub fn play_press(
  game game: Game,
  have have: BitArray,
  entry entry: List(Frame),
  env env: Env,
  start_zone start_zone: Int,
  creature creature: Int,
) -> Result(Played, Stuck) {
  let bot = at_the_entry(game:, have:, entry:, env:, start_zone:)
  use bot <- step(bot, "the press", fn(bot) {
    use way <- result.try(
      quest_plan.way_of(tables: bot.env.sources.tables, creature:)
      |> result.replace_error(Blocked(
        bot:,
        reason: "no press of Creature2 " <> int.to_string(creature),
      )),
    )
    press(bot:, ways: [way])
  })
  Ok(played(bot))
}

/// Plays only the slay of `kills` units of the creatures, from the entry: the checks of the
/// entry's loadout, then the fight. It gives every frame the server wrote, or the step it
/// stopped at.
pub fn play_slay(
  game game: Game,
  have have: BitArray,
  entry entry: List(Frame),
  env env: Env,
  route_start route_start: Int,
  start_zone start_zone: Int,
  creatures creatures: List(Int),
  kills kills: Int,
) -> Result(Played, Stuck) {
  let bot = at_the_entry(game:, have:, entry:, env:, start_zone:)
  use bot <- step(bot, "the quest and the ability the entry gave", preflight(
    _,
    route_start:,
  ))
  use bot <- step(bot, "the slay", slay(
    _,
    creatures:,
    kills:,
    slaying: fight_plan.ForHunt,
  ))
  Ok(played(bot))
}

/// Plays a character as far as its route says, from the entry: a new one enters its start
/// zone and plays from the quest the entry grants, a made-ready one stands in its leg's zone
/// at its typed level with no departure to wait for. Before each step the route's `turn` says
/// what to do. Past the landing a step that cannot go on is a stop, as in `play`.
pub fn play_route(
  game game: Game,
  have have: BitArray,
  entry entry: List(Frame),
  env env: Env,
  start_zone start_zone: Int,
  begin begin: Begin,
  route route: Route,
) -> Result(Played, Stuck) {
  let bot = at_the_entry(game:, have:, entry:, env:, start_zone:)
  let started = fn(bot: Bot) {
    roam(
      Bot(
        ..bot,
        max_health: bot_frames.full_health_in(
          frames: frames_of(bot),
          own: bot.own,
          or: bot.max_health,
        ),
        going: Some(Going(
          route:,
          leg: 0,
          kills_in_leg: 0,
          level_kills: #(0, 0),
          hunt_over: None,
          failed_hunts: 0,
          exit_tried: False,
          completed_before: completed(log: bot.log),
          abandoned: set.new(),
        )),
      ),
    )
  }
  use bot <- step(bot, "enter the simulation", entered)
  case begin {
    FromCreation(route_start:) -> {
      use bot <- step(
        bot,
        "the quest and the ability the entry gave",
        preflight(_, route_start:),
      )
      started(bot)
    }
    Prepared(level:) -> {
      let log =
        bot.log |> quest_plan.in_the_zone |> quest_plan.with_level(level:)
      // No frame says this character is in its zone, so the calls that hold are rung here.
      let log = quest_plan.ring(sources: bot.env.sources, log:)
      use bot <- step(
        Bot(..bot, log:, landed: True),
        "the ability of the entry",
        planned_if_any,
      )
      started(bot)
    }
  }
}

fn completed(log log: quest_plan.Log) -> Int {
  list.count(quest_plan.quest_ids(log:), fn(quest_id) {
    quest_plan.state_of(log:, quest_id:) == Some(quest_plan.Completed)
  })
}

/// One turn of a route after another, until its end or a stop.
fn roam(bot: Bot) -> Result(Played, Stuck) {
  use bot <- step(bot, "the world the server moved the bot to", followed)
  use bot <- step(bot, "the ability of the level", tidied)
  case bot.going {
    Some(going) -> turned(bot, going)
    None -> Ok(played(bot))
  }
}

/// The turn the route gives for the plan's next action, carried out.
fn turned(bot: Bot, going: Going) -> Result(Played, Stuck) {
  case quest_plan.next(sources: bot.env.sources, log: bot.log) {
    quest_plan.Pass(..) as pass ->
      roam(Bot(..bot, log: quest_plan.sent(log: bot.log, action: pass)))
    action -> {
      let has_quest = case action {
        quest_plan.Finished | quest_plan.Stop(..) -> False
        _ -> True
      }
      case going.route.turn(standing(bot:, going:, has_quest:)) {
        PlayQuest if has_quest ->
          step(bot, name_of(action:), carry_out_or_set_aside(_, action:), roam)
        PlayQuest | EndRoute -> Ok(played(bot))
        HuntOne(creatures:) -> step(bot, "the hunt", hunt(_, creatures:), roam)
        RideTo(node_id:, onward:) ->
          step(bot, "the ride", ride(_, node_id:, onward:, tries: 2), roam)
        WalkTo(place:, onward:) ->
          step(bot, "the move to the next zone", walk(_, place:, onward:), roam)
        LeaveBy(creature:) -> step(bot, "the exit", leave(_, creature:), roam)
        AskCredits(total:) -> {
          game_client.say(
            game: bot.game,
            text: "!currency 1 " <> int.to_string(total),
            chat_message_id: 1,
          )
          roam(heard_all(bot))
        }
      }
    }
  }
}

fn standing(
  bot bot: Bot,
  going going: Going,
  has_quest has_quest: Bool,
) -> Standing {
  let level = quest_plan.level(log: bot.log)
  Standing(
    level:,
    credits: bot.credits,
    has_quest:,
    quests_ended: completed(log: bot.log)
      - going.completed_before
      + list.length(quest_plan.aside(log: bot.log)),
    kills_in_leg: going.kills_in_leg,
    kills_at_level: case going.level_kills {
      #(at, kills) if at == level -> kills
      _ -> 0
    },
    hunt_over: case going.hunt_over {
      Some(#(at, end)) if at == level -> Some(end)
      _ -> None
    },
    leg: going.leg,
    world: option.unwrap(bot.now_world, 0),
    at: bot.at,
    achievements: quest_plan.achievements(bot.log),
    exit_tried: going.exit_tried,
  )
}

/// The bot after it read all the server has written, with that folded into its log.
fn heard_all(bot: Bot) -> Bot {
  let began = list.length(bot.chunks)
  heard_since(bot: settle(bot), began:)
}

/// The bot between two steps of a route: each quest newly set aside abandoned, each one the
/// level brings back taken up again, the frames read so far dropped and the fight plan made
/// again where the level changed.
fn tidied(bot: Bot) -> Result(Bot, Halt) {
  let bot = abandoned(bot)
  let bot =
    quest_plan.returns(tables: bot.env.sources.tables, log: bot.log)
    |> list.fold(bot, taken_back)
  let bot = case bot.landed && !moved_on(bot:) {
    True -> dropped(bot)
    False -> bot
  }
  case quest_plan.level(log: bot.log) == bot.planned_level {
    True -> Ok(bot)
    False -> planned_if_any(bot)
  }
}

/// The Quest2 flags the client's abandon rule reads (`shared/quest/quest` `can_abandon`): a
/// quest that may not be abandoned, and one that is kept once achieved.
const no_abandon_flag = 0x4000

const kept_when_achieved_flag = 0x8000

/// The bot after it abandoned each quest set aside that it holds and the client would let go.
fn abandoned(bot: Bot) -> Bot {
  case bot.going {
    Some(going) -> abandoning(bot, going)
    None -> bot
  }
}

fn abandoning(bot: Bot, going: Going) -> Bot {
  let fresh =
    quest_plan.aside(log: bot.log)
    |> list.map(fn(aside) { aside.quest_id })
    |> list.filter(fn(quest_id) { !set.contains(going.abandoned, quest_id) })
  let held = list.filter(fresh, abandonable(bot:, quest_id: _))
  case held {
    [] -> bot
    _ -> {
      list.each(held, fn(quest_id) {
        game_client.send_world(
          game: bot.game,
          message_id: quest_abandon.message_id,
          body: game_client.encoded_body(
            quest_abandon.encode(QuestAbandon(quest_id:)),
          ),
        )
      })
      let abandoned = list.fold(held, going.abandoned, set.insert)
      heard_all(Bot(..bot, going: Some(Going(..going, abandoned:))))
    }
  }
}

/// The bot with a quest its level brought back: its deaths are counted from none, and one it
/// had abandoned has its used units free and is abandoned again if it is set aside again.
fn taken_back(bot: Bot, quest_id: Int) -> Bot {
  let had_abandoned =
    option.map(bot.going, fn(going) { set.contains(going.abandoned, quest_id) })
  let used = case had_abandoned {
    Some(True) -> dict.filter(bot.used, fn(at, _) { at.0 != quest_id })
    Some(False) | None -> bot.used
  }
  let bot =
    going_on(bot, fn(going) {
      Going(..going, abandoned: set.delete(going.abandoned, quest_id))
    })
  Bot(
    ..bot,
    used:,
    deaths: dict.delete(bot.deaths, OnStep(quest_id: Some(quest_id))),
    log: quest_plan.returned(log: bot.log, quest_id:),
  )
}

fn abandonable(bot bot: Bot, quest_id quest_id: Int) -> Bool {
  case
    quest2.get(tables: bot.env.sources.tables, id: Quest2Id(quest_id)),
    quest_plan.state_of(log: bot.log, quest_id:)
  {
    Ok(row), Some(quest_plan.Accepted) ->
      !quest_row.has_flag(flags: row.flags, flag: no_abandon_flag)
    Ok(row), Some(quest_plan.Achieved) ->
      !quest_row.has_flag(flags: row.flags, flag: no_abandon_flag)
      && !quest_row.has_flag(flags: row.flags, flag: kept_when_achieved_flag)
    _, _ -> False
  }
}

/// The most newest moves of one unit the bot keeps past a drop: a bound of this bot's own.
const moves_kept = 32

/// The bot with the frames it read so far dropped, keeping what it goes on reading of them. A
/// bot drops them only between two actions, and only once it has entered every world they name.
fn dropped(bot: Bot) -> Bot {
  let frames = frames_of(bot)
  let loadout =
    list.filter(frames, fn(frame) {
      frame.message_id == item_added.message_id
      || frame.message_id == action_set.message_id
      || frame.message_id == innate_index_set.message_id
      || frame.message_id == ability_tiers.message_id
    })
  Bot(
    ..bot,
    chunks: [],
    worlds: 0,
    kept: Kept(
      loadout: list.append(bot.kept.loadout, loadout),
      moves: list.fold(frames, bot.kept.moves, moved),
      killer: killer_of(bot:),
    ),
  )
}

/// The units' creations and newest moves after one frame.
fn moved(
  moves: Dict(Int, #(Frame, List(Frame))),
  frame: Frame,
) -> Dict(Int, #(Frame, List(Frame))) {
  case frame.message_id {
    0x0262 ->
      case game_client.created_unit(body: frame.body) {
        Ok(game_client.CreatureCreated(unit:)) ->
          dict.insert(moves, unit.unit_id, #(frame, []))
        _ -> moves
      }
    0x0638 -> {
      use moves, moved <- list.fold(
        bot_frames.decoded(
          [frame],
          unit_movement.message_id,
          unit_movement.decode,
        ),
        moves,
      )
      case dict.get(moves, moved.unit_id) {
        Ok(#(created, newest)) ->
          dict.insert(moves, moved.unit_id, #(
            created,
            list.take([frame, ..newest], moves_kept),
          ))
        Error(Nil) -> moves
      }
    }
    0x0355 ->
      bot_frames.decoded(
        [frame],
        unit_destroyed.message_id,
        unit_destroyed.decode,
      )
      |> list.fold(moves, fn(moves, destroyed) {
        dict.delete(moves, destroyed.unit_id)
      })
    _ -> moves
  }
}

/// The wait for a removed unit to respawn, in milliseconds of the server's time.
const corpse_respawn_ms = 60_000

/// `first`, or, when it found no unit standing, `waits` holds and the bot's unit is alive,
/// what `again` gives a respawn's wait later.
fn after_a_respawn(
  first: Result(found, Halt),
  waits waits: fn(Bot) -> Bool,
  again again: fn(Bot) -> Result(found, Halt),
) -> Result(found, Halt) {
  case first {
    Error(Stopped(bot: empty, stop: NoUnitStands(creature_ids:))) -> {
      use <- bool.guard(
        when: is_dead(bot: empty) || !waits(empty),
        return: first,
      )
      empty.env.advance(corpse_respawn_ms)
      empty.env.respawn_waited(creature_ids, corpse_respawn_ms)
      again(empty)
    }
    _ -> first
  }
}

/// The hunts that may fail running, for another reason than an empty place, before the bot
/// gives up hunting at the level: a guess.
const failed_hunts_limit = 3

/// One kill of a creature of these, its loot taken and the items of it deleted
/// (`delete_added`), so that only the money stays. With no unit at any of their places
/// the bot waits one respawn and looks once more; a wait its first look made for a unit it
/// had used up is that one.
fn hunt(bot: Bot, creatures creatures: List(Int)) -> Result(Bot, Halt) {
  let bot =
    Bot(..bot, working: None, units: Units(..bot.units, spent: set.new()))
  let before = bot.units.deaths
  let level = quest_plan.level(log: bot.log)
  let began = list.length(bot.chunks)
  let slain = fn(bot) {
    slay(bot:, creatures:, kills: 1, slaying: fight_plan.ForHunt)
  }
  let hunted =
    after_a_respawn(
      slain(bot),
      waits: fn(empty) { empty.waited == bot.waited },
      again: fn(empty) { slain(settle(empty)) },
    )
  case hunted {
    Ok(bot) -> {
      game_client.loot_vacuum(game: bot.game)
      let vacuumed = list.length(bot.chunks)
      let bot = settle(bot)
      let bot = delete_added(bot, frames: read_since(bot:, began: vacuumed))
      let bot = heard_since(bot:, began:)
      let kills = kills_since(units: bot.units, creatures:, before:)
      let bot = counted(bot, level:, kills:)
      case is_dead(bot:) {
        False -> Ok(bot)
        True ->
          died_hunting(
            bot,
            Blocked(bot:, reason: "the bot's unit died in the hunt"),
          )
      }
    }
    Error(halt) -> {
      let halt = heard_by_halt(halt:, began:)
      let halted = halted_bot(halt)
      case is_dead(bot: halted), halt {
        True, _ -> died_hunting(halted, halt)
        False, Stopped(stop: NoUnitStands(..), ..) ->
          Ok(hunt_ended(halted, NoPreyStands))
        False, Stopped(stop:, ..) ->
          case sets_quest_aside(stop:) {
            None -> Error(halt)
            Some(_) -> Ok(hunt_failed(halted, describe(stop:)))
          }
        False, Blocked(reason:, ..) -> Ok(hunt_failed(halted, reason))
      }
    }
  }
}

/// The bot with its route's state changed; a bot with no route has none to change.
fn going_on(bot: Bot, change: fn(Going) -> Going) -> Bot {
  Bot(..bot, going: option.map(bot.going, change))
}

/// The route's counts after a hunt that killed this many at the level.
fn counted(bot: Bot, level level: Int, kills kills: Int) -> Bot {
  use going <- going_on(bot)
  let at_level = case going.level_kills {
    #(at, made) if at == level -> made
    _ -> 0
  }
  Going(
    ..going,
    kills_in_leg: going.kills_in_leg + kills,
    level_kills: #(level, at_level + kills),
    failed_hunts: 0,
  )
}

/// The route with its hunt at this level ended for this reason.
fn hunt_ended(bot: Bot, end: HuntEnd) -> Bot {
  let level = quest_plan.level(log: bot.log)
  use going <- going_on(bot)
  Going(..going, hunt_over: Some(#(level, end)), failed_hunts: 0)
}

/// The route with one more hunt failed; at the limit its hunt at this level is ended.
fn hunt_failed(bot: Bot, words: String) -> Bot {
  let bot =
    going_on(bot, fn(going) {
      Going(..going, failed_hunts: going.failed_hunts + 1)
    })
  case bot.going {
    Some(going) if going.failed_hunts >= failed_hunts_limit ->
      hunt_ended(bot, CouldNotFight(words:))
    _ -> bot
  }
}

/// The bot brought back from a death in a hunt: the third at one level ends that level's hunt.
fn died_hunting(bot: Bot, halt: Halt) -> Result(Bot, Halt) {
  answered_up_to_the_limit(
    bot:,
    died: Hunting(level: quest_plan.level(log: bot.log)),
    halt:,
    at_the_limit: hunt_ended(_, DiedTooOften),
  )
}

/// The bot brought back from a death that is no quest's: at the limit of them, what it died
/// at is given up.
fn answered_up_to_the_limit(
  bot bot: Bot,
  died died: Died,
  halt halt: Halt,
  at_the_limit at_the_limit: fn(Bot) -> Bot,
) -> Result(Bot, Halt) {
  use bot <- result.map(answer_the_death(bot:, died:, halt:))
  case times_died(bot:, died:) >= death_limit {
    True -> at_the_limit(bot)
    False -> bot
  }
}

fn times_died(bot bot: Bot, died died: Died) -> Int {
  result.unwrap(dict.get(bot.deaths, died), or: 0)
}

/// One move to a place in the next zone, its zone and terrain reported as after a projector's
/// move, and on with what is loaded for it.
fn walk(
  bot: Bot,
  place place: Point,
  onward onward: Onward,
) -> Result(Bot, Halt) {
  let bot = move(bot, to: place)
  game_client.report_zone(game: bot.game, old: bot.zone, new: onward.zone)
  load_terrain(bot, zone: onward.zone)
  let refusals = left_behind(bot)
  Ok(arrived(heard_all(Bot(..bot, zone: onward.zone)), onward:, refusals:))
}

/// Leaves by the exit, with the units used for the goals before it free again. A death there
/// is answered as a hunt's is, and the third leaves the exit tried for this zone, as does
/// every other way of not moving: no unit stands, no answer, a refused press, a cast that
/// opens no question, a yes that moves nobody (`zone_exit.StepsUndone`).
fn leave(bot: Bot, creature creature: Int) -> Result(Bot, Halt) {
  let bot =
    Bot(..bot, working: None, units: Units(..bot.units, spent: set.new()))
  let began = list.length(bot.chunks)
  let #(bot, halt) = case yes_to_exit(bot, creature:) {
    Ok(bot) -> #(bot, Blocked(bot:, reason: "the bot's unit died at the exit"))
    Error(halt) -> #(halted_bot(halt), halt)
  }
  use <- bool.guard(when: moved_on(bot:), return: Ok(bot))
  case is_dead(bot:) {
    False -> Ok(exit_tried(bot))
    True ->
      answered_up_to_the_limit(
        bot:,
        died: AtExit,
        halt: heard_by_halt(halt:, began:),
        at_the_limit: exit_tried,
      )
  }
}

/// Presses the exit, says yes (0x805 with result 1) and looks for the move (0xAD). Where the
/// silence is `Open` the move is looked for until the wait runs out.
fn yes_to_exit(bot: Bot, creature creature: Int) -> Result(Bot, Halt) {
  use #(bot, cast_id, _) <- result.try(pressed(bot, creatures: [creature]))
  use spell4_base_id <- result.map(
    quest_plan.cast_interaction_base(
      sources: bot.env.sources,
      log: bot.log,
      creature:,
    )
    |> result.replace_error(Blocked(
      bot:,
      reason: "the exit's cast opens no question",
    )),
  )
  let #(answered, have) =
    quest_bot.answer_window(
      game: bot.game,
      have: bot.have,
      read: bot.env.reading,
      cast_id:,
      spell4_base_id:,
      result: interaction_result.Succeeded,
    )
  let bot = timers_fired(took(bot:, frames: answered.frames, have:))
  case
    waited_out_since(
      bot:,
      since: silence.clock(silence: bot.env.silence),
      found: moved_on,
    )
  {
    Ok(bot) -> bot
    Error(unfound) -> unfound.state
  }
}

fn exit_tried(bot: Bot) -> Bot {
  use going <- going_on(bot)
  Going(..going, exit_tried: True)
}

/// The bot after the server's timers of 0 ms fired and it read what they wrote: a yes that
/// moves the player to another map starts one.
fn timers_fired(bot: Bot) -> Bot {
  bot.env.advance(0)
  settle(bot)
}

/// The quests never offered in the zone the bot is leaving.
fn left_behind(bot: Bot) -> Result(quest_plan.Refusals, quest_plan.Reason) {
  quest_plan.refused(sources: bot.env.sources, log: bot.log)
}

/// The bot in its next zone: the route told what it leaves behind, the new zone's sources
/// loaded and the hunt begun afresh.
fn arrived(
  bot: Bot,
  onward onward: Onward,
  refusals refusals: Result(quest_plan.Refusals, quest_plan.Reason),
) -> Bot {
  case bot.going {
    Some(going) -> going.route.left(refusals, quest_plan.aside(log: bot.log))
    None -> Nil
  }
  let bot =
    going_on(bot, fn(going) {
      Going(
        ..going,
        leg: going.leg + 1,
        kills_in_leg: 0,
        level_kills: #(0, 0),
        hunt_over: None,
        failed_hunts: 0,
        exit_tried: False,
      )
    })
  let deaths =
    dict.filter(bot.deaths, fn(died, _) {
      case died {
        Hunting(..) | AtExit -> False
        OnStep(..) -> True
      }
    })
  Bot(
    ..bot,
    deaths:,
    empty: dict.new(),
    env: Env(
      ..bot.env,
      sources: onward.sources,
      spawns: onward.spawns,
      places: onward.places,
    ),
  )
}

/// A rapid transport to the node and on in the next zone. The bot waits out a fight, makes the
/// client's checks of the ride itself and names the one that fails, presses, waits the cast
/// out and reads until the next world's entry. A refusal stops the route; an interrupted cast
/// is tried again from the start while `tries` are left.
fn ride(
  bot: Bot,
  node_id node_id: Int,
  onward onward: Onward,
  tries tries: Int,
) -> Result(Bot, Halt) {
  let #(bot, peaceful) = out_of_combat(bot, tries: approach_tries)
  use <- bool.guard(
    when: !peaceful,
    return: Error(not_ridden(bot:, node_id:, why: "the fight does not end")),
  )
  // The transport is a cast, which the global cooldown of the last press holds (0x7fc,
  // result 14): a route rides straight after a kill, so the press's wait runs first.
  let press_ms =
    result.map(bot.plan, fn(plan) { plan.killer.wait_ms }) |> result.unwrap(0)
  bot.env.advance(int.max(press_ms, bot.held_ms))
  cast_ride(settle(Bot(..bot, held_ms: 0)), node_id:, onward:, tries:)
}

fn not_ridden(bot bot: Bot, node_id node_id: Int, why why: String) -> Halt {
  Stopped(bot:, stop: RideRefused(node_id:, why:))
}

/// The bot once no 0x89a says its unit is in a fight, waiting at most `tries` rest steps, and
/// whether it is out of it.
fn out_of_combat(bot: Bot, tries tries: Int) -> #(Bot, Bool) {
  case set.contains(bot.units.fighting, bot.own) {
    False -> #(bot, True)
    True if tries == 0 -> #(bot, False)
    True -> {
      bot.env.advance(rest_step_ms)
      out_of_combat(heard_all(bot), tries: tries - 1)
    }
  }
}

/// Why the bot does not ride, in words.
type Unridden {
  Unridden(why: String)
}

/// The client's checks of the ride as the bot reads them, with its fare held: the fare, or the
/// check that fails.
fn ride_checks(bot bot: Bot, node_id node_id: Int) -> Result(Int, Unridden) {
  let sources = bot.env.sources
  use family <- result.try(option.to_result(
    sources.zone_family,
    Unridden("no zone family to read the player from"),
  ))
  use asker <- result.try(
    quest_plan.asker_of(sources:, family:, log: bot.log)
    |> result.replace_error(Unridden("the player cannot be read from the log")),
  )
  use faction <- result.try(
    player_faction.faction_of(faction_id: family.factions.current)
    |> result.replace_error(Unridden(
      "the faction is neither Exile nor Dominion",
    )),
  )
  // A bot that read no 0xAD stands in a world no node names.
  let world = option.unwrap(bot.now_world, -1)
  use place <- result.try(
    start_place.place(
      world_id: world,
      world_zone_id: bot.zone,
      x: bot.at.0,
      y: bot.at.1,
      z: bot.at.2,
      facing: start_place.facing_of_quaternion(x: 0.0, y: 0.0, z: 0.0, w: 1.0),
    )
    |> result.replace_error(Unridden("the bot's world is not known")),
  )
  case
    rapid_transport.decide(
      tables: sources.tables,
      node_id:,
      place:,
      faction:,
      player: asker.player,
      in_combat: set.contains(bot.units.fighting, bot.own),
    )
  {
    Error(rapid_transport.UnknownNode) -> Error(Unridden("no such node"))
    Error(rapid_transport.TooNear) -> Error(Unridden("too near the node"))
    Error(rapid_transport.NotOpen) -> Error(Unridden("the node is not open"))
    Error(rapid_transport.InCombat) -> Error(Unridden("in combat"))
    Ok(ride) ->
      case bot.credits >= ride.fare {
        True -> Ok(ride.fare)
        False ->
          Error(Unridden(
            "the fare of "
            <> int.to_string(ride.fare)
            <> " is not held: "
            <> int.to_string(bot.credits)
            <> " credits",
          ))
      }
  }
}

/// The transport spell's cast time, by the client's rows.
fn transport_cast_ms(bot: Bot) -> Result(Int, Unridden) {
  let tables = bot.env.sources.tables
  use spells <- result.try(
    rapid_transport.spells_of(tables:)
    |> result.replace_error(Unridden("no transport spell in the tables")),
  )
  spell4.get(tables:, id: Spell4Id(spells.plain))
  |> result.map(fn(row) { row.cast_time })
  |> result.replace_error(Unridden("no row of the transport spell"))
}

fn cast_ride(
  bot: Bot,
  node_id node_id: Int,
  onward onward: Onward,
  tries tries: Int,
) -> Result(Bot, Halt) {
  use _ <- result.try(
    ride_checks(bot:, node_id:)
    |> result.map_error(fn(unridden) {
      not_ridden(bot:, node_id:, why: "not asked for, " <> unridden.why)
    }),
  )
  use cast_ms <- result.try(
    transport_cast_ms(bot)
    |> result.map_error(fn(unridden) {
      not_ridden(bot:, node_id:, why: unridden.why)
    }),
  )
  let refusals = left_behind(bot)
  let client_cast_id = bot.cast_id
  let began = list.length(bot.chunks)
  game_client.send_world(
    game: bot.game,
    message_id: rapid_transport_request.message_id,
    body: game_client.encoded_body(
      rapid_transport_request.encode(RapidTransportRequest(
        taxi_node_id: node_id,
        client_cast_id:,
      )),
    ),
  )
  let bot = settle(Bot(..bot, cast_id: client_cast_id + 1))
  let reading = fn(bot: Bot) {
    bot_frames.cast_of(frames: read_since(bot:, began:), client_cast_id:)
  }
  let bot = case reading(bot) {
    bot_frames.Running -> {
      bot.env.advance(cast_ms)
      let bot = settle(bot)
      case reading(bot) {
        bot_frames.Running -> {
          let held = read_since(bot:, began:)
          read_until(bot, what: "the end of the ride's cast", found: fn(frames) {
            bot_frames.cast_of(
              frames: list.append(held, frames),
              client_cast_id:,
            )
            != bot_frames.Running
          })
        }
        _ -> bot
      }
    }
    _ -> bot
  }
  case reading(bot) {
    bot_frames.Arrived -> {
      let bot = heard_since(bot:, began:)
      use bot <- result.map(entered_world(
        bot,
        zone: onward.zone,
        what: "the ride's end",
      ))
      arrived(bot, onward:, refusals:)
    }
    bot_frames.Refused(result:) ->
      Error(not_ridden(
        bot: heard_since(bot:, began:),
        node_id:,
        why: "the server refused the cast with result "
          <> int.to_string(result)
          <> "; the bot read the node open, the distance kept, no fight and the fare held",
      ))
    bot_frames.Interrupted if tries > 1 ->
      ride(heard_since(bot:, began:), node_id:, onward:, tries: tries - 1)
    bot_frames.Interrupted | bot_frames.Running ->
      Error(not_ridden(
        bot: heard_since(bot:, began:),
        node_id:,
        why: "the cast was interrupted twice",
      ))
  }
}

/// A run that ended at a stop, for the caller that must reach the landing.
pub type RunStopped {
  RunStopped(stop: Stop)
}

/// The run as a result for the caller that must not go on from a stop: the played run when
/// it reached its landing, else the stop it ended at.
pub fn require_no_stop(played played: Played) -> Result(Played, RunStopped) {
  case played.stopped {
    None -> Ok(played)
    Some(stop) -> Error(RunStopped(stop:))
  }
}

/// A stuck run in a line: its step and its reason, never the frames it holds.
pub fn describe_stuck(stuck stuck: Stuck) -> String {
  stuck.step <> ": " <> stuck.reason
}

/// What the bot has heard of the units around it.
pub fn units(bot bot: Bot) -> Units {
  bot.units
}

/// Where the bot stands.
pub fn at(bot bot: Bot) -> Point {
  bot.at
}

/// The bytes the bot has read beyond the last frame it decoded.
pub fn have(bot bot: Bot) -> BitArray {
  bot.have
}

/// The bot after it moves to where a unit at `at` is within reach of use, and reads all
/// the connection wrote in answer.
pub fn approach_unit(bot bot: Bot, at at: Point) -> Bot {
  approach(bot:, at:)
}

/// The plan's next action as a step of its own, until it finishes, stops or `until` holds. The
/// condition is checked between actions, so a run ends at a credited boundary. A pass the plan
/// names is no step: the log folds it and the plan is asked again.
fn go(
  bot bot: Bot,
  until until: fn(quest_plan.Log) -> Bool,
) -> Result(Played, Stuck) {
  use <- bool.lazy_guard(when: until(bot.log), return: fn() { Ok(played(bot)) })
  case quest_plan.next(sources: bot.env.sources, log: bot.log) {
    quest_plan.Finished -> Ok(played(bot))
    quest_plan.Stop(reason:) -> Ok(played_at(bot:, stop: Unplayable(reason:)))
    quest_plan.Pass(..) as pass ->
      go(
        bot: Bot(..bot, log: quest_plan.sent(log: bot.log, action: pass)),
        until:,
      )
    action ->
      step(bot, name_of(action:), carry_out_or_set_aside(_, action:), go(
        _,
        until:,
      ))
  }
}

/// The bot after `carry_out` of the action, or, past the landing, after a halt that names
/// the action's quest: the quest is set aside, with the halt's words, as a pass the log
/// folds, and the run goes on from the bot the halt carries. A halt of a bot whose own unit
/// the server marked dead (0x88c) is the death, whatever the halt names (a dead unit cannot
/// act): the bot answers the server's offer and the run goes on with the same plan, which
/// resumes the quest it died in (`answer_the_death`). A halt that names the bot (its loadout
/// or its fight), or an action that names no quest, ends the run as it does before the
/// landing.
fn carry_out_or_set_aside(
  bot bot: Bot,
  action action: quest_plan.Action,
) -> Result(Bot, Halt) {
  use <- bool.lazy_guard(when: !bot.landed, return: fn() {
    carry_out(bot:, action:)
  })
  use halt <- result.try_recover(carry_out(bot:, action:))
  let halted = halted_bot(halt)
  use <- bool.lazy_guard(when: is_dead(bot: halted), return: fn() {
    let quest = option.map(quest_plan.named(action:), fn(at) { at.0 })
    let died = OnStep(quest_id: quest)
    use bot <- result.map(answer_the_death(bot: halted, died:, halt:))
    given_up(bot, action:, died:)
  })
  let stop = case halt {
    Blocked(reason:, ..) ->
      StuckAfterTheLanding(step: name_of(action:), reason:)
    Stopped(stop:, ..) -> stop
  }
  case sets_quest_aside(stop:) {
    Some(kind) ->
      case quest_plan.passing(action:, kind:, reason: describe(stop:)) {
        Some(pass) ->
          Ok(Bot(..halted, log: quest_plan.sent(log: halted.log, action: pass)))
        None -> Error(halt)
      }
    None -> Error(halt)
  }
}

/// The most deaths on one quest the bot plays through: the third ends the run, or on a route
/// sets the quest aside. A guess, that a bot dying three times in one quest's steps will not
/// get through them; no frame says so.
const death_limit = 3

/// On a route, the bot with the action's quest set aside once its deaths on it give it up
/// (`quest_plan.lost_to_deaths`, with `death_limit`).
fn given_up(
  bot: Bot,
  action action: quest_plan.Action,
  died died: Died,
) -> Bot {
  let deaths = times_died(bot:, died:)
  let quest_id = case died {
    OnStep(quest_id:) -> quest_id
    Hunting(..) | AtExit -> None
  }
  let too_often = case quest_id, bot.going {
    Some(quest_id), Some(_) ->
      quest_plan.lost_to_deaths(
        log: bot.log,
        quest_id:,
        deaths:,
        limit: death_limit,
      )
    _, _ -> False
  }
  use <- bool.guard(when: !too_often, return: bot)
  let reason =
    describe(stop: RepeatedDeath(quest_id:, deaths:, killer: killer_of(bot:)))
    <> " at level "
    <> int.to_string(quest_plan.level(log: bot.log))
  case quest_plan.passing(action:, kind: aside_kind.RepeatedDeath, reason:) {
    Some(pass) -> Bot(..bot, log: quest_plan.sent(log: bot.log, action: pass))
    None -> bot
  }
}

/// The bot after its own unit died in this action's step and the server brought it back: it
/// answers the 0x636 the server gave the ghost, as the client does (`opcode.0x635`), then the
/// offer of the death (`answering`). The run goes on from the bot, whose plan names the same
/// quest.
fn answer_the_death(
  bot bot: Bot,
  died died: Died,
  halt halt: Halt,
) -> Result(Bot, Halt) {
  let began = list.length(bot.chunks)
  echo_controls(
    bot:,
    frames: game_client.after_death_of(frames: frames_of(bot), unit: bot.own),
  )
  use answered <- result.map(answering(bot:, died:, halt:))
  heard_since(bot: answered, began:)
}

/// The bot after it answered the offer of its unit's death: with one 0x15a of its own unit
/// (`death_answer`: Wake Here, or Holocrypt when Wake Here is not offered, after the offer's
/// countdown), and again with the next offer when the server brought the unit back and killed
/// it again in the frames it wrote after the choice. The halt stands when the server made no
/// offer (a bot that cannot be brought back cannot go on). The run ends in a stop when this is
/// the third death on the quest (`death_limit`), when the offer holds no choice the bot takes,
/// or when the unit is dead after the choice and no 0x88c brought it back: a refused 0x15a is
/// a warning in the log and no frame (`life.life_message`), so the stop names what it wrote.
fn answering(
  bot bot: Bot,
  died died: Died,
  halt halt: Halt,
) -> Result(Bot, Halt) {
  case bot.offer {
    None ->
      without_offer(
        bot:,
        died:,
        halt:,
        waiting_for: "the offer for the death of the bot's unit",
      )
    Some(offer) -> {
      let deaths = times_died(bot:, died:) + 1
      let bot = Bot(..bot, deaths: dict.insert(bot.deaths, died, deaths))
      // A route answers every death, and gives up what the bot died at (`given_up`,
      // `died_hunting`).
      let ends_the_run = deaths >= death_limit && option.is_none(bot.going)
      use <- bool.guard(
        when: ends_the_run,
        return: Error(Stopped(
          bot:,
          stop: RepeatedDeath(
            quest_id: case died {
              OnStep(quest_id:) -> quest_id
              Hunting(..) | AtExit -> None
            },
            deaths:,
            killer: killer_of(bot:),
          ),
        )),
      )
      use chosen <- result.try(chosen(bot:, offer:, waited_ms: 0))
      case chosen {
        Closed(bot:) ->
          without_offer(
            bot:,
            died:,
            halt:,
            waiting_for: "the bot's unit alive after its offer closed",
          )
        Chose(bot:, offer:, choice:) ->
          after_the_choice(bot:, offer:, choice:, died:, halt:)
      }
    }
  }
}

/// The bot after it sent its choice of the offer, and read what the server wrote in answer: the
/// 0x88c of its unit alive means the server took the choice, and a unit dead again in the same
/// frames is a new death (`answering`); a unit dead with no 0x88c alive is a refused choice
/// where the read is final, and the answer not yet come where it is not (`the_answer`).
fn after_the_choice(
  bot bot: Bot,
  offer offer: ResurrectionWindow,
  choice choice: Int,
  died died: Died,
  halt halt: Halt,
) -> Result(Bot, Halt) {
  game_client.choose_resurrection(game: bot.game, unit_id: bot.own, choice:)
  let since = silence.clock(silence: bot.env.silence)
  the_answer(
    bot: settle_answering_controls(Bot(..bot, offer: None)),
    offer:,
    choice:,
    died:,
    halt:,
    since:,
  )
}

/// The bot after the server's answer to the choice, which the newest read holds or the
/// reads after it will: a new death goes on to the next offer (`answering`), and a unit dead
/// with no 0x88c alive is silence. Where the silence is `Final` that is the refused choice.
/// Where it is `Open` the bot reads again until the unit is alive or the wait that began
/// `since` milliseconds ago on the clock runs out, which raises `Silent`: a refused 0x15a is a
/// warning in the log and no frame (`life.life_message`), so a refusal and an answer not yet
/// come look the same.
fn the_answer(
  bot answered: Bot,
  offer offer: ResurrectionWindow,
  choice choice: Int,
  died died: Died,
  halt halt: Halt,
  since since: Int,
) -> Result(Bot, Halt) {
  case is_dead(bot: answered), unit_came_back(bot: answered) {
    True, False ->
      case
        waited_since(
          bot: answered,
          since:,
          found: fn(read) { !is_dead(bot: read) || unit_came_back(bot: read) },
          waiting_for: "the answer to resurrection choice "
            <> int.to_string(choice),
        )
      {
        Ok(read) -> the_answer(bot: read, offer:, choice:, died:, halt:, since:)
        Error(bot) ->
          Error(Stopped(
            bot:,
            stop: ChoiceRefused(
              choice:,
              offered: offer.choices,
              frame_count: list.length(newest_read(bot:)),
            ),
          ))
      }
    True, True -> answering(bot: answered, died:, halt:)
    False, _ -> Ok(answered)
  }
}

/// Whether the newest read holds the 0x88c that brings the bot's own unit back (the dead bit
/// clear).
fn unit_came_back(bot bot: Bot) -> Bool {
  list.contains(game_client.deaths_in(frames: newest_read(bot:)), #(
    bot.own,
    False,
  ))
}

/// The bot that holds no offer to answer: alive, it goes on. Dead, where the silence is `Final`
/// the halt stands, from this bot, since a bot that cannot be brought back cannot go on. Where
/// it is `Open` the bot reads again for an offer or its unit alive (`waited_for`, which names
/// `waiting_for` when the wait runs out): an offer is answered (`answering`), a unit alive goes
/// on.
fn without_offer(
  bot bot: Bot,
  died died: Died,
  halt halt: Halt,
  waiting_for waiting_for: String,
) -> Result(Bot, Halt) {
  use <- bool.guard(when: !is_dead(bot:), return: Ok(bot))
  let offered_or_alive = fn(read: Bot) {
    option.is_some(read.offer) || !is_dead(bot: read)
  }
  case waited_for(bot:, found: offered_or_alive, waiting_for:) {
    Error(bot) -> Error(in_halt(halt:, change: fn(_) { bot }))
    Ok(read) ->
      case is_dead(bot: read) {
        True -> answering(bot: read, died:, halt:)
        False -> Ok(read)
      }
  }
}

/// What the wait for an offer's countdown came to.
type Chosen {
  /// The countdown has run: the bot sends this choice of this offer, the newest it holds.
  Chose(bot: Bot, offer: ResurrectionWindow, choice: Int)
  /// The server closed the window while the bot waited, and holds no offer.
  Closed(bot: Bot)
}

/// The choice the offer gives once its countdown has run: each wait the rule names moves the
/// clock by that many milliseconds and reads, and the rule is asked again with the time waited
/// and the offer the bot holds after the read, so it ends in a choice, a stop, or a window the
/// server closed.
fn chosen(
  bot bot: Bot,
  offer offer: ResurrectionWindow,
  waited_ms waited_ms: Int,
) -> Result(Chosen, Halt) {
  case death_answer.answer(offer:, waited_ms:) {
    death_answer.Choose(choice:) -> Ok(Chose(bot:, offer:, choice:))
    death_answer.Wait(ms:) -> {
      bot.env.advance(ms)
      let waited = settle_answering_controls(bot)
      case waited.offer {
        Some(offer) -> chosen(bot: waited, offer:, waited_ms: waited_ms + ms)
        None -> Ok(Closed(bot: waited))
      }
    }
    death_answer.Stop(choices:) ->
      Error(Stopped(bot:, stop: NoChoiceOffered(choices:)))
  }
}

/// The name of a step: the quest number, then what the step does.
fn name_of(action action: quest_plan.Action) -> String {
  let quest = fn(quest_id, words) { int.to_string(quest_id) <> ": " <> words }
  let slot = fn(slot) { ", slot " <> int.to_string(slot) }
  let creature = int.to_string
  case action {
    quest_plan.Accept(quest_id:, givers:, ..) ->
      quest(quest_id, "accept from " <> creatures_named(givers))
    quest_plan.Visit(quest_id:, slot: at, ..) ->
      quest(quest_id, "visit a place" <> slot(at))
    quest_plan.Talk(quest_id:, slot: at, creatures:) ->
      quest(quest_id, "talk to " <> creatures_named(creatures) <> slot(at))
    quest_plan.UseUnit(quest_id:, slot: at, creature: used) ->
      quest(quest_id, "use " <> creature(used) <> slot(at))
    quest_plan.Press(quest_id:, slot: at, creature: pressed, ..) ->
      quest(quest_id, "press " <> creature(pressed) <> slot(at))
    quest_plan.PressOneOf(quest_id:, slot: at, ways:) ->
      quest(
        quest_id,
        "press one of "
          <> creatures_named(list.map(ways, fn(way) { way.creature }))
          <> slot(at),
      )
    quest_plan.UseTool(quest_id:, slot: at, spell4_id:, creatures:, ..) ->
      quest(
        quest_id,
        "press tool "
          <> int.to_string(spell4_id)
          <> " at one of "
          <> creatures_named(creatures)
          <> slot(at),
      )
    quest_plan.UseToolAlone(quest_id:, slot: at, spell4_id:, ..) ->
      quest(
        quest_id,
        "press spell "
          <> int.to_string(spell4_id)
          <> " with no target"
          <> slot(at),
      )
    quest_plan.VisitZone(quest_id:, slot: at, world_zone_id:, ..) ->
      quest(
        quest_id,
        "report zone " <> int.to_string(world_zone_id) <> slot(at),
      )
    quest_plan.Project(quest_id:, slot: at, creature: pressed, ..) ->
      quest(quest_id, "project by " <> creature(pressed) <> slot(at))
    quest_plan.Slay(quest_id:, slot: at, creatures:) ->
      quest(quest_id, "slay one of " <> creatures_named(creatures) <> slot(at))
    quest_plan.DestroyTurret(quest_id:, slot: at, creature: turret, ..) ->
      quest(quest_id, "destroy turret " <> creature(turret) <> slot(at))
    quest_plan.Depart(quest_id:, slot: at, terminal:, ..) ->
      quest(quest_id, "depart by terminal " <> creature(terminal) <> slot(at))
    quest_plan.TurnIn(quest_id:, receivers:) ->
      quest(quest_id, "turn in at " <> creatures_named(receivers))
    quest_plan.AwaitUpdate(quest_plan.StateOf(quest_id:)) ->
      quest(quest_id, "await its next state")
    quest_plan.AwaitUpdate(quest_plan.StandIn(quest_id:, slot: at)) ->
      quest(quest_id, "await the server's credit of a stand-in" <> slot(at))
    quest_plan.AwaitUpdate(quest_plan.Grant) ->
      "the next quest: await the server's grant"
    quest_plan.Hold(quest_id:, slot: at, event:, ..) ->
      quest(
        quest_id,
        "hold the event of " <> creature(event.starter.value) <> slot(at),
      )
    quest_plan.Pass(quest_id:, ..) -> quest(quest_id, "set aside")
    quest_plan.Finished -> "finished"
    quest_plan.Stop(..) -> "stopped"
  }
}

fn creatures_named(creatures creatures: List(Int)) -> String {
  string.join(list.map(creatures, int.to_string), " or ")
}

/// Carries out the action with the helper that does its one unit of work, folds what the
/// server wrote into the log once, and keeps reading, at most `awaiting_reads` further times,
/// until the change the action was for is told. An action that changed nothing is never sent
/// again: the step is blocked. A wait for the next quest that runs out is no block: the plan
/// then takes the quest the tables name. An `AwaitUpdate` sends nothing, so the first read it
/// folds into the log holds no frame (`heard_since` of no new chunk); the bound counts that
/// empty read and the `settle` reads after it.
fn carry_out(
  bot bot: Bot,
  action action: quest_plan.Action,
) -> Result(Bot, Halt) {
  use bot <- result.try(followed(bot))
  let bot = Bot(..working_on(bot, action:), asked: None)
  let bot = Bot(..bot, log: quest_plan.sent(log: bot.log, action:))
  let before = bot.log
  let began = list.length(bot.chunks)
  let carried = case action {
    quest_plan.Accept(quest_id:, givers:, mention:) ->
      accept_from(bot:, givers:, quest_id:, mention:)
    quest_plan.Visit(place:, ..) ->
      visit(bot:, place: game_client.point_of(place:))
    quest_plan.Talk(quest_id:, slot:, creatures:) ->
      talk_for_objective(bot:, creatures:, quest_id:, objective_index: slot)
    quest_plan.UseUnit(creature:, ..) -> use_creature(bot:, creature:)
    quest_plan.Press(creature:, cast_ms:, ..) ->
      press(bot:, ways: [quest_plan.Way(creature:, cast_ms:)])
    quest_plan.PressOneOf(ways:, ..) -> press(bot:, ways:)
    quest_plan.UseTool(spell4_id:, creatures:, cast_ms:, limits:, ..) ->
      use_tool(bot:, spell4_id:, creatures:, cast_ms:, limits:)
    quest_plan.UseToolAlone(spell4_id:, place:, cast_ms:, ..) ->
      use_tool_alone(
        bot:,
        spell4_id:,
        place: game_client.point_of(place:),
        cast_ms:,
      )
    quest_plan.VisitZone(place:, world_zone_id:, ..) ->
      visit_zone(bot:, place: game_client.point_of(place:), zone: world_zone_id)
    quest_plan.Project(creature:, place:, cast_ms:, ..) ->
      project(bot, creature:, landing: place, cast_ms:)
    quest_plan.Slay(creatures:, ..) ->
      slay(bot:, creatures:, kills: 1, slaying: fight_plan.ForQuest)
    quest_plan.DestroyTurret(creature:, kind:, ..) ->
      case bot.env.silence {
        silence.Final -> destroy_a_turret(bot, turret: creature, kind:)
        silence.Open(..) ->
          Error(Stopped(
            bot:,
            stop: TurretFlowNotOnARealClock(creature_id: creature),
          ))
      }
    quest_plan.Depart(terminal:, window_base:, ..) -> {
      use bot <- result.try(depart(bot, terminal:, window_base:))
      case bot.env.sources.zone_family {
        Some(family) -> entered_the_landing(bot, family:)
        None -> Ok(bot)
      }
    }
    quest_plan.TurnIn(quest_id:, receivers:) ->
      turn_in(bot:, quest_id:, receivers:)
    quest_plan.AwaitUpdate(..) -> Ok(bot)
    quest_plan.Hold(quest_id:, event:, cast_ms:, ..) ->
      hold(bot, quest_id:, event:, cast_ms:, lost: [])
    quest_plan.Pass(..) | quest_plan.Finished | quest_plan.Stop(..) ->
      Error(Blocked(
        bot:,
        reason: "an action that ends the plan was carried out",
      ))
  }
  {
    use bot <- result.try(result.map_error(carried, heard_by_halt(_, began:)))
    judged(bot: heard_since(bot:, began:), action:, before:)
    |> result.map(mounted(_, since: began))
  }
  |> result.map_error(naming_the_refusal(_, action:))
}

/// The halt of a step whose accept or hand-in the server answered with a generic error, which
/// names the error's code; any other halt as it is.
fn naming_the_refusal(
  halt halt: Halt,
  action action: quest_plan.Action,
) -> Halt {
  let bot = halted_bot(halt)
  let refusal =
    option.to_result(bot.asked, Nil)
    |> result.try(fn(began) { bag_keeping.refusal_in(read_since(bot:, began:)) })
  case refusal, bot.landed {
    Error(Nil), _ -> halt
    Ok(code), True ->
      Stopped(bot:, stop: ServerRefused(step: name_of(action:), code:))
    Ok(code), False -> Blocked(bot:, reason: bag_keeping.words(code:))
  }
}

/// On a route, the bot with the units already used for the action's quest and slot as the
/// ones used up: an accept and a turn-in use none up, and neither does a slot whose unit the
/// server counts again (`Sources.reused`). A play of the tutorial keeps the one set of used
/// units it has, which its committed measure is of.
fn working_on(bot: Bot, action action: quest_plan.Action) -> Bot {
  use <- bool.guard(when: option.is_none(bot.going), return: bot)
  let working = quest_plan.named(action:)
  let spent = case action {
    quest_plan.Accept(..) | quest_plan.TurnIn(..) | quest_plan.Hold(..) ->
      set.new()
    _ ->
      working
      |> option.then(fn(at) {
        use <- bool.guard(when: counts_a_unit_again(bot, at), return: None)
        option.from_result(dict.get(bot.used, at))
      })
      |> option.unwrap(set.new())
  }
  Bot(..bot, working:, units: Units(..bot.units, spent:))
}

/// Whether the server counts a use of one unit again for the objective of this quest and slot.
fn counts_a_unit_again(bot: Bot, at: #(Int, Option(Int))) -> Bool {
  let #(quest_id, slot) = at
  let objective = {
    use slot <- result.try(option.to_result(slot, Nil))
    use quest <- result.try(
      quest_row.quest_of(tables: bot.env.sources.tables, id: quest_id)
      |> result.replace_error(Nil),
    )
    list.drop(quest.objectives, slot) |> list.first
  }
  case objective {
    Ok(objective) ->
      set.contains(bot.env.sources.reused, objective.objective_id)
    Error(Nil) -> False
  }
}

/// The bot with the control of a mount answered, when a read since `began` chunks ago gave
/// one: the server drops the rider's moves until it is.
fn mounted(bot bot: Bot, since began: Int) -> Bot {
  let granted =
    controls_in(frames: read_since(bot:, began:))
    |> list.filter(fn(granted) {
      unit_id_range.is_mount(unit_id: granted.unit_id)
    })
  case granted {
    [] -> bot
    [_, ..] -> echoed_and_settled(bot, granted:)
  }
}

/// The halt with its bot's log holding the frames the bot read since `began` chunks ago, as
/// `carry_out` folds them for a step that went on.
fn heard_by_halt(halt halt: Halt, began began: Int) -> Halt {
  in_halt(halt:, change: heard_since(_, began:))
}

/// The bot the halt carries.
fn halted_bot(halt: Halt) -> Bot {
  case halt {
    Blocked(bot:, ..) | Stopped(bot:, ..) -> bot
  }
}

/// The halt with the bot it carries changed.
fn in_halt(halt halt: Halt, change change: fn(Bot) -> Bot) -> Halt {
  case halt {
    Blocked(bot:, reason:) -> Blocked(bot: change(bot), reason:)
    Stopped(bot:, stop:) -> Stopped(bot: change(bot), stop:)
  }
}

/// The frames the bot read since `began` chunks ago, in the order read.
fn read_since(bot bot: Bot, began began: Int) -> List(Frame) {
  list.take(bot.chunks, list.length(bot.chunks) - began)
  |> list.reverse
  |> list.flatten
}

/// The bot with the frames read since `began` chunks ago folded into its log as one read.
fn heard_since(bot bot: Bot, began began: Int) -> Bot {
  let frames = read_since(bot:, began:)
  let level =
    bot_frames.level_in(
      frames:,
      own: bot.own,
      or: quest_plan.level(log: bot.log),
    )
  let log =
    quest_plan.hear_ringing(
      sources: bot.env.sources,
      log: bot.log,
      frames:,
      level:,
    )
  Bot(..bot, log:)
}

/// Goes on once the log shows the change the action was for. Evidence is judged before time.
/// Where the silence is `Final` the plan's bound on reads decides an absence; where it is
/// `Open` the absence is pending, whatever the plan's read count says, until the silence's
/// wait runs out (`awaited`).
fn judged(
  bot bot: Bot,
  action action: quest_plan.Action,
  before before: quest_plan.Log,
) -> Result(Bot, Halt) {
  judged_since(
    bot:,
    action:,
    before:,
    since: silence.clock(silence: bot.env.silence),
  )
}

/// `judged` for an action whose first judgement was `since` milliseconds on the silence's clock.
fn judged_since(
  bot bot: Bot,
  action action: quest_plan.Action,
  before before: quest_plan.Log,
  since since: Int,
) -> Result(Bot, Halt) {
  let judgement = quest_plan.judge(action:, before:, after: bot.log)
  use <- bool.guard(when: judgement == quest_plan.Brought, return: Ok(bot))
  let verdict = awaited(bot:, since:, news_decides: is_dead(bot:))
  let read_again = fn() {
    let began = list.length(bot.chunks)
    judged_since(
      bot: heard_since(bot: settle(bot), began:),
      action:,
      before:,
      since:,
    )
  }
  case verdict, judgement {
    silence.Pending, _ | silence.PlanDecides, quest_plan.ReadAgain ->
      read_again()
    // A wait for the grant that ends on no grant plans the same wait again while the plan's
    // reads are not spent, so its reads are the least a wait for the grant makes.
    silence.TimedOut(..), quest_plan.ReadAgain
      if action == quest_plan.AwaitUpdate(quest_plan.Grant)
    -> read_again()
    silence.TimedOut(wait_ms:), _ -> timed_out(bot:, action:, wait_ms:)
    silence.PlanDecides, _ -> exhausted(bot:, action:)
  }
}

/// What the silence of the bot's env makes of a read that held no evidence, `since`
/// milliseconds on its clock after the action was sent. `news_decides` is whether what the
/// bot already read settles the absence (its own unit marked dead: the death flow takes it).
fn awaited(
  bot bot: Bot,
  since since: Int,
  news_decides news_decides: Bool,
) -> silence.Verdict {
  silence.next(
    silence: bot.env.silence,
    elapsed_ms: silence.clock(silence: bot.env.silence) - since,
    news_decides:,
  )
}

/// The bot after the first read that satisfies `found`, where the silence is `Open`: it reads
/// again, answering each 0x636 the read holds, until a read does or the silence's wait, which
/// began when the bot came here, runs out. That raises `socket_failure.Silent` for `waiting_for`:
/// the tool's timeout, never a game verdict. Evidence is judged before time, so a read that
/// satisfies `found` in the last moment of the wait counts. Where the silence is `Final` the
/// bot reads nothing and the bot as it is comes back as the `Error`, for the caller's rule to
/// decide from the absence. The caller folds the reads into the log (`heard_since`).
fn waited_for(
  bot bot: Bot,
  found found: fn(Bot) -> Bool,
  waiting_for waiting_for: String,
) -> Result(Bot, Bot) {
  waited_since(
    bot:,
    since: silence.clock(silence: bot.env.silence),
    found:,
    waiting_for:,
  )
}

/// `waited_for` for a wait that began `since` milliseconds on the silence's clock: the wait
/// that ran out is the tool's timeout.
fn waited_since(
  bot bot: Bot,
  since since: Int,
  found found: fn(Bot) -> Bool,
  waiting_for waiting_for: String,
) -> Result(Bot, Bot) {
  waited_out_since(bot:, since:, found:)
  |> fight_bot.silent_when_out(waiting_for:)
}

/// The wait of `fight_bot.waited_out` over reads that answer each 0x636, that began `since`
/// milliseconds on the silence's clock: its end with no evidence comes back as the `Error`,
/// for the caller that has another place to try.
fn waited_out_since(
  bot bot: Bot,
  since since: Int,
  found found: fn(Bot) -> Bool,
) -> Result(Bot, fight_bot.Unfound(Bot)) {
  fight_bot.waited_out(
    state: bot,
    silence: bot.env.silence,
    since:,
    read: settle_answering_controls,
    found:,
  )
}

/// The end of a wait for the action's evidence that ran out after `wait_ms`: the tool's
/// timeout, a `socket_failure.Silent` that names the step, and never a game verdict. The wait
/// for the next quest's grant is no failure: an end of the route has no grant, as under `Final`.
fn timed_out(
  bot bot: Bot,
  action action: quest_plan.Action,
  wait_ms wait_ms: Int,
) -> Result(Bot, Halt) {
  case action {
    quest_plan.AwaitUpdate(quest_plan.Grant) -> Ok(bot)
    _ ->
      socket_failure.fail(socket_failure.Silent(
        waiting_for: name_of(action:),
        wait_ms:,
      ))
  }
}

/// The bot, or its halt, once the plan's bound on reads is spent with no evidence of the
/// action's change.
fn exhausted(
  bot bot: Bot,
  action action: quest_plan.Action,
) -> Result(Bot, Halt) {
  case action {
    quest_plan.AwaitUpdate(quest_plan.Grant) -> Ok(bot)
    quest_plan.Hold(event:, ..) ->
      Error(Stopped(bot:, stop: EventWonUncounted(event_id: event.id.value)))
    quest_plan.Accept(..)
    | quest_plan.Visit(..)
    | quest_plan.Talk(..)
    | quest_plan.UseUnit(..)
    | quest_plan.Press(..)
    | quest_plan.PressOneOf(..)
    | quest_plan.UseTool(..)
    | quest_plan.UseToolAlone(..)
    | quest_plan.VisitZone(..)
    | quest_plan.Project(..)
    | quest_plan.Slay(..)
    | quest_plan.DestroyTurret(..)
    | quest_plan.Depart(..)
    | quest_plan.TurnIn(..)
    | quest_plan.AwaitUpdate(quest_plan.StateOf(..))
    | quest_plan.AwaitUpdate(quest_plan.StandIn(..)) ->
      case bot.landed {
        True ->
          Error(Stopped(
            bot:,
            stop: StuckAfterTheLanding(
              step: name_of(action:),
              reason: "brought no relevant change",
            ),
          ))
        False ->
          Error(Blocked(
            bot:,
            reason: name_of(action:) <> " brought no relevant change",
          ))
      }
    quest_plan.Pass(..) | quest_plan.Finished | quest_plan.Stop(..) -> Ok(bot)
  }
}

/// Every frame the server wrote to the bot, in order.
fn frames_of(bot: Bot) -> List(Frame) {
  list.flatten(list.reverse(bot.chunks))
}

/// The path played to its end.
fn played(bot: Bot) -> Played {
  Played(
    frames: frames_of(bot),
    stopped: None,
    aside: quest_plan.aside(log: bot.log),
    refusals: quest_plan.refused(sources: bot.env.sources, log: bot.log),
  )
}

/// The path ended at the stop, holding every frame the bot read.
fn played_at(bot bot: Bot, stop stop: Stop) -> Played {
  Played(..played(bot), stopped: Some(stop))
}

/// The bot standing where the entry placed it, holding the entry's frames.
fn at_the_entry(
  game game: Game,
  have have: BitArray,
  entry entry: List(Frame),
  env env: Env,
  start_zone start_zone: Int,
) -> Bot {
  let own = game_client.unit_create_player_in(frames: entry)
  took(
    bot: Bot(
      game:,
      env:,
      have:,
      chunks: [],
      units: no_units(),
      at: game_client.placed_at(unit: own),
      zone: start_zone,
      clock: 100,
      map_ahead_ms: own.tail.server_time_estimate_start - env.now(),
      cast_id: 1,
      own: own.unit_id,
      max_health: max_health_of(unit: own),
      plan: Error("no step has planned the fights"),
      held_ms: 0,
      log: quest_plan.with_level(
        log: quest_plan.hear(log: quest_plan.new(), frames: entry),
        level: bot_frames.level_in(frames: entry, own: own.unit_id, or: 1),
      )
        |> quest_plan.with_character(own:),
      landed: False,
      worlds: bot_frames.enter_worlds_in(entry),
      world: world_in(frames: entry),
      offer: None,
      deaths: dict.new(),
      going: None,
      planned_level: 1,
      used: dict.new(),
      waited: set.new(),
      working: None,
      asked: None,
      visiting_from: None,
      now_world: None,
      control: None,
      health: None,
      credits: 0,
      kept: Kept(loadout: [], moves: dict.new(), killer: None),
      pools: dict.new(),
      bar: None,
      ready_ms: dict.new(),
      strikes_refused: 0,
      empty: dict.new(),
      holdouts: dict.new(),
      holding: None,
    ),
    frames: entry,
    have:,
  )
}

/// The World of the last 0xAD of the frames, none when they hold none that reads.
fn world_in(frames frames: List(Frame)) -> Option(Int) {
  bot_frames.decoded(frames, enter_world.message_id, enter_world.decode)
  |> list.last
  |> option.from_result
  |> option.map(fn(entered) { entered.world_id })
}

/// The maximum health in the player's creation, cut to whole points as
/// `game_client.sheet` cuts it: zero, so that no rest follows, when the creation sets none.
fn max_health_of(unit unit: UnitCreatePlayer) -> Int {
  game_client.property_of(unit:, property_id: 7)
  |> result.unwrap(0.0)
  |> float.truncate
}

/// Runs the step and goes on with what it leaves, or stops the path at it.
fn step(
  bot bot: Bot,
  name name: String,
  run run: fn(Bot) -> Result(Bot, Halt),
  then then: fn(Bot) -> Result(Played, Stuck),
) -> Result(Played, Stuck) {
  case open_wait.named(name, fn() { run(bot) }) {
    Ok(bot) -> then(bot)
    Error(Blocked(bot: blocked, reason:)) ->
      case bot.landed {
        True ->
          Ok(played_at(
            bot: blocked,
            stop: StuckAfterTheLanding(step: name, reason:),
          ))
        False -> Error(Stuck(step: name, reason:, frames: frames_of(blocked)))
      }
    Error(Stopped(bot: stopped, stop:)) -> Ok(played_at(bot: stopped, stop:))
  }
}

/// Stops the path when the entry gave what the caller did not expect: another quest than the
/// route's start, 
/// or a loadout with no ability to kill or none to interrupt with. A base the rows do not
/// hold is no stop but a failure of the run's rows. The bot keeps the plan the loadout gives.
fn preflight(bot: Bot, route_start route_start: Int) -> Result(Bot, Halt) {
  let entry = frames_of(bot)
  let abilities = game_client.loadout_in(frames: entry).abilities
  use <- bool.guard(
    when: abilities == [],
    return: Error(Blocked(
      bot:,
      reason: "the entry held no 0x111 of a bag item to read the slot from",
    )),
  )
  case bot_frames.decoded(entry, quest_state.message_id, quest_state.decode) {
    [told, ..] if told.quest_id != route_start ->
      Error(Stopped(bot:, stop: QuestGranted(quest_id: told.quest_id)))
    _ ->
      case fight_plan.plan(bag: abilities, rows: bot.env.rows) {
        Ok(plan) ->
          Ok(
            Bot(
              ..bot,
              plan: Ok(plan),
              planned_level: quest_plan.level(log: bot.log),
            ),
          )
        Error(fight_plan.UnknownBase(..) as error) ->
          Error(Blocked(bot:, reason: fight_plan.describe(error:)))
        Error(error) -> Error(Stopped(bot:, stop: NoFightingAbility(error:)))
      }
  }
}

/// The bot with the fighting plan that the planned abilities of its entry's loadout give, or
/// with why they give none: a quest with no fight plays without one, and a fight that begins
/// then is a step that cannot go on.
fn planned_if_any(bot: Bot) -> Result(Bot, Halt) {
  let rows = bot.env.rows
  let abilities = bag_of(bot)
  let plan =
    fight_plan.plan(bag: fight_plan.planned(bag: abilities, rows:), rows:)
    |> result.map_error(fn(error) {
      "the entry's loadout gives no fight plan: " <> fight_plan.describe(error:)
    })
  Ok(Bot(..bot, plan:, planned_level: quest_plan.level(log: bot.log)))
}

/// The abilities the bot's bag holds, as (bag index, Spell4Base).
fn bag_of(bot: Bot) -> List(#(Int, Int)) {
  game_client.loadout_in(frames: list.append(bot.kept.loadout, frames_of(bot))).abilities
}

/// What the fights press: the plan of the entry's loadout.
fn plan_of(bot: Bot) -> Result(fight_plan.Plan, Halt) {
  result.map_error(bot.plan, Blocked(bot:, reason: _))
}

/// The ability of the fight bot that a press of the plan is.
fn ability_of(press press: fight_plan.Press) -> fight_bot.Ability {
  fight_bot.Ability(
    bag_index: press.bag_index,
    cast_ms: press.lands_ms,
    lingers_ms: press.wait_ms - press.lands_ms,
    strikes_most: press.strikes_most,
  )
}

/// The client's answer to the entry: 0x635 for the 0x636 it holds, and the first 0xF2
/// of the zone, which puts the player in the rings.
fn entered(bot: Bot) -> Result(Bot, Halt) {
  answer_the_grant(bot, frames: list.flatten(bot.chunks), what: "the entry")
}

/// The answer to the first 0x636 among the frames: 0x635 and the 0xF2 of the bot's zone,
/// then every read the connection wrote in answer.
fn answer_the_grant(
  bot: Bot,
  frames frames: List(Frame),
  what what: String,
) -> Result(Bot, Halt) {
  let granted =
    bot_frames.decoded(
      frames,
      client_control_granted.message_id,
      client_control_granted.decode,
    )
  case granted {
    [granted, ..] -> {
      game_client.echo_control(game: bot.game, echo_value: granted.echo_value)
      load_terrain(bot, zone: bot.zone)
      let began = list.length(bot.chunks)
      Ok(heard_since(bot: settle(bot), began:))
    }
    [] -> Error(Blocked(bot:, reason: what <> " held no 0x636 to answer"))
  }
}

/// The bot in the landing, entered as the first world was (`entered_world`), in the landing
/// zone. From here a step that cannot go on is a stop.
fn entered_the_landing(
  bot: Bot,
  family family: quest_plan.Family,
) -> Result(Bot, Halt) {
  let bot = Bot(..bot, landed: True)
  use zone <- result.try(
    list.first(family.zones)
    |> result.replace_error(Blocked(
      bot:,
      reason: "the zone family names no landing zone",
    )),
  )
  use bot <- result.map(entered_world(bot, zone:, what: "the landing"))
  Bot(..bot, world: bot.now_world)
}

/// The bot in the world its last 0xAD entered: what it held of the world it left (its own
/// unit, position, zone and the units it saw) is dropped for what the frames since that 0xAD
/// tell, and its 0x636 is answered with 0x635 and the terrain of `zone` loaded with 0xF2.
fn entered_world(
  bot: Bot,
  zone zone: Int,
  what what: String,
) -> Result(Bot, Halt) {
  let heard = frames_of(bot)
  let worlds = bot_frames.enter_worlds_in(heard)
  let frames = bot_frames.at_enter_world(heard, nth: worlds).1
  use own <- result.try(
    game_client.player_created_in(frames:)
    |> result.replace_error(Blocked(
      bot:,
      reason: what <> " held no 0x262 of the player",
    )),
  )
  let bot =
    Bot(
      ..bot,
      worlds:,
      own: own.unit_id,
      max_health: full_health(
        bot,
        frames:,
        own: own.unit_id,
        or: max_health_of(unit: own),
      ),
      health: bot_frames.own_health_in(frames:, own: own.unit_id, or: None),
      kept: Kept(..bot.kept, moves: dict.new(), killer: None),
      at: game_client.placed_at(unit: own),
      zone:,
      visiting_from: None,
      // Unit ids start again in a new world, so an old one would name another unit.
      used: dict.new(),
      waited: set.new(),
      pools: pools_after(dict.new(), frames:, own: own.unit_id),
      map_ahead_ms: ahead(
        of: bot.env.now(),
        held: own.tail.server_time_estimate_start - bot.env.now(),
        frames:,
      ),
      units: hear(units: no_units(), frames:),
    )
  answer_the_grant(bot, frames:, what:)
}

/// The bot once it has entered every world the server moved it to, which a 0xAD past the last
/// one it entered says: the move home at a use of the housing hologram, a Holocrypt's join,
/// or the yes at a zone's exit. It waits for the new world's 0x636. The frames name no zone,
/// so it reports the one it was in, unless the route goes on in another in that world
/// (`Route.moved`): then it enters that zone and `arrived` in it.
fn followed(bot: Bot) -> Result(Bot, Halt) {
  use <- bool.guard(when: !moved_on(bot:), return: Ok(bot))
  let grants = fn(frames: List(Frame)) {
    list.any(frames, fn(frame) {
      frame.message_id == client_control_granted.message_id
    })
  }
  let entered = bot_frames.enter_worlds_in(frames_of(bot))
  let bot = case
    grants(bot_frames.at_enter_world(frames_of(bot), nth: entered).1)
  {
    True -> bot
    False -> read_until(bot, what: "0x636 of the new world", found: grants)
  }
  case onward_of(bot) {
    None -> entered_world(bot, zone: bot.zone, what: "the new world")
    Some(onward) -> {
      let refusals = left_behind(bot)
      use bot <- result.map(entered_world(
        bot,
        zone: onward.zone,
        what: "the next zone's world",
      ))
      arrived(bot, onward:, refusals:)
    }
  }
}

/// The zone the route goes on in, in the World the server last moved the bot to.
fn onward_of(bot: Bot) -> Option(Onward) {
  use going <- option.then(bot.going)
  use world_id <- option.then(bot.now_world)
  going.route.moved(world_id)
}

/// Whether the bot read a 0xAD of a world it has not entered.
fn moved_on(bot bot: Bot) -> Bool {
  bot_frames.enter_worlds_in(frames_of(bot)) > bot.worlds
}

// Reading

/// What the bot holds after the frames it read and the bytes beyond them.
fn took(bot bot: Bot, frames frames: List(Frame), have have: BitArray) -> Bot {
  bot.env.heard(frames, quest_plan.aside(log: bot.log))
  Bot(
    ..bot,
    have:,
    chunks: [frames, ..bot.chunks],
    units: hear(units: bot.units, frames:),
    map_ahead_ms: ahead(of: bot.env.now(), held: bot.map_ahead_ms, frames:),
    max_health: full_health(bot, frames:, own: bot.own, or: bot.max_health),
    health: bot_frames.own_health_in(frames:, own: bot.own, or: bot.health),
    now_world: option.or(world_in(frames:), bot.now_world),
    control: option.or(
      option.from_result(list.last(controls_in(frames:))),
      bot.control,
    ),
    credits: bot_frames.credits_in(frames:, or: bot.credits),
    pools: pools_after(bot.pools, frames:, own: bot.own),
    holdouts: soldier_hold.heard(told: bot.holdouts, frames:),
    log: quest_plan.with_achievements(
      log: bot.log,
      achievements: bot_frames.completed_after(
        quest_plan.achievements(bot.log),
        frames:,
      ),
    ),
    offer: case list.last(game_client.offers_in(frames:)) {
      Ok(offer) if offer.dead == 1 -> Some(offer)
      Ok(_) -> None
      Error(Nil) -> bot.offer
    },
  )
}

/// The float stats of the own unit after the frames: its creation's (0x262) and each change
/// (0x935).
fn pools_after(
  held: Dict(Int, Float),
  frames frames: List(Frame),
  own own: Int,
) -> Dict(Int, Float) {
  list.fold(frames, held, fn(held, frame) {
    let set = fn(held, stat_id, bits) {
      float32.bits(bits)
      |> result.try(float32.value)
      |> result.map(dict.insert(held, stat_id, _))
      |> result.unwrap(held)
    }
    case frame.message_id {
      0x0262 ->
        case game_client.created_unit(body: frame.body) {
          Ok(game_client.PlayerCreated(unit:)) if unit.unit_id == own ->
            list.fold(unit.tail.stats, held, fn(held, stat) {
              case stat.value {
                unit_stat_value.Float(value) ->
                  set(held, stat.stat_id, value.value)
                _ -> held
              }
            })
          _ -> held
        }
      0x0935 ->
        case unit_float_stat_changed.decode(frame.body) {
          Ok(changed) if changed.unit_id == own ->
            set(held, changed.stat_id, changed.value)
          _ -> held
        }
      _ -> held
    }
  })
}

/// On a route, the maximum health the frames give the unit (`full_health_in`). A play of the
/// tutorial keeps the creation's, which its committed measure is of: a longer rest changes
/// when each fight falls, and with it who survives.
fn full_health(
  bot: Bot,
  frames frames: List(Frame),
  own own: Int,
  or or: Int,
) -> Int {
  use <- bool.guard(when: option.is_none(bot.going), return: or)
  bot_frames.full_health_in(frames:, own:, or:)
}

/// How far the map's time is ahead of `now` after the frames, by the map times in them.
fn ahead(of now: Int, held held: Int, frames frames: List(Frame)) -> Int {
  list.fold(game_client.map_times_in(frames:), held, fn(ahead_ms, time) {
    int.max(ahead_ms, time - now)
  })
}

/// What the units hold after the frames the bot read: each creature created, each unit's
/// faction, where each unit stands, and every unit that is dead, whichever read told it
/// (`learn_life`).
pub fn hear(units units: Units, frames frames: List(Frame)) -> Units {
  let #(dead, deaths) =
    list.fold(frames, #(units.dead, units.deaths), learn_life)
  Units(
    ..units,
    creatures: list.fold(frames, units.creatures, learn),
    factions: list.fold(frames, units.factions, learn_faction),
    others: list.fold(frames, units.others, fn(others, frame) {
      game_client.observe(others:, frame:)
    }),
    dead:,
    deaths:,
    fighting: list.fold(
      game_client.fight_in(frames:),
      units.fighting,
      fn(fighting, event) {
        case event {
          game_client.InCombat(unit_id:, in_combat: True) ->
            set.insert(fighting, unit_id)
          game_client.InCombat(unit_id:, in_combat: False) ->
            set.delete(fighting, unit_id)
          _ -> fighting
        }
      },
    ),
  )
}

/// The dead units and the deaths seen after the frame: a 0x88c marks its unit dead or alive,
/// and a 0x262 creates it dead or alive (`game_client.life_created_in`).
fn learn_life(
  held: #(Set(Int), Dict(Int, Int)),
  frame: Frame,
) -> #(Set(Int), Dict(Int, Int)) {
  let #(dead, deaths) = held
  case frame.message_id {
    0x088C ->
      list.fold(game_client.deaths_in(frames: [frame]), held, fn(held, state) {
        let #(dead, deaths) = held
        case state.1, set.contains(dead, state.0) {
          True, False -> #(
            set.insert(dead, state.0),
            dict.upsert(deaths, state.0, fn(died) { option.unwrap(died, 0) + 1 }),
          )
          True, True -> held
          False, _ -> #(set.delete(dead, state.0), deaths)
        }
      })
    0x0262 ->
      case game_client.life_created_in(frame:) {
        Ok(#(unit_id, True)) -> #(set.insert(dead, unit_id), deaths)
        Ok(#(unit_id, False)) -> #(set.delete(dead, unit_id), deaths)
        Error(Nil) -> held
      }
    _ -> held
  }
}

/// How many deaths of units of the creatures the bot saw since `before`, the deaths it had
/// seen then: the quest counts each such death, whichever fight read it.
pub fn kills_since(
  units units: Units,
  creatures creatures: List(Int),
  before before: Dict(Int, Int),
) -> Int {
  use kills, unit_id, died <- dict.fold(units.deaths, 0)
  case dict.get(units.creatures, unit_id) {
    Ok(creature) ->
      case list.contains(creatures, creature) {
        True -> kills + died - result.unwrap(dict.get(before, unit_id), 0)
        False -> kills
      }
    Error(Nil) -> kills
  }
}

/// The bot with the unit used up, unless the bot's own unit is dead: a press or a talk of a
/// dead unit used nothing up, and the unit is still there for the step that goes on after the
/// bot's revival.
fn spend(bot: Bot, unit_id: Int) -> Bot {
  use <- bool.guard(when: is_dead(bot:), return: bot)
  let spent = set.insert(bot.units.spent, unit_id)
  let used = case bot.working {
    Some(at) -> dict.insert(bot.used, at, spent)
    None -> bot.used
  }
  Bot(..bot, used:, units: Units(..bot.units, spent:))
}

/// The Creature2 of the unit a 0x262 creates, when it creates a creature or an object.
fn learn(creatures: Dict(Int, Int), frame: Frame) -> Dict(Int, Int) {
  case frame.message_id {
    0x0262 ->
      case game_client.created_unit(body: frame.body) {
        Ok(game_client.CreatureCreated(unit:)) ->
          dict.insert(creatures, unit.unit_id, unit.creature_id)
        Ok(game_client.ObjectCreated(unit_id:, ..)) ->
          unit_create_static.decode(frame.body)
          |> result.map(fn(object) {
            dict.insert(creatures, unit_id, object.creature_id)
          })
          |> result.unwrap(or: creatures)
        Ok(game_client.PlayerCreated(..))
        | Ok(game_client.GhostCreated(..))
        | Ok(game_client.PickupCreated(..))
        | Ok(game_client.HarvestCreated(..))
        | Ok(game_client.DestructibleCreated(..))
        | Ok(game_client.PlugCreated(..))
        | Ok(game_client.PetCreated(..))
        | Ok(game_client.MountCreated(..))
        | Error(Nil) -> creatures
      }
    _ -> creatures
  }
}

fn learn_faction(factions: Dict(Int, Int), frame: Frame) -> Dict(Int, Int) {
  case frame.message_id {
    0x0262 ->
      case game_client.created_unit(body: frame.body) {
        Ok(game_client.CreatureCreated(unit:)) ->
          dict.insert(factions, unit.unit_id, unit.tail.faction_id)
        Ok(game_client.PlayerCreated(unit:)) ->
          dict.insert(factions, unit.unit_id, unit.tail.faction_id)
        Ok(game_client.ObjectCreated(..))
        | Ok(game_client.GhostCreated(..))
        | Ok(game_client.PickupCreated(..))
        | Ok(game_client.HarvestCreated(..))
        | Ok(game_client.DestructibleCreated(..))
        | Ok(game_client.PlugCreated(..))
        | Ok(game_client.PetCreated(..))
        | Ok(game_client.MountCreated(..))
        | Error(Nil) -> factions
      }
    _ -> factions
  }
}

/// Reads all the server has written once its processes have taken all they were sent.
fn settle(bot: Bot) -> Bot {
  let #(frames, have) = bot.env.reading(bot.game, bot.have)
  took(bot:, frames:, have:)
}

/// The frames of the bot's last read.
fn newest_read(bot bot: Bot) -> List(Frame) {
  result.unwrap(list.first(bot.chunks), or: [])
}

/// Reads as `settle` does and answers each 0x636 the read holds, as the client does
/// (`opcode.0x635`).
fn settle_answering_controls(bot: Bot) -> Bot {
  let settled = settle(bot)
  echo_controls(bot: settled, frames: newest_read(bot: settled))
  settled
}

/// Sends a 0x635 for each 0x636 among the frames, in order: the same echo value.
fn echo_controls(bot bot: Bot, frames frames: List(Frame)) -> Nil {
  echo_each(bot:, granted: controls_in(frames:))
}

/// Sends a 0x635 for each of the 0x636s, in order.
fn echo_each(
  bot bot: Bot,
  granted granted: List(client_control_granted.ClientControlGranted),
) -> Nil {
  list.each(granted, fn(granted) {
    game_client.echo_control(game: bot.game, echo_value: granted.echo_value)
  })
}

/// Answers each of the 0x636s, then reads what that brought.
fn echoed_and_settled(
  bot: Bot,
  granted granted: List(client_control_granted.ClientControlGranted),
) -> Bot {
  echo_each(bot:, granted:)
  settle(bot)
}

/// The 0x636s among the frames, in order.
fn controls_in(
  frames frames: List(Frame),
) -> List(client_control_granted.ClientControlGranted) {
  bot_frames.decoded(
    frames,
    client_control_granted.message_id,
    client_control_granted.decode,
  )
}

/// Off the mount, when the last 0x636 gave the bot the control of one: a rider's press of a
/// projector is refused. It asks to leave (0x01AF) and answers the 0x636 of its own unit.
fn dismounted(bot: Bot) -> Bot {
  let riding = case bot.control {
    Some(granted) -> unit_id_range.is_mount(unit_id: granted.unit_id)
    None -> False
  }
  case riding {
    True -> {
      game_client.send_world(
        game: bot.game,
        message_id: leave_ride_request.message_id,
        body: game_client.encoded_body(leave_ride_request.encode(
          leave_ride_request.LeaveRideRequest,
        )),
      )
      let bot =
        read_until(bot, what: "0x636 of the bot's own unit", found: fn(frames) {
          list.any(controls_in(frames:), fn(granted) {
            granted.unit_id == bot.own
          })
        })
      echoed_and_settled(bot, granted: controls_in(frames: newest_read(bot:)))
    }
    False -> bot
  }
}

/// Reads until the frames read here satisfy `found`, which waits for `what`: the name
/// the test shows when its deadline passes in this wait.
fn read_until(
  bot: Bot,
  what what: String,
  found found: fn(List(Frame)) -> Bool,
) -> Bot {
  let #(frames, have) =
    open_wait.named(what, fn() {
      game_client.read_until(game: bot.game, have: bot.have, found:)
    })
  took(bot:, frames:, have:)
}

// Moving

/// Moves to the position and reads all the connection wrote in answer.
fn move(bot: Bot, to to: Point) -> Bot {
  game_client.move_to(
    game: bot.game,
    clock: bot.clock,
    x: to.0,
    y: to.1,
    z: to.2,
  )
  let bot = back_in_the_leg(Bot(..bot, at: to, clock: bot.clock + 100))
  settle(bot)
}

/// The distance, between the bot's place and the unit's, at which the bot presses a
/// tool's button: close (`use_distance`) for a spell with no minimum range, else the far end
/// of its range less `far_end_margin`, away from a unit that would see the player and fight
/// (a spell may refuse a target in combat). The server measures the edge-to-edge gap
/// (`activate.range_of`) and the unit's radius is not known to the bot; the test beside
/// `UseTool` holds every shipped row to it.
pub fn tool_distance(limits limits: Limits) -> Float {
  case limits.min >. 0.0 {
    True -> limits.max -. far_end_margin
    False -> use_distance
  }
}

/// How far inside a tool spell's maximum range the bot stands.
const far_end_margin = 1.0

/// Moves to where a unit at `at` is within reach of use.
fn approach(bot bot: Bot, at at: Point) -> Bot {
  move(bot, to: #(at.0 +. use_distance, at.1, at.2))
}

/// Moves to the place and reads what the connection wrote in answer, which holds the
/// objective's progress when the move counts.
fn visit(bot bot: Bot, place place: Point) -> Result(Bot, Halt) {
  game_client.move_to(
    game: bot.game,
    clock: bot.clock,
    x: place.0,
    y: place.1,
    z: place.2,
  )
  let bot = back_in_the_leg(Bot(..bot, at: place, clock: bot.clock + 100))
  Ok(settle(bot))
}

// Units

/// The nearest unit of one of the creatures that the bot has not used and that stands
/// within sight, waiting for its creation when none is known yet. Where the creatures'
/// units come from stored spawn rows and the caller knows the loaded rows, a creature none
/// of whose rows is loaded ends the path with the stop that names it (`missing_spawn`).
fn find(
  bot: Bot,
  creatures: List(Int),
  source: Source,
) -> Result(#(Bot, Int, Point), Halt) {
  case nearest(units: bot.units, from: bot.at, creatures:) {
    Ok(#(unit_id, at)) -> Ok(#(bot, unit_id, at))
    Error(Nil) ->
      case source, missing_spawn(spawns: bot.env.spawns, creatures:) {
        StoredSpawn, Some(stop) -> Error(Stopped(bot:, stop:))
        _, _ if bot.landed -> find_by_walking(bot, creatures, or_stop: False)
        StoredSpawn, None | PlacedByObjective, _ ->
          find(
            read_until(
              bot,
              what: "0x262 of a unit of Creature2 "
                <> string.join(list.map(creatures, int.to_string), " or "),
              found: fn(frames) {
                list.any(frames, fn(frame) { frame.message_id == 0x0262 })
              },
            ),
            creatures,
            source,
          )
      }
  }
}

/// The waits for a fight to end before the bot gives a calm target up, and the length of
/// each in milliseconds: guesses.
const calm_waits = 3

const calm_wait_ms = 10_000

/// `find` of a unit that is in no fight: each fighting unit found is passed over for this
/// look. With none left but those, the bot waits for a fight to end and looks again,
/// `calm_waits` times in all.
fn find_calm(
  bot: Bot,
  creatures: List(Int),
  passed passed: Set(Int),
  waited waited: Int,
) -> Result(#(Bot, Int, Point), Halt) {
  let spent = bot.units.spent
  let with_spent = fn(bot: Bot, spent) {
    Bot(..bot, units: Units(..bot.units, spent:))
  }
  let restored = with_spent(_, spent)
  let hidden = with_spent(bot, set.union(spent, passed))
  // Before the landing `find` reads until a unit is made, which none need be while the units
  // that stand fight.
  let looked = case
    set.is_empty(passed)
    || bot.landed
    || result.is_ok(nearest(units: hidden.units, from: bot.at, creatures:))
  {
    True -> find(hidden, creatures, StoredSpawn)
    False ->
      Error(Stopped(bot: hidden, stop: NoUnitStands(creature_ids: creatures)))
  }
  case looked |> result.map_error(in_halt(_, restored)) {
    Ok(#(found, unit_id, at)) -> {
      let found = restored(found)
      case set.contains(found.units.fighting, unit_id) {
        True ->
          find_calm(
            found,
            creatures,
            passed: set.insert(passed, unit_id),
            waited:,
          )
        False -> Ok(#(found, unit_id, at))
      }
    }
    Error(Stopped(bot: empty, stop: NoUnitStands(..)) as halt) -> {
      use <- bool.guard(
        when: set.is_empty(passed) || is_dead(bot: empty),
        return: Error(halt),
      )
      use <- bool.guard(
        when: waited >= calm_waits,
        return: Error(Stopped(
          bot: empty,
          stop: UnitsStayedFighting(creature_ids: creatures),
        )),
      )
      empty.env.advance(calm_wait_ms)
      find_calm(settle(empty), creatures, passed: set.new(), waited: waited + 1)
    }
    Error(halt) -> Error(halt)
  }
}

/// The eight directions around a unit a stand is tried in, on the ground's two axes, the
/// first the one every other stand is made in (`fight_plan.stand_place`).
const directions = [
  #(1.0, 0.0),
  #(0.707, 0.707),
  #(0.0, 1.0),
  #(-0.707, 0.707),
  #(-1.0, 0.0),
  #(-0.707, -0.707),
  #(0.0, -1.0),
  #(0.707, -0.707),
]

/// The place `metres` from the unit with the fewest living hostile units inside the aggro
/// ring of it, the first of `directions` among equals.
fn quiet_place(bot bot: Bot, unit unit: Point, metres metres: Float) -> Point {
  let hostiles = hostile_units(bot) |> result.unwrap([])
  let crowd = fn(place) {
    list.count(hostiles, fn(other) {
      creature_route.distance(place, other.1)
      <=. bot.env.rows.aggro_range_metres
    })
  }
  list.map(directions, fn(direction) {
    #(unit.0 +. direction.0 *. metres, unit.1, unit.2 +. direction.1 *. metres)
  })
  |> list.sort(fn(left, right) { int.compare(crowd(left), crowd(right)) })
  |> list.first
  |> result.unwrap(fight_plan.stand_place(unit:, stand_metres: metres))
}

/// The living units hostile to the bot's own, with where each stands; none while the bot
/// holds no faction of its own.
fn hostile_units(bot: Bot) -> Result(List(#(Int, Point)), Nil) {
  use own <- result.map(dict.get(bot.units.factions, bot.own))
  let levels = faction_level.build(tables: bot.env.sources.tables)
  list.filter(dict.to_list(bot.units.others), fn(held) {
    case dict.get(bot.units.factions, held.0) {
      Ok(faction) ->
        !set.contains(bot.units.dead, held.0)
        && faction_level.hostile(levels:, from: own, to: faction)
      Error(Nil) -> False
    }
  })
}

/// How many of the nearest spawn places of a creature the bot goes to before it stops: a
/// bound of this bot's own, a guess, so that a creature with many spawn rows ends the walk
/// (as a recorded stop) instead of crossing the world.
const places_tried = 6

/// Past the landing the units of the world stand where their spawn rows put them, far from the
/// bot: it goes to the nearest places of the creatures' rows, one at a time and reads what the
/// connection wrote there, until a unit of one of them stands within sight; with none it ends
/// the path with the stop that names the creatures.
fn find_by_walking(
  bot: Bot,
  creatures: List(Int),
  or_stop or_stop: Bool,
) -> Result(#(Bot, Int, Point), Halt) {
  let places =
    list.flat_map(creatures, fn(creature) {
      dict.get(bot.env.places, creature) |> result.unwrap(or: [])
    })
    |> list.sort(fn(left, right) {
      float.compare(
        squared_distance(left, bot.at),
        squared_distance(right, bot.at),
      )
    })
    |> list.take(places_tried)
  let look = fn(bot: Bot) {
    case nearest(units: bot.units, from: bot.at, creatures:) {
      Ok(#(unit_id, at)) -> Ok(#(bot, unit_id, at))
      Error(Nil) -> walk_to_places(bot, creatures:, places:, or_stop:)
    }
  }
  let fresh = set.difference(used_units_of(bot, creatures), bot.waited)
  after_a_respawn(
    look(bot),
    waits: fn(_) { !set.is_empty(fresh) },
    again: fn(empty) {
      look(Bot(..empty, waited: set.union(empty.waited, fresh)))
    },
  )
}

/// The units of these creatures the bot used up, which the server may have removed for a
/// respawn: a route keeps them by quest and slot (`working_on`).
fn used_units_of(bot: Bot, creatures: List(Int)) -> Set(Int) {
  dict.values(bot.used)
  |> list.fold(set.new(), set.union)
  |> set.filter(fn(unit_id) {
    dict.get(bot.units.creatures, unit_id)
    |> result.map(list.contains(creatures, _))
    |> result.unwrap(False)
  })
}

fn walk_to_places(
  bot: Bot,
  creatures creatures: List(Int),
  places places: List(Point),
  or_stop or_stop: Bool,
) -> Result(#(Bot, Int, Point), Halt) {
  case places {
    [] -> Error(Stopped(bot:, stop: NoUnitStands(creature_ids: creatures)))
    [place, ..rest] -> {
      let bot = move(bot, to: place)
      let stands = fn(bot: Bot) {
        nearest(units: bot.units, from: bot.at, creatures:)
      }
      // Under an open silence a place that shows no unit yet is pending until the wait ends:
      // the unit may be created in a later read. A wait that ran out goes on to the next
      // place, and the one at the last place is the tool's timeout. Under `Final` the next
      // place is tried at once.
      let bot = case stands(bot) {
        Ok(_) -> bot
        Error(Nil) ->
          case
            waited_out_since(
              bot:,
              since: silence.clock(silence: bot.env.silence),
              found: fn(read) { result.is_ok(stands(read)) },
            )
          {
            Ok(bot) -> bot
            Error(fight_bot.RanOut(wait_ms:, ..)) if rest == [] && !or_stop ->
              socket_failure.fail(socket_failure.Silent(
                waiting_for: "a unit of Creature2 "
                  <> creatures_named(creatures)
                  <> " shown at its spawn rows",
                wait_ms:,
              ))
            Error(unfound) -> unfound.state
          }
      }
      case stands(bot) {
        Ok(#(unit_id, at)) -> Ok(#(bot, unit_id, at))
        Error(Nil) -> walk_to_places(bot, creatures:, places: rest, or_stop:)
      }
    }
  }
}

/// The nearest unit of one of the creatures that is neither spent nor dead and stands within sight of
/// the point, with where it stands.
pub fn nearest(
  units units: Units,
  from from: Point,
  creatures creatures: List(Int),
) -> Result(#(Int, Point), Nil) {
  wanted_in_sight(units:, from:, creatures:)
  |> list.sort(fn(left, right) {
    float.compare(
      squared_distance(left.1, from),
      squared_distance(right.1, from),
    )
    |> order.break_tie(int.compare(left.0, right.0))
  })
  |> list.first
}

/// Every unit of one of the creatures that is neither spent nor dead and stands within sight
/// of the point, with where it stands.
fn wanted_in_sight(
  units units: Units,
  from from: Point,
  creatures creatures: List(Int),
) -> List(#(Int, Point)) {
  list.filter(dict.to_list(units.others), fn(held) {
    let #(unit_id, at) = held
    case dict.get(units.creatures, unit_id) {
      Ok(creature) ->
        list.contains(creatures, creature)
        && !set.contains(units.spent, unit_id)
        && !set.contains(units.dead, unit_id)
        && squared_distance(at, from) <=. sight.range *. sight.range
      Error(Nil) -> False
    }
  })
}

/// The unit of the creatures to fight: of those in sight that one player can fight, the one
/// with the fewest other living units hostile to the bot's near the place it would stand at,
/// the nearest of those.
fn loneliest(
  bot bot: Bot,
  creatures creatures: List(Int),
  stand_metres stand_metres: Float,
) -> Result(#(Int, Point), Nil) {
  use hostiles <- result.try(hostile_units(bot))
  fight_plan.loneliest(
    wanted: wanted_in_sight(units: bot.units, from: bot.at, creatures:)
      |> list.filter(fn(held) {
        option.is_none(group_stop_of(bot:, unit_id: held.0))
      }),
    hostiles:,
    stand_metres:,
    ring_metres: bot.env.rows.aggro_range_metres,
    from: bot.at,
  )
}

/// Finds the nearest unit of one of the creatures (`find`, from the stored spawns) and walks
/// to it: the bot and the unit's id. With `present` the bot walks to where the unit stands
/// now, along the path it runs, since a use or a press of a unit that walks misses at the
/// place it was told; else to that place.
fn approach_one_of(
  bot bot: Bot,
  creatures creatures: List(Int),
  present present: Bool,
) -> Result(#(Bot, Int), Halt) {
  use #(bot, unit_id, seen_at) <- result.map(find(bot, creatures, StoredSpawn))
  let at = case present {
    True -> place_now(bot:, unit_id:, seen_at:)
    False -> seen_at
  }
  #(approach(bot:, at:), unit_id)
}

// Quests

/// The bot after it mentioned the quest (0x360), which the server answers with nothing.
fn mentioned(bot: Bot, quest_id quest_id: Int) -> Bot {
  let #(answer, have) =
    quest_bot.mention(
      game: bot.game,
      have: bot.have,
      read: bot.env.reading,
      quest_id:,
    )
  took(bot:, frames: answer.frames, have:)
}

/// Whether the turn-in of the quest needs a mention first: a quest the log holds no state of
/// completes without being taken, and one with Quest2 flags 0x400 is then refused without
/// its mention.
fn needs_mention_to_turn_in(bot bot: Bot, quest_id quest_id: Int) -> Bool {
  quest_plan.state_of(log: bot.log, quest_id:) == None
  && case quest2.get(tables: bot.env.sources.tables, id: Quest2Id(quest_id)) {
    Ok(row) ->
      quest_row.has_flag(flags: row.flags, flag: quest_rule.needs_mention_flag)
    Error(Nil) -> False
  }
}

/// Opens the quest giver's dialog and accepts the quest at it, mentioning it first
/// when the client does.
fn accept_from(
  bot bot: Bot,
  givers givers: List(Int),
  quest_id quest_id: Int,
  mention mention: Bool,
) -> Result(Bot, Halt) {
  use #(bot, unit_id) <- result.try(approach_one_of(bot, givers, present: False))
  let #(talked, have) =
    quest_bot.talk(
      game: bot.game,
      have: bot.have,
      read: bot.env.reading,
      unit_id:,
    )
  let bot = took(bot:, frames: talked.frames, have:)
  let bot = case mention {
    True -> mentioned(bot, quest_id:)
    False -> bot
  }
  let bot = asking(bot)
  let #(accepted, have) =
    quest_bot.accept(
      game: bot.game,
      have: bot.have,
      read: bot.env.reading,
      quest_id:,
    )
  let bot = took(bot:, frames: accepted.frames, have:)
  case accepted.states {
    [] ->
      // Under an open silence the quest state may come in a later read, and a wait that
      // runs out is the tool's timeout, never a block; under `Final` the accept that gave
      // none is blocked from the absence, with no wait.
      case
        waited_for(
          bot:,
          found: fn(read) {
            bot_frames.decoded(
              newest_read(bot: read),
              quest_state.message_id,
              quest_state.decode,
            )
            != []
          },
          waiting_for: "the accept of quest " <> int.to_string(quest_id),
        )
      {
        Ok(read) -> Ok(read)
        Error(bot) ->
          Error(Blocked(bot:, reason: gave_no_quest_state(quest_id:)))
      }
    _ -> Ok(bot)
  }
}

/// Talks to a unit of one of the creatures the objective counts, and uses it up. The talk must
/// progress the objective in slot `objective_index` of the quest (Quest2.objective0 to
/// objective05). A talk that counts for another objective leaves this one short: under
/// `Final` the step is blocked from the frames at hand, and under an open silence the bot
/// waits for a progress that counts and ends with the tool's timeout when none comes.
fn talk_for_objective(
  bot bot: Bot,
  creatures creatures: List(Int),
  quest_id quest_id: Int,
  objective_index objective_index: Int,
) -> Result(Bot, Halt) {
  use #(bot, unit_id) <- result.try(approach_one_of(
    bot,
    creatures,
    present: False,
  ))
  let #(talked, have) =
    quest_bot.talk(
      game: bot.game,
      have: bot.have,
      read: bot.env.reading,
      unit_id:,
    )
  let bot = took(bot:, frames: talked.frames, have:)
  let bot = spend(bot, unit_id)
  let counts = fn(progress: List(QuestObjectiveProgress)) {
    list.any(progress, fn(progress) {
      progress.quest_id == quest_id
      && progress.objective_index == objective_index
    })
  }
  let talk_words =
    "the talk to unit "
    <> int.to_string(unit_id)
    <> " of Creature2 "
    <> creatures_named(creatures)
  case counts(talked.progress) {
    True -> Ok(bot)
    // Under an open silence a progress that does not count for this objective is pending
    // until the wait ends, so a later read may hold the one that does, and a wait that runs
    // out is the tool's timeout, never a block; under `Final` the step is blocked from the
    // frames at hand, with no wait.
    False ->
      case
        waited_for(
          bot:,
          found: fn(read) {
            counts(bot_frames.decoded(
              newest_read(bot: read),
              quest_objective_progress.message_id,
              quest_objective_progress.decode,
            ))
          },
          waiting_for: "the progress of objective slot "
            <> int.to_string(objective_index)
            <> " of quest "
            <> int.to_string(quest_id)
            <> " after "
            <> talk_words,
        )
      {
        Ok(read) -> Ok(read)
        Error(bot) ->
          Error(Blocked(
            bot:,
            reason: talk_words
              <> " did not progress objective slot "
              <> int.to_string(objective_index)
              <> " of quest "
              <> int.to_string(quest_id),
          ))
      }
  }
}

/// Opens the receiver's dialog and turns the quest in, with no reward chosen.
fn turn_in(
  bot bot: Bot,
  quest_id quest_id: Int,
  receivers receivers: List(Int),
) -> Result(Bot, Halt) {
  use <- bool.lazy_guard(
    when: turns_in_by_call(bot:, quest_id:, receivers:),
    return: fn() { Ok(rewarded(bot, quest_id:, by_communicator: True)) },
  )
  use #(bot, unit_id) <- result.try(approach_one_of(
    bot,
    receivers,
    present: False,
  ))
  let #(talked, have) =
    quest_bot.talk(
      game: bot.game,
      have: bot.have,
      read: bot.env.reading,
      unit_id:,
    )
  let bot = took(bot:, frames: talked.frames, have:)
  // A move read at the receiver: the talk went to a unit of the world left.
  use <- bool.lazy_guard(when: moved_on(bot:), return: fn() {
    use bot <- result.try(followed(bot))
    turn_in(bot:, quest_id:, receivers:)
  })
  let bot = case needs_mention_to_turn_in(bot:, quest_id:) {
    True -> mentioned(bot, quest_id:)
    False -> bot
  }
  Ok(rewarded(bot, quest_id:, by_communicator: False))
}

/// Whether the turn-in goes by the communicator: the server moved the bot to another world
/// or none of the receivers has a spawn in the leg's world, none is in sight, and the
/// quest's flags hold the one that lets any receiver call (`quest_plan.hands_in_by_call`).
fn turns_in_by_call(
  bot bot: Bot,
  quest_id quest_id: Int,
  receivers receivers: List(Int),
) -> Bool {
  {
    bot.now_world != bot.world
    || quest_plan.none_stands_here(
      sources: bot.env.sources,
      log: bot.log,
      creatures: receivers,
    )
  }
  && result.is_error(nearest(
    units: bot.units,
    from: bot.at,
    creatures: receivers,
  ))
  && quest_plan.hands_in_by_call(tables: bot.env.sources.tables, quest_id:)
}

/// The bot about to send its step's accept or hand-in.
fn asking(bot: Bot) -> Bot {
  Bot(..bot, asked: Some(list.length(bot.chunks)))
}

/// The bot after it turned the quest in (0x35D), at a creature or by the communicator.
fn rewarded(
  bot: Bot,
  quest_id quest_id: Int,
  by_communicator by_communicator: Bool,
) -> Bot {
  // The reward the bot chooses is the first choice row the server offers it, none when the
  // quest has none.
  let reward_id =
    quest_plan.offered_choices(
      sources: bot.env.sources,
      log: bot.log,
      choices: quest_turn_in.choices_of(
        tables: bot.env.sources.tables,
        quest_id:,
      ),
    )
    |> list.first
    |> result.map(fn(reward) { reward.id })
    |> result.unwrap(or: 0)
  let bot = asking(bot)
  // Past the landing a turn-in the server refuses is a step that changed nothing, not a wait.
  let #(turned, have) = case bot.landed {
    True ->
      quest_bot.turn_in_settled(
        game: bot.game,
        have: bot.have,
        read: bot.env.reading,
        quest_id:,
        reward_id:,
        by_communicator:,
      )
    False ->
      quest_bot.turn_in(
        game: bot.game,
        have: bot.have,
        quest_id:,
        reward_id:,
        by_communicator:,
      )
  }
  let bot = took(bot:, frames: turned.frames, have:)
  case bot.going {
    Some(_) -> delete_added(bot, frames: turned.frames)
    None -> bot
  }
}

/// The bot with the items the frames added to its bags deleted, as `bag_keeping` picks them.
fn delete_added(bot: Bot, frames frames: List(Frame)) -> Bot {
  bag_keeping.deleted(
    tables: bot.env.sources.tables,
    items: game_client.items_in(frames:),
  )
  |> list.each(item_bot.send_delete(game: bot.game, place: _))
  bot
}

/// Uses the nearest unit of the creature, which has no activate spell, as the client's own
/// use of a unit (0xB3).
fn use_creature(bot bot: Bot, creature creature: Int) -> Result(Bot, Halt) {
  use #(bot, unit_id) <- result.try(approach_one_of(
    bot,
    [creature],
    present: option.is_some(bot.going),
  ))
  let #(answer, have) =
    quest_bot.use_unit(
      game: bot.game,
      have: bot.have,
      read: bot.env.reading,
      unit_id:,
    )
  let bot = took(bot:, frames: answer.frames, have:)
  // A play of the tutorial uses a unit again, as its committed measure does.
  case bot.going {
    Some(_) -> Ok(spend(bot, unit_id))
    None -> Ok(bot)
  }
}

// Presses

/// Presses the activate spell of the nearest unit not yet pressed of any of the ways' creatures,
/// lets the cast time of that unit's creature pass and reads what its go counts.
fn press(bot bot: Bot, ways ways: List(quest_plan.Way)) -> Result(Bot, Halt) {
  let subject =
    quest_plan.pressing_subject(sources: bot.env.sources, log: bot.log)
  let creatures = list.map(ways, fn(way) { way.creature })
  use bot <- result.try(cleared(bot, creatures:, kills_left: kills_to_clear))
  use #(bot, server_cast_id, creature) <- result.try(pressed_for_goal(
    bot,
    creatures:,
  ))
  use way <- result.try(
    list.find(ways, fn(way) { way.creature == creature })
    |> result.replace_error(Blocked(
      bot:,
      reason: "the unit pressed is of Creature2 "
        <> int.to_string(creature)
        <> ", which no way names",
    )),
  )
  // The cast time of the column the server casts for this player, which the plan, with no
  // log to check it for, may not name.
  let cast_ms = cast_ms_for(bot, creature:, planned: way.cast_ms)
  case
    quest_plan.cast_interaction_base(
      sources: bot.env.sources,
      log: bot.log,
      creature:,
    )
  {
    Ok(spell4_base_id) -> {
      use bot <- result.map(interacted(
        bot:,
        cast_id: server_cast_id,
        spell4_base_id:,
        cast_ms:,
      ))
      // On a route the yes may be an exit's, whose move has to be read before the next
      // action is planned (`followed`).
      case bot.going {
        Some(_) -> timers_fired(bot)
        None -> bot
      }
    }
    Error(Nil) -> {
      let tables = bot.env.sources.tables
      let death_ms =
        quest_plan.activation_death_ms(tables:, creature:, subject:)
      gone(bot:, cast_ms: cast_ms + death_ms)
    }
  }
}

/// The cast time of the creature's activate cast for the bot's player, `planned` where it
/// cannot tell one.
fn cast_ms_for(bot: Bot, creature creature: Int, planned planned: Int) -> Int {
  quest_plan.activation_cast_ms(
    tables: bot.env.sources.tables,
    creature:,
    subject: quest_plan.pressing_subject(sources: bot.env.sources, log: bot.log),
  )
  |> result.unwrap(or: planned)
}

/// The most units the bot kills before one press: a bound of its own, a guess.
const kills_to_clear = 12

/// On a route past the landing, the bot beside the unit it is to press once it killed what
/// fights it there (`press_clearing`), when the press is one the server refuses in a fight.
/// Any other press goes out in the fight, since each enemy killed on the way costs the bot
/// health. A fight it cannot end halts the step.
fn cleared(
  bot: Bot,
  creatures creatures: List(Int),
  kills_left kills_left: Int,
) -> Result(Bot, Halt) {
  let refused_in_a_fight = fn(creature) {
    quest_plan.activation_needs_calm_caster(
      tables: bot.env.sources.tables,
      creature:,
      subject: quest_plan.pressing_subject(
        sources: bot.env.sources,
        log: bot.log,
      ),
    )
  }
  use <- bool.guard(
    when: option.is_none(bot.going)
      || !bot.landed
      || kills_left == 0
      || !list.any(creatures, refused_in_a_fight),
    return: Ok(bot),
  )
  use #(bot, _) <- result.try(approach_one_of(bot, creatures, present: True))
  bot.env.advance(rest_step_ms)
  let bot = heard_all(bot)
  case
    press_clearing.before(
      own: bot.own,
      fighting: bot.units.fighting,
      hostiles: hostile_units(bot) |> result.unwrap([]),
      creatures: bot.units.creatures,
      pressed: creatures,
      from: bot.at,
    )
  {
    press_clearing.Press -> Ok(bot)
    press_clearing.Wait -> Ok(out_of_combat(bot, tries: approach_tries).0)
    press_clearing.Kill(creature:) -> {
      use bot <- result.try(slay(
        bot:,
        creatures: [creature],
        kills: 1,
        slaying: fight_plan.ForHunt,
      ))
      cleared(bot, creatures:, kills_left: kills_left - 1)
    }
  }
}

/// The bot after the go of a cast of this cast time. A cast with none goes at once, and one
/// with several goes may write its progress with the first, so either has its progress in
/// the read that confirmed the press: the cast time passes, and what its later goes wrote is
/// read with nothing asked of it. Else the cast time passes and the go is read (`went`).
fn gone(bot bot: Bot, cast_ms cast_ms: Int) -> Result(Bot, Halt) {
  let progressed =
    list.any(newest_read(bot:), fn(frame) {
      frame.message_id == quest_objective_progress.message_id
    })
  case progressed, cast_ms {
    True, 0 -> Ok(bot)
    True, _ -> {
      bot.env.advance(cast_ms)
      Ok(settle(bot))
    }
    False, _ -> {
      bot.env.advance(cast_ms)
      went(bot:)
    }
  }
}

/// The press whose cast the client opens an interaction for, answered as the client answers
/// it: the window began (result 3), the cast time passes, the player succeeded (result 1),
/// at which the server sends the go. Progress the answer's read already holds is the go's.
fn interacted(
  bot bot: Bot,
  cast_id cast_id: Int,
  spell4_base_id spell4_base_id: Int,
  cast_ms cast_ms: Int,
) -> Result(Bot, Halt) {
  let #(bot, progress) = windowed(bot:, cast_id:, spell4_base_id:, cast_ms:)
  case progress, is_dead(bot:) {
    [_, ..], _ -> Ok(bot)
    [], True ->
      Error(Blocked(
        bot:,
        reason: "the bot's own unit died (0x88c) in the interaction, which wrote no objective progress (0x361)",
      ))
    [], False -> went(bot:)
  }
}

/// The bot after it answered the window of the cast as the client does: it began, the cast
/// time passes and the player succeeded, at which the server sends the go; and the objective
/// progress the last answer's read holds.
fn windowed(
  bot bot: Bot,
  cast_id cast_id: Int,
  spell4_base_id spell4_base_id: Int,
  cast_ms cast_ms: Int,
) -> #(Bot, List(QuestObjectiveProgress)) {
  let answer = fn(bot: Bot, result: InteractionResult) {
    let #(answered, have) =
      quest_bot.answer_window(
        game: bot.game,
        have: bot.have,
        read: bot.env.reading,
        cast_id:,
        spell4_base_id:,
        result:,
      )
    #(took(bot:, frames: answered.frames, have:), answered.progress)
  }
  let #(bot, _) = answer(bot, interaction_result.Started)
  bot.env.advance(cast_ms)
  answer(bot, interaction_result.Succeeded)
}

/// The bot after the go of the cast it let the cast time of pass, read for the objective's new
/// progress. A cast that wrote none because the bot's own unit died, or because the server has
/// nothing more to write, is the halt of the bot as it read it (`unwent`).
fn went(bot bot: Bot) -> Result(Bot, Halt) {
  case
    quest_bot.went(
      game: bot.game,
      have: bot.have,
      read: bot.env.reading,
      silence: bot.env.silence,
      own: bot.own,
    )
  {
    Ok(#(went, have)) -> Ok(took(bot:, frames: went.frames, have:))
    Error(unmet) -> Error(unwent(bot:, unmet:))
  }
}

/// The halt of a go that wrote no objective progress. The bot has read what it did write, so
/// a bot whose own unit died is a dead bot's halt, which the death flow takes past the landing.
fn unwent(bot bot: Bot, unmet unmet: quest_bot.Unmet) -> Halt {
  case unmet {
    quest_bot.Died(frames:, have:) ->
      Blocked(
        bot: took(bot:, frames:, have:),
        reason: "the bot's own unit died (0x88c) in the cast, which wrote no objective progress (0x361)",
      )
    quest_bot.NothingMore(frames:, have:) ->
      Blocked(
        bot: took(bot:, frames:, have:),
        reason: "the cast's go wrote no objective progress (0x361) and the server has nothing more to write",
      )
  }
}

/// Presses the button of the tool's spell at the nearest unit not yet pressed of any of the
/// creatures (the client's 0x9d, with the unit's position), lets the cast time pass and reads
/// what its go counts. A spell that asks for a calm target (`quest_plan.needs_calm_target`)
/// is not pressed at a unit that fights (`find_calm`), and the bot stands at the place beside
/// the unit with the fewest hostile units within their aggro range (`quiet_place`). A press
/// the server refuses ends the path with its refusal.
fn use_tool(
  bot bot: Bot,
  spell4_id spell4_id: Int,
  creatures creatures: List(Int),
  cast_ms cast_ms: Int,
  limits limits: Limits,
) -> Result(Bot, Halt) {
  // The wait is taken before the bot looks for the unit, and what was written meanwhile is
  // read: a unit walks on, and one gone to before the wait would be out of range after it,
  // or would reach the bot and fight.
  use bot <- result.try(cooled(bot:, spell4_id:))
  let calm =
    quest_plan.needs_calm_target(tables: bot.env.sources.tables, spell4_id:)
  use #(bot, unit_id, at) <- result.try(case calm {
    True -> find_calm(bot, creatures, passed: set.new(), waited: 0)
    False -> find(bot, creatures, StoredSpawn)
  })
  let at = place_now(bot:, unit_id:, seen_at: at)
  let metres = tool_distance(limits:)
  let stand = case calm {
    True -> quiet_place(bot:, unit: at, metres:)
    False -> fight_plan.stand_place(unit: at, stand_metres: metres)
  }
  let bot = move(bot, to: stand)
  let client_cast_id = bot.cast_id
  let bot = press_button(bot:, spell4_id:, unit_id:, at:) |> spend(unit_id)
  played_press(bot:, client_cast_id:, spell4_id:, cast_ms:)
}

/// Walks to the marker of a cast goal with no unit to aim at and presses the button of its
/// spell with no target (0x9d, unit 0) from where the bot stands. A press the server refuses
/// ends the path with its refusal: the bot guesses no target.
fn use_tool_alone(
  bot bot: Bot,
  spell4_id spell4_id: Int,
  place place: Point,
  cast_ms cast_ms: Int,
) -> Result(Bot, Halt) {
  use bot <- result.try(visit(bot:, place:))
  use bot <- result.try(cooled(bot:, spell4_id:))
  let client_cast_id = bot.cast_id
  let bot = press_button(bot:, spell4_id:, unit_id: 0, at: bot.at)
  played_press(bot:, client_cast_id:, spell4_id:, cast_ms:)
}

/// The bot after the wait that keeps an earlier press from holding the press of this spell,
/// with what was written meanwhile read.
fn cooled(bot bot: Bot, spell4_id spell4_id: Int) -> Result(Bot, Halt) {
  let tables = bot.env.sources.tables
  use cooldown_ms <- result.map(
    quest_plan.spell_cooldown_ms(tables:, spell4_id:)
    |> result.map_error(fn(error) {
      Blocked(bot:, reason: quest_plan.describe_cooldown(error:))
    }),
  )
  bot.env.advance(quest_plan.spell_wait_ms(tables:, spell4_id:, cooldown_ms:))
  settle(Bot(..bot, held_ms: cooldown_ms))
}

/// The bot after it pressed the button of the spell at the unit, 0 for none, from `at`.
fn press_button(
  bot bot: Bot,
  spell4_id spell4_id: Int,
  unit_id unit_id: Int,
  at at: Point,
) -> Bot {
  let #(answer, have) =
    quest_bot.press_tool(
      game: bot.game,
      have: bot.have,
      read: bot.env.reading,
      client_cast_id: bot.cast_id,
      spell4_id:,
      unit_id:,
      at:,
    )
  Bot(..took(bot:, frames: answer.frames, have:), cast_id: bot.cast_id + 1)
}

/// The bot after the server answered the button's press: the go of a confirmed cast, or the
/// halt of a refused or unanswered one.
fn played_press(
  bot bot: Bot,
  client_cast_id client_cast_id: Int,
  spell4_id spell4_id: Int,
  cast_ms cast_ms: Int,
) -> Result(Bot, Halt) {
  let #(bot, answered) =
    press_answered(
      bot:,
      client_cast_id:,
      waiting_for: "the confirmation or refusal of the press of tool spell "
        <> int.to_string(spell4_id),
    )
  case answered {
    PressConfirmed(..) -> gone(bot:, cast_ms:)
    PressRefusedWith(results:) -> {
      let stop = refusal(bot:, client_cast_id:, results:)
      Error(ending_the_goal(Stopped(bot:, stop:)))
    }
    PressUnanswered ->
      Error(Blocked(
        bot:,
        reason: "the press of tool spell "
          <> int.to_string(spell4_id)
          <> " was neither confirmed with a 0x7fd nor refused with a 0x7fc",
      ))
  }
}

/// The halt of a goal's press as the goal takes it: on a route past the landing a refusal
/// ends the goal, which sets the quest aside, and not the run. A dead bot's refusal is
/// `PressRefusedDead`, the stop the death is answered from, and a play that is no route ends
/// with its refusal.
fn ending_the_goal(halt: Halt) -> Halt {
  case halt {
    Stopped(bot:, stop: PressRefused(..) as stop) ->
      case option.is_some(bot.going) && bot.landed {
        True -> Blocked(bot:, reason: describe(stop:))
        False -> halt
      }
    Stopped(..) | Blocked(..) -> halt
  }
}

/// `pressed` for a goal of a quest (`ending_the_goal`).
fn pressed_for_goal(
  bot: Bot,
  creatures creatures: List(Int),
) -> Result(#(Bot, Int, Int), Halt) {
  pressed(bot, creatures:) |> result.map_error(ending_the_goal)
}

/// Walks to the marker of a zone goal and reports the zone it entered (0x63A), from the one it
/// last reported. A marker that is a teleporter's pad moves the player, so the 0x636 of that
/// move is answered, and one read after the report too: the server drops the bot's moves
/// until it is.
fn visit_zone(
  bot bot: Bot,
  place place: Point,
  zone zone: Int,
) -> Result(Bot, Halt) {
  use bot <- result.map(visit(bot:, place:))
  echo_controls(bot:, frames: newest_read(bot:))
  game_client.report_zone(game: bot.game, old: bot.zone, new: zone)
  settle_answering_controls(Bot(..bot, zone:, visiting_from: Some(bot.zone)))
}

/// The bot that moved on from a zone it visited for a goal, its leg's zone reported again:
/// the server settles a zone goal by the last report, so a later goal of the visited zone
/// would be done at its accept.
fn back_in_the_leg(bot: Bot) -> Bot {
  case bot.visiting_from {
    None -> bot
    Some(zone) -> {
      game_client.report_zone(game: bot.game, old: bot.zone, new: zone)
      Bot(..bot, zone:, visiting_from: None)
    }
  }
}

/// The server's answer to the press with this client cast id, from the bot's newest read, which
/// is the press's own, and the bot that read it. Where the silence is `Open` a read that holds
/// neither the confirmation nor the refusal is pending: the bot reads again until one does
/// or the wait ends (`waited_for`, which names `waiting_for` then). Where it is `Final` that
/// read is the `PressUnanswered` it is today.
fn press_answered(
  bot bot: Bot,
  client_cast_id client_cast_id: Int,
  waiting_for waiting_for: String,
) -> #(Bot, PressAnswer) {
  let answer_of = fn(bot: Bot) {
    press_answer(frames: newest_read(bot:), client_cast_id:)
  }
  let bot = case answer_of(bot) {
    PressUnanswered ->
      waited_for(
        bot:,
        found: fn(read) { answer_of(read) != PressUnanswered },
        waiting_for:,
      )
      |> result.unwrap(or: bot)
    PressConfirmed(..) | PressRefusedWith(..) -> bot
  }
  #(bot, answer_of(bot))
}

/// The bot turned to the unit, where its path has it now (`place_now`), from where it stands,
/// as a player faces what it right-clicks: a spell's persistence condition may end a cast
/// whose caster looks away. A unit the bot holds no place of leaves it as it is.
fn facing(bot: Bot, unit_id unit_id: Int) -> Bot {
  case dict.get(bot.units.others, unit_id) {
    Ok(seen_at) -> {
      face(bot:, from: bot.at, target: place_now(bot:, unit_id:, seen_at:))
      Bot(..bot, clock: bot.clock + 100)
    }
    Error(Nil) -> bot
  }
}

/// Presses the activate spell of the nearest unit not yet pressed of any of the creatures, and
/// gives what the server confirmed of the cast and the creature of the unit pressed.
fn pressed(
  bot: Bot,
  creatures creatures: List(Int),
) -> Result(#(Bot, Int, Int), Halt) {
  use #(bot, unit_id) <- result.try(approach_one_of(
    bot,
    creatures,
    present: option.is_some(bot.going),
  ))
  use creature <- result.try(
    dict.get(bot.units.creatures, unit_id)
    |> result.replace_error(Blocked(
      bot:,
      reason: "no creature is known of unit " <> int.to_string(unit_id),
    )),
  )
  let subject =
    quest_plan.pressing_subject(sources: bot.env.sources, log: bot.log)
  use cooldown_ms <- result.try(
    quest_plan.activation_cooldown_ms(
      tables: bot.env.sources.tables,
      creature:,
      subject:,
    )
    |> result.map_error(fn(error) {
      Blocked(bot:, reason: quest_plan.describe_cooldown(error:))
    }),
  )
  bot.env.advance(quest_plan.activation_wait_ms(
    tables: bot.env.sources.tables,
    creature:,
    subject:,
    cooldown_ms:,
  ))
  let bot = facing(Bot(..bot, held_ms: cooldown_ms), unit_id:)
  let client_cast_id = bot.cast_id
  let #(answer, have) =
    quest_bot.activate(
      game: bot.game,
      have: bot.have,
      read: bot.env.reading,
      client_cast_id:,
      unit_id:,
    )
  let bot =
    Bot(..took(bot:, frames: answer.frames, have:), cast_id: bot.cast_id + 1)
    |> spend(unit_id)
  let #(bot, answered) =
    press_answered(
      bot:,
      client_cast_id:,
      waiting_for: "the confirmation or refusal of the press on Creature2 "
        <> int.to_string(creature),
    )
  case answered {
    PressConfirmed(server_cast_id:) -> Ok(#(bot, server_cast_id, creature))
    PressRefusedWith(results:) ->
      Error(Stopped(bot:, stop: refusal(bot:, client_cast_id:, results:)))
    PressUnanswered ->
      Error(Blocked(
        bot:,
        reason: "the press on Creature2 "
          <> int.to_string(creature)
          <> " was neither confirmed with a 0x7fd nor refused with a 0x7fc",
      ))
  }
}

/// Presses a projector, lets its cast time pass and does what the client does at the
/// landing: answers the 0x636 of the move with 0x635, stands at the landing, reports
/// the zone it left and entered (0x63A) and its terrain (0xF2).
fn project(
  bot: Bot,
  creature creature: Int,
  landing landing: Place,
  cast_ms cast_ms: Int,
) -> Result(Bot, Halt) {
  let bot = dismounted(bot)
  use #(bot, _, _) <- result.try(pressed_for_goal(bot, creatures: [creature]))
  bot.env.advance(cast_ms)
  let bot =
    read_until(bot, what: "0x636 after the projector's go", found: fn(frames) {
      list.any(frames, fn(frame) {
        frame.message_id == client_control_granted.message_id
      })
    })
  let granted =
    bot_frames.decoded(
      list.flatten(list.reverse(bot.chunks)),
      client_control_granted.message_id,
      client_control_granted.decode,
    )
  case list.last(granted) {
    Error(Nil) ->
      Error(Blocked(bot:, reason: "the projector's go wrote no 0x636"))
    Ok(granted) -> {
      let zone = start_place.world_zone_id(landing)
      game_client.echo_control(game: bot.game, echo_value: granted.echo_value)
      let bot = move(bot, to: game_client.point_of(place: landing))
      game_client.report_zone(game: bot.game, old: bot.zone, new: zone)
      load_terrain(bot, zone:)
      Ok(settle(Bot(..bot, zone:)))
    }
  }
}

/// The client's 0xF2: the terrain of the zone is loaded.
fn load_terrain(bot: Bot, zone zone: Int) -> Nil {
  let assert Ok(body) =
    terrain_loaded.encode(TerrainLoaded(world_zone_id: zone))
    as "0x00F2 encodes"
  game_client.send_world(
    game: bot.game,
    message_id: terrain_loaded.message_id,
    body:,
  )
}

/// Presses the terminal, answers its window with yes and reads the move to the
/// landing, up to its last message of the entry and the pong after it.
fn depart(
  bot: Bot,
  terminal terminal: Int,
  window_base window_base: Int,
) -> Result(Bot, Halt) {
  use #(bot, server_cast_id, _) <- result.try(
    pressed_for_goal(bot, creatures: [terminal]),
  )
  let #(answered, have) =
    quest_bot.answer_window(
      game: bot.game,
      have: bot.have,
      read: bot.env.reading,
      cast_id: server_cast_id,
      spell4_base_id: window_base,
      result: interaction_result.Succeeded,
    )
  let bot = took(bot:, frames: answered.frames, have:)
  // The yes starts the departure's timer, which fires with no delay.
  bot.env.advance(0)
  // The settle reads the entry's writes up to the pong, so the clock moves on only after
  // the connection has written all of them.
  Ok(
    settle(read_until(
      bot,
      what: "0x1bc of the landing",
      found: game_client.entry_ended,
    )),
  )
}

// Fights

/// Kills at least `kills` units of the creatures: it rests to full health, stands at the
/// killer's distance from the unit it picks (`loneliest`), faces it and presses the killer
/// until it dies. The press strikes every unit inside its cone and its box, so each unit of
/// the creatures marked dead since the slay began is a kill, as the quest counts it,
/// whichever read brought the news.
fn slay(
  bot bot: Bot,
  creatures creatures: List(Int),
  kills kills: Int,
  slaying slaying: fight_plan.Slaying,
) -> Result(Bot, Halt) {
  // Past the landing a route's quest looks for the weakest creatures that count first.
  let groups = case bot.going, bot.landed {
    Some(_), True ->
      fight_plan.weakest_first(
        tables: bot.env.sources.tables,
        creatures:,
        spawned: bot.env.spawns,
        slaying:,
      )
      |> fight_plan.standing_groups(empty: bot.empty, now_ms: bot.env.now())
    _, _ -> [creatures]
  }
  slay_since(bot:, creatures:, groups:, kills:, before: bot.units.deaths)
}

/// Goes on with the fight unless the unit is made for a group, before any press on it.
fn unless_for_a_group(
  bot bot: Bot,
  unit_id unit_id: Int,
  fight fight: fn() -> Result(Bot, Halt),
) -> Result(Bot, Halt) {
  case group_stop_of(bot:, unit_id:) {
    Some(stop) -> Error(Stopped(bot:, stop:))
    None -> fight()
  }
}

/// The slay of `kills` units from the deaths the bot had seen when it began, looking for the
/// creatures of the first of `groups` that stands.
fn slay_since(
  bot bot: Bot,
  creatures creatures: List(Int),
  groups groups: List(List(Int)),
  kills kills: Int,
  before before: Dict(Int, Int),
) -> Result(Bot, Halt) {
  use <- bool.guard(
    when: kills_since(units: bot.units, creatures:, before:) >= kills,
    return: Ok(bot),
  )
  use bot <- result.try(rested(bot:, before: None))
  use bot <- result.try(with_bar(bot))
  use #(bot, found, found_at, groups) <- result.try(find_first(
    bot,
    groups:,
    creatures:,
  ))
  let wanted = result.unwrap(list.first(groups), creatures)
  use plan <- result.try(plan_of(bot))
  let killer = plan.killer
  let #(unit_id, at) =
    loneliest(bot:, creatures: wanted, stand_metres: killer.stand_metres)
    |> result.unwrap(#(found, found_at))
  use <- unless_for_a_group(bot:, unit_id:)
  let unit = place_now(bot:, unit_id:, seen_at: at)
  let stands = fight_plan.stand_place(unit:, stand_metres: killer.stand_metres)
  use ready <- result.try(ready_at(bot, unit_id:, unit:, from: stands, killer:))
  let again = fn(bot: Bot) {
    slay_since(bot: settle(bot), creatures:, groups:, kills:, before:)
  }
  use bot, stands <- when_there(ready:, gone: fn(bot) {
    slay_since(bot:, creatures:, groups:, kills:, before:)
  })
  case bot.going {
    Some(_) -> {
      use bot <- result.try(fight_by_turns(
        bot,
        unit_id:,
        from: stands,
        unit:,
        killer:,
        turns: turns_at_most,
      ))
      again(bot)
    }
    None -> {
      use bot <- result.try(killed_by_the_killer(
        bot,
        unit_id:,
        from: stands,
        killer:,
      ))
      again(bot)
    }
  }
}

/// The bot stood at `from` facing the unit, once the last press lets the next one go and the
/// unit is in reach (`ready_to_strike`). A press within the last press's cooldown is held, and
/// answers nothing until it ends: the wait of the plan's killer holds the cooldown of its own
/// spell, and an activation press before it holds the next press by its own spell's.
fn ready_at(
  bot: Bot,
  unit_id unit_id: Int,
  unit unit: Point,
  from from: Point,
  killer killer: fight_plan.Press,
) -> Result(Ready, Halt) {
  let bot = stand(bot:, from:, facing: unit)
  bot.env.advance(int.max(killer.wait_ms, bot.held_ms))
  ready_to_strike(
    bot: settle(Bot(..bot, held_ms: 0)),
    unit_id:,
    press: killer,
    from:,
    unit:,
    tries: approach_tries,
  )
}

// Soldier holdouts

/// Holds the event until it is won (`soldier_hold`), one use of its starter at a time, and
/// stops once `soldier_hold.most_losses` are lost. `lost` is the results of the losses so far,
/// the latest first. Before a use the bot is out of its fight and rested.
fn hold(
  bot: Bot,
  quest_id quest_id: Int,
  event event: soldier_event.Event,
  cast_ms cast_ms: Int,
  lost lost: List(SoldierEventResult),
) -> Result(Bot, Halt) {
  use <- bool.guard(
    when: list.length(lost) >= soldier_hold.most_losses,
    return: Error(Stopped(
      bot:,
      stop: EventLost(
        event_id: event.id.value,
        results: list.reverse(list.map(lost, soldier_event_result.to_value)),
      ),
    )),
  )
  use bot <- result.try(case dict.get(bot.holdouts, event.id) {
    Ok(soldier_hold.Running) -> Ok(bot)
    _ -> {
      let #(bot, _) = out_of_combat(bot, tries: save_combat_tries)
      result.try(rested(bot:, before: None), with_bar)
    }
  })
  use #(bot, starter) <- result.try(started(bot, event:, cast_ms:, uses: 1))
  use #(bot, ending) <- result.try(held(
    bot,
    quest_id:,
    event:,
    starter:,
    idle_ms: 0,
  ))
  case ending {
    None -> Ok(bot)
    Some(result) ->
      hold(bot, quest_id:, event:, cast_ms:, lost: [result, ..lost])
  }
}

/// The bot with the event running, and where its starter stands. An event that does not run,
/// one whose use by a goal of its own did not already start it, is started by a use of the
/// starter, and `uses` counts those.
fn started(
  bot: Bot,
  event event: soldier_event.Event,
  cast_ms cast_ms: Int,
  uses uses: Int,
) -> Result(#(Bot, Point), Halt) {
  let starter = event.starter.value
  let bot = Bot(..bot, units: Units(..bot.units, spent: set.new()))
  use #(bot, _, at) <- result.try(find(bot, [starter], StoredSpawn))
  case dict.get(bot.holdouts, event.id) {
    Ok(soldier_hold.Running) -> Ok(#(bot, at))
    _ -> {
      let bot = Bot(..bot, holdouts: dict.delete(bot.holdouts, event.id))
      use bot <- result.try(used_starter(bot, starter:, cast_ms:))
      let bot = answered(bot, event_id: event.id)
      case dict.has_key(bot.holdouts, event.id) {
        True -> Ok(#(bot, at))
        False if uses < soldier_hold.most_uses ->
          started(bot, event:, cast_ms:, uses: uses + 1)
        False ->
          Error(Stopped(
            bot:,
            stop: EventNotStarted(event_id: event.id.value, starter:),
          ))
      }
    }
  }
}

/// Uses the starter, through to the go of its cast.
fn used_starter(
  bot: Bot,
  starter starter: Int,
  cast_ms cast_ms: Int,
) -> Result(Bot, Halt) {
  use bot <- result.try(cleared(
    bot,
    creatures: [starter],
    kills_left: kills_to_clear,
  ))
  use #(bot, cast_id, creature) <- result.map(
    pressed_for_goal(bot, creatures: [starter]),
  )
  let cast_ms = cast_ms_for(bot, creature:, planned: cast_ms)
  case
    quest_plan.cast_interaction_base(
      sources: bot.env.sources,
      log: bot.log,
      creature:,
    )
  {
    Ok(spell4_base_id) -> windowed(bot:, cast_id:, spell4_base_id:, cast_ms:).0
    Error(Nil) -> {
      bot.env.advance(cast_ms)
      settle(bot)
    }
  }
}

/// The bot after it read for what the server tells of the event: at once, then after
/// `soldier_hold.answer_wait_ms` of the bot's time. Under an open silence an absence is still
/// pending until that wait ends.
fn answered(bot: Bot, event_id event_id: PathSoldierEventId) -> Bot {
  let told = fn(bot: Bot) { dict.has_key(bot.holdouts, event_id) }
  let bot = settle(bot)
  use <- bool.guard(when: told(bot), return: bot)
  bot.env.advance(soldier_hold.answer_wait_ms)
  let bot = settle(bot)
  use <- bool.guard(when: told(bot), return: bot)
  case
    waited_out_since(
      bot:,
      since: silence.clock(silence: bot.env.silence),
      found: told,
    )
  {
    Ok(bot) -> bot
    Error(unfound) -> unfound.state
  }
}

/// Fights the running event until the server ends it: `None` for a win, else the result of the
/// loss. `idle_ms` is how long no attacker has been in reach, which the event's own time limit
/// bounds.
fn held(
  bot: Bot,
  quest_id quest_id: Int,
  event event: soldier_event.Event,
  starter starter: Point,
  idle_ms idle_ms: Int,
) -> Result(#(Bot, Option(SoldierEventResult)), Halt) {
  use plan <- result.try(plan_of(bot))
  let killer = plan.killer
  let units =
    wanted_in_sight(
      units: bot.units,
      from: starter,
      creatures: soldier_hold.attackers(event:),
    )
    |> list.map(fn(held) {
      #(held.0, place_now(bot:, unit_id: held.0, seen_at: held.1))
    })
  case
    soldier_hold.next(
      told: dict.get(bot.holdouts, event.id),
      dead: is_dead(bot:),
      units:,
      starter:,
      from: bot.at,
      stand_metres: killer.stand_metres,
    )
  {
    soldier_hold.Done -> Ok(#(bot, None))
    soldier_hold.Retry(result:) -> Ok(#(bot, Some(result)))
    soldier_hold.Revive(result:) -> {
      use bot <- result.map(answer_the_death(
        bot:,
        died: OnStep(quest_id: Some(quest_id)),
        halt: died(bot),
      ))
      #(bot, Some(result))
    }
    soldier_hold.Strike(unit_id:, unit:, from:) ->
      case struck(bot, unit_id:, unit:, from:, starter:, killer:) {
        Ok(bot) -> held(bot, quest_id:, event:, starter:, idle_ms: 0)
        // A death in the fight is the event's: the next look answers it.
        Error(halt) ->
          case is_dead(bot: halted_bot(halt)) {
            True ->
              held(halted_bot(halt), quest_id:, event:, starter:, idle_ms: 0)
            False -> Error(halt)
          }
      }
    soldier_hold.Wait -> {
      use <- bool.guard(
        when: idle_ms > event.limit_ms,
        return: Error(Blocked(
          bot:,
          reason: "the event sent no end within its time limit",
        )),
      )
      bot.env.advance(rest_step_ms)
      held(
        settle_answering_controls(bot),
        quest_id:,
        event:,
        starter:,
        idle_ms: idle_ms + rest_step_ms,
      )
    }
  }
}

/// The fight of one attacker from `from`, as a route fights (`fight_by_turns`). A unit gone
/// before the first press is left. The bot is `holding` the starter for this fight alone.
fn struck(
  bot: Bot,
  unit_id unit_id: Int,
  unit unit: Point,
  from from: Point,
  starter starter: Point,
  killer killer: fight_plan.Press,
) -> Result(Bot, Halt) {
  let fought = {
    let bot = Bot(..bot, holding: Some(starter))
    use ready <- result.try(ready_at(bot, unit_id:, unit:, from:, killer:))
    use bot, from <- when_there(ready:, gone: Ok)
    fight_by_turns(bot, unit_id:, from:, unit:, killer:, turns: turns_at_most)
  }
  let let_go = fn(bot) { Bot(..bot, holding: None) }
  fought
  |> result.map(let_go)
  |> result.map_error(in_halt(halt: _, change: let_go))
}

/// A unit of the first group that has one, the groups from that one on. A group none of whose
/// units stands is left out for the rest of the slay; the last is looked for as `find` does.
fn find_first(
  bot: Bot,
  groups groups: List(List(Int)),
  creatures creatures: List(Int),
) -> Result(#(Bot, Int, Point, List(List(Int))), Halt) {
  case groups {
    [group, next, ..rest] ->
      case find_by_walking(bot, group, or_stop: True) {
        Ok(#(bot, unit_id, at)) -> Ok(#(bot, unit_id, at, groups))
        Error(Stopped(bot: looked, stop: NoUnitStands(..)) as halt) ->
          case is_dead(bot: looked) {
            True -> Error(halt)
            False -> {
              let empty =
                fight_plan.emptied(
                  empty: looked.empty,
                  group:,
                  until_ms: looked.env.now() + corpse_respawn_ms,
                )
              find_first(
                Bot(..looked, empty:),
                groups: [next, ..rest],
                creatures:,
              )
            }
          }
        Error(halt) -> Error(halt)
      }
    _ ->
      case
        find(
          bot,
          result.unwrap(list.first(groups), creatures),
          PlacedByObjective,
        )
      {
        Ok(#(bot, unit_id, at)) -> Ok(#(bot, unit_id, at, groups))
        // The stop names every creature that counts, not the last group's alone.
        Error(Stopped(bot:, stop: NoUnitStands(..))) ->
          Error(Stopped(bot:, stop: NoUnitStands(creature_ids: creatures)))
        Error(halt) -> Error(halt)
      }
  }
}

/// Presses the plan's killer at the unit until its death is read: the fight of a play that is
/// no route.
fn killed_by_the_killer(
  bot: Bot,
  unit_id unit_id: Int,
  from from: Point,
  killer killer: fight_plan.Press,
) -> Result(Bot, Halt) {
  let aim = facing_the_unit(bot:, unit_id:, from:)
  aim([])
  use #(seen, have) <- result.try(
    result.map_error(
      fight_bot.presses_until_the_target_dies(
        ability: ability_of(press: killer),
        aim:,
        reading: bot.env.reading,
        advance: bot.env.advance,
        recharge_ms: 0,
        game: bot.game,
        have: bot.have,
        caster: bot.own,
        target: unit_id,
        cast_id: bot.cast_id,
        seen: [],
        silence: bot.env.silence,
      ),
      refused(bot, _),
    ),
  )
  let bot = Bot(..took(bot:, frames: seen, have:), cast_id: bot.cast_id + 100)
  case set.contains(bot.units.dead, unit_id) {
    True -> Ok(bot)
    False ->
      Error(Blocked(
        bot:,
        reason: "the unit " <> int.to_string(unit_id) <> " did not die",
      ))
  }
}

/// The turns of one route fight, and the wait of a turn with nothing to press: bounds of this
/// bot's own, guesses.
const turns_at_most = 200

const turn_wait_ms = 250

/// A route's fight: each turn it stands where the plan's killer reaches and presses what
/// `fight_plan.turn` picks from the bar it saved (the killer alone with none), until the unit is
/// dead or gone. An unanswered press or a refused free strike ends the fight.
fn fight_by_turns(
  bot: Bot,
  unit_id unit_id: Int,
  from from: Point,
  unit unit: Point,
  killer killer: fight_plan.Press,
  turns turns: Int,
) -> Result(Bot, Halt) {
  use <- bool.guard(
    when: set.contains(bot.units.dead, unit_id),
    return: Ok(bot),
  )
  use <- bool.guard(when: is_dead(bot:), return: Error(died(bot)))
  use <- bool.guard(
    when: turns == 0,
    return: Error(Blocked(
      bot:,
      reason: "the unit "
        <> int.to_string(unit_id)
        <> " did not die in "
        <> int.to_string(turns_at_most)
        <> " turns",
    )),
  )
  use ready <- result.try(ready_to_strike(
    bot:,
    unit_id:,
    press: killer,
    from:,
    unit:,
    tries: approach_tries,
  ))
  use bot, from <- when_there(ready:, gone: Ok)
  let unit = place_now(bot:, unit_id:, seen_at: unit)
  let bar = case bot.bar {
    Some(barred) -> barred.abilities
    None ->
      result.values([
        fight_plan.slotted(
          bag_index: killer.bag_index,
          base: killer.spell4_base_id,
          rows: bot.env.rows,
        ),
      ])
  }
  let seen =
    fight_plan.Seen(
      health: health_of(bot:),
      most: bot.max_health,
      pools: seen_pools(bot),
      now_ms: bot.env.now(),
      ready_ms: bot.ready_ms,
      metres: creature_route.distance(from, unit),
    )
  use bot <- result.try(case fight_plan.turn(bar:, seen:) {
    None -> {
      bot.env.advance(turn_wait_ms)
      Ok(settle(bot))
    }
    Some(ability) -> pressed_in_turn(bot, unit_id:, from:, ability:)
  })
  fight_by_turns(bot, unit_id:, from:, unit:, killer:, turns: turns - 1)
}

/// What the turn rule reads of the bot's resources.
fn seen_pools(bot: Bot) -> fight_plan.Pools {
  let vitals =
    option.to_result(bot.env.sources.zone_family, Nil)
    |> result.try(fn(family) {
      class.get(tables: bot.env.sources.tables, id: family.class_id)
      |> result.replace_error(Nil)
    })
    |> result.map(class_resource.vitals_of)
    |> result.unwrap([])
  let slots =
    list.index_map(vitals, fn(_, slot) {
      dict.get(bot.pools, unit_fields.resource_stat_id(slot:))
      |> result.map(fn(value) { #(slot, value) })
    })
    |> result.values
    |> dict.from_list
  fight_plan.Pools(
    slots:,
    vitals:,
    focus: result.unwrap(
      dict.get(
        bot.pools,
        unit_fields.resource_stat_id(slot: class_resource.focus_slot),
      ),
      0.0,
    ),
  )
}

fn died(bot: Bot) -> Halt {
  Blocked(bot:, reason: "the bot's unit died in the fight")
}

/// One press of an ability of the bar at the unit. An accepted press holds the ability for its
/// recharge, a refused one for `fight_plan.refused_wait_ms`; the free strike refused
/// `fight_plan.strikes_refused_most` times in a row ends the fight.
fn pressed_in_turn(
  bot: Bot,
  unit_id unit_id: Int,
  from from: Point,
  ability ability: fight_plan.Slotted,
) -> Result(Bot, Halt) {
  facing_the_unit(bot:, unit_id:, from:)([])
  let cast_id = bot.cast_id
  let pressed_ms = bot.env.now()
  let answered = fn(frames) {
    fight_bot.refusals_in(frames:, cast_id:) != []
    || list.any(game_client.casts_in(frames:), fn(event) {
      case event {
        game_client.CastConfirmed(client_cast_id:, ..) ->
          client_cast_id == cast_id
        _ -> False
      }
    })
    || fight_bot.answers_the_press(
      seen: frames,
      started: frames,
      caster: bot.own,
      target: unit_id,
      strikes_most: ability.strikes_most,
    )
    || list.any(game_client.deaths_in(frames:), fn(death) {
      death.1 && { death.0 == unit_id || death.0 == bot.own }
    })
  }
  let #(frames, have) =
    fight_bot.press_through_a_hold(
      bag_index: ability.bag_index,
      cast_ms: ability.lands_ms,
      reading: bot.env.reading,
      advance: bot.env.advance,
      game: bot.game,
      have: bot.have,
      cast_id:,
      silence: bot.env.silence,
      answered:,
      waiting_for: "the answer to the press with client cast id "
        <> int.to_string(cast_id),
    )
  let bot = Bot(..took(bot:, frames:, have:), cast_id: cast_id + 1)
  use <- bool.guard(
    when: !answered(frames),
    return: Error(Blocked(
      bot:,
      reason: "the press with client cast id "
        <> int.to_string(cast_id)
        <> " had no answer",
    )),
  )
  let held_until = fn(bot: Bot, ms) {
    Bot(..bot, ready_ms: dict.insert(bot.ready_ms, ability.spell4_base_id, ms))
  }
  case fight_bot.refusals_in(frames:, cast_id:) {
    [] -> {
      bot.env.advance(int.max(0, ability.free_ms - ability.lands_ms))
      let bot = Bot(..bot, strikes_refused: 0)
      // Only a recharge holds the ability back: the wait above has spent the rest.
      Ok(
        settle(case ability.recharge_ms {
          0 -> bot
          recharge_ms ->
            held_until(bot, pressed_ms + ability.lands_ms + recharge_ms)
        }),
      )
    }
    results -> {
      use <- bool.guard(when: is_dead(bot:), return: Error(died(bot)))
      case fight_plan.refused(ability:, before: bot.strikes_refused) {
        Error(Nil) ->
          Error(Blocked(
            bot:,
            reason: describe(stop: refusal(
              bot:,
              client_cast_id: cast_id,
              results:,
            )),
          ))
        Ok(strikes_refused) ->
          Ok(held_until(
            Bot(..bot, strikes_refused:),
            bot.env.now() + fight_plan.refused_wait_ms,
          ))
      }
    }
  }
}

/// How many rest steps a save waits for a fight to end, a guess.
const save_combat_tries = 10

/// The bot once its unit is out of its fight, or as soon as it is struck in the wait
/// (`fight_plan.calm`), and whether it is out of it.
fn calm_for_a_save(
  bot: Bot,
  before before: Int,
  tries tries: Int,
) -> #(Bot, Bool) {
  case
    fight_plan.calm(
      in_combat: set.contains(bot.units.fighting, bot.own),
      health: health_of(bot:),
      before:,
      tries:,
    )
  {
    fight_plan.Calm -> #(bot, True)
    fight_plan.NoCalm -> #(bot, False)
    fight_plan.CalmOn -> {
      bot.env.advance(rest_step_ms)
      calm_for_a_save(heard_all(bot), before:, tries: tries - 1)
    }
  }
}

/// On a route with a zone family, the bot with a bar saved for its level: the level's open
/// slots filled from its bag (`fight_plan.bar`), saved out of combat (0x00B1). One refused for a
/// fight (30) or a dead player (27), or a fight that goes on, leaves the old bar and tries
/// again before the next. Under blows it does not wait for the fight's end.
fn with_bar(bot: Bot) -> Result(Bot, Halt) {
  let level = quest_plan.level(log: bot.log)
  let saved = option.map(bot.bar, fn(barred) { barred.level })
  case bot.going, bot.env.sources.zone_family {
    Some(_), Some(family) if saved != Some(level) -> {
      let #(bot, peaceful) =
        calm_for_a_save(bot, before: health_of(bot:), tries: save_combat_tries)
      // The server refuses a dead player's save (27).
      use <- bool.guard(when: !peaceful || is_dead(bot:), return: Ok(bot))
      let open =
        limited_action_set.open_slots(
          limited_action_set.unlocks(tables: bot.env.sources.tables),
          level:,
        )
      let abilities =
        fight_plan.bar(
          bag: bag_of(bot),
          loadout: family.loadout,
          open: list.length(open),
          rows: bot.env.rows,
        )
      game_client.save_tiers(
        game: bot.game,
        bar: fight_plan.action_set(bar: abilities, open_slots: open),
        changes: [],
      )
      let began = list.length(bot.chunks)
      let results = fn(bot: Bot) {
        game_client.action_set_results_in(frames: read_since(bot:, began:))
      }
      let bot = settle(bot)
      let bot = case results(bot) {
        [] ->
          case
            waited_out_since(
              bot:,
              since: silence.clock(silence: bot.env.silence),
              found: fn(read) { results(read) != [] },
            )
          {
            Ok(bot) -> bot
            Error(unfound) -> unfound.state
          }
        _ -> bot
      }
      case results(bot) {
        [1, ..] -> Ok(Bot(..bot, bar: Some(Barred(level:, abilities:))))
        [30, ..] | [27, ..] -> Ok(bot)
        [] -> Error(Blocked(bot:, reason: "the save of the bar had no answer"))
        [result, ..] -> Error(Stopped(bot:, stop: BarRefused(result:)))
      }
    }
    _, _ -> Ok(bot)
  }
}

/// One wait of a rest, in milliseconds: two ticks of the server's health regeneration, so a
/// wait that brings no health means none comes. The tick is the `health_regen_tick_ms` game
/// number, 500 ms in the world database's seed (migration 0015), and this repeats it: the bot
/// is not given the game numbers. The client says only that health comes back slowly out of
/// combat (text 149418).
const rest_step_ms = 1000

/// The bot before a fight, resting until the health the server last told it is full, so the
/// fight begins with all of it whatever hurt the bot since the last one. A dead unit and a
/// unit in a fight do not rest, and a rest that stops gaining health stops the step. `before`
/// is the health at the last wait.
fn rested(bot bot: Bot, before before: Option(Int)) -> Result(Bot, Halt) {
  use <- bool.guard(when: is_dead(bot:), return: Ok(bot))
  let health = health_of(bot:)
  case
    fight_plan.rest(
      health:,
      most: bot.max_health,
      before:,
      in_combat: set.contains(bot.units.fighting, bot.own),
    )
  {
    fight_plan.Rested | fight_plan.FightingNow -> Ok(bot)
    fight_plan.RestOn -> {
      bot.env.advance(rest_step_ms)
      rested(bot: settle(bot), before: Some(health))
    }
    fight_plan.HealthStopped(health:, most:) ->
      Error(Blocked(
        bot:,
        reason: "the health stopped rising at "
          <> int.to_string(health)
          <> " of "
          <> int.to_string(most),
      ))
  }
}

/// The health in the last 0x92f the bot read for its unit, full before it read one.
fn health_of(bot bot: Bot) -> Int {
  option.unwrap(bot.health, bot.max_health)
}

/// Moves to `from`, turns to `facing` and reads the answers: the server's answer to the move
/// and the facing is read before the clock moves, for a frame still in flight at an advance
/// makes what the read holds depend on timing.
fn stand(bot bot: Bot, from from: Point, facing facing: Point) -> Bot {
  let bot = move(bot, to: from)
  face(bot:, from:, target: facing)
  settle(Bot(..bot, clock: bot.clock + 100))
}

/// How many times the walker waits or stands again before one press, and how long one wait
/// is: bounds of this bot's own, guesses. With none left the slay stops with the reason.
const approach_tries = 200

const approach_wait_ms = 500

/// What a wait for a unit to press came to.
type Ready {
  /// The unit is in reach of the place the bot stands at.
  Ready(bot: Bot, from: Point)
  /// The unit died or left the bot's sight before the first press.
  Gone(bot: Bot)
}

/// Goes on with the fight at a unit in reach, or with `gone` when the unit is no more.
fn when_there(
  ready ready: Ready,
  gone gone: fn(Bot) -> Result(Bot, Halt),
  fight fight: fn(Bot, Point) -> Result(Bot, Halt),
) -> Result(Bot, Halt) {
  case ready {
    Ready(bot:, from:) -> fight(bot, from)
    Gone(bot:) -> gone(bot)
  }
}

/// Waits and stands again until `fight_plan.approach` says to strike the unit from where the
/// bot stands, and gives that place. `unit` is where the unit was last known to be, and stays
/// so for a unit whose frames tell no motion.
fn ready_to_strike(
  bot bot: Bot,
  unit_id unit_id: Int,
  press press: fight_plan.Press,
  from from: Point,
  unit unit: Point,
  tries tries: Int,
) -> Result(Ready, Halt) {
  use <- bool.guard(
    when: !dict.has_key(bot.units.others, unit_id)
      || set.contains(bot.units.dead, unit_id),
    return: Ok(Gone(bot:)),
  )
  let now_ms = map_now(bot:)
  // A route judges the reach where the unit will be when the press lands: a wandering
  // creature can walk out of it in that time, and the press then strikes nothing.
  let lands_ms = case bot.going {
    Some(_) -> press.lands_ms
    None -> 0
  }
  let #(unit, walking_home) = case motion_of(bot:, unit_id:) {
    Ok(motion) -> #(
      game_client.place_of(motion:, now_ms: now_ms + lands_ms),
      game_client.walking_home(
        motion:,
        in_combat: set.contains(bot.units.fighting, unit_id),
        now_ms:,
      ),
    )
    Error(Nil) -> #(unit, False)
  }
  let approach = fight_plan.approach(press:, from:, unit:, walking_home:)
  use <- bool.guard(
    when: tries <= 0 && approach != fight_plan.Strike,
    return: Error(Blocked(
      bot:,
      reason: "the unit "
        <> int.to_string(unit_id)
        <> " did not come in reach in "
        <> int.to_string(approach_tries)
        <> " waits or stands",
    )),
  )
  case approach {
    fight_plan.Strike -> Ok(Ready(bot:, from:))
    fight_plan.Wait -> {
      bot.env.advance(approach_wait_ms)
      ready_to_strike(
        bot: settle(bot),
        unit_id:,
        press:,
        from:,
        unit:,
        tries: tries - 1,
      )
    }
    fight_plan.StandAt(place:) -> {
      let place =
        option.map(bot.holding, soldier_hold.stand_toward(
          unit:,
          starter: _,
          stand_metres: press.stand_metres,
        ))
        |> option.unwrap(place)
      ready_to_strike(
        bot: stand(bot:, from: place, facing: unit),
        unit_id:,
        press:,
        from: place,
        unit:,
        tries: tries - 1,
      )
    }
  }
}

/// The map's time now.
fn map_now(bot bot: Bot) -> Int {
  bot.env.now() + bot.map_ahead_ms
}

/// Where the unit is now, along the path it runs; `seen_at` for one whose motion the bot
/// does not hold.
fn place_now(
  bot bot: Bot,
  unit_id unit_id: Int,
  seen_at seen_at: Point,
) -> Point {
  case motion_of(bot:, unit_id:) {
    Ok(motion) -> game_client.place_of(motion:, now_ms: map_now(bot:))
    Error(Nil) -> seen_at
  }
}

/// How the unit moves, by every frame the bot read, or none for a unit it does not hold.
fn motion_of(
  bot bot: Bot,
  unit_id unit_id: Int,
) -> Result(game_client.Motion, Nil) {
  dict.get(motions_heard(bot:, unit_id:), unit_id)
}

/// The motion of the unit alone by every frame the bot read: empty for one it does not hold.
fn motions_heard(bot bot: Bot, unit_id unit_id: Int) -> game_client.Motions {
  let kept = case dict.get(bot.kept.moves, unit_id) {
    Ok(#(created, newest)) -> [created, ..list.reverse(newest)]
    Error(Nil) -> []
  }
  game_client.motions_of(
    motions: dict.new(),
    frames: list.append(kept, frames_of(bot)),
    unit_id:,
    route_of: route_of(bot.env.sources.tables, _),
  )
}

/// The route a kind 5 command names, from the client's spline rows, walked in the mode, at
/// the speed and with the offset the command carries.
fn route_of(
  tables: table_store.Tables,
  walk: MovementKind5,
) -> Result(creature_route.Route, Nil) {
  use spline <- result.try(spline2.get(tables:, id: Spline2Id(walk.spline_id)))
  use speed <- result.try(float32.bits(walk.speed) |> result.try(float32.value))
  use x <- result.try(half_float.client_value(bits: walk.offset_x))
  use y <- result.try(half_float.client_value(bits: walk.offset_y))
  use z <- result.try(half_float.client_value(bits: walk.offset_z))
  creature_route.build(
    curve: spline_kind.kind_of(spline.spline_type),
    nodes: creature_route_book.node_rows(tables:, of: fn(spline_id) {
      spline_id == walk.spline_id
    })
      |> creature_route_book.ordered_nodes,
    mode_number: walk.mode,
    speed:,
    offset: #(x, y, z),
  )
  |> result.replace_error(Nil)
}

/// Turns the bot toward where the unit is at each press, after the frames read so far: a
/// creature that has seen the player comes to it, so a press that strikes in front of the
/// caster must face the creature's place at that press.
fn facing_the_unit(
  bot bot: Bot,
  unit_id unit_id: Int,
  from from: Point,
) -> fn(List(Frame)) -> Nil {
  let held = motions_heard(bot:, unit_id:)
  fn(seen) {
    let motions =
      game_client.motions_of(
        motions: held,
        frames: seen,
        unit_id:,
        route_of: route_of(bot.env.sources.tables, _),
      )
    case dict.get(motions, unit_id) {
      Ok(motion) ->
        face(
          bot:,
          from:,
          target: game_client.place_of(motion:, now_ms: map_now(bot:)),
        )
      Error(Nil) -> Nil
    }
  }
}

/// A press the server refused (0x7fc) ends the path with the refusal's results, holding the
/// frames the fight read.
fn refused(bot: Bot, refused: fight_bot.Refused) -> Halt {
  let bot = took(bot:, frames: refused.frames, have: refused.have)
  Stopped(
    bot:,
    stop: refusal(
      bot:,
      client_cast_id: refused.client_cast_id,
      results: refused.results,
    ),
  )
}

/// The stop of a refused press: `PressRefusedDead` when the server marked the bot's own unit
/// dead, else `PressRefused`.
fn refusal(
  bot bot: Bot,
  client_cast_id client_cast_id: Int,
  results results: List(Int),
) -> Stop {
  case is_dead(bot:) {
    False -> PressRefused(client_cast_id:, results:)
    True -> PressRefusedDead(client_cast_id:, results:, killer: killer_of(bot:))
  }
}

/// Whether the server marked the bot's own unit dead (0x88c).
fn is_dead(bot bot: Bot) -> Bool {
  set.contains(bot.units.dead, bot.own)
}

/// The unit that cast the last go (0x7f4) with damage on the bot's own unit, from the 0x7ff
/// that started that cast, and the Creature2 the bot saw it created as.
fn killer_of(bot bot: Bot) -> Option(Killer) {
  option.or(struck_in(bot:), bot.kept.killer)
}

fn struck_in(bot bot: Bot) -> Option(Killer) {
  let events = game_client.fight_in(frames: frames_of(bot))
  let struck =
    list.filter_map(events, fn(event) {
      case event {
        game_client.Went(cast_id:, targets:) ->
          case
            list.any(targets, fn(target) {
              target.0 == bot.own && target.1 != []
            })
          {
            True -> Ok(cast_id)
            False -> Error(Nil)
          }
        _ -> Error(Nil)
      }
    })
  use cast_id <- option.then(option.from_result(list.last(struck)))
  list.find_map(events, fn(event) {
    case event {
      game_client.Started(cast_id: started, caster_unit_id:, ..)
        if started == cast_id
      ->
        Ok(Killer(
          unit_id: caster_unit_id,
          creature_id: dict.get(bot.units.creatures, caster_unit_id)
            |> option.from_result,
        ))
      _ -> Error(Nil)
    }
  })
  |> option.from_result
}

fn face(bot bot: Bot, from from: Point, target target: Point) -> Nil {
  game_client.face(
    game: bot.game,
    yaw: game_client.yaw_toward(from: #(from.0, from.2), target: #(
      target.0,
      target.2,
    )),
    clock: bot.clock,
  )
}

/// What the bot reads of a Sim-Turret's kind: the spells it casts and how long its opening
/// lasts, as the server's `creature_kind` record holds them.
type TurretSpells {
  TurretSpells(
    /// The guard it casts, which makes it take no damage.
    guard_spell4_id: Int,
    /// The opening that lifts the guard, and how long it lasts.
    opening_spell4_id: Int,
    opening_ms: Int,
    /// The charge it casts at each attack tick, and the time between ticks.
    charge_spell4_id: Int,
    interval_ms: Int,
  )
}

/// The most openings a bot may take to destroy a turret: a bound, not a count, since the
/// loop ends at the turret's death. A turret deflects a strike with chance 0.016
/// (CreatureLevel 101's 0.05 times Creature2Difficulty 1's multiplier 0.32), and a class whose
/// killer takes little health a press needs several openings.
const openings_to_destroy_a_turret = 12

/// Walks in range of the nearest Sim-Turret and destroys it: one press interrupts each of
/// its charges, and the presses within the opening that follows are all the damage it takes
/// (its guard takes none), so a turret stays up through several openings.
fn destroy_a_turret(
  bot: Bot,
  turret creature: Int,
  kind kind: creature_kind.Kind,
) -> Result(Bot, Halt) {
  use guard <- result.try(option.to_result(
    kind.guard,
    Blocked(
      bot:,
      reason: "the creature "
        <> int.to_string(creature)
        <> " has no guard in its kind, so it is no turret",
    ),
  ))
  let spells =
    TurretSpells(
      guard_spell4_id: guard.spell4_id,
      opening_spell4_id: guard.opening.spell4_id,
      opening_ms: guard.opening.ends_after_ms,
      charge_spell4_id: { kind.attack_spell4_id }.value,
      interval_ms: kind.attack_interval_ms,
    )
  use #(bot, turret, place) <- result.try(find(bot, [creature], StoredSpawn))
  let guarded = fn(frames) { guards_of(frames:, turret:, spells:) != [] }
  let bot = case guarded(list.flatten(bot.chunks)) {
    True -> bot
    False ->
      read_until(bot, what: "the turret's guard cast (0x7ff)", found: guarded)
  }
  use plan <- result.try(plan_of(bot))
  let interrupter = plan.interrupter
  let stands = #(
    place.0
      +. fight_plan.nearest_reach(press: interrupter, metres: turret_distance),
    place.1,
    place.2,
  )
  game_client.move_to(
    game: bot.game,
    clock: bot.clock,
    x: stands.0,
    y: stands.1,
    z: stands.2,
  )
  let bot = Bot(..bot, at: stands, clock: bot.clock + 100)
  face(bot:, from: stands, target: place)
  let bot = Bot(..bot, clock: bot.clock + 100)
  let own = bot.own
  let bot =
    read_until(bot, what: "the turret's aggro on the player", found: fn(frames) {
      list.contains(
        game_client.fight_in(frames:),
        game_client.Targeted(unit_id: turret, target_unit_id: own, threat: 1),
      )
    })
  use bot <- result.map(
    open_and_press(
      bot:,
      turret:,
      spells:,
      place:,
      openings: openings_to_destroy_a_turret,
      broken: [],
    ),
  )
  // The kill's credit comes from the creature after its death is written.
  settle(spend(bot, turret))
}

/// The 0x7ff of the guard's Spell4 that the turret cast, in the order sent: each as the
/// cast's id and the caster.
fn guards_of(
  frames frames: List(Frame),
  turret turret: Int,
  spells spells: TurretSpells,
) -> List(#(Int, Int)) {
  list.filter(
    game_client.starts_of(
      events: game_client.casts_in(frames:),
      spell4_id: spells.guard_spell4_id,
    ),
    fn(guard) { guard.1 == turret },
  )
}

/// The 0x7ff of the charge's Spell4 that the turret cast, in the order sent: each as the
/// cast's id and the caster.
fn charges_of(
  frames frames: List(Frame),
  turret turret: Int,
  spells spells: TurretSpells,
) -> List(#(Int, Int)) {
  list.filter(
    game_client.starts_of(
      events: game_client.casts_in(frames:),
      spell4_id: spells.charge_spell4_id,
    ),
    fn(charge) { charge.1 == turret },
  )
}

/// The turret's charges read so far that are none of the `broken` ones.
fn open_charges(
  bot: Bot,
  turret turret: Int,
  spells spells: TurretSpells,
  broken broken: List(Int),
) -> List(#(Int, Int)) {
  list.filter(
    charges_of(frames: list.flatten(list.reverse(bot.chunks)), turret:, spells:),
    fn(charge) { !list.contains(broken, charge.0) },
  )
}

/// How far the clock moves at a time while a route waits for its interrupter or for the
/// charge after it.
const recharge_step_ms = 500

/// The most such moves a route waits for that charge: thirty seconds, more than the
/// charge's cast and the turret's interval together.
const moves_to_a_charge = 60

/// On a route, when the interrupter still recharges from the bot's last press of it, in a
/// fight or at a turret (`Bot.ready_ms`), moves the clock until it has, and then until the
/// turret opens a charge: the charges read by then may be about to end, so they join `broken`
/// and the next one is taken. A play of the tutorial presses at once, as its committed measure
/// does.
fn recharged(
  bot bot: Bot,
  turret turret: Int,
  spells spells: TurretSpells,
  interrupter interrupter: fight_plan.Press,
  broken broken: List(Int),
) -> #(Bot, List(Int)) {
  let left = case
    bot.going,
    dict.get(bot.ready_ms, interrupter.spell4_base_id)
  {
    Some(_), Ok(ready_ms) -> ready_ms - bot.env.now()
    Some(_), Error(Nil) | None, _ -> 0
  }
  use <- bool.guard(when: left <= 0, return: #(bot, broken))
  let bot = waited(bot, turret:, ms: left)
  let read = list.map(open_charges(bot, turret:, spells:, broken:), pair.first)
  let broken = list.append(read, broken)
  #(
    until_a_charge(bot, turret:, spells:, broken:, moves: moves_to_a_charge),
    broken,
  )
}

/// Moves the clock by `ms`, a step at a time, reading what each step brought.
fn waited(bot: Bot, turret turret: Int, ms ms: Int) -> Bot {
  use <- bool.guard(when: ms <= 0, return: bot)
  turret_settled(bot:, turret:, when: "while the interrupter recharges")
  bot.env.advance(int.min(ms, recharge_step_ms))
  waited(settle(bot), turret:, ms: ms - recharge_step_ms)
}

/// Moves the clock a step at a time until the turret has opened a charge that is none of
/// the `broken` ones, or the moves are spent.
fn until_a_charge(
  bot: Bot,
  turret turret: Int,
  spells spells: TurretSpells,
  broken broken: List(Int),
  moves moves: Int,
) -> Bot {
  case open_charges(bot, turret:, spells:, broken:) {
    [] if moves > 0 ->
      until_a_charge(
        waited(bot, turret:, ms: recharge_step_ms),
        turret:,
        spells:,
        broken:,
        moves: moves - 1,
      )
    [] | [_, ..] -> bot
  }
}

/// Takes the turret's charge that is not one of the `broken` ones of the earlier openings,
/// moving the clock to the attack tick only when it has not been read, interrupts it with one
/// press and presses on within the opening until the turret is destroyed; when the opening
/// ends with the turret up, the guard returns and the next charge is the next opening, up to
/// `openings` of them.
fn open_and_press(
  bot bot: Bot,
  turret turret: Int,
  spells spells: TurretSpells,
  place place: Point,
  openings openings: Int,
  broken broken: List(Int),
) -> Result(Bot, Halt) {
  let assert Ok(#(guard_cast, _)) =
    list.last(guards_of(
      frames: list.flatten(list.reverse(bot.chunks)),
      turret:,
      spells:,
    ))
    as "the turret's guard was read"
  use plan <- result.try(plan_of(bot))
  let interrupter = plan.interrupter
  let killer = plan.killer
  let #(bot, broken) = recharged(bot:, turret:, spells:, interrupter:, broken:)
  // The attack tick, within the kind's interval of the aggro or the guard's return, opens the charge. The
  // opening's end and a tick that falls at the same instant run in no fixed order: when the
  // guard returns first, the tick charges in the same advance, and the charge's 0x7ff was
  // read with the guard's return, so the charge is looked for in all that was read, and the
  // clock moves on only when it is not there.
  let open_charges = open_charges(_, turret:, spells:, broken:)
  let bot = case open_charges(bot) {
    [_, ..] -> bot
    [] -> {
      turret_settled(bot:, turret:, when: "before the attack tick")
      bot.env.advance(spells.interval_ms)
      settle(bot)
    }
  }
  use charge_cast <- result.try(case open_charges(bot) {
    [#(charge_cast, _), ..] -> Ok(charge_cast)
    [] ->
      Error(Blocked(
        bot:,
        reason: "the turret "
          <> int.to_string(turret)
          <> " opened no charge, 0x7ff of Spell4 "
          <> int.to_string(spells.charge_spell4_id)
          <> ", in "
          <> int.to_string(spells.interval_ms)
          <> " ms after its aggro or its guard's return",
      ))
  })
  // The press interrupts the charge: the interrupter's stun breaks it, and the turret's guard
  // comes off. The read waits for each message of the
  // interrupt, which the turret and the connection write in no fixed order.
  turret_settled(bot:, turret:, when: "before the interrupting press")
  let interrupt_cast = bot.cast_id
  // The press's own frames are counted from here: the read before the advance and the one
  // after it.
  let before = list.length(bot.chunks)
  game_client.press_ability(
    game: bot.game,
    client_cast_id: interrupt_cast,
    bag_index: interrupter.bag_index,
    target: 0,
  )
  // The id is spent from the press on: a halt after it, which past the landing sets the
  // turret's quest aside and goes on, hands the next press an id no earlier press sent.
  let bot =
    Bot(
      ..bot,
      cast_id: interrupt_cast + 1,
      ready_ms: dict.insert(
        bot.ready_ms,
        interrupter.spell4_base_id,
        bot.env.now() + interrupter.wait_ms,
      ),
    )
  // The server's answer to the press is read before the clock moves: a frame still in flight
  // at the advance makes what the read holds depend on timing.
  turret_settled(bot:, turret:, when: "before the read of the press's answer")
  let bot = settle(bot)
  bot.env.advance(interrupter.lands_ms)
  let verdict_of = fn(frames) {
    charge_verdict(
      frames:,
      client_cast_id: interrupt_cast,
      charge_cast:,
      guard_cast:,
      opening_spell4_id: spells.opening_spell4_id,
      turret:,
      strikes_damage: interrupter.strikes_damage,
    )
  }
  let settled = fn(frames) {
    case verdict_of(frames) {
      InterruptRefused | Broken -> True
      ImmunityMissing | StunnedUnbroken(..) | NotStunned(..) -> False
    }
  }
  // The press's own frames are all the server wrote after it: the stun lands at the cast's
  // delays, which the clock has run, and a connection's pong follows every frame the turret
  // and the connection wrote for it (`settle`). A charge still unbroken then gets the cast's
  // whole life, and one still unbroken after that is a stun that did not land.
  let since = fn(bot: Bot) {
    list.take(bot.chunks, list.length(bot.chunks) - before)
    |> list.reverse
    |> list.flatten
  }
  turret_settled(bot:, turret:, when: "before the read of the interrupt")
  let bot = settle(bot)
  let #(bot, lingered) = case settled(since(bot)) {
    True -> #(bot, False)
    False -> {
      bot.env.advance(interrupter.linger_ms)
      turret_settled(bot:, turret:, when: "after the interrupter's cast ended")
      #(settle(bot), True)
    }
  }
  use <- bool.guard(
    when: !settled(since(bot))
      && press_answer(frames: since(bot), client_cast_id: interrupt_cast)
      == PressUnanswered,
    return: Error(Blocked(
      bot:,
      reason: "the interrupting press "
        <> int.to_string(interrupt_cast)
        <> " was neither confirmed with a 0x7fd nor refused with a 0x7fc",
    )),
  )
  use _ <- result.try(case verdict_of(since(bot)) {
    ImmunityMissing ->
      Error(Blocked(
        bot:,
        reason: "the interrupting press "
          <> int.to_string(interrupt_cast)
          <> " broke the charge, and its tree holds a damage effect, but the turret wrote no 0x247 of type 18",
      ))
    NotStunned(struck:) ->
      Error(Blocked(
        bot:,
        reason: "the interrupting press "
          <> int.to_string(interrupt_cast)
          <> " broke no charge and its gos named units ["
          <> string.join(list.map(struck, int.to_string), " ")
          <> "], none the turret",
      ))
    StunnedUnbroken(struck:) ->
      Error(Stopped(
        bot:,
        stop: ChargeNotBroken(client_cast_id: interrupt_cast, struck:),
      ))
    InterruptRefused | Broken -> Ok(Nil)
  })
  let refusals =
    fight_bot.refusals_in(
      frames: list.flatten(bot.chunks),
      cast_id: interrupt_cast,
    )
  use <- bool.guard(
    when: refusals != [],
    return: Error(refused(
      bot,
      fight_bot.Refused(
        client_cast_id: interrupt_cast,
        results: refusals,
        frames: [],
        have: bot.have,
      ),
    )),
  )
  turret_settled(bot:, turret:, when: "before the first press of the opening")
  let bot = case lingered {
    True -> bot
    False -> {
      bot.env.advance(interrupter.linger_ms)
      settle(bot)
    }
  }
  let killer_at = #(
    place.0 +. fight_plan.nearest_reach(press: killer, metres: turret_distance),
    place.1,
    place.2,
  )
  let bot = case killer_at == bot.at {
    True -> bot
    False -> {
      let bot = move(bot, to: killer_at)
      face(bot:, from: killer_at, target: place)
      Bot(..bot, clock: bot.clock + 100)
    }
  }
  // The presses that fit in the opening: the first goes at the interrupter's linger, each
  // next one a wait later, the last one's go within the opening.
  let #(presses_in_the_opening, opening_used_ms) =
    opening_presses(opening_ms: spells.opening_ms, interrupter:, killer:)
  use #(killed, have) <- result.try(
    result.map_error(
      fight_bot.presses_at_most(
        ability: ability_of(press: killer),
        aim: fn(_) { Nil },
        reading: bot.env.reading,
        advance: bot.env.advance,
        recharge_ms: 0,
        game: bot.game,
        have: bot.have,
        caster: bot.own,
        target: turret,
        cast_id: bot.cast_id,
        seen: [],
        presses: presses_in_the_opening,
        silence: bot.env.silence,
      ),
      refused(bot, _),
    ),
  )
  let bot =
    Bot(
      ..took(bot:, frames: killed, have:),
      cast_id: bot.cast_id + presses_in_the_opening,
    )
  case list.contains(game_client.deaths_in(frames: killed), #(turret, True)) {
    True -> Ok(bot)
    False if openings <= 1 ->
      Error(Blocked(
        bot:,
        reason: "the turret " <> int.to_string(turret) <> " was not destroyed",
      ))
    False -> {
      // The opening ends its own length after the interrupt, and the guard is cast anew.
      turret_settled(bot:, turret:, when: "before the opening ends")
      bot.env.advance(int.max(0, spells.opening_ms - opening_used_ms))
      // The advance has written the guard's return, which the connection's pong follows.
      let bot = settle(bot)
      let returned = case
        list.last(guards_of(
          frames: list.flatten(list.reverse(bot.chunks)),
          turret:,
          spells:,
        ))
      {
        Ok(#(latest, _)) -> latest != guard_cast
        Error(Nil) -> False
      }
      use <- bool.guard(
        when: !returned,
        return: Error(Blocked(
          bot:,
          reason: "the turret "
            <> int.to_string(turret)
            <> " cast no guard anew when its opening ended",
        )),
      )
      open_and_press(
        bot:,
        turret:,
        spells:,
        place:,
        openings: openings - 1,
        broken: [charge_cast, ..broken],
      )
    }
  }
}

/// Waits until the turret has taken all it was sent, named for the wait it ends.
fn turret_settled(bot bot: Bot, turret turret: Int, when when: String) -> Nil {
  open_wait.named(
    "the turret "
      <> int.to_string(turret)
      <> " has taken what it was sent "
      <> when,
    fn() { bot.env.settled(turret) },
  )
}

// Geometry

/// The squared distance between two points, as the server's sight measures it
/// (`sight.squared_distance`), which takes places: the distance reads only the
/// positions, so the world and the zone of the places made here do not matter.
fn squared_distance(left: Point, right: Point) -> Float {
  sight.squared_distance(first: place_at(left), second: place_at(right))
}

/// A place at the point, for the sight's distance.
fn place_at(point: Point) -> Place {
  let assert Ok(place) =
    start_place.place(
      world_id: 1,
      world_zone_id: 0,
      x: point.0,
      y: point.1,
      z: point.2,
      facing: start_place.unturned,
    )
    as "world 1 is not world 0, which has no place"
  place
}
