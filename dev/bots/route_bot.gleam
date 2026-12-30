//// The route bot's rule: what a new character does next on its way to level 50, and the
//// legs it goes by.

import bots/tutorial_bot.{type HuntEnd}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/creature/spawn.{type WorldSpawns}
import gleam/option.{type Option, None}

/// The level a route ends at (GameFormula 145's first value).
pub const top_level = 50

pub type Side {
  Exile
  Dominion
}

/// One zone for one side: its entry level is the level the bot needs to go there.
pub type Leg {
  Leg(
    side: Side,
    zone: Int,
    name: String,
    world: Int,
    level: Int,
    node: Option(Int),
    fare: Int,
  )
}

/// What bounds a run: `one_leg` plays a prepared character through one leg alone.
pub type Limits {
  Limits(quests: Option(Int), minutes: Int, one_leg: Bool, grant_fare: Bool)
}

/// What the rule reads between two actions. `onward` is the next leg of the route, none at
/// the last.
pub type Facts {
  Facts(
    level: Int,
    credits: Int,
    has_quest: Bool,
    has_prey: Bool,
    kills_in_leg: Int,
    kills_at_level: Int,
    hunt_over: Option(HuntEnd),
    quests_ended: Int,
    elapsed_ms: Int,
    leg: Leg,
    onward: Option(Leg),
  )
}

pub type Order {
  Quest
  Hunt
  Travel(to: Leg, grant: Int)
  Stop(reason: Reason)
}

pub type Reason {
  Reached
  QuestBound(quests: Int)
  MinuteBound(minutes: Int)
  LegDone(next_level: Int)
  FareShort(fare: Int, credits: Int, kills: Int)
  LevelShort(why: NoHunt)
}

/// Why no hunt is left.
pub type NoHunt {
  NoPrey
  KillBound(kills: Int)
  HuntOver(end: HuntEnd)
}

/// The legs a side's route goes through, in order, after its start zone.
pub fn legs(side _side: Side) -> List(Leg) {
  []
}

/// The legs that are played only alone.
pub fn lone_legs(side _side: Side) -> List(Leg) {
  []
}

/// The start zones' legs.
pub fn start_legs(side _side: Side) -> List(Leg) {
  []
}

/// The leg of the route after this one.
pub fn onward(leg _leg: Leg) -> Option(Leg) {
  None
}

/// What the bot does next: the first matching row of the rule.
pub fn next(facts _facts: Facts, limits _limits: Limits) -> Order {
  Stop(Reached)
}

/// The quests a prepared leg marks done: the prerequisites, at any depth, of the quests of
/// `zones` that are offered to a player of the side, that are not in `zones` themselves.
pub fn marked_done(
  tables _tables: table_store.Tables,
  zones _zones: List(Int),
  side _side: Side,
) -> List(Int) {
  []
}

/// The creatures a hunt may kill.
pub fn prey(
  spawns _spawns: WorldSpawns,
  tables _tables: table_store.Tables,
  faction_id _faction_id: Int,
  level _level: Int,
) -> List(Int) {
  []
}
