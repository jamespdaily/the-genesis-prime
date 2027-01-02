//// What the quest bot keeps between steps: the bot, what it heard of the units, where its route
//// stands, and the halt that carries the bot out of a step that cannot go on.

import bots/fight_plan
import bots/game_client.{type Game}
import bots/quest_bot
import bots/quest_plan
import bots/route_bot/stops.{type Killer, type Stop}
import bots/route_bot/wearing
import bots/silence.{type Silence}
import bots/soldier_hold
import bots/telegraph_step
import genesis_prime/data/message/client_control_granted
import genesis_prime/data/message/resurrection_window.{type ResurrectionWindow}
import genesis_prime/data/table/id.{type PathSoldierEventId}
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/dict.{type Dict}
import gleam/list
import gleam/option.{type Option}
import gleam/result
import gleam/set.{type Set}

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
    /// Called with what the bot tells of its fights.
    told: fn(Told) -> Nil,
  )
}

/// What the bot tells of its fights, for the report of a run.
pub type Told {
  /// Its unit died doing this, at this level, struck by units of these creatures.
  Fell(died: Died, level: Int, strikers: List(Int))
  /// It leaves the creature out of a slay.
  LeftAlone(creature_id: Int, why: fight_plan.LeftOut)
  /// What came of one warned strike of the spell, or of a spell that gave no warning.
  Telegraph(spell4_id: Int, came: telegraph_step.Came)
  /// It fought this long, and its casts and the casts on it did this damage.
  Fought(ms: Int, dealt: Int, taken: Int)
  /// It passes over a unit of this creature as too dear at this level.
  PassedOver(creature_id: Int, level: Int)
  /// It put the item on, or the server refused to with this code.
  Equipped(item2_id: Int, refused: Option(Int))
  /// The server accepted its save of this level's bar with these tiers and AMPs.
  KitSaved(level: Int, kit: fight_plan.Kit)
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
    /// The damage a second the bot does (`fight_plan.damage_a_second`), which its prey is
    /// chosen by.
    damage_a_second: Int,
  )
}

/// Whether a move starts the route's next leg or goes on with the one it is in.
pub type LegChange {
  NewLeg
  SameLeg
}

/// The zone a route moves on to, and what is loaded for it.
pub type Onward {
  Onward(
    leg: LegChange,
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
/// the bot in its zone's quests. It is given where in that World the move put the bot.
pub type Route {
  Route(
    turn: fn(Standing) -> Turn,
    moved: fn(Int, Point) -> Option(Onward),
    left: fn(
      Result(quest_plan.Refusals, quest_plan.Reason),
      List(quest_plan.Aside),
    ) -> Nil,
  )
}

/// Why a step cannot go on, with the bot as it stood, holding every frame the step read: it
/// is stuck for a reason that names no evidence (a failure of the run before the landing),
/// or it reached a stop the script's limits name. Past the landing, a halt that names its
/// quest sets that quest aside and the run goes on from the bot; any other halt ends the
/// run.
pub type Halt {
  Blocked(bot: Bot, reason: String)
  Stopped(bot: Bot, stop: Stop)
}

/// A position as the client reports it: x, y, z.
pub type Point =
  #(Float, Float, Float)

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
    /// The Creature2DisplayInfo each creature's 0x262 gave it, whose hit radius is its body.
    displays: Dict(Int, Int),
    /// The units that hold a tool the bot pressed on them, each with the tool's Spell4, until
    /// the client holds the unit no more: the server keeps the tool on a unit that long, and
    /// refuses it a second time where the spell's prerequisite asks.
    holding_tool: Set(#(Int, Int)),
    /// The stands the goal in hand has counted at (`Slot.counted`): the bot looks for no unit
    /// there.
    done: List(Point),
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
    displays: dict.new(),
    holding_tool: set.new(),
    done: [],
  )
}

/// What the bot keeps for one slot of one quest.
pub type Slot {
  Slot(
    /// The units used up for the slot: a unit used for one objective still counts for
    /// another, and still takes a turn-in.
    used: Set(Int),
    /// The stands where a press counted, for a slot whose server counts a stand once: a body
    /// that respawns there counts nothing, under whatever unit id.
    counted: List(Point),
    /// How many tries in a row a wounded press lost (`presses.use_tool`).
    lost: Int,
  )
}

/// What is kept for the slot `at` of `Bot.slots`: nothing used, counted or lost when the bot
/// holds no record of it.
pub fn slot_of(bot bot: Bot, at at: Option(#(Int, Option(Int)))) -> Slot {
  dict.get(bot.slots, at)
  |> result.unwrap(Slot(used: set.new(), counted: [], lost: 0))
}

/// The bot with the record of the slot `at` changed by `change`.
pub fn with_slot(
  bot bot: Bot,
  at at: Option(#(Int, Option(Int))),
  change change: fn(Slot) -> Slot,
) -> Bot {
  Bot(..bot, slots: dict.insert(bot.slots, at, change(slot_of(bot:, at:))))
}

/// Everything the bot keeps between steps. Only `tutorial_bot.at_the_entry` builds one; the
/// other modules of the bot change the one they are handed by a record update.
pub type Bot {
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
    /// given plus the death in hand. A hunt's death that left a killer out is not counted.
    deaths: Dict(Died, Int),
    /// The route the bot goes by, none for a play of the tutorial or of one quest.
    going: Option(Going),
    /// The level the fight plan was last made at.
    planned_level: Int,
    /// Where the unit of the last activate press stood, none before one.
    stand: Option(Point),
    /// The record of each slot of each quest, by what `working` was: none is a play that
    /// names no slot.
    slots: Dict(Option(#(Int, Option(Int))), Slot),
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
    /// The position of the last 0xAD read, none when none was: it tells a capital's rooms
    /// from its open ground, which are one World.
    now_at: Option(#(Float, Float, Float)),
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
    /// The tiers and AMPs the server last told action set 0 holds (`hearing.held_kit`).
    held_kit: fight_plan.Kit,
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
    /// What the bot heard of its fights: who strikes it, what it gave up and what it may not
    /// press.
    foes: fight_plan.Foes,
    /// The units it passed over as too dear, until it judges them again.
    passed_over: Dict(Int, Passed),
    /// The items it holds and those that wait to be put on.
    wearing: wearing.Wearing,
  )
}

/// Where a unit was judged too dear: the bot's level then and the place it stood at.
pub type Passed {
  Passed(level: Int, from: Point)
}

/// A saved bar and the level its open slots were filled at.
pub type Barred {
  Barred(level: Int, abilities: List(fight_plan.Slotted))
}

/// What a bot's deaths are counted by: the quest of the step it died in (none for a step that
/// names no quest), or the level it was hunting at.
pub type Died {
  OnStep(quest_id: Option(Int))
  Hunting(level: Int)
  /// At the exit of a start zone.
  AtExit
}

/// What the bot goes on reading of the frames it dropped: the messages its loadout is read
/// from, each unit's creation and its newest moves, and who last struck the bot.
pub type Kept {
  Kept(
    loadout: List(Frame),
    moves: Dict(Int, #(Frame, List(Frame))),
    killer: Option(Killer),
  )
}

/// Where a route stands: the zones moved on to, the kills made in this one and at one level,
/// the level and reason a hunt ended, the hunts that failed running, the creatures this zone's
/// hunts leave out, whether this zone's exit was tried, the quests completed before the route
/// and the quests abandoned.
pub type Going {
  Going(
    route: Route,
    leg: Int,
    kills_in_leg: Int,
    level_kills: #(Int, Int),
    hunt_over: Option(#(Int, HuntEnd)),
    failed_hunts: Int,
    /// A hunt gave up a fight on a unit of each, or one killed the bot in a hunt of it, so no
    /// later hunt of the zone picks one.
    left_out_of_hunts: Set(Int),
    /// The creatures of the hunt under way, or of the last one.
    prey: Set(Int),
    exit_tried: Bool,
    completed_before: Int,
    abandoned: Set(Int),
    /// The warnings of the casts that strike an area.
    telegraphs: telegraph_step.Telegraphs,
    /// When it took its last step out of a shape, by `Env.now`.
    stepped_ms: Int,
  )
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

/// The bot the halt carries.
pub fn halted_bot(halt: Halt) -> Bot {
  case halt {
    Blocked(bot:, ..) | Stopped(bot:, ..) -> bot
  }
}

/// The halt with the bot it carries changed.
pub fn in_halt(halt halt: Halt, change change: fn(Bot) -> Bot) -> Halt {
  case halt {
    Blocked(bot:, reason:) -> Blocked(bot: change(bot), reason:)
    Stopped(bot:, stop:) -> Stopped(bot: change(bot), stop:)
  }
}

/// Every frame the server wrote to the bot, in order.
pub fn frames_of(bot: Bot) -> List(Frame) {
  list.flatten(list.reverse(bot.chunks))
}

/// Whether the server marked the bot's own unit dead (0x88c).
pub fn is_dead(bot bot: Bot) -> Bool {
  set.contains(bot.units.dead, bot.own)
}
