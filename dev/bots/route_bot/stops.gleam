//// Why the quest bot's play ends short: each stop with its words, and the words of a step.

import bots/aside_kind
import bots/bag_keeping
import bots/fight_plan
import bots/quest_plan
import bots/soldier_hold
import genesis_prime/data/message/crowd_control_state.{type CrowdControlState}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set.{type Set}
import gleam/string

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
  /// Every creature a slay could kill is one the bot leaves out of its fights.
  NoCreatureToFight(left: List(#(Int, fight_plan.LeftOut)))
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
  /// No use of or talk with this starter brought the 0x67b of its Soldier holdout.
  EventNotStarted(event_id: Int, starter: Int)
  /// This Soldier holdout was won and its goal did not count: the win went to a closed goal.
  EventWonUncounted(event_id: Int)
  /// Every unit found of these creatures costs more to fight, or to reach, than the bot's
  /// health allows.
  TooDear(creature_ids: List(Int))
  /// The server kept this state on the bot's unit, which holds it where it stands, for all of
  /// the `waited_ms` the bot waited for its end.
  HeldTooLong(state: CrowdControlState, waited_ms: Int)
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
    NoCreatureToFight(left:) ->
      "no creature to fight: "
      <> string.join(
        list.map(left, fn(left) {
          "Creature2 "
          <> int.to_string(left.0)
          <> " "
          <> fight_plan.left_words(why: left.1)
        }),
        ", ",
      )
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
      "no use of or talk with Creature2 "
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
    TooDear(creature_ids:) ->
      "every unit of Creature2 "
      <> creatures_named(creature_ids)
      <> " costs more than the bot's health allows"
    HeldTooLong(state:, waited_ms:) ->
      "the bot's unit stayed in the state "
      <> state_name(state)
      <> ", which holds it where it stands, after "
      <> int.to_string(waited_ms)
      <> " ms"
  }
}

/// The state's name, for the states that hold a unit where it stands, else its number.
fn state_name(state: CrowdControlState) -> String {
  case state {
    crowd_control_state.Stun -> "Stun"
    crowd_control_state.Sleep -> "Sleep"
    crowd_control_state.Root -> "Root"
    crowd_control_state.Hold -> "Hold"
    crowd_control_state.Knockdown -> "Knockdown"
    _ -> int.to_string(crowd_control_state.to_value(state))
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
    | BarRefused(..)
    | HeldTooLong(..) -> None
    NoCreatureToFight(..) -> Some(aside_kind.NothingToFight)
    GroupCreature(..) -> Some(aside_kind.GroupCreature)
    EventLost(..) -> Some(aside_kind.EventLost)
    EventNotStarted(..) -> Some(aside_kind.EventNotStarted)
    EventWonUncounted(..) -> Some(aside_kind.EventWonUncounted)
    TooDear(..) -> Some(aside_kind.TooDear)
  }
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

/// The name of a step: the quest number, then what the step does.
pub fn name_of(action action: quest_plan.Action) -> String {
  let quest = fn(quest_id, words) { int.to_string(quest_id) <> ": " <> words }
  let slot = fn(slot) { ", slot " <> int.to_string(slot) }
  let creature = int.to_string
  case action {
    quest_plan.Accept(quest_id:, givers:, ..) ->
      quest(quest_id, "accept from " <> creatures_named(givers))
    quest_plan.AcceptByCall(quest_id:) -> quest(quest_id, "accept by call")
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
    quest_plan.PressElseSlay(quest_id:, slot: at, ways:, creatures:) ->
      quest(
        quest_id,
        "press one of "
          <> creatures_named(list.map(ways, fn(way) { way.creature }))
          <> ", else slay one of "
          <> creatures_named(creatures)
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
    quest_plan.PassThrough(quest_id:, slot: at, creature: passed) ->
      quest(quest_id, "pass through " <> creature(passed) <> slot(at))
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

/// The creatures as the words of a step or a stop list them.
pub fn creatures_named(creatures creatures: List(Int)) -> String {
  string.join(list.map(creatures, int.to_string), " or ")
}

/// The waits for a fight to end before the bot gives a calm target up, and the length of
/// each in milliseconds: guesses.
pub const calm_waits = 3

pub const calm_wait_ms = 10_000
