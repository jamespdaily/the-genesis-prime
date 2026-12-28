//// One bot's step: where it goes and when it attacks. A pure rule: the owner's unit tells it
//// what it sees of its owner and of the creature picked for it, and carries its effects out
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
import genesis_prime/shared/combat/area
import genesis_prime/shared/creature/creature_path.{type Path}
import genesis_prime/shared/spell/spell_plan.{type BotAttack, type BotShield}
import gleam/bool
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// The creature a bot is to attack.
pub type Target {
  Target(unit_id: Int, life: Int, place: Place, hit_radius: Float)
}

/// What a bot sees at one step: its owner's place and speed, the creature picked for it, the
/// spot it holds, the id its next cast takes and the time on the monotonic clock in
/// milliseconds.
pub type Seen {
  Seen(
    owner: Place,
    speed: Float,
    target: Option(Target),
    spot: Option(Place),
    cast_id: Int,
    now_ms: Int,
  )
}

/// Where a bot's attack is.
pub type Phase {
  /// No cast is open: the next may start at `next_at_ms`.
  Idle(next_at_ms: Int)
  /// The cast `cast_id` at the creature `unit_id` of life `life`, whose pulses still to come
  /// are `left`, each its number and time: it is over at `ends_ms`, and the next may start at
  /// `next_at_ms`.
  Casting(
    cast_id: Int,
    unit_id: Int,
    life: Int,
    left: List(#(Int, Int)),
    ends_ms: Int,
    next_at_ms: Int,
  )
}

/// The shield a shot of the spell `parent` still owes its bot's owner at `at_ms`. It does not
/// depend on the shot's target or on the phase.
pub type Owed {
  Owed(at_ms: Int, parent: Spell4Id, shield: BotShield)
}

/// One bot: the path it was last sent on, whether that path follows its owner's trail (a run
/// to a spot or at a creature does not), the places its owner has been since, which it runs
/// (the owner's trail holds the ground under it, which a player's unit does not otherwise
/// know), its attack and the shields it still owes.
pub type Bot {
  Bot(
    path: Path,
    on_trail: Bool,
    trail: List(Place),
    phase: Phase,
    owed: List(Owed),
  )
}

/// What the owner's unit carries out for one bot, in order.
pub type Effect {
  /// The bot runs `path`: its viewers are told.
  Ran(path: Path)
  /// The bot stands at `place` at once: its viewers are told.
  Placed(place: Place)
  /// The bot starts the cast `cast_id` of the spell `spell4_id` at the unit `target`, or at
  /// itself for `None`: its viewers and the owner are told.
  CastStarted(cast_id: Int, spell4_id: Spell4Id, target: Option(Int))
  /// The open cast `cast_id` ends with no go to come: its channel is over, or its target is
  /// gone or another.
  Ended(cast_id: Int)
  /// The shot of the cast `cast_id` of the spell `spell4_id` goes at the creature `unit_id`
  /// of life `life`: the creature is told the strike of the damage row.
  Struck(
    cast_id: Int,
    spell4_id: Spell4Id,
    damage_effect_id: Spell4EffectsId,
    unit_id: Int,
    life: Int,
  )
  /// The pulse `phase` of the channel `cast_id` of the spell `parent` is due: the child spell
  /// `spell4_id` is cast on each creature `row` selects around the bot, and strikes its damage
  /// row.
  Swept(
    cast_id: Int,
    phase: Int,
    parent: Spell4Id,
    row: area.Row,
    spell4_id: Spell4Id,
    damage_effect_id: Spell4EffectsId,
  )
  /// The shield a shot of the spell `parent` owed is given to the owner.
  Shielded(parent: Spell4Id, shield: BotShield)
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

/// How near its spot a bot counts as on it, in metres: the server's own choice.
const spot_slack = 0.5

/// How far inside its attack's range a closing bot aims, in metres, so that rounding does
/// not leave it outside the range of a target of hit radius 0: the server's own choice.
const inside_range = 0.1

/// The time a vanity pet takes over the way it has to go, in milliseconds, and the least speed
/// it runs at, in metres a second: both guesses after bezgelor. The client's own speed of a pet
/// out of combat is its owner's (`0x1405b45e0`), which the server does not work out for a rider.
const pet_way_ms = 1250.0

const pet_slowest = 3.0

/// The speed a vanity pet runs at, at `now_ms`: the way to where it stops short of its owner,
/// gone in `pet_way_ms`, so that it keeps a rider's pace. It is at most 30 m/s, since a pet
/// further behind than `jump_beyond` is placed.
pub fn pet_speed(
  bot bot: Bot,
  owner owner: Place,
  now_ms now_ms: Int,
) -> Float {
  let way =
    creature_path.distance(from: place(bot:, now_ms:), to: owner) -. stop_short
  float.max(way *. 1000.0 /. pet_way_ms, pet_slowest)
}

/// A bot that stands at `place` with no cast open.
pub fn new(place place: Place) -> Bot {
  Bot(
    path: creature_path.Standing(at: place),
    on_trail: True,
    trail: [],
    phase: Idle(0),
    owed: [],
  )
}

/// One step of the bot, and what the owner's unit carries out for it. A bot attacks the
/// creature picked for it (genesis_prime/unit/summon/pet_order); with none it goes to the
/// spot it holds, and else follows its owner. The shields that are due are given whatever
/// the bot does.
pub fn step(
  bot bot: Bot,
  attack attack: Option(BotAttack),
  seen seen: Seen,
) -> #(Bot, List(Effect)) {
  let bot = Bot(..bot, trail: kept_trail(bot:, seen:))
  let #(bot, effects, wake) = case attack, seen.target {
    Some(attack), Some(Target(unit_id:, life:, place:, hit_radius:)) ->
      attacking(
        bot:,
        attack:,
        seen:,
        unit_id:,
        life:,
        place:,
        reach: reach(attack:, hit_radius:),
      )
    Some(_), None | None, _ ->
      case seen.spot {
        Some(spot) -> holding(bot: Bot(..bot, on_trail: False), spot:, seen:)
        None -> following(bot:, seen:)
      }
  }
  let #(due, owed) =
    list.partition(bot.owed, fn(one) { one.at_ms <= seen.now_ms })
  let shields =
    list.map(due, fn(one) { Shielded(parent: one.parent, shield: one.shield) })
  let wakes =
    list.append(option.values([wake]), list.map(owed, fn(one) { one.at_ms }))
  let wait = case list.reduce(wakes, int.min) {
    Ok(earliest) -> [Wait(int.max(0, earliest - seen.now_ms))]
    Error(Nil) -> []
  }
  #(Bot(..bot, owed:), list.flatten([effects, shields, wait]))
}

/// How near the target's point a bot casts from. An area around the bot selects by the
/// point alone (`area.InsideRow`), so its reach adds no hit radius.
pub fn reach(attack attack: BotAttack, hit_radius hit_radius: Float) -> Float {
  case attack.blow {
    spell_plan.AreaPulses(..) -> attack.range
    spell_plan.Shot(..) -> attack.range +. hit_radius
  }
}

/// The bot placed beside its owner, who stands at `owner`: a cast it holds open ends, so
/// that no blow lands around the new place.
pub fn beside(bot bot: Bot, owner owner: Place) -> #(Bot, List(Effect)) {
  let #(bot, ended) = dropped_cast(bot:)
  #(
    Bot(
      ..bot,
      path: creature_path.Standing(at: owner),
      on_trail: True,
      trail: [],
    ),
    list.append(ended, [Placed(owner)]),
  )
}

/// Where the bot stands now.
pub fn place(bot bot: Bot, now_ms now_ms: Int) -> Place {
  creature_path.place_at(bot.path, now_ms)
}

/// Where the bot stands, when it runs no path.
pub fn standing(bot bot: Bot, now_ms now_ms: Int) -> Result(Place, Nil) {
  case arrival(bot:, now_ms:) {
    Some(_) -> Error(Nil)
    None -> Ok(place(bot:, now_ms:))
  }
}

/// The unit the open cast is at.
pub fn casting_at(bot bot: Bot) -> Option(Int) {
  case bot.phase {
    Casting(unit_id:, ..) -> Some(unit_id)
    Idle(..) -> None
  }
}

/// Whether a bot at `here` is at the spot it was sent to.
pub fn on_spot(here here: Place, spot spot: Place) -> Bool {
  creature_path.distance(from: here, to: spot) <=. spot_slack
}

/// Whether a bot at `here` is back at its owner, near enough that it does not follow.
pub fn beside_owner(here here: Place, owner owner: Place) -> Bool {
  creature_path.distance(from: here, to: owner) <=. follow_beyond
}

/// The bot with its actions stopped: an open cast ends and a run stops where it is.
pub fn halted(bot bot: Bot, now_ms now_ms: Int) -> #(Bot, List(Effect)) {
  let #(bot, ended) = dropped_cast(bot:)
  let #(bot, stopped) = stopped(bot:, here: place(bot:, now_ms:), now_ms:)
  #(bot, list.append(ended, stopped))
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

/// A bot that holds a spot and has nothing to attack: it runs straight to the spot, which
/// can cut through a hill (a stated gap), and stays there however far its owner goes.
fn holding(
  bot bot: Bot,
  spot spot: Place,
  seen seen: Seen,
) -> #(Bot, List(Effect), Option(Int)) {
  let #(bot, ended) = dropped_cast(bot:)
  let #(bot, moved, wake) = case
    on_spot(here: creature_path.end(bot.path), spot:)
  {
    True -> #(bot, [], arrival(bot:, now_ms: seen.now_ms))
    False ->
      run(
        bot:,
        from: place(bot:, now_ms: seen.now_ms),
        via: [],
        to: spot,
        seen:,
      )
  }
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

/// The run after the owner. A bot that cannot run keeps the way it had still to go. A bot
/// that was not on its owner's trail turns to it at once, though it still runs elsewhere
/// near its owner, and joins it where it passes by (`rejoined`). One placed beside its owner
/// is woken at once, so that it is stepped from there.
fn followed(
  bot bot: Bot,
  seen seen: Seen,
) -> #(Bot, List(Effect), Option(Int)) {
  let here = creature_path.place_at(bot.path, seen.now_ms)
  let behind = creature_path.distance(from: here, to: seen.owner)
  let headed =
    creature_path.distance(from: creature_path.end(bot.path), to: seen.owner)
  let astray =
    !bot.on_trail && option.is_some(arrival(bot:, now_ms: seen.now_ms))
  use <- bool.lazy_guard(when: behind >. jump_beyond, return: fn() {
    let #(bot, effects) = beside(bot:, owner: seen.owner)
    #(bot, effects, Some(seen.now_ms))
  })
  // It stays on its way when that already ends near its owner, or while it is near its
  // owner and runs to nowhere else.
  use <- bool.lazy_guard(
    when: headed <=. follow_beyond || { behind <=. follow_beyond && !astray },
    return: fn() { #(bot, [], arrival(bot:, now_ms: seen.now_ms)) },
  )
  let way = case bot.on_trail {
    True -> {
      let ahead = case creature_path.rest_of(bot.path, seen.now_ms) {
        creature_path.Running(via:, to:, ..) -> list.append(via, [to])
        creature_path.Standing(..)
        | creature_path.Timed(..)
        | creature_path.Routed(..) -> []
      }
      list.append(ahead, bot.trail)
    }
    False -> rejoined(trail: bot.trail, here:)
  }
  let bot = Bot(..bot, on_trail: True)
  case creature_path.runs(speed: seen.speed) {
    True -> {
      let #(via, to) = cut_short(first: here, rest: way, by: stop_short)
      run(bot: Bot(..bot, trail: []), from: here, via:, to:, seen:)
    }
    False -> {
      let #(bot, stopped) = stopped(bot:, here:, now_ms: seen.now_ms)
      #(Bot(..bot, trail: latest(way)), stopped, None)
    }
  }
}

/// The trail from the last of its places that is no more than `follow_beyond` further from
/// `here` than the nearest of them, so that a bot that was off the trail does not run the
/// whole of its owner's wander.
fn rejoined(trail trail: List(Place), here here: Place) -> List(Place) {
  let far = creature_path.distance(from: here, to: _)
  case list.reduce(list.map(trail, far), float.min) {
    Error(Nil) -> []
    Ok(nearest) -> {
      let #(after, before) =
        list.reverse(trail)
        |> list.split_while(fn(place) { far(place) >. nearest +. follow_beyond })
      list.append(list.take(before, 1), list.reverse(after))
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

/// The bot's step at the creature picked for it: it closes in while the creature is out of
/// reach, and else stands and casts at its attack's period.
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
    -> landed(bot:, attack:, now_ms:)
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
          case arrival(bot:, now_ms:) {
            Some(arrives_ms) if heading <=. reach -> #(bot, [], Some(arrives_ms))
            Some(_) | None ->
              run(
                bot: Bot(..bot, on_trail: False),
                from: here,
                via: [],
                to:,
                seen:,
              )
          }
        }
        False -> {
          let #(bot, stopped) =
            stopped(bot: Bot(..bot, on_trail: False), here:, now_ms:)
          case now_ms >= next_at_ms {
            False -> #(bot, stopped, Some(next_at_ms))
            True -> {
              // The client casts a channel on an area at its caster
              // (`Spell4TargetMechanics.targetType` 2, record `Spell4.35503`).
              let #(target, left) = case attack.blow {
                spell_plan.AreaPulses(pulses_ms:, ..) -> #(
                  None,
                  list.index_map(pulses_ms, fn(at_ms, phase) {
                    #(phase, now_ms + at_ms)
                  }),
                )
                spell_plan.Shot(..) -> #(Some(unit_id), [])
              }
              let phase =
                Casting(
                  cast_id: seen.cast_id,
                  unit_id:,
                  life:,
                  left:,
                  ends_ms: now_ms + attack.cast_ms,
                  next_at_ms: now_ms + attack.period_ms,
                )
              let started =
                CastStarted(
                  cast_id: seen.cast_id,
                  spell4_id: attack.spell4_id,
                  target:,
                )
              let #(bot, due, wake) =
                landed(bot: Bot(..bot, phase:), attack:, now_ms:)
              #(bot, list.flatten([stopped, [started], due]), wake)
            }
          }
        }
      }
    }
  }
}

/// The open cast's blows that are due by `now_ms`, in order. A shot goes as its cast ends,
/// which closes the cast and puts its shields in `owed`; a channel's cast is closed at its
/// end, after its pulses.
fn landed(
  bot bot: Bot,
  attack attack: BotAttack,
  now_ms now_ms: Int,
) -> #(Bot, List(Effect), Option(Int)) {
  case bot.phase {
    Idle(..) -> #(bot, [], None)
    Casting(cast_id:, unit_id:, life:, left:, ends_ms:, next_at_ms:) -> {
      let over = Bot(..bot, phase: Idle(next_at_ms))
      let is_over = now_ms >= ends_ms
      let parent = attack.spell4_id
      case attack.blow {
        spell_plan.Shot(damage_effect_id:, shields:) if is_over -> {
          let owed =
            list.map(shields, fn(shield) {
              Owed(at_ms: ends_ms + shield.after_ms, parent:, shield:)
            })
          #(
            Bot(..over, owed: list.append(bot.owed, owed)),
            [
              Struck(
                cast_id:,
                spell4_id: parent,
                damage_effect_id:,
                unit_id:,
                life:,
              ),
            ],
            Some(next_at_ms),
          )
        }
        spell_plan.Shot(..) -> #(bot, [], Some(ends_ms))
        spell_plan.AreaPulses(row:, spell4_id:, damage_effect_id:, ..) -> {
          let #(due, left) =
            list.split_while(left, fn(pulse) { pulse.1 <= now_ms })
          let pulses =
            list.map(due, fn(pulse) {
              Swept(
                cast_id:,
                phase: pulse.0,
                parent:,
                row:,
                spell4_id:,
                damage_effect_id:,
              )
            })
          let open =
            Bot(
              ..bot,
              phase: Casting(
                cast_id:,
                unit_id:,
                life:,
                left:,
                ends_ms:,
                next_at_ms:,
              ),
            )
          case left {
            [next, ..] -> #(open, pulses, Some(next.1))
            [] if is_over -> #(
              over,
              list.append(pulses, [Ended(cast_id:)]),
              Some(next_at_ms),
            )
            [] -> #(open, pulses, Some(ends_ms))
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
  case arrival(bot:, now_ms:) {
    Some(_) -> #(Bot(..bot, path: creature_path.Standing(at: here)), [
      Placed(here),
    ])
    None -> #(bot, [])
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
