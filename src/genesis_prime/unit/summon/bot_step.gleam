//// One bot's step: where it goes and when it attacks. A pure rule: the owner's unit tells it
//// what it sees of its owner and of the owner's target, and carries its effects out
//// (genesis_prime/unit/summon/summoned_unit). The distances are guesses after bezgelor; no
//// client row or code holds one.
////
//// ```
//// after each input of the owner, and at the bot's timer ─▶ Seen ─▶ step ─▶ Ran | Placed | CastStarted | Struck | Wait
//// ```

import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/shared/creature/creature_path.{type Path}
import genesis_prime/shared/spell/spell_plan.{type BotAttack}
import gleam/option.{type Option}

/// The unit the owner holds as its target, as far as a bot reads it.
pub type Target {
  /// A creature of the life `life`. `fighting` is True when it fights the owner already
  /// (`player_life.fighters`).
  Creature(
    unit_id: Int,
    life: Int,
    place: Place,
    hit_radius: Float,
    alive: Bool,
    fighting: Bool,
  )
  /// Any other unit, a player's among them, which a bot never attacks.
  NotACreature(unit_id: Int)
}

/// What a bot sees at one step: its owner's place and speed, the owner's target, the id its
/// next cast takes and the time on the monotonic clock in milliseconds.
pub type Seen {
  Seen(
    owner: Place,
    speed: Float,
    target: Result(Target, Nil),
    cast_id: Int,
    now_ms: Int,
  )
}

/// Where a bot's attack is.
pub type Phase {
  /// No cast is open: the next may start at `next_at_ms`.
  Idle(next_at_ms: Int)
  /// The cast `cast_id` at the creature `unit_id` of life `life` goes at `ends_ms`, and the
  /// next may start at `next_at_ms`.
  Casting(cast_id: Int, unit_id: Int, life: Int, ends_ms: Int, next_at_ms: Int)
}

/// One bot: the path it was last sent on, the places its owner has been since, which it runs
/// (the owner's trail holds the ground under it, which a player's unit does not otherwise
/// know), and its attack.
pub type Bot {
  Bot(path: Path, trail: List(Place), phase: Phase)
}

/// What the owner's unit carries out for one bot, in order.
pub type Effect {
  /// The bot runs `path`: its viewers are told.
  Ran(path: Path)
  /// The bot stands at `place` at once: its viewers are told.
  Placed(place: Place)
  /// The bot starts the cast `cast_id` at the unit `unit_id`: its viewers and the owner are
  /// told.
  CastStarted(cast_id: Int, unit_id: Int)
  /// The cast `cast_id` goes at the creature `unit_id` of life `life`: the creature is told
  /// the strike.
  Struck(cast_id: Int, unit_id: Int, life: Int)
  /// The bot's timer is set `after_ms` from now.
  Wait(after_ms: Int)
}

/// A bot that stands at `place` with no cast open.
pub fn new(place place: Place) -> Bot {
  Bot(path: creature_path.Standing(at: place), trail: [], phase: Idle(0))
}

/// One step of the bot, and what the owner's unit carries out for it.
pub fn step(
  bot bot: Bot,
  attack _attack: Option(BotAttack),
  seen _seen: Seen,
) -> #(Bot, List(Effect)) {
  #(bot, [])
}

/// The bot placed beside its owner, who stands at `owner`.
pub fn beside(bot bot: Bot, owner _owner: Place) -> #(Bot, List(Effect)) {
  #(bot, [])
}
