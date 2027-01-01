//// The summons of a player unit run: after each input of the owner, each bot's and the Geist's
//// turn (genesis_prime/unit/summon/pet_order) is given what its owner sees, and what its step
//// (genesis_prime/unit/summon/bot_step) decides is written to the owner and told to the map.
//// The owner's presses of its pet bar and its stance picks change the bots' orders here.
////
//// ```
//// an input of the owner ─▶ settled ─▶ each of `attackers`: Sight ─▶ turn ─▶ its effects
////                                       │
////                                       ▼
////      path, place and cast: to the owner as frames, to the map as `OwnedNews`
////      a shot that goes: the strike rule (genesis_prime/unit/spell/casting `bot_strikes`)
////      a channel's pulse: a child cast on each foe in the area, then `bot_strikes`
////      a shield due: a child cast on the owner (genesis_prime/unit/spell/casting `bot_shields`)
//// ```
////
//// A vanity pet takes the same turn with the orders of a new bot, which nothing changes, no
//// attack and no creature in sight, so it only follows its owner (`pet_settled`). The Geist's
//// orders stay a new bot's too, since no press names it. A standing unit takes no turn.
////
//// The bot's `Wait` sets its own timer anew, whose firing is an input like any other.

import genesis_prime/data/message/pet_bar_asked.{type PetBarAsked}
import genesis_prime/data/message/pet_button_pressed.{type PetButtonPressed}
import genesis_prime/data/message/pet_command_pressed.{type PetCommandPressed}
import genesis_prime/data/message/pet_stance_chosen.{type PetStanceChosen}
import genesis_prime/data/table/id.{type Spell4EffectsId, type Spell4Id}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/step/step.{type Now, LogWarning}
import genesis_prime/shared/combat/area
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
import genesis_prime/unit/summon/pet_order
import genesis_prime/unit/summon/summoned_unit.{type Running}
import genesis_prime/unit/tell as unit_tell
import genesis_prime/unit/unit_settings.{type UnitSettings}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set

/// The speed a bot runs at, in metres a second, before the owner's MoveSpeedMultiplier: the
/// client's land speed of a unit with no display (`0x1405b4780`). A guess, without the
/// client's GameFormula 747 factor and its display's run speed in combat.
const run_speed = 8.0

/// The turn of each bot and of the Geist, then the vanity pet's, after an input of their
/// owner.
pub fn settled(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
) -> #(unit_state.State, List(Out)) {
  let #(summoned, jumped) = summoned_unit.jump_taken(state: entered.summoned)
  let entered = unit_state.State(..entered, summoned:)
  let #(entered, done) = bots_settled(entered:, unit_settings:, now:, jumped:)
  let #(entered, more) = pet_settled(entered:, unit_settings:, now:, jumped:)
  #(entered, list.append(done, more))
}

fn bots_settled(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  jumped jumped: Bool,
) -> #(unit_state.State, List(Out)) {
  let summoned = entered.summoned
  case summoned_unit.attackers(state: summoned) {
    [] -> #(entered, [])
    [_, ..] as attackers -> {
      let sight =
        pet_order.Sight(
          owner: movement.place(entered.movement),
          jumped:,
          held: entered.held_target,
          foes: summoned_unit.sighted(
            state: summoned,
            view: summoned_unit.View(
              picture: entered.shown,
              faction: connection_casting.faction_of(entered:),
              owner_unit_id: entered.unit_id,
              fighters: player_life.fighters(life: entered.life),
              strikers: player_life.strikers(life: entered.life),
              now_ms: now.monotonic_ms,
            ),
            held: entered.held_target,
            owner: movement.place(entered.movement),
          ),
        )
      list.fold(attackers, #(entered, []), fn(so_far, running) {
        let #(entered, done) = so_far
        let speed =
          run_speed
          *. unit_properties.value(
            properties: entered.properties,
            property: unit_properties.move_speed_multiplier,
          )
        let #(entered, more) =
          turned(entered:, unit_settings:, now:, running:, sight:, speed:)
        #(entered, list.append(done, more))
      })
    }
  }
}

/// A vanity pet follows its owner at a pace its distance sets (`bot_step.pet_speed`), and is
/// placed beside one the server placed.
fn pet_settled(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  jumped jumped: Bool,
) -> #(unit_state.State, List(Out)) {
  case summoned_unit.pet(state: entered.summoned) {
    None -> #(entered, [])
    Some(running) -> {
      let owner = movement.place(entered.movement)
      turned(
        entered:,
        unit_settings:,
        now:,
        running:,
        sight: pet_order.Sight(owner:, jumped:, held: None, foes: []),
        speed: bot_step.pet_speed(
          bot: running.bot,
          owner:,
          now_ms: now.monotonic_ms,
        ),
      )
    }
  }
}

/// One turn of a bot or the pet: what it leaves of them, and its effects carried out.
fn turned(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  running running: Running,
  sight sight: pet_order.Sight,
  speed speed: Float,
) -> #(unit_state.State, List(Out)) {
  let #(orders, bot, effects) =
    pet_order.turn(
      orders: running.orders,
      bot: running.bot,
      attack: running.summon.bot.attack,
      halt: running.halt,
      sight:,
      speed:,
      cast_id: next_cast_id(entered:),
      now_ms: now.monotonic_ms,
    )
  let entered =
    unit_state.State(
      ..entered,
      summoned: summoned_unit.stepped(
        state: entered.summoned,
        running:,
        bot:,
        orders:,
      ),
    )
  list.fold(effects, #(entered, []), fn(so_far, effect) {
    let #(entered, done) = so_far
    let #(entered, more) =
      carried(entered:, unit_settings:, now:, running:, bot:, effect:)
    #(entered, list.append(done, more))
  })
}

/// What the owner's client asks of its pet bar.
pub fn asked(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  asked asked: PetBarAsked,
) -> #(unit_state.State, List(Out)) {
  case asked {
    pet_bar_asked.PetStanceChosen(message: choice) ->
      stance_chosen(entered:, now:, choice:)
    pet_bar_asked.PetCommandPressed(message: press) ->
      commanded(entered:, unit_settings:, now:, press:)
    pet_bar_asked.PetButtonPressed(message: press) ->
      button_used(entered:, unit_settings:, now:, press:)
  }
}

/// The owner's 0x68E, a stance picked for one pet or for all: each pet it names is
/// answered with its stance, and a pick that changes nothing is logged.
fn stance_chosen(
  entered entered: unit_state.State,
  now now: Now,
  choice choice: PetStanceChosen,
) -> #(unit_state.State, List(Out)) {
  let #(summoned, frames, refused) =
    summoned_unit.stance_picked(
      state: entered.summoned,
      unit_id: choice.unit_id,
      bits: choice.stance,
      now_ms: now.monotonic_ms,
    )
  let logged = case refused {
    Some(why) -> [
      out.Log(
        level: LogWarning,
        text: "0x68E for unit "
          <> int.to_string(choice.unit_id)
          <> " and stance "
          <> int.to_string(choice.stance)
          <> " changes nothing: "
          <> why,
      ),
    ]
    None -> []
  }
  #(
    unit_state.State(..entered, summoned:),
    list.append(logged, list.map(frames, out.Write)),
  )
}

/// The owner's 0x73, a press of a command button of its pet bar.
fn commanded(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  press press: PetCommandPressed,
) -> #(unit_state.State, List(Out)) {
  let ordered = fn(summoned) { #(unit_state.State(..entered, summoned:), []) }
  case
    summoned_unit.command(
      state: entered.summoned,
      tables: unit_settings.tables,
      bar: press.bar,
      slot: press.slot,
    )
  {
    Ok(summoned_unit.AttackButton) ->
      ordered(summoned_unit.attack_pressed(
        state: entered.summoned,
        held: entered.held_target,
        picture: entered.shown,
        faction: connection_casting.faction_of(entered:),
        owner_unit_id: entered.unit_id,
      ))
    Ok(summoned_unit.StopButton) ->
      ordered(summoned_unit.stop_pressed(
        state: entered.summoned,
        held: entered.held_target,
        owner: movement.place(entered.movement),
      ))
    Ok(summoned_unit.DismissAllButton) ->
      connection_casting.dismissed(
        entered:,
        unit_settings:,
        now:,
        unit_ids: list.map(
          summoned_unit.bots(state: entered.summoned),
          fn(running) { running.summon.unit_id },
        ),
      )
    Ok(summoned_unit.DismissButton)
    | Ok(summoned_unit.GoToButton(..))
    | Error(Nil) ->
      not_shown(entered:, message: "0x73", bar: press.bar, slot: press.slot)
  }
}

/// The owner's 0x68A, a press of one pet's own dismiss.
fn button_used(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  press press: PetButtonPressed,
) -> #(unit_state.State, List(Out)) {
  case
    summoned_unit.own_dismiss(
      state: entered.summoned,
      tables: unit_settings.tables,
      bar: press.bar,
      slot: press.slot,
    )
  {
    Ok(unit_id) ->
      connection_casting.dismissed(entered:, unit_settings:, now:, unit_ids: [
        unit_id,
      ])
    Error(Nil) ->
      not_shown(entered:, message: "0x68A", bar: press.bar, slot: press.slot)
  }
}

fn not_shown(
  entered entered: unit_state.State,
  message message: String,
  bar bar: Int,
  slot slot: Int,
) -> #(unit_state.State, List(Out)) {
  #(entered, [
    out.Log(
      level: LogWarning,
      text: message
        <> " of bar "
        <> int.to_string(bar)
        <> " slot "
        <> int.to_string(slot)
        <> ", which the unit's pet bars do not show",
    ),
  ])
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
    bot_step.Placed(place:) -> #(
      entered,
      connection_casting.bot_told(
        entered:,
        bot_unit_id: unit_id,
        frame: connection_frames.placed_frame(
          entered:,
          unit_id:,
          place:,
          at_ms: now_ms,
          replaces_route: False,
        ),
        news: unit_news.CreaturePlaced(place:, at_ms: now_ms),
      ),
    )
    bot_step.CastStarted(cast_id:, spell4_id:, target:) ->
      started(
        entered:,
        bot_unit_id: unit_id,
        cast_id:,
        spell4_id:,
        parent: None,
        target_unit_id: option.unwrap(target, unit_id),
        place:,
      )
    bot_step.Ended(cast_id:) -> #(
      entered,
      connection_casting.bot_finished(entered:, bot_unit_id: unit_id, cast_id:),
    )
    bot_step.Struck(
      cast_id:,
      spell4_id:,
      damage_effect_id:,
      unit_id: target_unit_id,
      life:,
    ) ->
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
        spell4_id:,
        damage_effect_id:,
      )
    bot_step.Swept(
      cast_id:,
      phase:,
      parent:,
      row:,
      spell4_id:,
      damage_effect_id:,
    ) ->
      swept(
        entered:,
        unit_settings:,
        now:,
        bot_unit_id: unit_id,
        place:,
        cast_id:,
        phase:,
        parent:,
        row:,
        spell4_id:,
        damage_effect_id:,
      )
    // The shield's spell is cast at its caster (`Spell4TargetMechanics.targetType` 2), and
    // its go lists the owner.
    bot_step.Shielded(parent:, shield:) -> {
      let #(child, entered, announced) =
        child_started(
          entered:,
          bot_unit_id: unit_id,
          spell4_id: shield.spell4_id,
          parent:,
          target_unit_id: unit_id,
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
          heal: shield.heal,
          area_effects: shield.area_effects,
        )
      #(entered, list.append(announced, gone))
    }
    // The step says when to wake at each input, so the bot's timer often runs already, and
    // the service shell ends a process that starts a running timer.
    bot_step.Wait(after_ms:) ->
      case summoned_unit.timer(running:) {
        Some(timer) -> #(entered, [
          out.CancelTimer(timer:),
          out.StartTimer(timer:, after_ms:),
        ])
        None -> #(entered, [])
      }
  }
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
      ancestors: option.values([parent]),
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

/// A cast the bot's cast of `parent` starts at a unit, as `started`, with the id it took.
fn child_started(
  entered entered: unit_state.State,
  bot_unit_id bot_unit_id: Int,
  spell4_id spell4_id: Spell4Id,
  parent parent: Spell4Id,
  target_unit_id target_unit_id: Int,
  place place: Place,
) -> #(Int, unit_state.State, List(Out)) {
  let cast_id = next_cast_id(entered:)
  let #(entered, announced) =
    started(
      entered:,
      bot_unit_id:,
      cast_id:,
      spell4_id:,
      parent: Some(parent),
      target_unit_id:,
      place:,
    )
  #(cast_id, entered, announced)
}

/// A channel's pulse: its go names the creatures of the area around the bot, with no effect
/// info, and marks each as chosen by the area; a child cast on each strikes it. The client counts the channel's gos before its
/// 0x7fe (`cast.channel_sequence`), so the go is sent though the area holds nobody.
fn swept(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  bot_unit_id bot_unit_id: Int,
  place place: Place,
  cast_id cast_id: Int,
  phase phase: Int,
  parent parent: Spell4Id,
  row row: area.Row,
  spell4_id spell4_id: Spell4Id,
  damage_effect_id damage_effect_id: Spell4EffectsId,
) -> #(unit_state.State, List(Out)) {
  let foes =
    foes_around(entered:, bot_unit_id:, place:, row:, now_ms: now.monotonic_ms)
  let go =
    cast_frame.go_message(
      cast_id:,
      phase:,
      place:,
      area_effects: set.new(),
      in_area: list.map(foes, fn(foe) { foe.0 }),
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
    let #(child, entered, announced) =
      child_started(
        entered:,
        bot_unit_id:,
        spell4_id:,
        parent:,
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

/// The creatures the area around the bot strikes, each with its life: of those the owner may
/// hurt, whether or not they fight the owner, the ones the area row selects, in its order. No
/// telegraph row names a bot's area spell, so the row alone says who is inside.
fn foes_around(
  entered entered: unit_state.State,
  bot_unit_id bot_unit_id: Int,
  place place: Place,
  row row: area.Row,
  now_ms now_ms: Int,
) -> List(#(Int, Int)) {
  shown.candidates(
    picture: entered.shown,
    faction: connection_casting.faction_of(entered:),
    caster_unit_id: bot_unit_id,
    now_ms:,
  )
  // The order is by distance, which reads no seed.
  |> area.select_ordered(
    centre: area.pose_of(place:),
    row:,
    inside: area.InsideRow,
    seed: 0,
  )
  |> list.filter_map(fn(unit_id) {
    shown.life_of(picture: entered.shown, unit_id:)
    |> result.map(fn(life) { #(unit_id, life) })
  })
}
