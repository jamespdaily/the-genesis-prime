//// The bots of a player unit run: after each input of the owner, each bot's step
//// (genesis_prime/unit/summon/bot_step) is given what its owner sees, and what it decides is
//// written to the owner and told to the map.
////
//// ```
//// an input of the owner ─▶ settled ─▶ each bot: Seen ─▶ bot_step ─▶ its effects
////                                       │
////                                       ▼
////      path, place and cast: to the owner as frames, to the map as `OwnedNews`
////      a shot that goes: the strike rule (genesis_prime/unit/spell/casting `bot_strikes`)
////      a channel's pulse: a child cast on each foe in the area, then `bot_strikes`
////      a shield due: a child cast on the owner (genesis_prime/unit/spell/casting `bot_shields`)
//// ```
////
//// The bot's `Wait` sets its own timer anew, whose firing is an input like any other.

import genesis_prime/data/table/id.{type Spell4EffectsId, type Spell4Id}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/step/step.{type Now, LogError}
import genesis_prime/shared/combat/area
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/spell/spell_area
import genesis_prime/shared/spell/spell_plan.{type BotAttack}
import genesis_prime/shared/spell/telegraph_entries
import genesis_prime/shared/unit/unit_news
import genesis_prime/shared/unit/unit_properties
import genesis_prime/unit/cast/frame as cast_frame
import genesis_prime/unit/life/player_life
import genesis_prime/unit/movement/movement
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/sight/frames as connection_frames
import genesis_prime/unit/sight/shown
import genesis_prime/unit/spell/casting as connection_casting
import genesis_prime/unit/spell/strike
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/summon/bot_step
import genesis_prime/unit/summon/summoned_unit.{type Running}
import genesis_prime/unit/tell as unit_tell
import genesis_prime/unit/unit_settings.{type UnitSettings}
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// The speed a bot runs at, in metres a second, before the owner's MoveSpeedMultiplier: the
/// client's land speed of a unit with no display (`0x1405b4780`). A guess, without the
/// client's GameFormula 747 factor and its display's run speed in combat.
const run_speed = 8.0

/// Each bot's step, after an input of its owner.
pub fn settled(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
) -> #(unit_state.State, List(Out)) {
  let #(summoned, jumped) = summoned_unit.jump_taken(state: entered.summoned)
  let entered = unit_state.State(..entered, summoned:)
  case summoned_unit.bots(state: summoned) {
    [] -> #(entered, [])
    [_, ..] as bots -> {
      let target = target_of(entered:, now_ms: now.monotonic_ms)
      list.fold(bots, #(entered, []), fn(so_far, running) {
        let #(entered, done) = so_far
        let #(entered, more) =
          bot_settled(
            entered:,
            unit_settings:,
            now:,
            running:,
            target:,
            jumped:,
          )
        #(entered, list.append(done, more))
      })
    }
  }
}

fn bot_settled(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  running running: Running,
  target target: Result(bot_step.Target, Nil),
  jumped jumped: Bool,
) -> #(unit_state.State, List(Out)) {
  let owner = movement.place(entered.movement)
  let #(bot, effects) = case jumped {
    True -> bot_step.beside(bot: running.bot, owner:)
    False ->
      bot_step.step(
        bot: running.bot,
        attack: running.summon.bot.attack,
        seen: bot_step.Seen(
          owner:,
          speed: run_speed
            *. unit_properties.value(
            properties: entered.properties,
            property: unit_properties.move_speed_multiplier,
          ),
          target:,
          cast_id: next_cast_id(entered:),
          now_ms: now.monotonic_ms,
        ),
      )
  }
  let entered =
    unit_state.State(
      ..entered,
      summoned: summoned_unit.stepped(state: entered.summoned, running:, bot:),
    )
  list.fold(effects, #(entered, []), fn(so_far, effect) {
    let #(entered, done) = so_far
    let #(entered, more) =
      carried(entered:, unit_settings:, now:, running:, bot:, effect:)
    #(entered, list.append(done, more))
  })
}

/// The owner's held target as a bot reads it.
fn target_of(
  entered entered: unit_state.State,
  now_ms now_ms: Int,
) -> Result(bot_step.Target, Nil) {
  case entered.held_target {
    None -> Error(Nil)
    Some(unit_id) ->
      case dict.get(entered.shown, unit_id) {
        Ok(shown.ShownCreature(path:, life:, alive:, hit_radius:, ..)) ->
          Ok(bot_step.Creature(
            unit_id:,
            life:,
            place: creature_path.place_at(path:, now_ms:),
            hit_radius:,
            alive:,
            fighting: result.is_ok(fought_life(entered:, unit_id:)),
          ))
        Ok(shown.ShownPlayer(..))
        | Ok(shown.ShownObject(..))
        | Ok(shown.ShownPet(..)) -> Ok(bot_step.NotACreature(unit_id:))
        Error(Nil) -> Error(Nil)
      }
  }
}

/// The life of the creature `unit_id` of the owner's picture when it fights the owner. A bot
/// attacks only such a creature, and its area reaches only such creatures though the
/// client's spell has no such test: this server's standing rule, listed in the coverage gap
/// "Summons".
fn fought_life(
  entered entered: unit_state.State,
  unit_id unit_id: Int,
) -> Result(Int, Nil) {
  case dict.get(entered.shown, unit_id) {
    Ok(shown.ShownCreature(life:, ..)) ->
      case
        list.contains(player_life.fighters(life: entered.life), #(unit_id, life))
      {
        True -> Ok(life)
        False -> Error(Nil)
      }
    _ -> Error(Nil)
  }
}

/// One thing a bot's step decided, carried out.
fn carried(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  running running: Running,
  bot bot: bot_step.Bot,
  effect effect: bot_step.Effect,
) -> #(unit_state.State, List(Out)) {
  let unit_id = running.summon.unit_id
  let now_ms = now.monotonic_ms
  let place = creature_path.place_at(path: bot.path, now_ms:)
  case effect {
    bot_step.Ran(path:) -> {
      let written = case
        connection_frames.path_frame(
          entered:,
          unit_id:,
          path:,
          face: None,
          now_ms:,
          replaces_route: False,
        )
      {
        Some(frame) -> [out.Write(frame:)]
        None -> []
      }
      #(
        entered,
        list.append(written, [
          unit_tell.owned(
            entered:,
            unit_id:,
            news: unit_news.CreatureMoved(path:),
          ),
        ]),
      )
    }
    bot_step.Placed(place:) -> #(entered, [
      out.Write(frame: connection_frames.placed_frame(
        entered:,
        unit_id:,
        place:,
        at_ms: now_ms,
        replaces_route: False,
      )),
      unit_tell.owned(
        entered:,
        unit_id:,
        news: unit_news.CreaturePlaced(place:, at_ms: now_ms),
      ),
    ])
    bot_step.CastStarted(cast_id:, unit_id: target_unit_id) ->
      with_attack(entered:, running:, then: fn(attack) {
        started(
          entered:,
          bot_unit_id: unit_id,
          cast_id:,
          spell4_id: attack.spell4_id,
          parent: None,
          target_unit_id:,
          place:,
        )
      })
    bot_step.Ended(cast_id:) -> #(
      entered,
      connection_casting.bot_told(
        entered:,
        bot_unit_id: unit_id,
        frame: cast_frame.finished_frame(cast_id:),
        news: unit_news.CastFinished(cast_id:),
      ),
    )
    bot_step.Struck(cast_id:, unit_id: target_unit_id, life:) ->
      with_attack(entered:, running:, then: fn(attack) {
        case shot_row(attack:) {
          Error(Nil) -> #(entered, [])
          Ok(damage_effect_id) ->
            connection_casting.bot_strikes(
              entered:,
              unit_settings:,
              now:,
              asked: strike.BotAsked(
                cast_id:,
                bot_unit_id: unit_id,
                place:,
                unit_id: target_unit_id,
                life:,
              ),
              spell4_id: attack.spell4_id,
              damage_effect_id:,
            )
        }
      })
    bot_step.Swept(cast_id:, phase:, spell4_id:, damage_effect_id:) ->
      with_attack(entered:, running:, then: fn(attack) {
        swept(
          entered:,
          unit_settings:,
          now:,
          bot_unit_id: unit_id,
          place:,
          attack:,
          cast_id:,
          phase:,
          spell4_id:,
          damage_effect_id:,
        )
      })
    bot_step.Shielded(spell4_id:, heal:) ->
      with_attack(entered:, running:, then: fn(attack) {
        let child = next_cast_id(entered:)
        let #(entered, announced) =
          started(
            entered:,
            bot_unit_id: unit_id,
            cast_id: child,
            spell4_id:,
            parent: Some(attack.spell4_id),
            target_unit_id: entered.unit_id,
            place:,
          )
        let #(entered, gone) =
          connection_casting.bot_shields(
            entered:,
            unit_settings:,
            now:,
            cast_id: child,
            bot_unit_id: unit_id,
            place:,
            heal:,
          )
        #(entered, list.append(announced, gone))
      })
    // The step says when to wake at each input, so the bot's timer often runs already, and
    // the service shell ends a process that starts a running timer.
    bot_step.Wait(after_ms:) -> {
      let timer = summoned_unit.timer(running:)
      #(entered, [out.CancelTimer(timer:), out.StartTimer(timer:, after_ms:)])
    }
  }
}

/// What a cast's effect does with the bot's attack: nothing for a bot that has none.
fn with_attack(
  entered entered: unit_state.State,
  running running: Running,
  then then: fn(BotAttack) -> #(unit_state.State, List(Out)),
) -> #(unit_state.State, List(Out)) {
  case running.summon.bot.attack {
    Some(attack) -> then(attack)
    None -> #(entered, [])
  }
}

/// The damage row of an attack that shoots, and none for one that does not.
fn shot_row(attack attack: BotAttack) -> Result(Spell4EffectsId, Nil) {
  list.find_map(attack.blows, fn(blow) {
    case blow {
      spell_plan.Shot(damage_effect_id:, ..) -> Ok(damage_effect_id)
      spell_plan.AreaBlow(..) | spell_plan.Shield(..) -> Error(Nil)
    }
  })
}

/// The id the unit's next bot cast takes.
fn next_cast_id(entered entered: unit_state.State) -> Int {
  summoned_unit.next_cast_id(state: entered.summoned, owner: entered.unit_id)
}

/// The bot's cast `cast_id` of the spell `spell4_id` starts at a unit: it takes the id and
/// its 0x7ff is written and told. A cast another starts names that one as its `parent`.
fn started(
  entered entered: unit_state.State,
  bot_unit_id bot_unit_id: Int,
  cast_id cast_id: Int,
  spell4_id spell4_id: Spell4Id,
  parent parent: Option(Spell4Id),
  target_unit_id target_unit_id: Int,
  place place: Place,
) -> #(unit_state.State, List(Out)) {
  let start =
    cast_frame.creature_started(
      cast_id:,
      spell4_id: spell4_id.value,
      caster_unit_id: bot_unit_id,
      target_unit_id:,
      place:,
      opening: telegraph_entries.none,
      parent:,
    )
  #(
    unit_state.State(
      ..entered,
      summoned: summoned_unit.cast_taken(state: entered.summoned),
    ),
    connection_casting.bot_told(
      entered:,
      bot_unit_id:,
      frame: cast_frame.started_frame(start:),
      news: unit_news.CastStarted(start:),
    ),
  )
}

/// A channel's pulse: its go names the creatures of the area around the bot, with no effect
/// info, and a child cast on each strikes it. The client counts the channel's gos before its
/// 0x7fe (`cast.channel_sequence`), so the go is sent though the area holds nobody.
fn swept(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  bot_unit_id bot_unit_id: Int,
  place place: Place,
  attack attack: BotAttack,
  cast_id cast_id: Int,
  phase phase: Int,
  spell4_id spell4_id: Spell4Id,
  damage_effect_id damage_effect_id: Spell4EffectsId,
) -> #(unit_state.State, List(Out)) {
  let area =
    spell_area.area_of_spell(
      tables: unit_settings.tables,
      spell4_id: attack.spell4_id,
    )
    |> result.replace_error(Nil)
  case area {
    Ok(Some(around)) -> {
      let foes =
        foes_around(
          entered:,
          bot_unit_id:,
          place:,
          around:,
          now_ms: now.monotonic_ms,
        )
      let go =
        cast_frame.go_message(
          cast_id:,
          phase:,
          place:,
          struck: [],
          listed: list.map(foes, fn(foe) { #(foe.0, []) }),
        )
      let went =
        connection_casting.bot_told(
          entered:,
          bot_unit_id:,
          frame: cast_frame.went_frame(go:),
          news: unit_news.CastWent(go:),
        )
      list.fold(foes, #(entered, went), fn(so_far, foe) {
        let #(entered, done) = so_far
        let #(unit_id, life) = foe
        let child = next_cast_id(entered:)
        let #(entered, announced) =
          started(
            entered:,
            bot_unit_id:,
            cast_id: child,
            spell4_id:,
            parent: Some(attack.spell4_id),
            target_unit_id: unit_id,
            place:,
          )
        let #(entered, struck) =
          connection_casting.bot_strikes(
            entered:,
            unit_settings:,
            now:,
            asked: strike.BotAsked(
              cast_id: child,
              bot_unit_id:,
              place:,
              unit_id:,
              life:,
            ),
            spell4_id:,
            damage_effect_id:,
          )
        #(entered, list.flatten([done, announced, struck]))
      })
    }
    Ok(None) | Error(Nil) -> #(entered, [
      out.Log(
        level: LogError,
        text: "the area of the bot's attack, Spell4 "
          <> int.to_string(attack.spell4_id.value)
          <> ", cannot be read, so the bot strikes nothing",
      ),
    ])
  }
}

/// The creatures the area around the bot strikes, each with its life: of those the owner may
/// hurt and that fight the owner, the ones the area row selects, in its order.
fn foes_around(
  entered entered: unit_state.State,
  bot_unit_id bot_unit_id: Int,
  place place: Place,
  around around: spell_area.CreatureArea,
  now_ms now_ms: Int,
) -> List(#(Int, Int)) {
  shown.candidates(
    picture: entered.shown,
    faction: connection_casting.faction_of(entered:),
    caster_unit_id: bot_unit_id,
    now_ms:,
  )
  |> list.filter(fn(candidate) {
    result.is_ok(fought_life(entered:, unit_id: candidate.unit_id))
  })
  // The order is by distance, which reads no seed.
  |> area.select_ordered(
    centre: area.pose_of(place:),
    row: around.row,
    inside: around.inside,
    seed: 0,
  )
  |> list.filter_map(fn(unit_id) {
    fought_life(entered:, unit_id:)
    |> result.map(fn(life) { #(unit_id, life) })
  })
}
