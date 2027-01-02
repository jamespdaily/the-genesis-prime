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
////   ▲                                                    │ one unit of work (a helper of route_bot/)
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
//// - a quest set aside is abandoned, and of the items a kill's loot or a turn-in adds to the
////   bags only the quest items and those better than what is worn are kept, so that neither
////   the quest log nor the bags fill (`bag_keeping`);
//// - between actions a better item that is kept is put on, never in a fight or while dead
////   (`wearing`), and a hand-in refused for full bags is sent once more after they are emptied;
//// - past the landing, what fights the bot beside a unit whose press is refused in a fight
////   is killed before the press (`press_clearing`);
//// - the fight plan is made again at each level;
//// - between actions the frames read so far are dropped, and what the bot goes on reading of
////   them is kept (`Kept`), so that a long run holds no more frames than one action reads.

import bots/bot_frames
import bots/fight_plan
import bots/game_client.{type Game}
import bots/item_bot
import bots/quest_plan
import bots/route_bot/bot_state.{
  type Bot, type Env, type Going, type Halt, type HuntEnd, type Onward,
  type Point, type Route, type Standing, AskCredits, Blocked, Bot, CouldNotFight,
  DiedTooOften, EndRoute, Going, HuntOne, Hunting, Kept, LeaveBy, NoPreyStands,
  OnStep, PlayQuest, RideTo, Standing, Stopped, Units, WalkTo,
}
import bots/route_bot/door_step
import bots/route_bot/doors
import bots/route_bot/dying
import bots/route_bot/entering
import bots/route_bot/fights
import bots/route_bot/finding.{StoredSpawn}
import bots/route_bot/hearing
import bots/route_bot/holdouts
import bots/route_bot/moving
import bots/route_bot/presses
import bots/route_bot/quests
import bots/route_bot/stops.{
  type Stop, NoFightingAbility, NoUnitStands, QuestGranted, RideRefused,
  StuckAfterTheLanding, TurretFlowNotOnARealClock, Unplayable,
}
import bots/route_bot/turrets
import bots/route_bot/waiting
import bots/route_bot/wearing
import bots/silence
import bots/telegraph_step
import genesis_prime/data/gap
import genesis_prime/data/message/ability_tiers
import genesis_prime/data/message/action_set
import genesis_prime/data/message/innate_index_set
import genesis_prime/data/message/item_added
import genesis_prime/data/message/item_move
import genesis_prime/data/message/quest_abandon.{QuestAbandon}
import genesis_prime/data/message/quest_state
import genesis_prime/data/message/rapid_transport_request.{RapidTransportRequest}
import genesis_prime/data/message/unit_destroyed
import genesis_prime/data/message/unit_movement
import genesis_prime/data/table/id.{Quest2Id, Spell4Id}
import genesis_prime/data/table/quest2
import genesis_prime/data/table/spell4
import genesis_prime/data/world/start_place
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/spell/rapid_transport
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/unit/player_faction
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set
import tools/open_wait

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

/// How a route's character begins.
pub type Begin {
  /// Made new, at the entry of its start zone: the quest the entry is to grant.
  FromCreation(route_start: Int)
  /// Made ready for one leg, past any landing, at this level.
  Prepared(level: Int)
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
      missing: "in a Soldier holdout with defended units the bot strikes the attacker nearest to it, not the one that strikes a defended unit, so the event may be lost",
    ),
    gap.Entry(
      area: "Route bot",
      missing: "an ability of the cast method ChargeRelease or PressHold is never pressed on a route, since each needs a second press the bot does not send",
    ),
    gap.Entry(
      area: "Route bot",
      missing: "an ability refused for the caster's own cast condition (result 151, as Atomize and Dual Shock) is left alone for the rest of the fight: the bot is shown no effect that would meet it",
    ),
    gap.Entry(
      area: "Route bot",
      missing: "gear is ranked by its Item2 power level alone, with no stat and no level of its wearer, so a healer's item and a fighter's of one power level are equal",
    ),
    gap.Entry(
      area: "Route bot",
      missing: "an item that is better but asks a higher level than the bot's is deleted, and bags are never worn, so the bags keep 16 slots",
    ),
    gap.Entry(
      area: "Route bot",
      missing: "walls and cliffs are not tested: a step out of a shape keeps the bot's height and can cross a wall, as its walk to a target does",
    ),
    gap.Entry(
      area: "Route bot",
      missing: "only the step out of a shape is at a player's run: the walk to a target is still one move",
    ),
    gap.Entry(
      area: "Route bot",
      missing: "a unit is wounded before a tool only for a condition that bounds its health from above in a TargetCast whose conditions must all hold: a tool that asks for another vital, or holds the bound in a list where any one is enough, is pressed at the unit as it is",
    ),
    gap.Entry(
      area: "Route bot",
      missing: "of the creatures a quest link names for a slot, one with no activate spell is used only when it is the first named and no two others have an activate spell",
    ),
    gap.Entry(
      area: "Route bot",
      missing: "a stand that counted a press is every place within 1 m of it along the ground, a guess, so another creature's spawn that near is left alone too",
    ),
    gap.Entry(
      area: "Route bot",
      missing: "a shape's facing is worked out from the target's place when the bot first looks, since the bot does not keep the caster's rotation: a caster that turns during its cast is read wrong",
    ),
    gap.Entry(
      area: "Route bot",
      missing: "over a real socket each slice of a wait is a quiet window of 500 ms, so the bot sees a warning late there",
    ),
    gap.Entry(
      area: "Route bot",
      missing: "only a hostile unit whose aggro ring holds the place a counted one is struck from is drawn out first: units that stand farther and still join its fight are fought together, and three at once have killed the bot",
    ),
    gap.Entry(
      area: "Route bot",
      missing: "no ship and no console is used, and where two doors lead to one place only the first is taken",
    ),
    gap.Entry(
      area: "Route bot",
      missing: "no dungeon and no adventure is entered, since their entrance opens a dialog (0x0163, 0x0164) the bot does not answer",
    ),
    gap.Entry(
      area: "Route bot",
      missing: "a quest whose call has rung is accepted where the bot stands only when none of its givers stands for it: else the bot goes to a giver, out of a world behind a door too",
    ),
    gap.Entry(
      area: "Route bot",
      missing: "the units used are forgotten at a door, so a ground quest set aside half done may press one again",
    ),
    gap.Entry(
      area: "Route bot",
      missing: "a world behind a door is crossed in one move, so a pad is reached without the pads and walls before it",
    ),
    gap.Entry(
      area: "Route bot",
      missing: "a creature group that names no creature is filled from the units of the leg's world, also for a goal done behind a door",
    ),
  ]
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
  use bot <- step(bot, "enter the simulation", entering.entered)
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
  use bot <- step(bot, "enter the simulation", entering.entered)
  use bot <- step(bot, "the ability of the entry", planned_if_any)
  use bot <- step(bot, "the preparation of the player", fn(bot) {
    prepare(bot.game)
    let began = list.length(bot.chunks)
    Ok(hearing.heard_since(bot: hearing.settle(bot), began:))
  })
  let bot = Bot(..bot, landed: True)
  let action = quest_plan.taking(sources: bot.env.sources, log: bot.log, row:)
  case action {
    quest_plan.Stop(reason:) -> Ok(played_at(bot:, stop: Unplayable(reason:)))
    _ ->
      step(bot, stops.name_of(action:), carry_out_or_set_aside(_, action:), go(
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
    use #(bot, _, _) <- result.try(finding.find(bot, creatures, StoredSpawn))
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
      quest_plan.way_of(
        tables: bot.env.sources.tables,
        creature:,
        subject: quest_plan.pressing_subject(
          sources: bot.env.sources,
          log: bot.log,
        ),
      )
      |> result.replace_error(Blocked(
        bot:,
        reason: "no press of Creature2 " <> int.to_string(creature),
      )),
    )
    presses.press(bot:, ways: [way])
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
  use bot <- step(bot, "the slay", fights.slay(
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
  let tables = env.sources.tables
  let spell_sources = spell_plan.sources_of(tables:)
  let new_telegraphs =
    telegraph_step.new(source: fn(spell4_id) {
      telegraph_step.spec_of(tables:, sources: spell_sources, spell4_id:)
    })
  // The clock is the runtime's own, which starts below zero: no time stands at 0.
  let telegraphs =
    telegraph_step.Telegraphs(..new_telegraphs, read_ms: env.now())
  let started = fn(bot: Bot) {
    roam(
      Bot(
        ..bot,
        max_health: bot_frames.full_health_in(
          frames: bot_state.frames_of(bot),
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
          left_out_of_hunts: set.new(),
          prey: set.new(),
          exit_tried: False,
          completed_before: completed(log: bot.log),
          abandoned: set.new(),
          telegraphs:,
          stepped_ms: env.now() - telegraph_step.reaction_ms,
        )),
      ),
    )
  }
  use bot <- step(bot, "enter the simulation", entering.entered)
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
  use bot <- step(
    bot,
    "the world the server moved the bot to",
    entering.followed,
  )
  use bot <- step(bot, "the ability of the level", tidied)
  use bot <- step(bot, "the gear the bot was given", geared)
  case bot.going {
    Some(going) -> turned(bot, going)
    None -> Ok(played(bot))
  }
}

/// The turn the route gives for the plan's next action, carried out.
fn turned(bot: Bot, going: Going) -> Result(Played, Stuck) {
  let sources = quest_plan.Sources(..bot.env.sources, here: area_stood_in(bot))
  case quest_plan.next(sources:, log: bot.log) {
    quest_plan.Pass(..) as pass ->
      roam(Bot(..bot, log: quest_plan.sent(log: bot.log, action: pass)))
    action -> {
      let has_quest = case action {
        quest_plan.Finished | quest_plan.Stop(..) -> False
        _ -> True
      }
      let turn = going.route.turn(standing(bot:, going:, has_quest:))
      // A hunt, a ride, a walk and an exit are on the leg's ground, and so is the way to any
      // door: away from it, what needs the ground takes the way back. A route that ends in a
      // room leaves it too.
      let way_back = way_back(sources:, log: bot.log)
      let back_to_ground = fn(door) {
        taken(
          bot,
          sources:,
          door:,
          action: quest_plan.Finished,
          to_the_ground: True,
        )
      }
      let in_a_room = case sources.here {
        Some(doors.Area(room: Some(_), ..)) -> True
        Some(_) | None -> False
      }
      case turn, way_back {
        HuntOne(..), Some(door)
        | RideTo(..), Some(door)
        | WalkTo(..), Some(door)
        | LeaveBy(..), Some(door)
        -> back_to_ground(door)
        EndRoute, Some(door) if in_a_room -> back_to_ground(door)
        PlayQuest, _ if has_quest ->
          case quest_plan.passage(sources:, log: bot.log, action:) {
            quest_plan.By(door:, to:) ->
              taken(
                bot,
                sources:,
                door:,
                action:,
                to_the_ground: Some(to) == ground_of(sources),
              )
            quest_plan.NoWay(to:) -> set_aside_by_place(bot, action:, to:)
            quest_plan.Here ->
              step(
                bot,
                stops.name_of(action:),
                carry_out_or_set_aside(_, action:),
                roam,
              )
          }
        PlayQuest, _ | EndRoute, _ -> Ok(played(bot))
        HuntOne(creatures:), None ->
          step(bot, "the hunt", hunt(_, creatures:), roam)
        RideTo(node_id:, onward:), None ->
          step(bot, "the ride", ride(_, node_id:, onward:, tries: 2), roam)
        WalkTo(place:, onward:), None ->
          step(bot, "the move to the next zone", walk(_, place:, onward:), roam)
        LeaveBy(creature:), None ->
          step(bot, "the exit", door_step.leave(_, creature:), roam)
        AskCredits(total:), _ -> {
          game_client.say(
            game: bot.game,
            text: "!currency 1 " <> int.to_string(total),
            chat_message_id: 1,
          )
          roam(hearing.heard_all(bot))
        }
      }
    }
  }
}

/// The area of the last 0xAD the bot read, none before one.
fn area_stood_in(bot: Bot) -> Option(doors.Area) {
  use world <- option.then(bot.now_world)
  use at <- option.map(bot.now_at)
  doors.area_of(rooms: doors.rooms_of(bot.env.sources.doors), world:, at:)
}

/// The open ground of the leg the bot plays, none with no zone family.
fn ground_of(sources: quest_plan.Sources) -> Option(doors.Area) {
  option.map(sources.zone_family, fn(family) { doors.ground(family.world_id) })
}

/// Sets aside the quest of an action no door leads to, which is never carried out from where
/// the bot stands.
fn set_aside_by_place(
  bot: Bot,
  action action: quest_plan.Action,
  to to: doors.Area,
) -> Result(Played, Stuck) {
  case quest_plan.passing_by_place(action:, to:) {
    Some(pass) ->
      roam(Bot(..bot, log: quest_plan.sent(log: bot.log, action: pass)))
    None -> Ok(played(bot))
  }
}

/// The first door from where the bot stands to the leg's ground, none where it stands there
/// and where no door it may press leads there.
fn way_back(
  sources sources: quest_plan.Sources,
  log log: quest_plan.Log,
) -> Option(doors.Door) {
  use ground <- option.then(ground_of(sources))
  use here <- option.then(sources.here)
  use <- bool.guard(when: here == ground, return: None)
  doors.next_door(
    doors: quest_plan.opened(sources:, log:).doors,
    from: here,
    to: ground,
  )
}

/// Goes through the door, and on with the route. A door on the way to the leg's ground, which
/// everything done there needs, is the way back: a run that cannot take it stops, whichever
/// door of that way it is. A door onward or further in that moves nobody sets the action's
/// quest aside.
fn taken(
  bot: Bot,
  sources sources: quest_plan.Sources,
  door door: doors.Door,
  action action: quest_plan.Action,
  to_the_ground to_the_ground: Bool,
) -> Result(Played, Stuck) {
  let onto_the_ground =
    Some(doors.landing_area(doors: sources.doors, door:)) == ground_of(sources)
  case to_the_ground || onto_the_ground {
    True -> step(bot, "the way back", door_step.back(_, door:), roam)
    False -> step(bot, "the door", door_step.through(_, door:, action:), roam)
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
    damage_a_second: fight_plan.damage_a_second(bot.foes),
  )
}

/// The bot between two steps of a route: each quest newly set aside abandoned, each one the
/// level brings back taken up again, the frames read so far dropped and the fight plan made
/// again where the level changed.
fn tidied(bot: Bot) -> Result(Bot, Halt) {
  let bot = abandoned(bot)
  let bot =
    quest_plan.returns(tables: bot.env.sources.tables, log: bot.log)
    |> list.fold(bot, taken_back)
  let bot = case bot.landed && !entering.moved_on(bot:) {
    True -> dropped(bot)
    False -> bot
  }
  case quest_plan.level(log: bot.log) == bot.planned_level {
    True -> Ok(bot)
    False -> planned_if_any(bot)
  }
}

/// The bot with each item that waits in its bags put on (0x182), the strongest first, each
/// move's answer read before the next is sent; nothing is sent while its unit is dead or in a
/// fight. A move the server cannot take now ends the step, and the next one tries again.
fn geared(bot: Bot) -> Result(Bot, Halt) {
  let tables = bot.env.sources.tables
  let next =
    wearing.next(
      tables:,
      wearing: bot.wearing,
      dead: bot_state.is_dead(bot:),
      in_combat: set.contains(bot.units.fighting, bot.own),
    )
  case next {
    None -> Ok(bot)
    Some(move) -> {
      game_client.send_world(
        game: bot.game,
        message_id: item_move.message_id,
        body: item_bot.move_body(from: move.from, to: move.to),
      )
      let began = list.length(bot.chunks)
      let answer = fn(bot) {
        wearing.answer_in(frames: hearing.read_since(bot:, began:), move:)
      }
      let words = "the move of Item2 " <> int.to_string(move.item2_id)
      let read = hearing.settle(bot)
      let read = case answer(read) {
        Ok(_) -> Ok(read)
        Error(Nil) ->
          waiting.waited_for(
            bot: read,
            found: fn(read) { result.is_ok(answer(read)) },
            waiting_for: "the answer to " <> words,
          )
      }
      use bot <- result.try(
        result.map_error(read, Blocked(_, words <> " had no answer")),
      )
      use answer <- result.try(result.replace_error(
        answer(bot),
        Blocked(bot:, reason: words <> " had no answer"),
      ))
      // The read that answers the move may tell of a quest, and the next step drops its
      // frames.
      let bot = hearing.heard_since(bot:, began:)
      let answered =
        wearing.answered(tables:, wearing: bot.wearing, move:, answer:)
      let bot =
        quests.deleted(
          Bot(..bot, wearing: answered.wearing),
          places: answered.delete,
        )
      let told = fn(refused) {
        bot.env.told(bot_state.Equipped(item2_id: move.item2_id, refused:))
      }
      case answered.outcome {
        wearing.NotNow -> Ok(bot)
        wearing.PutOn -> {
          told(None)
          geared(bot)
        }
        wearing.GivenUp(code:) -> {
          told(Some(code))
          geared(bot)
        }
      }
    }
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
      hearing.heard_all(Bot(..bot, going: Some(Going(..going, abandoned:))))
    }
  }
}

/// The bot with a quest its level brought back: its deaths are counted from none, and one it
/// had abandoned has its used units free and is abandoned again if it is set aside again.
fn taken_back(bot: Bot, quest_id: Int) -> Bot {
  let had_abandoned =
    option.map(bot.going, fn(going) { set.contains(going.abandoned, quest_id) })
  let slots = case had_abandoned {
    Some(True) ->
      dict.filter(bot.slots, fn(at, _) {
        option.map(at, fn(at) { at.0 }) != Some(quest_id)
      })
    Some(False) | None -> bot.slots
  }
  let bot =
    entering.going_on(bot, fn(going) {
      Going(..going, abandoned: set.delete(going.abandoned, quest_id))
    })
  Bot(
    ..bot,
    slots:,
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
  let frames = bot_state.frames_of(bot)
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
      killer: hearing.killer_of(bot:),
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

/// The hunts that may fail running, for another reason than an empty place, before the bot
/// gives up hunting at the level: a guess.
const failed_hunts_limit = 3

/// The words a hunt ends with when every creature of its prey is left out.
const all_left_out = "the bot gave up a fight on every creature of the hunt"

/// One kill of a creature of these, its loot taken and the items of it kept to be put on or
/// deleted (`quests.sort_added`). With no unit at any of their places
/// the bot waits one respawn and looks once more; a wait its first look made for a unit it
/// had used up is that one. A creature this zone's hunts leave out is not picked.
fn hunt(bot: Bot, creatures creatures: List(Int)) -> Result(Bot, Halt) {
  let bot =
    Bot(
      ..bot,
      working: None,
      units: Units(..bot.units, spent: set.new()),
      foes: fight_plan.Foes(..bot.foes, gave_up_on: set.new()),
    )
  let left_out = case bot.going {
    Some(going) -> going.left_out_of_hunts
    None -> set.new()
  }
  let creatures =
    list.filter(creatures, fn(one) { !set.contains(left_out, one) })
  use <- bool.guard(
    when: list.is_empty(creatures),
    return: Ok(hunt_ended(bot, CouldNotFight(words: all_left_out))),
  )
  let bot =
    entering.going_on(bot, fn(going) {
      Going(..going, prey: set.from_list(creatures))
    })
  let before = bot.units.deaths
  let level = quest_plan.level(log: bot.log)
  let began = list.length(bot.chunks)
  let slain = fn(bot) {
    fights.slay(bot:, creatures:, kills: 1, slaying: fight_plan.ForHunt)
  }
  let hunted =
    finding.after_a_respawn(
      slain(bot),
      waits: fn(empty) { empty.waited == bot.waited },
      again: fn(empty) { slain(hearing.settle(empty)) },
    )
    |> result.map(leaving_out)
    |> result.map_error(bot_state.in_halt(halt: _, change: leaving_out))
  case hunted {
    Ok(bot) -> {
      game_client.loot_vacuum(game: bot.game)
      let vacuumed = list.length(bot.chunks)
      let bot = hearing.settle(bot)
      // Heard before the items are judged: the kill may bring the level one of them needs.
      let bot = hearing.heard_since(bot:, began:)
      let bot =
        quests.sort_added(
          bot,
          frames: hearing.read_since(bot:, began: vacuumed),
        )
      let kills = hearing.kills_since(units: bot.units, creatures:, before:)
      let bot = counted(bot, level:, kills:)
      case bot_state.is_dead(bot:) {
        False -> Ok(bot)
        True ->
          died_hunting(
            bot,
            Blocked(bot:, reason: "the bot's unit died in the hunt"),
          )
      }
    }
    Error(halt) -> {
      let halt = hearing.heard_by_halt(halt:, began:)
      let halted = bot_state.halted_bot(halt)
      case bot_state.is_dead(bot: halted), halt {
        True, _ -> died_hunting(halted, halt)
        False, Stopped(stop: NoUnitStands(..), ..) ->
          Ok(hunt_ended(halted, NoPreyStands))
        False, Stopped(stop: stops.TooDear(..) as stop, ..) ->
          Ok(hunt_ended(halted, CouldNotFight(words: stops.describe(stop:))))
        False, Stopped(stop:, ..) ->
          case stops.sets_quest_aside(stop:) {
            None -> Error(halt)
            Some(_) -> Ok(hunt_failed(halted, stops.describe(stop:)))
          }
        False, Blocked(reason:, ..) -> Ok(hunt_failed(halted, reason))
      }
    }
  }
}

/// The route with the creatures of the units this hunt gave up a fight on left out of the
/// zone's hunts.
fn leaving_out(bot: Bot) -> Bot {
  let gave_up_on =
    set.to_list(bot.foes.gave_up_on)
    |> list.filter_map(dict.get(bot.units.creatures, _))
    |> set.from_list
  entering.leave_out(bot, creatures: gave_up_on, why: fight_plan.FightGivenUp)
}

/// The route's counts after a hunt that killed this many at the level.
fn counted(bot: Bot, level level: Int, kills kills: Int) -> Bot {
  use going <- entering.going_on(bot)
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
  use going <- entering.going_on(bot)
  Going(..going, hunt_over: Some(#(level, end)), failed_hunts: 0)
}

/// The route with one more hunt failed; at the limit its hunt at this level is ended.
fn hunt_failed(bot: Bot, words: String) -> Bot {
  let bot =
    entering.going_on(bot, fn(going) {
      Going(..going, failed_hunts: going.failed_hunts + 1)
    })
  case bot.going {
    Some(going) if going.failed_hunts >= failed_hunts_limit ->
      hunt_ended(bot, CouldNotFight(words:))
    _ -> bot
  }
}

/// The bot brought back from a death in a hunt: the third counted at one level ends that
/// level's hunt (`dying.answer_the_death` says which deaths count).
fn died_hunting(bot: Bot, halt: Halt) -> Result(Bot, Halt) {
  dying.answered_up_to_the_limit(
    bot:,
    died: Hunting(level: quest_plan.level(log: bot.log)),
    halt:,
    at_the_limit: fn(bot) { Ok(hunt_ended(bot, DiedTooOften)) },
  )
}

/// One move to a place in the next zone, its zone and terrain reported as after a projector's
/// move, and on with what is loaded for it.
fn walk(
  bot: Bot,
  place place: Point,
  onward onward: Onward,
) -> Result(Bot, Halt) {
  use bot <- result.try(moving.move(bot, to: place))
  game_client.report_zone(game: bot.game, old: bot.zone, new: onward.zone)
  moving.load_terrain(bot, zone: onward.zone)
  let refusals = entering.left_behind(bot)
  Ok(entering.arrived(
    hearing.heard_all(Bot(..bot, zone: onward.zone)),
    onward:,
    refusals:,
  ))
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
  let #(bot, peaceful) = fights.out_of_combat(bot, tries: fights.approach_tries)
  use <- bool.guard(
    when: !peaceful,
    return: Error(not_ridden(bot:, node_id:, why: "the fight does not end")),
  )
  // The transport is a cast, which the global cooldown of the last press holds (0x7fc,
  // result 14): a route rides straight after a kill, so the press's wait runs first.
  let press_ms =
    result.map(bot.plan, fn(plan) { plan.killer.wait_ms }) |> result.unwrap(0)
  bot.env.advance(int.max(press_ms, bot.held_ms))
  cast_ride(hearing.settle(Bot(..bot, held_ms: 0)), node_id:, onward:, tries:)
}

fn not_ridden(bot bot: Bot, node_id node_id: Int, why why: String) -> Halt {
  Stopped(bot:, stop: RideRefused(node_id:, why:))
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
  let refusals = entering.left_behind(bot)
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
  let bot = hearing.settle(Bot(..bot, cast_id: client_cast_id + 1))
  let reading = fn(bot: Bot) {
    bot_frames.cast_of(
      frames: hearing.read_since(bot:, began:),
      client_cast_id:,
    )
  }
  let bot = case reading(bot) {
    bot_frames.Running -> {
      bot.env.advance(cast_ms)
      let bot = hearing.settle(bot)
      case reading(bot) {
        bot_frames.Running -> {
          let held = hearing.read_since(bot:, began:)
          hearing.read_until(
            bot,
            what: "the end of the ride's cast",
            found: fn(frames) {
              bot_frames.cast_of(
                frames: list.append(held, frames),
                client_cast_id:,
              )
              != bot_frames.Running
            },
          )
        }
        _ -> bot
      }
    }
    _ -> bot
  }
  case reading(bot) {
    bot_frames.Arrived -> {
      let bot = hearing.heard_since(bot:, began:)
      use bot <- result.map(entering.entered_world(
        bot,
        zone: onward.zone,
        what: "the ride's end",
      ))
      entering.arrived(bot, onward:, refusals:)
    }
    bot_frames.Refused(result:) ->
      Error(not_ridden(
        bot: hearing.heard_since(bot:, began:),
        node_id:,
        why: "the server refused the cast with result "
          <> int.to_string(result)
          <> "; the bot read the node open, the distance kept, no fight and the fare held",
      ))
    bot_frames.Interrupted if tries > 1 ->
      ride(
        hearing.heard_since(bot:, began:),
        node_id:,
        onward:,
        tries: tries - 1,
      )
    bot_frames.Interrupted | bot_frames.Running ->
      Error(not_ridden(
        bot: hearing.heard_since(bot:, began:),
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
      step(bot, stops.name_of(action:), carry_out_or_set_aside(_, action:), go(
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
  let halted = bot_state.halted_bot(halt)
  use <- bool.lazy_guard(when: bot_state.is_dead(bot: halted), return: fn() {
    let quest = option.map(quest_plan.named(action:), fn(at) { at.0 })
    let died = OnStep(quest_id: quest)
    use bot <- result.map(dying.answer_the_death(bot: halted, died:, halt:))
    dying.given_up(bot, action:, died:)
  })
  let stop = case halt {
    Blocked(reason:, ..) ->
      StuckAfterTheLanding(step: stops.name_of(action:), reason:)
    Stopped(stop:, ..) -> stop
  }
  case stops.sets_quest_aside(stop:) {
    Some(kind) ->
      case quest_plan.passing(action:, kind:, reason: stops.describe(stop:)) {
        Some(pass) ->
          Ok(Bot(..halted, log: quest_plan.sent(log: halted.log, action: pass)))
        None -> Error(halt)
      }
    None -> Error(halt)
  }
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
  use bot <- result.try(entering.followed(bot))
  let bot = Bot(..working_on(bot, action:), asked: None)
  let bot = Bot(..bot, log: quest_plan.sent(log: bot.log, action:))
  let before = bot.log
  let began = list.length(bot.chunks)
  let carried = case action {
    quest_plan.AcceptByCall(quest_id:) -> quests.accept_by_call(bot:, quest_id:)
    quest_plan.Accept(quest_id:, givers:, mention:) ->
      quests.accept_from(bot:, givers:, quest_id:, mention:)
    quest_plan.Visit(place:, ..) ->
      moving.visit(bot:, place: game_client.point_of(place:))
    quest_plan.Talk(quest_id:, slot:, creatures:) ->
      quests.talk_for_objective(
        bot:,
        creatures:,
        quest_id:,
        objective_index: slot,
      )
    quest_plan.UseUnit(creature:, ..) -> quests.use_creature(bot:, creature:)
    quest_plan.Press(creature:, cast_ms:, ..) ->
      presses.press(bot:, ways: [quest_plan.Way(creature:, cast_ms:)])
    quest_plan.PressOneOf(ways:, ..) | quest_plan.PressElseSlay(ways:, ..) ->
      presses.press(bot:, ways:)
    quest_plan.UseTool(spell4_id:, creatures:, cast_ms:, limits:, wound:, ..) ->
      presses.use_tool(bot:, spell4_id:, creatures:, cast_ms:, limits:, wound:)
    quest_plan.UseToolAlone(spell4_id:, place:, cast_ms:, ..) ->
      presses.use_tool_alone(
        bot:,
        spell4_id:,
        place: game_client.point_of(place:),
        cast_ms:,
      )
    quest_plan.VisitZone(place:, world_zone_id:, ..) ->
      presses.visit_zone(
        bot:,
        place: game_client.point_of(place:),
        zone: world_zone_id,
      )
    quest_plan.Project(creature:, place:, cast_ms:, ..) ->
      presses.project(bot, creature:, landing: place, cast_ms:)
    quest_plan.Slay(creatures:, ..) ->
      fights.slay(bot:, creatures:, kills: 1, slaying: fight_plan.ForQuest)
      |> result.map(quests.looted(_, since: began))
    quest_plan.PassThrough(creature:, ..) ->
      quests.pass_through(bot:, creature:)
    quest_plan.DestroyTurret(creature:, kind:, ..) ->
      case bot.env.silence {
        silence.Final -> turrets.destroy_a_turret(bot, turret: creature, kind:)
        silence.Open(..) ->
          Error(Stopped(
            bot:,
            stop: TurretFlowNotOnARealClock(creature_id: creature),
          ))
      }
    quest_plan.Depart(terminal:, window_base:, ..) -> {
      use bot <- result.try(presses.depart(bot, terminal:, window_base:))
      case bot.env.sources.zone_family {
        Some(family) -> entering.entered_the_landing(bot, family:)
        None -> Ok(bot)
      }
    }
    quest_plan.TurnIn(quest_id:, receivers:) ->
      quests.turn_in(bot:, quest_id:, receivers:)
    quest_plan.AwaitUpdate(..) -> Ok(bot)
    quest_plan.Hold(quest_id:, event:, start:, ..) ->
      holdouts.hold(bot, quest_id:, event:, start:, lost: [])
    quest_plan.Pass(..) | quest_plan.Finished | quest_plan.Stop(..) ->
      Error(Blocked(
        bot:,
        reason: "an action that ends the plan was carried out",
      ))
  }
  {
    use bot <- result.try(
      result.map_error(carried, hearing.heard_by_halt(_, began:)),
    )
    waiting.judged(bot: hearing.heard_since(bot:, began:), action:, before:)
    |> result.map(hearing.mounted(_, since: began))
    |> result.map(stand_counted(_, action:))
  }
  |> result.map_error(waiting.naming_the_refusal(_, action:))
}

/// The bot after a press of a unit that counted: its stand kept for the quest and slot,
/// unless the server counts a stand again there (`Sources.reused`).
fn stand_counted(bot: Bot, action action: quest_plan.Action) -> Bot {
  case action, bot.working, bot.stand {
    quest_plan.Press(..), Some(at), Some(stand)
    | quest_plan.PressOneOf(..), Some(at), Some(stand)
    -> {
      use <- bool.guard(when: counts_a_unit_again(bot, at), return: bot)
      bot_state.with_slot(bot:, at: bot.working, change: fn(slot) {
        bot_state.Slot(..slot, counted: [stand, ..slot.counted])
      })
    }
    _, _, _ -> bot
  }
}

/// On a route, the bot with the units already used for the action's quest and slot as the
/// ones used up and the stands it counted at left out: an accept and a turn-in use none up,
/// and neither does a slot whose unit the server counts again (`Sources.reused`). A play of
/// the tutorial keeps the one set of used units it has, which its committed measure is of.
fn working_on(bot: Bot, action action: quest_plan.Action) -> Bot {
  use <- bool.guard(when: option.is_none(bot.going), return: bot)
  let working = quest_plan.named(action:)
  let once = case action {
    quest_plan.Accept(..)
    | quest_plan.AcceptByCall(..)
    | quest_plan.TurnIn(..)
    | quest_plan.Hold(..) -> None
    _ ->
      option.then(working, fn(at) {
        use <- bool.guard(when: counts_a_unit_again(bot, at), return: None)
        Some(at)
      })
  }
  // Nothing is ever used or counted under no slot, so `once` of none reads an empty record.
  let slot = bot_state.slot_of(bot:, at: once)
  let units = Units(..bot.units, spent: slot.used, done: slot.counted)
  Bot(..bot, working:, units:)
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

/// The path played to its end.
fn played(bot: Bot) -> Played {
  Played(
    frames: bot_state.frames_of(bot),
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
  hearing.took(
    bot: Bot(
      game:,
      env:,
      have:,
      chunks: [],
      units: bot_state.no_units(),
      at: game_client.placed_at(unit: own),
      zone: start_zone,
      clock: 100,
      map_ahead_ms: own.tail.server_time_estimate_start - env.now(),
      cast_id: 1,
      own: own.unit_id,
      max_health: entering.max_health_of(unit: own),
      plan: Error("no step has planned the fights"),
      held_ms: 0,
      log: quest_plan.with_level(
        log: quest_plan.hear(log: quest_plan.new(), frames: entry),
        level: bot_frames.level_in(frames: entry, own: own.unit_id, or: 1),
      )
        |> quest_plan.with_character(own:),
      landed: False,
      worlds: bot_frames.enter_worlds_in(entry),
      world: hearing.world_in(frames: entry),
      offer: None,
      deaths: dict.new(),
      going: None,
      planned_level: 1,
      stand: None,
      slots: dict.new(),
      waited: set.new(),
      working: None,
      asked: None,
      visiting_from: None,
      now_world: None,
      now_at: None,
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
      foes: fight_plan.no_foes(),
      passed_over: dict.new(),
      wearing: wearing.new(),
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
    Error(Blocked(bot: blocked, reason:)) ->
      case bot.landed {
        True ->
          Ok(played_at(
            bot: blocked,
            stop: StuckAfterTheLanding(step: name, reason:),
          ))
        False ->
          Error(Stuck(step: name, reason:, frames: bot_state.frames_of(blocked)))
      }
    Error(Stopped(bot: stopped, stop:)) -> Ok(played_at(bot: stopped, stop:))
  }
}

/// Stops the path when the entry gave what the caller did not expect: another quest than the
/// route's start, 
/// or a loadout with no ability to kill or none to interrupt with. A base the rows do not
/// hold is no stop but a failure of the run's rows. The bot keeps the plan the loadout gives.
fn preflight(bot: Bot, route_start route_start: Int) -> Result(Bot, Halt) {
  let entry = bot_state.frames_of(bot)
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
  let abilities = fights.bag_of(bot)
  let plan =
    fight_plan.plan(bag: fight_plan.planned(bag: abilities, rows:), rows:)
    |> result.map_error(fn(error) {
      "the entry's loadout gives no fight plan: " <> fight_plan.describe(error:)
    })
  Ok(Bot(..bot, plan:, planned_level: quest_plan.level(log: bot.log)))
}
