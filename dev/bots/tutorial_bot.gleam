//// A scripted client that plays a new Exile through the training simulation's quests in
//// the order the client's tables give them, takes the Departures Terminal's yes and
//// ends at the landing in the Northern Wilds. Each step is a named stretch of the path.
//// The path ends early only at a `Stop`, a limit of the script that the server's own
//// frames or the loaded spawns name: the quest the entry granted, a loadout with no ability to
//// kill or none to interrupt with, the result of a refused press, a stun that did not break a
//// turret's charge, a creature with no spawn row. A step that cannot
//// go on for any other reason gives the `Stuck` that names it, and a step that waits on a
//// frame that never comes is named to the test that owns the process (`open_wait`); neither
//// is a stop.
////
//// ```
//// entry ─▶ 10513 visits ─▶ 10527 hoverboard, finish line, projector 73735
////       ─▶ 10518 beasts, mines, two turrets, ring ─▶ 10529 Dorian ─▶ 10525 projector 73741, talks
////       ─▶ 10540 projector 73743 ─▶ 10519 three presses ─▶ 10520 places, boss, projector 73745
////       ─▶ 10528 Rhoda, the terminal's yes ─▶ the 0xAD of the Northern Wilds
//// ```
////
//// The bot sends what the client sends and nothing the server did not cause: it moves
//// only to a place or to a unit it sees, answers each 0x636 with 0x635, and reports a
//// zone (0x63A) and its terrain (0xF2) after a projector's move. Time moves only by the
//// `advance` of its `Env`, which the caller gives, so a step waits on the server's
//// frames and never on a fixed time.

import bots/bot_frames
import bots/fight_bot
import bots/fight_plan
import bots/game_client.{type Game}
import bots/quest_bot
import bots/quest_plan
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/client_control_granted
import genesis_prime/data/message/combat_log_immunity
import genesis_prime/data/message/interaction_result
import genesis_prime/data/message/quest_objective_progress
import genesis_prime/data/message/quest_state
import genesis_prime/data/message/terrain_loaded.{TerrainLoaded}
import genesis_prime/data/message/unit_create_static
import genesis_prime/data/message/world_zone_changed.{WorldZoneChanged}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/unit/sight
import gleam/bool
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result
import gleam/set.{type Set}
import gleam/string
import tools/open_wait

/// What the caller gives the bot to move the world on.
pub type Env {
  Env(
    /// Moves the clock the server's timers run on by that many milliseconds.
    advance: fn(Int) -> Nil,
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
    /// The tables, projector landings and creature kinds the plan reads.
    sources: quest_plan.Sources,
  )
}

/// The path played to its end: every frame the server wrote, in the order read,
/// beginning with the entry's.
pub type Played {
  Played(frames: List(Frame), stopped: Option(Stop))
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
  /// The creature has no row among the loaded spawns.
  MissingSpawn(creature_id: Int)
  /// The press of the interrupter was answered, a go of its cast or of a Proxy child it
  /// started named the turret, its cast ran its whole life, and the turret's charge was not
  /// broken: `struck` is every unit those gos named.
  ChargeNotBroken(client_cast_id: Int, struck: List(Int))
  /// The plan ends in a stop: a quest or slot the tables give no action for.
  Unplayable(reason: quest_plan.Reason)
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
    MissingSpawn(creature_id:) ->
      "no spawn row of Creature2 " <> int.to_string(creature_id)
    ChargeNotBroken(client_cast_id:, struck:) ->
      "press "
      <> int.to_string(client_cast_id)
      <> " went on units ["
      <> string.join(list.map(struck, int.to_string), " ")
      <> "] and the turret's charge was not broken"
    Unplayable(reason:) -> describe_unplayable(reason:)
  }
}

/// The presses of the killer that fit in an opening of `opening_ms` after the interrupter's
/// press, and the time they use from the interrupt.
pub fn opening_presses(
  opening_ms _opening_ms: Int,
  interrupter _interrupter: fight_plan.Press,
  killer _killer: fight_plan.Press,
) -> #(Int, Int) {
  #(0, 0)
}

/// The words of the reason a plan ends in a stop.
fn describe_unplayable(reason reason: quest_plan.Reason) -> String {
  case reason {
    quest_plan.NoGiver(quest_id:) ->
      "no creature gives quest " <> int.to_string(quest_id)
    quest_plan.UnhandledObjective(quest_id:, slot:, type_number:) ->
      "quest "
      <> int.to_string(quest_id)
      <> " slot "
      <> int.to_string(slot)
      <> " is an objective of type "
      <> int.to_string(type_number)
      <> ", which the bot has no action for"
    quest_plan.UnknownQuest(quest_id:) ->
      "the tables hold no row of quest "
      <> int.to_string(quest_id)
      <> " or of one of its objectives"
    quest_plan.NoTerminal(quest_id:) ->
      "no terminal of the departure of quest "
      <> int.to_string(quest_id)
      <> " lands where its receiver is"
    quest_plan.NoNextQuest -> "no quest is open, granted or eligible"
  }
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

/// The quest the entry grants a new Exile: the first of the chain the script plays
/// (Quest2 10513, `tutorial_quest`; the Dominion's chain starts at 10521).
const first_quest = 10_513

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

/// Why a step cannot go on: it is stuck for a reason that names no evidence, which fails
/// the run, or it reached a stop the script's limits name, which ends the run with the
/// bot as it stood.
type Halt {
  Blocked(reason: String)
  Stopped(bot: Bot, stop: Stop)
}

/// A position as the client reports it: x, y, z.
type Point =
  #(Float, Float, Float)

/// A projector (Creature2) and where its press leaves the player: the cast time of its
/// activate spell, the landing's WorldLocation2 position and that row's WorldZone.
type Projector {
  Projector(creature: Int, cast_ms: Int, landing: Point, zone: Int)
}

/// The Sim-Turret (Creature2 73494).
const turret_creature = 73_494

/// The Departures Terminal of the Northern Wilds (Creature2 73606).
const northern_wilds_terminal = 73_606

/// The base of the terminal's activate spell (Spell4 34680 `spell4BaseIdBaseline`), the
/// base its window opens for.
const northern_wilds_terminal_base = 20_650

/// Dorian Walker, who gives and takes the simulation's quests (Creature2 73491).
const dorian = 73_491

/// The same, on the last island (Creature2 74812).
const dorian_on_the_last_island = 74_812

/// The zone the training simulation's first area is in (WorldLocation2 of the entry,
/// WorldZone 6009).
const entry_zone = 6009

/// The distance from a unit at which the bot stands to use it, talk to it or turn in
/// to it: well inside the activate range, which is measured edge to edge less both
/// hit radii.
const use_distance = 1.0

/// The global cooldown a press waits out before the next press: the cooldownTime of
/// SpellCoolDown 100, the `spellCoolDownIdGlobal` of every activate spell it presses
/// (Spell4 85452, 86744, 87061), which is longer than the global cooldown of any ability of
/// the Exile classes' bags (SpellCoolDown 82, 115, 121, 125, 154, 159 and 213, at most 1250).
const global_cooldown_ms = 1500

/// How far beyond a Sim-Turret the bot prefers to stand: inside its aggro range of 10, so it
/// charges. A press that does not reach so far is made from the nearest distance it reaches.
const turret_distance = 8.0

/// The projector of the hoverboard run (Creature2 73735), whose landing is WorldLocation2
/// 51615.
const first_projector =
  Projector(
    creature: 73_735,
    cast_ms: 1000,
    landing: #(-50.5335, -861.401, 307.808),
    zone: 5967,
  )

/// The projector to the talks (Creature2 73741), whose landing is WorldLocation2 51617.
const talks_projector =
  Projector(
    creature: 73_741,
    cast_ms: 1000,
    landing: #(1177.16, -493.389, 223.459),
    zone: 5969,
  )

/// The projector to the Solitude of Secrets (Creature2 73743), whose landing is
/// WorldLocation2 51616.
const solitude_projector =
  Projector(
    creature: 73_743,
    cast_ms: 1000,
    landing: #(476.463, -393.812, 254.228),
    zone: 5968,
  )

/// The projector to the last island (Creature2 73745, cast time 2000), whose landing is
/// WorldLocation2 51658.
const last_projector =
  Projector(
    creature: 73_745,
    cast_ms: 2000,
    landing: #(-4338.952, -445.6, -4104.568),
    zone: 5998,
  )

/// What the bot has heard of the units around it, kept for the whole session.
pub type Units {
  Units(
    /// The Creature2 of each unit the bot has seen created.
    creatures: Dict(Int, Int),
    /// Where each unit the client holds stands.
    others: game_client.Others,
    /// The units the bot has used up: a unit counts once for an objective.
    spent: Set(Int),
    /// The units the server marked dead (0x88c), whichever read the news came in.
    dead: Set(Int),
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
    cast_id: Int,
    own: Int,
    /// What the fights press, chosen from the entry's loadout by `preflight`.
    plan: Option(fight_plan.Plan),
  )
}

/// Plays the path from the world entry (`entry`, the frames up to its 0x1BC and the
/// 0x35C after it, with the bytes beyond them in `have`) to the landing in the Northern
/// Wilds, and gives every frame the server wrote, or the step it stopped at.
pub fn play(
  game _game: Game,
  have _have: BitArray,
  entry entry: List(Frame),
  env _env: Env,
  route_start route_start: Int,
  start_zone start_zone: Int,
  until _until: fn(quest_plan.Log) -> Bool,
) -> Result(Played, Stuck) {
  Error(Stuck(
    step: "stub",
    reason: "the planner is not wired for the route of "
      <> int.to_string(route_start)
      <> " from zone "
      <> int.to_string(start_zone),
    frames: entry,
  ))
}

/// The constant script, kept until the planner plays in its place.
pub fn old_play(
  game game: Game,
  have have: BitArray,
  entry entry: List(Frame),
  env env: Env,
) -> Result(Played, Stuck) {
  let bot = at_the_entry(game:, have:, entry:, env:)
  use bot <- the_opening(bot)
  use bot <- the_fights(bot)
  use bot <- step(bot, "10529 and 10525: Dorian, the talks", the_talks)
  use bot <- step(bot, "10540: the Solitude of Secrets", the_solitude)
  use bot <- step(bot, "10519: the three presses", the_presses)
  use bot <- step(bot, "10520: places, boss, last projector", the_last_island)
  use bot <- step(bot, "10528: Rhoda, the terminal's yes", the_departure)
  Ok(played(bot))
}

/// Plays the first steps of `play` and stops after one kill of the first beast: the
/// entry, 10513's three places, 10527's hoverboard, finish line and projector, and one
/// slay of Creature2 73464 (the start of 10518). It gives every frame the server wrote,
/// or the step it stopped at.
pub fn play_opening(
  game game: Game,
  have have: BitArray,
  entry entry: List(Frame),
  env env: Env,
) -> Result(Played, Stuck) {
  let bot = at_the_entry(game:, have:, entry:, env:)
  use bot <- the_opening(bot)
  use bot <- step(bot, "10518: the first beast", the_first_kill)
  Ok(played(bot))
}

/// Plays only the search for a unit of one of the creatures, from the entry: the run
/// stops at `missing_spawn` when no creature has a loaded row, else it waits for a unit.
/// It gives every frame the server wrote, or the step it stopped at.
pub fn play_search(
  game game: Game,
  have have: BitArray,
  entry entry: List(Frame),
  env env: Env,
  start_zone _start_zone: Int,
  creatures creatures: List(Int),
) -> Result(Played, Stuck) {
  let bot = at_the_entry(game:, have:, entry:, env:)
  use bot <- step(bot, "the search for a unit", fn(bot) {
    use #(bot, _, _) <- result.try(find(bot, creatures, StoredSpawn))
    Ok(bot)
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
  route_start _route_start: Int,
  start_zone _start_zone: Int,
  creatures creatures: List(Int),
  kills kills: Int,
) -> Result(Played, Stuck) {
  let bot = at_the_entry(game:, have:, entry:, env:)
  use bot <- step(bot, "the quest and the ability the entry gave", preflight)
  use bot <- step(bot, "the slay", slay(_, creatures:, kills:))
  Ok(played(bot))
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

/// The steps every path starts with: the entry, 10513's three places, and 10527's
/// hoverboard, finish line and projector.
fn the_opening(
  bot bot: Bot,
  then then: fn(Bot) -> Result(Played, Stuck),
) -> Result(Played, Stuck) {
  use bot <- step(bot, "enter the simulation", entered)
  use bot <- step(bot, "the quest and the ability the entry gave", preflight)
  use bot <- step(bot, "10513: visit the three places", the_first_visits)
  use bot <- step(
    bot,
    "10527: hoverboard, finish line, projector",
    hoverboard_run,
  )
  then(bot)
}

/// The step of 10518's beasts, mines, turrets and ring.
fn the_fights(
  bot bot: Bot,
  then then: fn(Bot) -> Result(Played, Stuck),
) -> Result(Played, Stuck) {
  use bot <- step(
    bot,
    "10518: beasts, mines, turrets, ring",
    the_training_fights,
  )
  then(bot)
}

/// Every frame the server wrote to the bot, in order.
fn frames_of(bot: Bot) -> List(Frame) {
  list.flatten(list.reverse(bot.chunks))
}

/// The path played to its end.
fn played(bot: Bot) -> Played {
  Played(frames: frames_of(bot), stopped: None)
}

/// The bot standing where the entry placed it, holding the entry's frames.
fn at_the_entry(
  game game: Game,
  have have: BitArray,
  entry entry: List(Frame),
  env env: Env,
) -> Bot {
  let own = game_client.unit_create_player_in(frames: entry)
  took(
    bot: Bot(
      game:,
      env:,
      have:,
      chunks: [],
      units: Units(
        creatures: dict.new(),
        others: dict.new(),
        spent: set.new(),
        dead: set.new(),
      ),
      at: game_client.placed_at(unit: own),
      zone: entry_zone,
      clock: 100,
      cast_id: 1,
      own: own.unit_id,
      plan: None,
    ),
    frames: entry,
    have:,
  )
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
    Error(Blocked(reason:)) ->
      Error(Stuck(step: name, reason:, frames: frames_of(bot)))
    Error(Stopped(bot: stopped, stop:)) ->
      Ok(Played(frames: frames_of(stopped), stopped: Some(stop)))
  }
}

/// Stops the path when the entry gave what the script cannot play: another faction's quest,
/// or a loadout with no ability to kill or none to interrupt with. A base the rows do not
/// hold is no stop but a failure of the run's rows. The bot keeps the plan the loadout gives.
fn preflight(bot: Bot) -> Result(Bot, Halt) {
  let entry = frames_of(bot)
  let abilities = game_client.loadout_in(frames: entry).abilities
  use <- bool.guard(
    when: abilities == [],
    return: Error(Blocked(
      "the entry held no 0x111 of a bag item to read the slot from",
    )),
  )
  case bot_frames.decoded(entry, quest_state.message_id, quest_state.decode) {
    [told, ..] if told.quest_id != first_quest ->
      Error(Stopped(bot:, stop: QuestGranted(quest_id: told.quest_id)))
    _ ->
      case fight_plan.plan(bag: abilities, rows: bot.env.rows) {
        Ok(plan) -> Ok(Bot(..bot, plan: Some(plan)))
        Error(fight_plan.UnknownBase(..) as error) ->
          Error(Blocked(fight_plan.describe(error:)))
        Error(error) -> Error(Stopped(bot:, stop: NoFightingAbility(error:)))
      }
  }
}

/// What the fights press: the plan `preflight` made.
fn plan_of(bot: Bot) -> Result(fight_plan.Plan, Halt) {
  option.to_result(
    bot.plan,
    Blocked("a fight began before the preflight step planned the fights"),
  )
}

/// The ability of the fight bot that a press of the plan is.
fn ability_of(press press: fight_plan.Press) -> fight_bot.Ability {
  fight_bot.Ability(
    bag_index: press.bag_index,
    cast_ms: press.lands_ms,
    lingers_ms: press.wait_ms - press.lands_ms,
  )
}

/// The client's answer to the entry: 0x635 for the 0x636 it holds, and the first 0xF2
/// of the zone, which puts the player in the rings.
fn entered(bot: Bot) -> Result(Bot, Halt) {
  let granted =
    bot_frames.decoded(
      list.flatten(bot.chunks),
      client_control_granted.message_id,
      client_control_granted.decode,
    )
  case granted {
    [granted, ..] -> {
      game_client.echo_control(game: bot.game, echo_value: granted.echo_value)
      load_terrain(bot, zone: entry_zone)
      Ok(settle(bot))
    }
    [] -> Error(Blocked("the entry held no 0x636 to answer"))
  }
}

fn the_first_visits(bot: Bot) -> Result(Bot, Halt) {
  // WorldLocation2 51735, 51736 and 51737, the places of 10513's objectives 21271,
  // 21279 and 21272.
  use bot <- result.try(
    list.try_fold(
      [
        #(32.5895, -854.5823, -544.84),
        #(54.0913, -854.5638, -540.177),
        #(48.8309, -851.7351, -519.369),
      ],
      bot,
      fn(bot, place) { visit(bot:, quest_id: 10_513, place:) },
    ),
  )
  let bot = await_state(bot:, quest_id: 10_513, state: 3)
  Ok(await_state(bot:, quest_id: 10_527, state: 1))
}

fn hoverboard_run(bot: Bot) -> Result(Bot, Halt) {
  // WorldLocation2 51703 (objective 21321) and 51734 (the finish line, 21323).
  use bot <- result.try(
    visit(bot:, quest_id: 10_527, place: #(57.3973, -847.1022, -504.7461)),
  )
  use bot <- result.try(press(bot:, creature: 73_419, cast_ms: 1500))
  use bot <- result.try(
    visit(bot:, quest_id: 10_527, place: #(48.0406, -830.3301, 156.467)),
  )
  use bot <- result.try(project(bot, projector: first_projector))
  let bot = await_state(bot:, quest_id: 10_527, state: 3)
  Ok(await_state(bot:, quest_id: 10_518, state: 1))
}

fn the_training_fights(bot: Bot) -> Result(Bot, Halt) {
  use bot <- result.try(slay(bot:, creatures: [73_464], kills: 5))
  use bot <- result.try(press(bot:, creature: 73_463, cast_ms: 2000))
  use bot <- result.try(press(bot:, creature: 73_667, cast_ms: 2000))
  use bot <- result.try(press(bot:, creature: 73_668, cast_ms: 2000))
  use bot <- result.try(destroy_a_turret(bot))
  use bot <- result.try(destroy_a_turret(bot))
  use bot <- result.try(slay(bot:, creatures: [73_492, 73_567], kills: 3))
  let bot = await_state(bot:, quest_id: 10_518, state: 3)
  Ok(await_state(bot:, quest_id: 10_529, state: 1))
}

/// One kill of a first beast (Creature2 73464), 10518's first objective.
fn the_first_kill(bot: Bot) -> Result(Bot, Halt) {
  slay(bot:, creatures: [73_464], kills: 1)
}

fn the_talks(bot: Bot) -> Result(Bot, Halt) {
  use #(bot, dorian_unit, at) <- result.try(find(bot, [dorian], StoredSpawn))
  let bot = approach(bot:, at:)
  let #(answer, have) =
    quest_bot.use_unit(
      game: bot.game,
      have: bot.have,
      read: bot.env.reading,
      unit_id: dorian_unit,
    )
  let bot = took(bot:, frames: answer.frames, have:)
  let bot = await_state(bot:, quest_id: 10_529, state: 3)
  use bot <- result.try(accept_from(
    bot:,
    givers: [dorian],
    quest_id: 10_525,
    mention: False,
  ))
  use bot <- result.try(project(bot, projector: talks_projector))
  // Quest2 10525's objective slots 1 to 4 are objectives 21319 (TargetGroup 14368, Creature2
  // 73422, twice), 21332 (14369, 73662, twice), 21333 (73663) and 21334 (73664).
  use bot <- result.try(talk_for_objective(
    bot:,
    creature: 73_422,
    quest_id: 10_525,
    objective_index: 1,
  ))
  use bot <- result.try(talk_for_objective(
    bot:,
    creature: 73_422,
    quest_id: 10_525,
    objective_index: 1,
  ))
  use bot <- result.try(talk_for_objective(
    bot:,
    creature: 73_662,
    quest_id: 10_525,
    objective_index: 2,
  ))
  use bot <- result.try(talk_for_objective(
    bot:,
    creature: 73_662,
    quest_id: 10_525,
    objective_index: 2,
  ))
  use bot <- result.try(talk_for_objective(
    bot:,
    creature: 73_663,
    quest_id: 10_525,
    objective_index: 3,
  ))
  use bot <- result.try(talk_for_objective(
    bot:,
    creature: 73_664,
    quest_id: 10_525,
    objective_index: 4,
  ))
  // WorldLocation2 52819, the place of 10525's objective 21382, at Creature2 73421.
  use bot <- result.try(
    visit(bot:, quest_id: 10_525, place: #(1357.56, -493.6102, 166.48)),
  )
  turn_in(bot:, quest_id: 10_525, receivers: [73_421])
}

fn the_solitude(bot: Bot) -> Result(Bot, Halt) {
  use bot <- result.try(accept_from(
    bot:,
    givers: [73_421],
    quest_id: 10_540,
    mention: False,
  ))
  use bot <- result.try(project(bot, projector: solitude_projector))
  turn_in(bot:, quest_id: 10_540, receivers: [dorian])
}

fn the_presses(bot: Bot) -> Result(Bot, Halt) {
  use bot <- result.try(accept_from(
    bot:,
    givers: [dorian],
    quest_id: 10_519,
    mention: False,
  ))
  use bot <- result.try(press(bot:, creature: 73_498, cast_ms: 2000))
  use bot <- result.try(press(bot:, creature: 74_745, cast_ms: 2000))
  use bot <- result.try(press(bot:, creature: 74_746, cast_ms: 2000))
  turn_in(bot:, quest_id: 10_519, receivers: [dorian])
}

fn the_last_island(bot: Bot) -> Result(Bot, Halt) {
  // Quest2 10520 has accept flag 0x400, so the client mentions it before the accept.
  use bot <- result.try(accept_from(
    bot:,
    givers: [dorian],
    quest_id: 10_520,
    mention: True,
  ))
  // WorldLocation2 51698, 51699 and 51700 (the three visits of objective 21294) and
  // 51674 (21295).
  use bot <- result.try(
    list.try_fold(
      [
        #(508.5964, -424.2453, 294.0719),
        #(482.6148, -416.2688, 296.1966),
        #(465.2186, -405.4728, 280.6568),
        #(472.994, -393.19, 255.803),
      ],
      bot,
      fn(bot, place) { visit(bot:, quest_id: 10_520, place:) },
    ),
  )
  use bot <- result.try(slay(bot:, creatures: [73_499], kills: 1))
  use bot <- result.try(project(bot, projector: last_projector))
  turn_in(bot:, quest_id: 10_520, receivers: [dorian_on_the_last_island])
}

fn the_departure(bot: Bot) -> Result(Bot, Halt) {
  use bot <- result.try(accept_from(
    bot:,
    givers: [dorian_on_the_last_island],
    quest_id: 10_528,
    mention: False,
  ))
  // Quest2 10528's objective slot 0 is objective 21326, a talk to Creature2 73604.
  use bot <- result.try(talk_for_objective(
    bot:,
    creature: 73_604,
    quest_id: 10_528,
    objective_index: 0,
  ))
  depart(bot)
}

// Reading

/// What the bot holds after the frames it read and the bytes beyond them.
fn took(bot bot: Bot, frames frames: List(Frame), have have: BitArray) -> Bot {
  Bot(
    ..bot,
    have:,
    chunks: [frames, ..bot.chunks],
    units: hear(units: bot.units, frames:),
  )
}

/// What the units hold after the frames the bot read: each creature created, where each
/// unit stands, and every unit a 0x88c marks dead, whichever read it came in.
pub fn hear(units units: Units, frames frames: List(Frame)) -> Units {
  Units(
    ..units,
    creatures: list.fold(frames, units.creatures, learn),
    others: list.fold(frames, units.others, fn(others, frame) {
      game_client.observe(others:, frame:)
    }),
    dead: set.union(units.dead, set.from_list(game_client.dead_in(frames:))),
  )
}

/// How many units of the creatures the server has marked dead since `before`, the dead
/// the bot held then: the quest counts each such unit, whichever fight read its death.
pub fn kills_since(
  units units: Units,
  creatures creatures: List(Int),
  before before: Set(Int),
) -> Int {
  set.difference(units.dead, before)
  |> set.filter(fn(unit) {
    case dict.get(units.creatures, unit) {
      Ok(creature) -> list.contains(creatures, creature)
      Error(Nil) -> False
    }
  })
  |> set.size
}

/// The bot with the unit used up.
fn spend(bot: Bot, unit_id: Int) -> Bot {
  Bot(
    ..bot,
    units: Units(..bot.units, spent: set.insert(bot.units.spent, unit_id)),
  )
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
        Ok(game_client.PlayerCreated(..)) | Error(Nil) -> creatures
      }
    _ -> creatures
  }
}

/// Reads all the server has written once its processes have taken all they were sent.
fn settle(bot: Bot) -> Bot {
  let #(frames, have) = bot.env.reading(bot.game, bot.have)
  took(bot:, frames:, have:)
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

/// Returns once the quest has told its state: at once when an earlier read held it,
/// else when it comes.
fn await_state(bot bot: Bot, quest_id quest_id: Int, state state: Int) -> Bot {
  let told = fn(frames) {
    list.any(
      bot_frames.decoded(frames, quest_state.message_id, quest_state.decode),
      fn(told) { told.quest_id == quest_id && told.state == state },
    )
  }
  case told(list.flatten(bot.chunks)) {
    True -> bot
    False ->
      read_until(
        bot,
        what: "0x35c of quest "
          <> int.to_string(quest_id)
          <> " in state "
          <> int.to_string(state),
        found: told,
      )
  }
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
  settle(Bot(..bot, at: to, clock: bot.clock + 100))
}

/// Moves to where a unit at `at` is within reach of use.
fn approach(bot bot: Bot, at at: Point) -> Bot {
  move(bot, to: #(at.0 +. use_distance, at.1, at.2))
}

/// Moves to the place and reads the objective's progress, which the move counts.
fn visit(
  bot bot: Bot,
  quest_id quest_id: Int,
  place place: Point,
) -> Result(Bot, Halt) {
  game_client.move_to(
    game: bot.game,
    clock: bot.clock,
    x: place.0,
    y: place.1,
    z: place.2,
  )
  let bot = Bot(..bot, at: place, clock: bot.clock + 100)
  let progressed = fn(frames) {
    list.any(
      bot_frames.decoded(
        frames,
        quest_objective_progress.message_id,
        quest_objective_progress.decode,
      ),
      fn(progress) { progress.quest_id == quest_id },
    )
  }
  Ok(
    settle(read_until(
      bot,
      what: "0x361 of quest " <> int.to_string(quest_id) <> " after a visit",
      found: progressed,
    )),
  )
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

/// The nearest unit of one of the creatures that is neither spent nor dead and stands within sight of
/// the point, with where it stands.
pub fn nearest(
  units units: Units,
  from from: Point,
  creatures creatures: List(Int),
) -> Result(#(Int, Point), Nil) {
  let candidates =
    list.filter_map(dict.to_list(units.others), fn(held) {
      let #(unit_id, at) = held
      case dict.get(units.creatures, unit_id) {
        Ok(creature) ->
          case
            list.contains(creatures, creature)
            && !set.contains(units.spent, unit_id)
            && !set.contains(units.dead, unit_id)
            && squared_distance(at, from) <=. sight.range *. sight.range
          {
            True -> Ok(#(unit_id, at))
            False -> Error(Nil)
          }
        Error(Nil) -> Error(Nil)
      }
    })
    |> list.sort(fn(left, right) {
      case
        float.compare(
          squared_distance(left.1, from),
          squared_distance(right.1, from),
        )
      {
        order.Eq -> int.compare(left.0, right.0)
        other -> other
      }
    })
  case candidates {
    [first, ..] -> Ok(first)
    [] -> Error(Nil)
  }
}

// Quests

/// Opens the quest giver's dialog and accepts the quest at it, mentioning it first
/// when the client does.
fn accept_from(
  bot bot: Bot,
  givers givers: List(Int),
  quest_id quest_id: Int,
  mention mention: Bool,
) -> Result(Bot, Halt) {
  use #(bot, unit_id, at) <- result.try(find(bot, givers, StoredSpawn))
  let bot = approach(bot:, at:)
  let #(talked, have) =
    quest_bot.talk(
      game: bot.game,
      have: bot.have,
      read: bot.env.reading,
      unit_id:,
    )
  let bot = took(bot:, frames: talked.frames, have:)
  let bot = case mention {
    True -> {
      let #(mentioned, have) =
        quest_bot.mention(
          game: bot.game,
          have: bot.have,
          read: bot.env.reading,
          quest_id:,
        )
      took(bot:, frames: mentioned.frames, have:)
    }
    False -> bot
  }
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
      Error(Blocked(
        "the accept of quest "
        <> int.to_string(quest_id)
        <> " gave no quest state",
      ))
    _ -> Ok(bot)
  }
}

/// Talks to a unit of the creature the objective counts, and uses it up. The talk must
/// progress the objective in slot `objective_index` of the quest (Quest2.objective0 to
/// objective05), else the step is blocked at once: a talk that counts for another
/// objective leaves this one short.
fn talk_for_objective(
  bot bot: Bot,
  creature creature: Int,
  quest_id quest_id: Int,
  objective_index objective_index: Int,
) -> Result(Bot, Halt) {
  use #(bot, unit_id, at) <- result.try(find(bot, [creature], StoredSpawn))
  let bot = approach(bot:, at:)
  let #(talked, have) =
    quest_bot.talk(
      game: bot.game,
      have: bot.have,
      read: bot.env.reading,
      unit_id:,
    )
  let bot = took(bot:, frames: talked.frames, have:)
  let bot = spend(bot, unit_id)
  case
    list.any(talked.progress, fn(progress) {
      progress.quest_id == quest_id
      && progress.objective_index == objective_index
    })
  {
    True -> Ok(bot)
    False ->
      Error(Blocked(
        "the talk to unit "
        <> int.to_string(unit_id)
        <> " of Creature2 "
        <> int.to_string(creature)
        <> " did not progress objective slot "
        <> int.to_string(objective_index)
        <> " of quest "
        <> int.to_string(quest_id),
      ))
  }
}

/// Opens the receiver's dialog and turns the quest in, with no reward chosen.
fn turn_in(
  bot bot: Bot,
  quest_id quest_id: Int,
  receivers receivers: List(Int),
) -> Result(Bot, Halt) {
  use #(bot, unit_id, at) <- result.try(find(bot, receivers, StoredSpawn))
  let bot = approach(bot:, at:)
  let #(talked, have) =
    quest_bot.talk(
      game: bot.game,
      have: bot.have,
      read: bot.env.reading,
      unit_id:,
    )
  let bot = took(bot:, frames: talked.frames, have:)
  let #(turned, have) =
    quest_bot.turn_in(game: bot.game, have: bot.have, quest_id:, reward_id: 0)
  Ok(took(bot:, frames: turned.frames, have:))
}

// Presses

/// Presses the activate spell of the nearest unit of the creature, lets its cast time
/// pass and reads what its go counts.
fn press(
  bot bot: Bot,
  creature creature: Int,
  cast_ms cast_ms: Int,
) -> Result(Bot, Halt) {
  use #(bot, _) <- result.try(pressed(bot, creature:))
  bot.env.advance(cast_ms)
  let #(went, have) =
    quest_bot.went(game: bot.game, have: bot.have, read: bot.env.reading)
  Ok(took(bot:, frames: went.frames, have:))
}

/// Presses the activate spell of the nearest unit of the creature, and gives what the
/// server confirmed of the cast.
fn pressed(bot: Bot, creature creature: Int) -> Result(#(Bot, Int), Halt) {
  use #(bot, unit_id, at) <- result.try(find(bot, [creature], StoredSpawn))
  let bot = approach(bot:, at:)
  bot.env.advance(global_cooldown_ms)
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
  case press_answer(frames: answer.frames, client_cast_id:) {
    PressConfirmed(server_cast_id:) -> Ok(#(bot, server_cast_id))
    PressRefusedWith(results:) ->
      Error(Stopped(bot:, stop: PressRefused(client_cast_id:, results:)))
    PressUnanswered ->
      Error(Blocked(
        "the press on Creature2 "
        <> int.to_string(creature)
        <> " was neither confirmed with a 0x7fd nor refused with a 0x7fc",
      ))
  }
}

/// Presses a projector, lets its cast time pass and does what the client does at the
/// landing: answers the 0x636 of the move with 0x635, stands at the landing, reports
/// the zone it left and entered (0x63A) and its terrain (0xF2).
fn project(bot: Bot, projector projector: Projector) -> Result(Bot, Halt) {
  use #(bot, _) <- result.try(pressed(bot, creature: projector.creature))
  bot.env.advance(projector.cast_ms)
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
    Error(Nil) -> Error(Blocked("the projector's go wrote no 0x636"))
    Ok(granted) -> {
      game_client.echo_control(game: bot.game, echo_value: granted.echo_value)
      let bot = move(bot, to: projector.landing)
      report_zone(bot, new: projector.zone)
      load_terrain(bot, zone: projector.zone)
      Ok(settle(Bot(..bot, zone: projector.zone)))
    }
  }
}

/// The client's 0x63A: the zone it left and the zone it entered.
fn report_zone(bot: Bot, new new: Int) -> Nil {
  let assert Ok(body) =
    world_zone_changed.encode(WorldZoneChanged(
      old_world_zone_id: bot.zone,
      new_world_zone_id: new,
    ))
    as "0x063A encodes"
  game_client.send_world(
    game: bot.game,
    message_id: world_zone_changed.message_id,
    body:,
  )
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
fn depart(bot: Bot) -> Result(Bot, Halt) {
  use #(bot, server_cast_id) <- result.try(pressed(
    bot,
    creature: northern_wilds_terminal,
  ))
  let #(answered, have) =
    quest_bot.answer_window(
      game: bot.game,
      have: bot.have,
      read: bot.env.reading,
      cast_id: server_cast_id,
      spell4_base_id: northern_wilds_terminal_base,
      result: interaction_result.Succeeded,
    )
  let bot = took(bot:, frames: answered.frames, have:)
  // The yes starts the departure's timer, which fires with no delay.
  bot.env.advance(0)
  // The settle reads the entry's writes up to the pong, so the clock moves on only after
  // the connection has written all of them.
  Ok(
    settle(
      read_until(bot, what: "0x1bc of the landing", found: fn(frames) {
        list.any(frames, fn(frame) { frame.message_id == 0x01BC })
      }),
    ),
  )
}

// Fights

/// Kills at least `kills` units of the creatures: for the nearest unit the bot has not
/// killed it stands at the killer's distance from it, faces it and presses the killer until
/// it dies. The
/// press strikes every unit inside its cone and its box, so each unit of the creatures
/// marked dead since the slay began is a kill, as the quest counts it, whichever read
/// brought the news.
fn slay(
  bot bot: Bot,
  creatures creatures: List(Int),
  kills kills: Int,
) -> Result(Bot, Halt) {
  slay_since(bot:, creatures:, kills:, before: bot.units.dead)
}

/// The slay of `kills` units from the dead the bot held when it began.
fn slay_since(
  bot bot: Bot,
  creatures creatures: List(Int),
  kills kills: Int,
  before before: Set(Int),
) -> Result(Bot, Halt) {
  use <- bool.guard(
    when: kills_since(units: bot.units, creatures:, before:) >= kills,
    return: Ok(bot),
  )
  use #(bot, unit_id, at) <- result.try(find(bot, creatures, PlacedByObjective))
  use plan <- result.try(plan_of(bot))
  let killer = plan.killer
  let stands = #(at.0 +. killer.stand_metres, at.1, at.2)
  let bot = move(bot, to: stands)
  face(bot:, from: stands, target: at)
  let bot = Bot(..bot, clock: bot.clock + 100)
  // A press within the last press's global cooldown is held, and answers nothing until it ends.
  bot.env.advance(global_cooldown_ms)
  let bot = settle(bot)
  let aim = facing_the_unit(bot:, unit_id:, from: stands)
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
        target: unit_id,
        cast_id: bot.cast_id,
        seen: [],
      ),
      refused(bot, _),
    ),
  )
  let bot = Bot(..took(bot:, frames: seen, have:), cast_id: bot.cast_id + 100)
  case set.contains(bot.units.dead, unit_id) {
    True -> slay_since(bot: settle(bot), creatures:, kills:, before:)
    False ->
      Error(Blocked("the unit " <> int.to_string(unit_id) <> " did not die"))
  }
}

/// Turns the bot toward where the unit stands after the frames read so far: a creature that
/// has seen the player comes to it, so a press that strikes in front of the caster must face
/// the creature's place at that press.
fn facing_the_unit(
  bot bot: Bot,
  unit_id unit_id: Int,
  from from: Point,
) -> fn(List(Frame)) -> Nil {
  fn(seen) {
    let others =
      list.fold(seen, bot.units.others, fn(others, frame) {
        game_client.observe(others:, frame:)
      })
    case dict.get(others, unit_id) {
      Ok(at) -> face(bot:, from:, target: at)
      Error(Nil) -> Nil
    }
  }
}

/// A press the server refused (0x7fc) ends the path with the refusal's results, holding the
/// frames the fight read.
fn refused(bot: Bot, refused: fight_bot.Refused) -> Halt {
  Stopped(
    bot: took(bot:, frames: refused.frames, have: refused.have),
    stop: PressRefused(
      client_cast_id: refused.client_cast_id,
      results: refused.results,
    ),
  )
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

/// How long a Sim-Turret stays open after an interrupt: the Fluff effect of Spell4 85472's
/// opening lasts 15 s (Spell4Effects 224715).
const opening_ms = 15_000

/// The most openings a bot may take to destroy a turret: a bound, not a count, since the
/// loop ends at the turret's death. A turret deflects a strike with chance 0.016
/// (CreatureLevel 101's 0.05 times Creature2Difficulty 1's multiplier 0.32), and a class whose
/// killer takes little health a press needs several openings.
const openings_to_destroy_a_turret = 12

/// Walks in range of the nearest Sim-Turret and destroys it: one press interrupts each of
/// its charges, and the presses within the opening that follows are all the damage it takes
/// (its guard takes none), so a turret stays up through several openings.
fn destroy_a_turret(bot: Bot) -> Result(Bot, Halt) {
  use #(bot, turret, place) <- result.try(find(
    bot,
    [turret_creature],
    StoredSpawn,
  ))
  let guarded = fn(frames) { guards_of(frames:, turret:) != [] }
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
      place:,
      openings: openings_to_destroy_a_turret,
      broken: [],
    ),
  )
  // The kill's credit comes from the creature after its death is written.
  settle(spend(bot, turret))
}

/// The 0x7ff of Spell4 85474, the guard, that the turret cast, in the order sent: each
/// as the cast's id and the caster.
fn guards_of(
  frames frames: List(Frame),
  turret turret: Int,
) -> List(#(Int, Int)) {
  list.filter(
    game_client.starts_of(
      events: game_client.casts_in(frames:),
      spell4_id: 85_474,
    ),
    fn(guard) { guard.1 == turret },
  )
}

/// The 0x7ff of Spell4 85469, the charge, that the turret cast, in the order sent: each
/// as the cast's id and the caster.
fn charges_of(
  frames frames: List(Frame),
  turret turret: Int,
) -> List(#(Int, Int)) {
  list.filter(
    game_client.starts_of(
      events: game_client.casts_in(frames:),
      spell4_id: 85_469,
    ),
    fn(charge) { charge.1 == turret },
  )
}

/// Takes the turret's charge that is not one of the `broken` ones of the earlier openings,
/// moving the clock to the attack tick only when it has not been read, interrupts it with one
/// press and presses on within the opening until the turret is destroyed; when the opening
/// ends with the turret up, the guard returns and the next charge is the next opening, up to
/// `openings` of them.
fn open_and_press(
  bot bot: Bot,
  turret turret: Int,
  place place: Point,
  openings openings: Int,
  broken broken: List(Int),
) -> Result(Bot, Halt) {
  let assert Ok(#(guard_cast, _)) =
    list.last(guards_of(frames: list.flatten(list.reverse(bot.chunks)), turret:))
    as "the turret's guard was read"
  // The attack tick, within 3000 ms of the aggro or the guard's return, opens the charge. The
  // opening's end and a tick that falls at the same instant run in no fixed order: when the
  // guard returns first, the tick charges in the same advance, and the charge's 0x7ff was
  // read with the guard's return, so the charge is looked for in all that was read, and the
  // clock moves on only when it is not there.
  let open_charges = fn(bot: Bot) {
    list.filter(
      charges_of(frames: list.flatten(list.reverse(bot.chunks)), turret:),
      fn(charge) { !list.contains(broken, charge.0) },
    )
  }
  let bot = case open_charges(bot) {
    [_, ..] -> bot
    [] -> {
      turret_settled(bot:, turret:, when: "before the attack tick")
      bot.env.advance(3000)
      settle(bot)
    }
  }
  use charge_cast <- result.try(case open_charges(bot) {
    [#(charge_cast, _), ..] -> Ok(charge_cast)
    [] ->
      Error(Blocked(
        "the turret "
        <> int.to_string(turret)
        <> " opened no charge, 0x7ff of Spell4 85469, in 3000 ms after its aggro or its guard's return",
      ))
  })
  // The press interrupts the charge: the interrupter's stun breaks it, and the turret's guard
  // comes off. The read waits for each message of the
  // interrupt, which the turret and the connection write in no fixed order.
  use plan <- result.try(plan_of(bot))
  let interrupter = plan.interrupter
  let killer = plan.killer
  turret_settled(bot:, turret:, when: "before the interrupting press")
  game_client.press_ability(
    game: bot.game,
    client_cast_id: bot.cast_id,
    bag_index: interrupter.bag_index,
    target: 0,
  )
  bot.env.advance(interrupter.lands_ms)
  let interrupt_cast = bot.cast_id
  let verdict_of = fn(frames) {
    charge_verdict(
      frames:,
      client_cast_id: interrupt_cast,
      charge_cast:,
      guard_cast:,
      opening_spell4_id: 85_472,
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
  let before = list.length(bot.chunks)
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
      "the interrupting press "
      <> int.to_string(interrupt_cast)
      <> " was neither confirmed with a 0x7fd nor refused with a 0x7fc",
    )),
  )
  use _ <- result.try(case verdict_of(since(bot)) {
    ImmunityMissing ->
      Error(Blocked(
        "the interrupting press "
        <> int.to_string(interrupt_cast)
        <> " broke the charge, and its tree holds a damage effect, but the turret wrote no 0x247 of type 18",
      ))
    NotStunned(struck:) ->
      Error(Blocked(
        "the interrupting press "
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
  let presses_in_the_opening =
    int.max(
      1,
      { opening_ms - interrupter.linger_ms - killer.lands_ms }
        / killer.wait_ms
        + 1,
    )
  let opening_used_ms =
    interrupter.linger_ms
    + { presses_in_the_opening - 1 }
    * killer.wait_ms
    + killer.lands_ms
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
        target: turret,
        cast_id: bot.cast_id + 1,
        seen: [],
        presses: presses_in_the_opening,
      ),
      refused(bot, _),
    ),
  )
  let bot =
    Bot(
      ..took(bot:, frames: killed, have:),
      cast_id: bot.cast_id + presses_in_the_opening + 1,
    )
  case list.contains(game_client.deaths_in(frames: killed), #(turret, True)) {
    True -> Ok(bot)
    False if openings <= 1 ->
      Error(Blocked(
        "the turret " <> int.to_string(turret) <> " was not destroyed",
      ))
    False -> {
      // The opening ends 15000 ms after the interrupt, and the guard is cast anew.
      turret_settled(bot:, turret:, when: "before the opening ends")
      bot.env.advance(int.max(0, opening_ms - opening_used_ms))
      // The advance has written the guard's return, which the connection's pong follows.
      let bot = settle(bot)
      let returned = case
        list.last(guards_of(
          frames: list.flatten(list.reverse(bot.chunks)),
          turret:,
        ))
      {
        Ok(#(latest, _)) -> latest != guard_cast
        Error(Nil) -> False
      }
      use <- bool.guard(
        when: !returned,
        return: Error(Blocked(
          "the turret "
          <> int.to_string(turret)
          <> " cast no guard anew when its opening ended",
        )),
      )
      open_and_press(bot:, turret:, place:, openings: openings - 1, broken: [
        charge_cast,
        ..broken
      ])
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
