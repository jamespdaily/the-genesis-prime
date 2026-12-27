//// One bot's step: where it goes and when it attacks. A pure rule: the owner's unit tells it
//// what it sees of its owner and of the owner's target, and carries its effects out
//// (genesis_prime/unit/summon/summoned_unit). The distances are guesses after bezgelor; no
//// client row or code holds one.
////
//// ```
//// after each input of the owner, and at the bot's timer ─▶ Seen ─▶ step ─▶ Ran | Placed | CastStarted | Struck | Wait
//// ```

import genesis_prime/data/table/id.{type Spell4EffectsId, type Spell4Id}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/shared/creature/creature_path.{type Path}
import genesis_prime/shared/spell/spell_plan.{type BotAttack, type Heal}
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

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
  /// The open cast `cast_id` ends with no go to come.
  Ended(cast_id: Int)
  /// The cast `cast_id` goes at the creature `unit_id` of life `life`: the creature is told
  /// the strike.
  Struck(cast_id: Int, unit_id: Int, life: Int)
  /// A pulse of a channel's area blow is due. Not emitted yet.
  Swept(
    cast_id: Int,
    phase: Int,
    spell4_id: Spell4Id,
    damage_effect_id: Spell4EffectsId,
  )
  /// The owner's shield is due. Not emitted yet.
  Shielded(spell4_id: Spell4Id, heal: Heal)
  /// The bot's timer is set `after_ms` from now.
  Wait(after_ms: Int)
}

/// A bot follows an owner further off than this, in metres. This and the next three are
/// guesses after bezgelor: no client row or code holds one.
const follow_beyond = 5.0

/// How far short of its owner a following bot stops.
const stop_short = 2.5

/// A bot further behind than this is placed beside its owner.
const jump_beyond = 40.0

/// The owner's trail keeps a place once it is this far from the last one kept.
const trail_spacing = 1.0

/// The most places of the trail kept, the latest ones.
const trail_most = 100

/// How far inside its attack's range a closing bot aims, in metres, so that rounding does
/// not leave it outside the range of a target of hit radius 0: the server's own choice.
const inside_range = 0.1

/// A bot that stands at `place` with no cast open.
pub fn new(place place: Place) -> Bot {
  Bot(path: creature_path.Standing(at: place), trail: [], phase: Idle(0))
}

/// One step of the bot, and what the owner's unit carries out for it. A bot attacks only
/// the creature its owner holds as target and that fights the owner already, and follows
/// its owner otherwise.
pub fn step(
  bot bot: Bot,
  attack attack: Option(BotAttack),
  seen seen: Seen,
) -> #(Bot, List(Effect)) {
  let bot = Bot(..bot, trail: kept_trail(bot:, seen:))
  case attack, seen.target {
    Some(attack),
      Ok(Creature(
        unit_id:,
        life:,
        place:,
        hit_radius:,
        alive: True,
        fighting: True,
      ))
    ->
      attacking(
        bot:,
        attack:,
        seen:,
        unit_id:,
        life:,
        place:,
        reach: attack.range +. hit_radius,
      )
    Some(_), Ok(_) | Some(_), Error(Nil) | None, _ -> following(bot:, seen:)
  }
}

/// The bot placed beside its owner, who stands at `owner`.
pub fn beside(bot bot: Bot, owner owner: Place) -> #(Bot, List(Effect)) {
  #(Bot(..bot, path: creature_path.Standing(at: owner), trail: []), [
    Placed(owner),
  ])
}

/// The trail with where the owner stands now. An owner near the bot needs no trail but the
/// place it stands at.
fn kept_trail(bot bot: Bot, seen seen: Seen) -> List(Place) {
  let here = creature_path.place_at(bot.path, seen.now_ms)
  use <- bool.guard(
    when: creature_path.distance(from: here, to: seen.owner) <=. follow_beyond,
    return: [seen.owner],
  )
  case list.last(bot.trail) {
    Ok(last) ->
      case creature_path.distance(from: last, to: seen.owner) <. trail_spacing {
        True -> bot.trail
        False ->
          list.append(bot.trail, [seen.owner])
          |> list.reverse
          |> list.take(trail_most)
          |> list.reverse
      }
    Error(Nil) -> [seen.owner]
  }
}

/// A bot with nothing to attack: a cast at a target that is gone does not go, and the bot
/// runs after its owner along the owner's trail, which holds the ground under it.
fn following(bot bot: Bot, seen seen: Seen) -> #(Bot, List(Effect)) {
  let #(bot, cancelled) = dropped_cast(bot:)
  let #(bot, moved) = followed(bot:, seen:)
  #(bot, list.append(cancelled, moved))
}

/// The bot with no cast open: one it holds is dropped.
fn dropped_cast(bot bot: Bot) -> #(Bot, List(Effect)) {
  case bot.phase {
    Casting(cast_id:, next_at_ms:, ..) -> #(
      Bot(..bot, phase: Idle(next_at_ms)),
      [Ended(cast_id:)],
    )
    Idle(..) -> #(bot, [])
  }
}

/// The run after the owner.
fn followed(bot bot: Bot, seen seen: Seen) -> #(Bot, List(Effect)) {
  let here = creature_path.place_at(bot.path, seen.now_ms)
  let behind = creature_path.distance(from: here, to: seen.owner)
  let headed =
    creature_path.distance(from: creature_path.end(bot.path), to: seen.owner)
  case behind >. jump_beyond, behind >. follow_beyond {
    True, _ -> beside(bot:, owner: seen.owner)
    False, False -> #(bot, [])
    // The path it runs already ends near its owner.
    False, True if headed <=. follow_beyond -> #(bot, [])
    False, True -> {
      let ahead = case creature_path.rest_of(bot.path, seen.now_ms) {
        creature_path.Running(via:, to:, ..) -> list.append(via, [to])
        creature_path.Standing(..)
        | creature_path.Timed(..)
        | creature_path.Routed(..) -> []
      }
      let #(via, to) =
        cut_short(
          first: here,
          rest: list.append(ahead, bot.trail),
          by: stop_short,
        )
      run(bot: Bot(..bot, trail: []), from: here, via:, to:, seen:)
    }
  }
}

/// The bot's step at a creature that fights its owner: it closes in while the creature is
/// out of reach, and else stands and casts at its attack's period.
fn attacking(
  bot bot: Bot,
  attack attack: BotAttack,
  seen seen: Seen,
  unit_id unit_id: Int,
  life life: Int,
  place place: Place,
  reach reach: Float,
) -> #(Bot, List(Effect)) {
  let now_ms = seen.now_ms
  case bot.phase {
    Casting(cast_id:, unit_id: at, life: at_life, ends_ms:, next_at_ms:)
      if at == unit_id && at_life == life
    ->
      case now_ms >= ends_ms {
        True -> #(Bot(..bot, phase: Idle(next_at_ms)), [
          Struck(cast_id:, unit_id:, life:),
          Wait(int.max(0, next_at_ms - now_ms)),
        ])
        False -> #(bot, [Wait(ends_ms - now_ms)])
      }
    Casting(..) -> {
      let #(bot, cancelled) = dropped_cast(bot:)
      let #(bot, effects) =
        attacking(bot:, attack:, seen:, unit_id:, life:, place:, reach:)
      #(bot, list.append(cancelled, effects))
    }
    Idle(next_at_ms:) -> {
      let here = creature_path.place_at(bot.path, now_ms)
      let distance = creature_path.distance(from: here, to: place)
      case distance >. reach {
        // Straight to it, which can cut through a hill: a stated gap.
        True -> {
          let fraction =
            { distance -. { attack.range -. inside_range } } /. distance
          let to = creature_path.along(from: here, to: place, fraction:)
          let heading =
            creature_path.distance(from: creature_path.end(bot.path), to: place)
          let arrives_ms = creature_path.arrives_ms(bot.path, now_ms)
          case heading <=. reach && now_ms < arrives_ms {
            True -> #(bot, [Wait(arrives_ms - now_ms)])
            False -> run(bot:, from: here, via: [], to:, seen:)
          }
        }
        False -> {
          let #(bot, stopped) = stopped(bot:, here:, now_ms:)
          case now_ms >= next_at_ms {
            False -> #(bot, list.append(stopped, [Wait(next_at_ms - now_ms)]))
            True -> #(
              Bot(
                ..bot,
                phase: Casting(
                  cast_id: seen.cast_id,
                  unit_id:,
                  life:,
                  ends_ms: now_ms + attack.cast_ms,
                  next_at_ms: now_ms + attack.period_ms,
                ),
              ),
              list.append(stopped, [
                CastStarted(cast_id: seen.cast_id, unit_id:),
                Wait(attack.cast_ms),
              ]),
            )
          }
        }
      }
    }
  }
}

/// A running bot stopped where it is; a standing one as it is.
fn stopped(
  bot bot: Bot,
  here here: Place,
  now_ms now_ms: Int,
) -> #(Bot, List(Effect)) {
  case now_ms < creature_path.arrives_ms(bot.path, now_ms) {
    True -> #(Bot(..bot, path: creature_path.Standing(at: here)), [Placed(here)])
    False -> #(bot, [])
  }
}

/// The bot sent along the path, and woken when it has run it. A bot that does not run at
/// its owner's speed (`creature_path.runs`) is stopped where it is and not woken: nothing
/// changes for it until the owner's next input, which steps it again.
fn run(
  bot bot: Bot,
  from from: Place,
  via via: List(Place),
  to to: Place,
  seen seen: Seen,
) -> #(Bot, List(Effect)) {
  let path = case
    creature_path.through(
      from:,
      via:,
      to:,
      speed: seen.speed,
      now_ms: seen.now_ms,
    )
  {
    Ok(path) -> path
    // More places than a kind 4 holds, which the trail's cap stays under: straight there.
    Error(creature_path.TooManyPoints(..)) ->
      creature_path.straight(from:, to:, speed: seen.speed, now_ms: seen.now_ms)
  }
  case path {
    creature_path.Standing(..) -> stopped(bot:, here: from, now_ms: seen.now_ms)
    creature_path.Running(..)
    | creature_path.Timed(..)
    | creature_path.Routed(..) -> #(Bot(..bot, path:), [
      Ran(path),
      Wait(creature_path.arrives_ms(path, seen.now_ms) - seen.now_ms),
    ])
  }
}

/// The places between `first` and the end of the way from it through `rest`, and that end:
/// the way's own point `by` metres short of its last.
fn cut_short(
  first first: Place,
  rest rest: List(Place),
  by by: Float,
) -> #(List(Place), Place) {
  cut_back(backwards: list.reverse(rest), first:, by:)
}

fn cut_back(
  backwards backwards: List(Place),
  first first: Place,
  by by: Float,
) -> #(List(Place), Place) {
  case backwards {
    [] -> #([], first)
    [last, ..before] -> {
      let previous = list.first(before) |> result.unwrap(first)
      let leg = creature_path.distance(from: previous, to: last)
      case leg >. by {
        True -> #(
          list.reverse(before),
          creature_path.along(
            from: previous,
            to: last,
            fraction: { leg -. by } /. leg,
          ),
        )
        False -> cut_back(backwards: before, first:, by: by -. leg)
      }
    }
  }
}
