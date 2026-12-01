//// A scripted client's fight: it presses one ability of its bag at a unit it
//// faces until the unit's death is read. Time moves only by the `advance` the caller
//// passes, which moves the clock the server's timers run on by that many milliseconds,
//// so a fight waits on the server's frames and never on a fixed time.

import bots/game_client
import bots/quest_bot
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/bool
import gleam/int
import gleam/list
import gleam/string

/// The cast time of Paralytic Surge (Spell4 42352, castTime 0): its go is due at
/// the press.
pub const paralytic_surge_cast_ms = 0

/// How long a hit of Paralytic Surge lasts after its go: the cast ends, with its 0x7fe,
/// when the node of its second effect, Spell4Effects 96126, ends at its durationTime
/// (`Spell4Effects.durationTime`, 2700 ms).
pub const paralytic_surge_lingers_ms = 2700

/// The Spell4Base of Paralytic Surge (Spell4 42352's spell4BaseId), the item the Medic's
/// bag slot 2 holds (`opcode.0x111.ability_bag`).
pub const paralytic_surge_spell4_base_id = 26_543

/// The ability a fight presses: its slot in the ability bag (the bag index of a press),
/// the Spell4's `castTime` that the clock runs before its go, and how long a hit of it
/// lasts after its go.
pub type Ability {
  Ability(bag_index: Int, cast_ms: Int, lingers_ms: Int)
}

/// Paralytic Surge as the Medic of the marker ring holds it, in bag slot 2.
pub const paralytic_surge =
  Ability(
    bag_index: 2,
    cast_ms: paralytic_surge_cast_ms,
    lingers_ms: paralytic_surge_lingers_ms,
  )

/// How long the bot lets the clock run after a press that did not kill, before it presses
/// again: the hit's lingering, or the spell's own recharge when that is longer. The
/// caller gives the recharge: the Spell4's `spellCoolDown` its rows hold (25 000 ms on
/// the client's own row 42352, 0 on a row whose recharge a test plants away).
fn between_presses_ms(
  ability ability: Ability,
  recharge_ms recharge_ms: Int,
) -> Int {
  int.max(ability.lingers_ms, recharge_ms)
}

/// A press the server refused (0x7fc), with the result of each refusal: a caster that
/// is dead or stunned, a target out of range or a cooldown still running gets no go, so
/// no frame the fight waits for would ever come. It holds every frame the fight read,
/// the refusal's among them, and the bytes read beyond them.
pub type Refused {
  Refused(
    client_cast_id: Int,
    results: List(Int),
    frames: List(Frame),
    have: BitArray,
  )
}

/// The results of the refusals (0x7fc) of the press with this client cast id among the
/// frames.
pub fn refusals_in(
  frames frames: List(Frame),
  cast_id cast_id: Int,
) -> List(Int) {
  list.filter_map(game_client.casts_in(frames:), fn(event) {
    case event {
      game_client.CastRefused(client_cast_id:, result:, ..)
        if client_cast_id == cast_id
      -> Ok(result)
      _ -> Error(Nil)
    }
  })
}

/// Presses the ability at the unit, facing it, until its death is read, and
/// gives every frame read and the bytes beyond, or the press the server refused. A
/// press that neither struck the unit
/// nor was shown missing it (0x7fb) ends the test; a deflected press is pressed
/// again, since a creature of the client's rows deflects some strikes (the placed
/// Creature2 73492's defence holds a deflect chance of 0.02, so about one run in
/// six sees one in the nine presses its 117 health takes), each on the rolls of the
/// connection's own random seed.
pub fn presses_until_the_target_dies(
  ability ability: Ability,
  aim aim: fn(List(Frame)) -> Nil,
  reading reading: quest_bot.Reading,
  advance advance: fn(Int) -> Nil,
  recharge_ms recharge_ms: Int,
  game game: game_client.Game,
  have have: BitArray,
  target target: Int,
  cast_id cast_id: Int,
  seen seen: List(Frame),
) -> Result(#(List(Frame), BitArray), Refused) {
  presses_at_most(
    ability:,
    aim:,
    reading:,
    advance:,
    recharge_ms:,
    game:,
    have:,
    target:,
    cast_id:,
    seen:,
    presses: 1000,
  )
}

/// What the test shows when a press neither struck its target nor was shown missing it:
/// the gos of the press, the deaths read in the fight and the target's last health, so a
/// target that was already dead, or a go that selected no unit, names itself.
fn unstruck_message(
  target target: Int,
  cast_id cast_id: Int,
  pressed pressed: List(Frame),
  seen seen: List(Frame),
) -> String {
  let gos =
    list.map(game_client.go_targets_in(frames: pressed), fn(go) {
      "go of cast "
      <> int.to_string(go.0)
      <> " on units ["
      <> string.join(list.map(go.1, int.to_string), " ")
      <> "]"
    })
  let deaths =
    list.map(game_client.deaths_in(frames: seen), fn(death) {
      "unit "
      <> int.to_string(death.0)
      <> case death.1 {
        True -> " dead"
        False -> " alive"
      }
    })
  let health =
    list.filter(game_client.health_in(frames: seen), fn(health) {
      health.0 == target
    })
    |> list.last
  let health = case health {
    Ok(#(_, health, dead)) ->
      int.to_string(health)
      <> case dead {
        True -> " (dead)"
        False -> ""
      }
    Error(Nil) -> "none read"
  }
  "a press facing the target strikes it or is shown missing it: the press with client cast id "
  <> int.to_string(cast_id)
  <> " at unit "
  <> int.to_string(target)
  <> " had the gos ["
  <> string.join(gos, ", ")
  <> "], the fight read the deaths ["
  <> string.join(deaths, ", ")
  <> "], and the target's last health read is "
  <> health
}

/// Whether the press opened a RapidTap threshold (0x816): the ability's first tap casts the
/// ability itself and strikes nothing, and each tap inside the threshold that follows casts
/// the next stage (`opcode.0x816`, `press`).
fn opened_a_threshold(pressed pressed: List(Frame)) -> Bool {
  game_client.thresholds_opened_in(frames: pressed) != []
}

/// Whether the fight's frames show the target struck or missed by a go, or the press opened
/// a threshold.
pub fn struck_or_missed(
  seen seen: List(Frame),
  pressed pressed: List(Frame),
  target target: Int,
) -> Bool {
  list.any(game_client.go_targets_in(frames: seen), fn(go) {
    list.contains(go.1, target)
  })
  || list.any(game_client.missed_in(frames: seen), fn(missed) {
    list.contains(missed.1, target)
  })
  || opened_a_threshold(pressed:)
}

/// The same, at most `presses` presses: the frames read and the bytes beyond, the
/// target's death among them or not, or the press the server refused.
pub fn presses_at_most(
  ability ability: Ability,
  aim aim: fn(List(Frame)) -> Nil,
  reading reading: quest_bot.Reading,
  advance advance: fn(Int) -> Nil,
  recharge_ms recharge_ms: Int,
  game game: game_client.Game,
  have have: BitArray,
  target target: Int,
  cast_id cast_id: Int,
  seen seen: List(Frame),
  presses presses: Int,
) -> Result(#(List(Frame), BitArray), Refused) {
  aim(seen)
  game_client.press_ability(
    game:,
    client_cast_id: cast_id,
    bag_index: ability.bag_index,
    target: 0,
  )
  let #(taken, have) = game_client.read_until_pong(game:, have:, number: 1)
  advance(ability.cast_ms)
  // Every strike of the press has landed once the clock has run its time, and the settled
  // read gives every frame the server wrote for it, however its processes order them.
  let #(went, have) = reading(game, have)
  let pressed = list.append(taken, went)
  let refused = refusals_in(frames: pressed, cast_id:)
  use <- bool.guard(
    when: refused != [],
    return: Error(Refused(
      client_cast_id: cast_id,
      results: refused,
      frames: list.append(seen, pressed),
      have:,
    )),
  )
  let seen = list.append(seen, pressed)
  assert struck_or_missed(seen:, pressed:, target:)
    as unstruck_message(target:, cast_id:, pressed:, seen:)
  let dead = list.contains(game_client.deaths_in(frames: seen), #(target, True))
  let at_zero =
    list.any(game_client.health_in(frames: seen), fn(health) {
      health == #(target, 0, True)
    })
  case dead, at_zero {
    True, _ -> Ok(#(seen, have))
    False, True -> {
      let #(more, have) =
        game_client.read_until(game:, have:, found: fn(more) {
          list.contains(game_client.deaths_in(frames: more), #(target, True))
        })
      Ok(#(list.append(seen, more), have))
    }
    False, False if presses <= 1 -> Ok(#(seen, have))
    False, False -> {
      advance(between_presses_ms(ability:, recharge_ms:))
      let #(later, have) = game_client.read_until_pong(game:, have:, number: 3)
      presses_at_most(
        ability:,
        aim:,
        reading:,
        advance:,
        recharge_ms:,
        game:,
        have:,
        target:,
        cast_id: cast_id + 1,
        seen: list.append(seen, later),
        presses: presses - 1,
      )
    }
  }
}
