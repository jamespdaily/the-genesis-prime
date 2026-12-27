//// One bot's step: where it goes and when it attacks. A pure rule: the owner's unit tells it
//// what it sees of its owner and of the owner's target, and carries its effects out
//// (genesis_prime/unit/summon/summoned_unit). The distances are guesses after bezgelor; no
//// client row or code holds one.
////
//// ```
//// after each input of the owner, and at the bot's timer ─▶ Seen ─▶ step
////   ─▶ Ran | Placed | CastStarted | Struck | Swept | Ended | Shielded | Wait
//// ```
////
//// A cast's blows are due by time, not by timer: a step carries out every blow whose time has
//// passed, in order, also when it comes late, and asks for one `Wait`, to the earliest thing
//// still due.

import genesis_prime/data/table/id.{type Spell4EffectsId, type Spell4Id}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/shared/creature/creature_path.{type Path}
import genesis_prime/shared/spell/spell_plan.{
  type BotAttack, type BotBlow, type Heal,
}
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
  /// The cast `cast_id` at the creature `unit_id` of life `life`, started at `started_ms`,
  /// whose blows still to come are `left`: it is over at `ends_ms`, and the next may start
  /// at `next_at_ms`.
  Casting(
    cast_id: Int,
    unit_id: Int,
    life: Int,
    started_ms: Int,
    left: List(BotBlow),
    ends_ms: Int,
    next_at_ms: Int,
  )
}

/// The shield a shot still owes its bot's owner at `at_ms`, by the child spell and its heal
/// row. It does not depend on the shot's target or on the phase.
pub type Owed {
  Owed(at_ms: Int, spell4_id: Spell4Id, heal: Heal)
}

/// One bot: the path it was last sent on, the places its owner has been since, which it runs
/// (the owner's trail holds the ground under it, which a player's unit does not otherwise
/// know), its attack and the shields it still owes.
pub type Bot {
  Bot(path: Path, trail: List(Place), phase: Phase, owed: List(Owed))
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
  /// The open cast `cast_id` ends with no go to come: its channel is over, or its target is
  /// gone or another.
  Ended(cast_id: Int)
  /// The shot of the cast `cast_id` goes at the creature `unit_id` of life `life`: the
  /// creature is told the strike.
  Struck(cast_id: Int, unit_id: Int, life: Int)
  /// The pulse `phase` of the channel `cast_id` is due: the child spell `spell4_id` is cast
  /// on each creature of the area around the bot, and strikes its damage row.
  Swept(
    cast_id: Int,
    phase: Int,
    spell4_id: Spell4Id,
    damage_effect_id: Spell4EffectsId,
  )
  /// The child spell `spell4_id` restores the owner's shield by its row `heal`.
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
  Bot(
    path: creature_path.Standing(at: place),
    trail: [],
    phase: Idle(0),
    owed: [],
  )
}

/// One step of the bot, and what the owner's unit carries out for it. A bot attacks only
/// the creature its owner holds as target and that fights the owner already, and follows
/// its owner otherwise. The shields that are due are given whatever the bot does.
pub fn step(
  bot bot: Bot,
  attack attack: Option(BotAttack),
  seen seen: Seen,
) -> #(Bot, List(Effect)) {
  let bot = Bot(..bot, trail: kept_trail(bot:, seen:))
  let #(bot, effects, wake) = case attack, seen.target {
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
        reach: reach_of(attack:, hit_radius:),
      )
    Some(_), Ok(_) | Some(_), Error(Nil) | None, _ -> following(bot:, seen:)
  }
  let #(due, owed) =
    list.partition(bot.owed, fn(shield) { shield.at_ms <= seen.now_ms })
  let shields =
    list.map(due, fn(shield) { Shielded(shield.spell4_id, shield.heal) })
  let waits =
    list.map(owed, fn(shield) { shield.at_ms })
    |> list.append(option.values([wake]))
  let wait = case list.sort(waits, int.compare) {
    [earliest, ..] -> [Wait(int.max(0, earliest - seen.now_ms))]
    [] -> []
  }
  #(Bot(..bot, owed:), list.flatten([effects, shields, wait]))
}

/// How near the target's point a bot casts from. An area around the bot selects by the
/// point alone (`area.InsideRow`), so its reach adds no hit radius.
fn reach_of(attack attack: BotAttack, hit_radius hit_radius: Float) -> Float {
  let on_an_area =
    list.any(attack.blows, fn(blow) {
      case blow {
        spell_plan.AreaBlow(..) -> True
        spell_plan.Shot(..) | spell_plan.Shield(..) -> False
      }
    })
  case on_an_area {
    True -> attack.range
    False -> attack.range +. hit_radius
  }
}

/// The bot placed beside its owner, who stands at `owner`: a cast it holds open ends, so
/// that no blow lands around the new place.
pub fn beside(bot bot: Bot, owner owner: Place) -> #(Bot, List(Effect)) {
  let #(bot, ended) = dropped_cast(bot:)
  #(
    Bot(..bot, path: creature_path.Standing(at: owner), trail: []),
    list.append(ended, [Placed(owner)]),
  )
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
        False -> latest(list.append(bot.trail, [seen.owner]))
      }
    Error(Nil) -> [seen.owner]
  }
}

/// The last `trail_most` places of a trail.
fn latest(trail: List(Place)) -> List(Place) {
  list.drop(trail, list.length(trail) - trail_most)
}

/// A bot with nothing to attack: a cast at a target that is gone does not go, and the bot
/// runs after its owner along the owner's trail, which holds the ground under it. The last
/// value of this and the next steps is the time the bot is to wake at, when it has one.
fn following(
  bot bot: Bot,
  seen seen: Seen,
) -> #(Bot, List(Effect), Option(Int)) {
  let #(bot, ended) = dropped_cast(bot:)
  let #(bot, moved, wake) = followed(bot:, seen:)
  #(bot, list.append(ended, moved), wake)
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

/// The run after the owner. A bot that cannot run keeps the way it had still to go.
fn followed(
  bot bot: Bot,
  seen seen: Seen,
) -> #(Bot, List(Effect), Option(Int)) {
  let here = creature_path.place_at(bot.path, seen.now_ms)
  let behind = creature_path.distance(from: here, to: seen.owner)
  let headed =
    creature_path.distance(from: creature_path.end(bot.path), to: seen.owner)
  case behind >. jump_beyond, behind >. follow_beyond {
    True, _ -> {
      let #(bot, effects) = beside(bot:, owner: seen.owner)
      #(bot, effects, None)
    }
    False, False -> #(bot, [], arrival(bot:, now_ms: seen.now_ms))
    // The path it runs already ends near its owner.
    False, True if headed <=. follow_beyond -> #(
      bot,
      [],
      arrival(bot:, now_ms: seen.now_ms),
    )
    False, True -> {
      let ahead = case creature_path.rest_of(bot.path, seen.now_ms) {
        creature_path.Running(via:, to:, ..) -> list.append(via, [to])
        creature_path.Standing(..)
        | creature_path.Timed(..)
        | creature_path.Routed(..) -> []
      }
      let way = list.append(ahead, bot.trail)
      let #(via, to) = cut_short(first: here, rest: way, by: stop_short)
      let #(sent, effects, wake) = run(bot:, from: here, via:, to:, seen:)
      let trail = case sent.path {
        creature_path.Standing(..) -> latest(way)
        creature_path.Running(..)
        | creature_path.Timed(..)
        | creature_path.Routed(..) -> []
      }
      #(Bot(..sent, trail:), effects, wake)
    }
  }
}

/// When a bot that is still running reaches its path's end.
fn arrival(bot bot: Bot, now_ms now_ms: Int) -> Option(Int) {
  let arrives_ms = creature_path.arrives_ms(bot.path, now_ms)
  case now_ms < arrives_ms {
    True -> Some(arrives_ms)
    False -> None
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
) -> #(Bot, List(Effect), Option(Int)) {
  let now_ms = seen.now_ms
  case bot.phase {
    Casting(unit_id: at, life: at_life, ..)
      if at == unit_id && at_life == life
    -> landed(bot:, now_ms:)
    Casting(..) -> {
      let #(bot, ended) = dropped_cast(bot:)
      let #(bot, effects, wake) =
        attacking(bot:, attack:, seen:, unit_id:, life:, place:, reach:)
      #(bot, list.append(ended, effects), wake)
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
            True -> #(bot, [], Some(arrives_ms))
            False -> run(bot:, from: here, via: [], to:, seen:)
          }
        }
        False -> {
          let #(bot, stopped) = stopped(bot:, here:, now_ms:)
          case now_ms >= next_at_ms {
            False -> #(bot, stopped, Some(next_at_ms))
            True -> {
              let phase =
                Casting(
                  cast_id: seen.cast_id,
                  unit_id:,
                  life:,
                  started_ms: now_ms,
                  left: attack.blows,
                  ends_ms: now_ms + attack.cast_ms,
                  next_at_ms: now_ms + attack.period_ms,
                )
              let started = CastStarted(cast_id: seen.cast_id, unit_id:)
              let #(bot, due, wake) = landed(bot: Bot(..bot, phase:), now_ms:)
              #(bot, list.flatten([stopped, [started], due]), wake)
            }
          }
        }
      }
    }
  }
}

/// The open cast's blows that are due by `now_ms`, in order. A shot's go closes the cast and
/// puts its shields in `owed`; a channel's cast is over at its end.
fn landed(
  bot bot: Bot,
  now_ms now_ms: Int,
) -> #(Bot, List(Effect), Option(Int)) {
  case bot.phase {
    Idle(..) -> #(bot, [], None)
    Casting(
      cast_id:,
      unit_id:,
      life:,
      started_ms:,
      left:,
      ends_ms:,
      next_at_ms:,
    ) -> {
      let #(due, left) =
        list.split_while(left, fn(blow) { started_ms + blow.at_ms <= now_ms })
      let effects =
        list.filter_map(due, fn(blow) {
          case blow {
            spell_plan.Shot(..) -> Ok(Struck(cast_id:, unit_id:, life:))
            spell_plan.AreaBlow(phase:, spell4_id:, damage_effect_id:, ..) ->
              Ok(Swept(cast_id:, phase:, spell4_id:, damage_effect_id:))
            spell_plan.Shield(..) -> Error(Nil)
          }
        })
      let shot =
        list.any(due, fn(blow) {
          case blow {
            spell_plan.Shot(..) -> True
            spell_plan.AreaBlow(..) | spell_plan.Shield(..) -> False
          }
        })
      let over = Bot(..bot, phase: Idle(next_at_ms))
      case shot, left {
        True, _ -> {
          let owed =
            list.filter_map(list.append(due, left), fn(blow) {
              case blow {
                spell_plan.Shield(at_ms:, spell4_id:, heal:) ->
                  Ok(Owed(at_ms: started_ms + at_ms, spell4_id:, heal:))
                spell_plan.Shot(..) | spell_plan.AreaBlow(..) -> Error(Nil)
              }
            })
          #(
            Bot(..over, owed: list.append(bot.owed, owed)),
            effects,
            Some(next_at_ms),
          )
        }
        False, [] if now_ms >= ends_ms -> #(
          over,
          list.append(effects, [Ended(cast_id:)]),
          Some(next_at_ms),
        )
        False, _ -> {
          let wake = case left {
            [blow, ..] -> started_ms + blow.at_ms
            [] -> ends_ms
          }
          let phase =
            Casting(
              cast_id:,
              unit_id:,
              life:,
              started_ms:,
              left:,
              ends_ms:,
              next_at_ms:,
            )
          #(Bot(..bot, phase:), effects, Some(wake))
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
) -> #(Bot, List(Effect), Option(Int)) {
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
    creature_path.Standing(..) -> {
      let #(bot, stopped) = stopped(bot:, here: from, now_ms: seen.now_ms)
      #(bot, stopped, None)
    }
    creature_path.Running(..)
    | creature_path.Timed(..)
    | creature_path.Routed(..) -> #(
      Bot(..bot, path:),
      [Ran(path)],
      Some(creature_path.arrives_ms(path, seen.now_ms)),
    )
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
