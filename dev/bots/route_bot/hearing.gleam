//// What the quest bot reads: each read folded into the bot, and the answers a read asks for.

import bots/bot_frames
import bots/fight_plan
import bots/game_client
import bots/quest_plan
import bots/route_bot/bot_state.{type Bot, type Halt, type Units, Bot, Units}
import bots/route_bot/stops.{type Killer, Killer}
import bots/route_bot/wearing
import bots/soldier_hold
import bots/telegraph_step
import genesis_prime/data/message/ability_tiers
import genesis_prime/data/message/action_set_amps
import genesis_prime/data/message/client_control_granted
import genesis_prime/data/message/enter_world
import genesis_prime/data/message/float32
import genesis_prime/data/message/leave_ride_request
import genesis_prime/data/message/unit_cc_state_applied
import genesis_prime/data/message/unit_cc_state_ended
import genesis_prime/data/message/unit_create_tail.{type UnitCreateTail}
import genesis_prime/data/message/unit_float_stat_changed
import genesis_prime/data/message/unit_properties_changed
import genesis_prime/data/message/unit_stat_value
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/unit/faction_level
import genesis_prime/shared/unit/unit_fields
import genesis_prime/shared/unit/unit_id_range
import genesis_prime/unit/sight/player_state
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}
import tools/open_wait

/// Whether the unit's faction is hostile to the faction `own`.
pub fn hostile(
  units units: Units,
  levels levels: faction_level.Levels,
  own own: Int,
  unit_id unit_id: Int,
) -> Bool {
  case dict.get(units.factions, unit_id) {
    Ok(faction) -> faction_level.hostile(levels:, from: own, to: faction)
    Error(Nil) -> False
  }
}

/// The bot after it read all the server has written, with that folded into its log.
pub fn heard_all(bot: Bot) -> Bot {
  let began = list.length(bot.chunks)
  heard_since(bot: settle(bot), began:)
}

/// The bot after the server's timers of 0 ms fired and it read what they wrote: a yes that
/// moves the player to another map starts one.
pub fn timers_fired(bot: Bot) -> Bot {
  bot.env.advance(0)
  settle(bot)
}

/// The bot with the control of a mount answered, when a read since `began` chunks ago gave
/// one: the server drops the rider's moves until it is.
pub fn mounted(bot bot: Bot, since began: Int) -> Bot {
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
pub fn heard_by_halt(halt halt: Halt, began began: Int) -> Halt {
  bot_state.in_halt(halt:, change: heard_since(_, began:))
}

/// The frames the bot read since `began` chunks ago, in the order read.
pub fn read_since(bot bot: Bot, began began: Int) -> List(Frame) {
  list.take(bot.chunks, list.length(bot.chunks) - began)
  |> list.reverse
  |> list.flatten
}

/// The bot with the frames read since `began` chunks ago folded into its log as one read.
pub fn heard_since(bot bot: Bot, began began: Int) -> Bot {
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

/// The World of the last 0xAD of the frames, none when they hold none that reads.
pub fn world_in(frames frames: List(Frame)) -> Option(Int) {
  option.map(entered_in(frames), fn(entered) { entered.world_id })
}

/// The position the last 0xAD of the frames puts the bot at, none when they hold none that
/// reads.
fn position_in(frames: List(Frame)) -> Option(#(Float, Float, Float)) {
  use entered <- option.then(entered_in(frames))
  let value = fn(number) { float32.bits(number) |> result.try(float32.value) }
  option.from_result({
    use x <- result.try(value(entered.position_x))
    use y <- result.try(value(entered.position_y))
    use z <- result.map(value(entered.position_z))
    #(x, y, z)
  })
}

fn entered_in(frames: List(Frame)) -> Option(enter_world.EnterWorld) {
  bot_frames.decoded(frames, enter_world.message_id, enter_world.decode)
  |> list.last
  |> option.from_result
}

/// What the bot holds after the frames it read and the bytes beyond them.
pub fn took(
  bot bot: Bot,
  frames frames: List(Frame),
  have have: BitArray,
) -> Bot {
  bot.env.heard(frames, quest_plan.aside(log: bot.log))
  let units = hear(units: bot.units, frames:)
  let foes = foes_after(bot, frames:)
  Bot(
    ..bot,
    have:,
    chunks: [frames, ..bot.chunks],
    units:,
    going: warned(bot, units:, foes:, frames:),
    foes:,
    wearing: wearing.heard(bot.wearing, frames:),
    map_ahead_ms: ahead(of: bot.env.now(), held: bot.map_ahead_ms, frames:),
    max_health: full_health(bot, frames:, own: bot.own, or: bot.max_health),
    health: bot_frames.own_health_in(frames:, own: bot.own, or: bot.health),
    now_world: option.or(world_in(frames:), bot.now_world),
    now_at: option.or(position_in(frames), bot.now_at),
    control: option.or(
      option.from_result(list.last(controls_in(frames:))),
      bot.control,
    ),
    credits: bot_frames.credits_in(frames:, or: bot.credits),
    pools: pools_after(bot.pools, frames:, own: bot.own),
    held_kit: held_kit(bot.held_kit, frames:),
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

/// What the server told action set 0 holds after the frames: the tiers above 1 of the last
/// 0x01A0 that names the set, and the AMPs of the set's last 0x01A3; the frames without one
/// leave what was held. The server sends both at a world entry and after each save, refused or
/// not, so a refused save is never taken as held.
fn held_kit(
  held: fight_plan.Kit,
  frames frames: List(Frame),
) -> fight_plan.Kit {
  let tiers =
    bot_frames.decoded(frames, ability_tiers.message_id, ability_tiers.decode)
    |> list.map(fn(told) {
      list.filter(told.tiers, fn(tier) { tier.action_set_index == 0 })
    })
    |> list.filter(fn(tiers) { tiers != [] })
    |> list.last
    |> result.map(
      list.filter_map(_, fn(tier) {
        case tier.tier > 1 {
          True -> Ok(#(tier.spell4_base_id, tier.tier))
          False -> Error(Nil)
        }
      }),
    )
  let amps =
    bot_frames.decoded(
      frames,
      action_set_amps.message_id,
      action_set_amps.decode,
    )
    |> list.filter(fn(told) { told.action_set_index == 0 })
    |> list.last
    |> result.map(fn(told) { told.amp_ids })
  fight_plan.Kit(
    tiers: result.unwrap(tiers, held.tiers),
    amps: result.unwrap(amps, held.amps),
  )
}

/// On a route, the bot's warnings after the frames, and what came of the warned strikes and
/// the damage told to the run.
fn warned(
  bot: Bot,
  units units: Units,
  foes foes: fight_plan.Foes,
  frames frames: List(Frame),
) -> Option(bot_state.Going) {
  use going <- option.map(bot.going)
  let hostile = fn(unit_id) {
    case dict.get(units.factions, bot.own) {
      Ok(own) ->
        hostile(
          units:,
          levels: faction_level.build(tables: bot.env.sources.tables),
          own:,
          unit_id:,
        )
      Error(Nil) -> False
    }
  }
  let #(telegraphs, came) =
    telegraph_step.heard(
      telegraphs: going.telegraphs,
      frames:,
      own: bot.own,
      hostile:,
      now_ms: bot.env.now(),
    )
  list.each(came, fn(one) {
    bot.env.told(bot_state.Telegraph(spell4_id: one.0, came: one.1))
  })
  let dealt = foes.dealt - bot.foes.dealt
  let taken = foes.taken - bot.foes.taken
  case dealt, taken {
    0, 0 -> Nil
    _, _ -> bot.env.told(bot_state.Fought(ms: 0, dealt:, taken:))
  }
  bot_state.Going(..going, telegraphs:)
}

/// The bot's foes after the frames: each new creature's health, the crowd control put on the
/// bot's unit and ended, and what the fight events say. A death of the bot's unit and a world
/// entry end every state on it with no 0x880.
fn foes_after(bot: Bot, frames frames: List(Frame)) -> fight_plan.Foes {
  let told =
    fight_plan.Foes(
      ..bot.foes,
      health: health_after(bot.foes.health, frames:),
      max_health: max_health_after(bot.foes.max_health, frames:),
    )
  let told =
    list.fold(
      bot_frames.decoded(
        frames,
        unit_cc_state_applied.message_id,
        unit_cc_state_applied.decode,
      ),
      told,
      fn(foes, applied) {
        use <- bool.guard(when: applied.unit_id != bot.own, return: foes)
        let held = dict.insert(foes.held, applied.instance_id, applied.state)
        fight_plan.Foes(..foes, held:)
      },
    )
  let told =
    list.fold(
      bot_frames.decoded(
        frames,
        unit_cc_state_ended.message_id,
        unit_cc_state_ended.decode,
      ),
      told,
      fn(foes, ended) {
        use <- bool.guard(when: ended.unit_id != bot.own, return: foes)
        let held = dict.delete(foes.held, ended.instance_id)
        fight_plan.Foes(..foes, held:)
      },
    )
  let cleared =
    list.contains(game_client.deaths_in(frames:), #(bot.own, True))
    || option.is_some(world_in(frames:))
  let told = case cleared {
    True -> fight_plan.Foes(..told, held: dict.new())
    False -> told
  }
  fight_plan.heard(
    foes: told,
    events: game_client.fight_in(frames:),
    own: bot.own,
    now_ms: bot.env.now(),
  )
}

/// The health of each unit after the frames created it (0x262).
pub fn health_after(
  healths: Dict(Int, Int),
  frames frames: List(Frame),
) -> Dict(Int, Int) {
  list.fold(frames, healths, fn(healths, frame) {
    case fought_created(frame) {
      Ok(#(unit_id, tail)) -> with_health(healths, unit_id:, tail:)
      Error(Nil) -> healths
    }
  })
}

/// The unit a 0x262 creates and its tail, when it is one a fight can strike: a creature or a
/// harvest node.
fn fought_created(frame: Frame) -> Result(#(Int, UnitCreateTail), Nil) {
  use <- bool.guard(when: frame.message_id != 0x0262, return: Error(Nil))
  case game_client.created_unit(body: frame.body) {
    Ok(game_client.CreatureCreated(unit:)) -> Ok(#(unit.unit_id, unit.tail))
    Ok(game_client.HarvestCreated(unit:)) -> Ok(#(unit.unit_id, unit.tail))
    _ -> Error(Nil)
  }
}

/// The maximum health of each unit after the frames: the Base Health (property 7) its
/// creation (0x262) or a later 0x93a gives; one that names none keeps what it had.
fn max_health_after(
  held: Dict(Int, Int),
  frames frames: List(Frame),
) -> Dict(Int, Int) {
  list.fold(frames, held, fn(held, frame) {
    let told = case frame.message_id {
      0x093A ->
        unit_properties_changed.decode(frame.body)
        |> result.map(fn(changed) { #(changed.unit_id, changed.properties) })
        |> result.replace_error(Nil)
      _ ->
        fought_created(frame)
        |> result.map(fn(created) { #(created.0, { created.1 }.properties) })
    }
    {
      use #(unit_id, properties) <- result.try(told)
      use most <- result.map(player_state.base_health_of(properties:))
      dict.insert(held, unit_id, most)
    }
    |> result.unwrap(held)
  })
}

/// The healths with that of the unit its create's tail gives, when it gives one.
fn with_health(
  healths: Dict(Int, Int),
  unit_id unit_id: Int,
  tail tail: UnitCreateTail,
) -> Dict(Int, Int) {
  unit_fields.stat(tail:, stat_id: unit_fields.health_stat)
  |> result.map(dict.insert(healths, unit_id, _))
  |> result.unwrap(healths)
}

/// The float stats of the own unit after the frames: its creation's (0x262) and each change
/// (0x935).
pub fn pools_after(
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
pub fn full_health(
  bot: Bot,
  frames frames: List(Frame),
  own own: Int,
  or or: Int,
) -> Int {
  use <- bool.guard(when: option.is_none(bot.going), return: or)
  bot_frames.full_health_in(frames:, own:, or:)
}

/// How far the map's time is ahead of `now` after the frames, by the map times in them.
pub fn ahead(of now: Int, held held: Int, frames frames: List(Frame)) -> Int {
  list.fold(game_client.map_times_in(frames:), held, fn(ahead_ms, time) {
    int.max(ahead_ms, time - now)
  })
}

/// What the units hold after the frames the bot read: each creature created, each unit's
/// faction, where each unit stands, and every unit that is dead, whichever read told it
/// (`learn_life`). A unit the client holds no more holds no tool: a respawn removes it and
/// creates it again, so each frame is looked at in turn.
pub fn hear(units units: Units, frames frames: List(Frame)) -> Units {
  let #(dead, deaths) =
    list.fold(frames, #(units.dead, units.deaths), learn_life)
  let #(others, holding_tool) =
    list.fold(frames, #(units.others, units.holding_tool), fn(held, frame) {
      let others = game_client.observe(others: held.0, frame:)
      #(others, set.filter(held.1, fn(pair) { dict.has_key(others, pair.0) }))
    })
  Units(
    ..units,
    creatures: list.fold(frames, units.creatures, learn),
    factions: list.fold(frames, units.factions, learn_faction),
    displays: list.fold(
      game_client.creatures_created_in(frames:),
      units.displays,
      fn(displays, unit) {
        dict.insert(displays, unit.unit_id, unit.tail.display_info_id)
      },
    ),
    others:,
    holding_tool:,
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
pub fn spend(bot: Bot, unit_id: Int) -> Bot {
  use <- bool.guard(when: bot_state.is_dead(bot:), return: bot)
  let spent = set.insert(bot.units.spent, unit_id)
  let bot = Bot(..bot, units: Units(..bot.units, spent:))
  case bot.working {
    Some(_) ->
      bot_state.with_slot(bot:, at: bot.working, change: fn(slot) {
        bot_state.Slot(..slot, used: spent)
      })
    None -> bot
  }
}

/// The Creature2 of the unit a 0x262 creates, when it creates a creature, a harvest node or an
/// object.
fn learn(creatures: Dict(Int, Int), frame: Frame) -> Dict(Int, Int) {
  case frame.message_id {
    0x0262 ->
      case game_client.created_unit(body: frame.body) {
        Ok(game_client.CreatureCreated(unit:)) ->
          dict.insert(creatures, unit.unit_id, unit.creature_id)
        Ok(game_client.HarvestCreated(unit:)) ->
          dict.insert(creatures, unit.unit_id, unit.creature_id)
        Ok(game_client.ObjectCreated(unit_id:, creature_id:, ..)) ->
          dict.insert(creatures, unit_id, creature_id)
        Ok(game_client.PlayerCreated(..))
        | Ok(game_client.GhostCreated(..))
        | Ok(game_client.PickupCreated(..))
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
        Ok(game_client.HarvestCreated(unit:)) ->
          dict.insert(factions, unit.unit_id, unit.tail.faction_id)
        Ok(game_client.ObjectCreated(..))
        | Ok(game_client.GhostCreated(..))
        | Ok(game_client.PickupCreated(..))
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
pub fn settle(bot: Bot) -> Bot {
  let #(frames, have) = bot.env.reading(bot.game, bot.have)
  took(bot:, frames:, have:)
}

/// The frames of the bot's last read.
pub fn newest_read(bot bot: Bot) -> List(Frame) {
  result.unwrap(list.first(bot.chunks), or: [])
}

/// Reads as `settle` does and answers each 0x636 the read holds, as the client does
/// (`opcode.0x635`).
pub fn settle_answering_controls(bot: Bot) -> Bot {
  let settled = settle(bot)
  echo_controls(bot: settled, frames: newest_read(bot: settled))
  settled
}

/// Sends a 0x635 for each 0x636 among the frames, in order: the same echo value.
pub fn echo_controls(bot bot: Bot, frames frames: List(Frame)) -> Nil {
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
pub fn dismounted(bot: Bot) -> Bot {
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
pub fn read_until(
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

/// The unit that cast the last go (0x7f4) with damage on the bot's own unit, from the 0x7ff
/// that started that cast, and the Creature2 the bot saw it created as.
pub fn killer_of(bot bot: Bot) -> Option(Killer) {
  option.or(struck_in(bot:), bot.kept.killer)
}

fn struck_in(bot bot: Bot) -> Option(Killer) {
  let events = game_client.fight_in(frames: bot_state.frames_of(bot))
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
