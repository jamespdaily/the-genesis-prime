//// The bots of a player unit run: after each input of the owner, each bot's step
//// (genesis_prime/unit/summon/bot_step) is given what its owner sees, and what it decides is
//// written to the owner and told to the map.
////
//// ```
//// an input of the owner ─▶ settled ─▶ each bot: Seen ─▶ bot_step ─▶ its effects
////                                       │
////                                       ▼
////      path, place and cast: to the owner as frames, to the map as `OwnedNews`
////      a cast that goes off: the strike rule (genesis_prime/unit/spell/casting `bot_strikes`)
//// ```
////
//// The bot's `Wait` sets its own timer anew, whose firing is an input like any other.

import genesis_prime/platform/step/step.{type Now}
import genesis_prime/shared/creature/creature_path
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
import gleam/list
import gleam/option.{None, Some}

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
          cast_id: summoned_unit.next_cast_id(
            state: entered.summoned,
            owner: entered.unit_id,
          ),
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
            fighting: list.contains(player_life.fighters(life: entered.life), #(
              unit_id,
              life,
            )),
          ))
        Ok(shown.ShownPlayer(..))
        | Ok(shown.ShownObject(..))
        | Ok(shown.ShownPet(..)) -> Ok(bot_step.NotACreature(unit_id:))
        Error(Nil) -> Error(Nil)
      }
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
      case running.summon.bot.attack {
        None -> #(entered, [])
        Some(attack) -> {
          let start =
            cast_frame.creature_started(
              cast_id:,
              spell4_id: attack.spell4_id.value,
              caster_unit_id: unit_id,
              target_unit_id:,
              place:,
              opening: telegraph_entries.none,
              parent: None,
            )
          #(
            unit_state.State(
              ..entered,
              summoned: summoned_unit.cast_taken(state: entered.summoned),
            ),
            [
              out.Write(frame: cast_frame.started_frame(start:)),
              unit_tell.owned(
                entered:,
                unit_id:,
                news: unit_news.CastStarted(start:),
              ),
            ],
          )
        }
      }
    bot_step.Swept(..) | bot_step.Shielded(..) -> #(entered, [])
    bot_step.Ended(cast_id:) -> #(entered, [
      out.Write(frame: cast_frame.finished_frame(cast_id:)),
      unit_tell.owned(
        entered:,
        unit_id:,
        news: unit_news.CastFinished(cast_id:),
      ),
    ])
    bot_step.Struck(cast_id:, unit_id: target_unit_id, life:) ->
      case running.summon.bot.attack {
        None -> #(entered, [])
        Some(attack) ->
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
            attack:,
          )
      }
    // The step says when to wake at each input, so the bot's timer often runs already, and
    // the service shell ends a process that starts a running timer.
    bot_step.Wait(after_ms:) -> {
      let timer = summoned_unit.timer(running:)
      #(entered, [out.CancelTimer(timer:), out.StartTimer(timer:, after_ms:)])
    }
  }
}
