//// A scripted client's fight: it presses one ability of its bag at a unit it
//// faces until the unit's death is read. Time moves only by the `advance` the caller
//// passes, which moves the clock the server's timers run on by that many milliseconds,
//// so a fight waits on the server's frames and never on a fixed time.

import bots/game_client
import bots/quest_bot
import bots/silence.{type Silence}
import bots/socket_failure
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/unit/cast/state as cast_state
import gleam/bool
import gleam/int
import gleam/list
import gleam/result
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
/// lasts after its go, and the most units one go of it strikes (0 where the bot holds no
/// limit, so every press must name its target).
pub type Ability {
  Ability(bag_index: Int, cast_ms: Int, lingers_ms: Int, strikes_most: Int)
}

/// Paralytic Surge as the Medic of the marker ring holds it, in bag slot 2.
pub const paralytic_surge =
  Ability(
    bag_index: 2,
    cast_ms: paralytic_surge_cast_ms,
    lingers_ms: paralytic_surge_lingers_ms,
    strikes_most: 0,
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
/// press that neither struck the unit nor was shown missing it (0x7fb) ends the test,
/// unless its go struck as many units as its area may or the death of its `caster` was
/// read in it; a deflected press is pressed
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
  caster caster: Int,
  target target: Int,
  cast_id cast_id: Int,
  seen seen: List(Frame),
  silence silence: Silence,
) -> Result(#(List(Frame), BitArray), Refused) {
  presses_at_most(
    ability:,
    aim:,
    reading:,
    advance:,
    recharge_ms:,
    game:,
    have:,
    caster:,
    target:,
    cast_id:,
    seen:,
    presses: 1000,
    silence:,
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

/// Whether the frames it is given show the target struck or missed by a go. A RapidTap
/// ability's first tap strikes too: its base proxies a Damage 1 spell (Spell4Effects 177146
/// to Spell4 70033, 83776 to 38767), so a press that struck nothing is excused only by its
/// caster's death (`presses_at_most`). The fight gives it the frames read after a press was
/// sent and no others (`presses_at_most`), so a go read before a press was sent never
/// answers it.
pub fn struck_or_missed(seen seen: List(Frame), target target: Int) -> Bool {
  list.any(game_client.go_targets_in(frames: seen), fn(go) {
    list.contains(go.1, target)
  })
  || list.any(game_client.missed_in(frames: seen), fn(missed) {
    list.contains(missed.1, target)
  })
}

/// Whether the frames answer a press at the target whose area strikes at most
/// `strikes_most` units (0 for no limit): the target is struck or missed, or a go of the
/// `caster` took as many units as the area may, those it struck and those its miss (0x7fb)
/// names, which leaves a unit in reach out of it. The caster's own casts are the pressed one,
/// which its 0x7fd confirms, and that one's children, whose 0x7ff names the caster. `started`
/// holds every frame the fight read, for either may come in a read before the cast's go.
pub fn answers_the_press(
  seen seen: List(Frame),
  started started: List(Frame),
  caster caster: Int,
  target target: Int,
  strikes_most strikes_most: Int,
) -> Bool {
  struck_or_missed(seen:, target:)
  || {
    let missed = game_client.missed_in(frames: seen)
    let own =
      list.filter_map(game_client.casts_in(frames: started), fn(event) {
        case event {
          game_client.CastStarted(cast_id:, caster_unit_id:, ..)
            if caster_unit_id == caster
          -> Ok(cast_id)
          game_client.CastConfirmed(server_cast_id:, ..) -> Ok(server_cast_id)
          _ -> Error(Nil)
        }
      })
    strikes_most > 0
    && list.any(game_client.go_targets_in(frames: seen), fn(go) {
      let deflected = list.key_filter(missed, go.0) |> list.flatten
      list.contains(own, go.0)
      && list.length(list.unique(list.append(go.1, deflected))) >= strikes_most
    })
  }
}

/// Whether the frames mark the unit dead (0x88c).
fn died_in(frames frames: List(Frame), unit unit: Int) -> Bool {
  list.contains(game_client.deaths_in(frames:), #(unit, True))
}

/// How a wait for evidence ended with none, and the state it ended in.
pub type Unfound(a) {
  /// The silence is `Final`: nothing was read.
  NothingRead(state: a)
  /// The silence is `Open` and its wait ran out after `wait_ms` milliseconds.
  RanOut(state: a, wait_ms: Int)
}

/// The state after the first read that satisfies `found`, where the silence is `Open`: it
/// reads again until a read does or the silence's wait, which began `since` milliseconds on
/// its clock, runs out. Evidence is judged before time, so a read that satisfies `found` in
/// the last moment of the wait counts. The end with no evidence comes back as the `Error`,
/// for the caller that has something else to try before it is the tool's timeout. The caller
/// asks only after a state that does not satisfy `found`.
pub fn waited_out(
  state state: a,
  silence silence: Silence,
  since since: Int,
  read read: fn(a) -> a,
  found found: fn(a) -> Bool,
) -> Result(a, Unfound(a)) {
  case
    silence.next(
      silence:,
      elapsed_ms: silence.clock(silence:) - since,
      news_decides: False,
    )
  {
    silence.PlanDecides -> Error(NothingRead(state:))
    silence.TimedOut(wait_ms:) -> Error(RanOut(state:, wait_ms:))
    silence.Pending -> {
      let state = read(state)
      case found(state) {
        True -> Ok(state)
        False -> waited_out(state:, silence:, since:, read:, found:)
      }
    }
  }
}

/// `waited_out` where a wait that ran out is the tool's timeout, which raises
/// `socket_failure.Silent` for `waiting_for`: never a game verdict. Where the silence is
/// `Final` nothing is read and the state as it is comes back as the `Error`, for the caller's
/// rule to decide from the absence.
pub fn waited(
  state state: a,
  silence silence: Silence,
  since since: Int,
  read read: fn(a) -> a,
  found found: fn(a) -> Bool,
  waiting_for waiting_for: String,
) -> Result(a, a) {
  waited_out(state:, silence:, since:, read:, found:)
  |> silent_when_out(waiting_for:)
}

/// A `waited_out` result with a wait that ran out turned into the tool's timeout, which
/// raises `socket_failure.Silent` for `waiting_for`, and a `Final` end into the state.
pub fn silent_when_out(
  waited waited: Result(a, Unfound(a)),
  waiting_for waiting_for: String,
) -> Result(a, a) {
  case waited {
    Ok(state) -> Ok(state)
    Error(NothingRead(state:)) -> Error(state)
    Error(RanOut(wait_ms:, ..)) ->
      socket_failure.fail(socket_failure.Silent(waiting_for:, wait_ms:))
  }
}

/// The frames the settled reads after a press hold until `found` holds of them (`waited`,
/// from now), and the bytes beyond; `Error` where the silence is `Final`, which reads none.
fn waited_for_frames(
  reading reading: quest_bot.Reading,
  game game: game_client.Game,
  have have: BitArray,
  silence silence: Silence,
  found found: fn(List(Frame)) -> Bool,
  waiting_for waiting_for: String,
) -> Result(#(List(Frame), BitArray), Nil) {
  waited(
    state: #([], have),
    silence:,
    since: silence.clock(silence:),
    read: fn(state) {
      let #(more, have) = reading(game, state.1)
      #(list.append(state.0, more), have)
    },
    found: fn(state) { found(state.0) },
    waiting_for:,
  )
  |> result.replace_error(Nil)
}

/// Whether the frames tell the state of the unit after a press: a 0x88c that marks it dead,
/// a 0x7FB miss on it, or its last 0x937 health read, which is above 0 (it lives) or marks it
/// dead. A guess of this bot's own, not a client rule: a health above 0 is a target that lives,
/// to be pressed again, and a health of 0 that marks no death, or no health read, tells
/// nothing yet. A miss is the server's whole answer to a deflected strike (`missed_message`
/// in `unit/cast/frame`, no health read goes with it): the unit was not struck, so it lives.
fn state_told(frames frames: List(Frame), unit unit: Int) -> Bool {
  died_in(frames:, unit:)
  || list.any(game_client.missed_in(frames:), fn(missed) {
    list.contains(missed.1, unit)
  })
  || case
    list.last(
      list.filter(game_client.health_in(frames:), fn(health) {
        health.0 == unit
      }),
    )
  {
    Ok(#(_, health, dead)) -> health > 0 || dead
    Error(Nil) -> False
  }
}

/// How the caller waits for a press to land: `ms` of its clock pass and it reads, from the
/// bytes it held beyond the last frame. It gives its state, the frames and the bytes beyond.
pub type Landing(state) =
  fn(state, Int, BitArray) -> #(state, List(Frame), BitArray)

/// The landing of a caller with no state of its own: the clock moves, then one read.
pub fn one_read(
  game game: game_client.Game,
  reading reading: quest_bot.Reading,
  advance advance: fn(Int) -> Nil,
) -> Landing(state) {
  fn(state, ms, have) {
    advance(ms)
    let #(frames, have) = reading(game, have)
    #(state, frames, have)
  }
}

/// `press_once` for a press the server may hold: one that comes with the queue window of a
/// recharge or a cast left, or less, is answered at its end (`0x1403b14c0`,
/// `cast_state.queue_window_ms`). On the caller's own clock that end comes only when it
/// advances, so where the silence is `Final` an unanswered press moves the clock on by the
/// window and is read once more. An `Open` silence has waited on the server's own clock.
pub fn press_through_a_hold(
  bag_index bag_index: Int,
  cast_ms cast_ms: Int,
  reading reading: quest_bot.Reading,
  state state: state,
  landing landing: Landing(state),
  heard heard: fn(state, List(Frame), BitArray) -> state,
  game game: game_client.Game,
  have have: BitArray,
  cast_id cast_id: Int,
  silence silence: Silence,
  answered answered: fn(List(Frame)) -> Bool,
  waiting_for waiting_for: String,
) -> #(state, List(Frame), BitArray) {
  let #(state, frames, have) =
    press_once(
      bag_index:,
      cast_ms:,
      reading:,
      state:,
      landing:,
      heard:,
      game:,
      have:,
      cast_id:,
      silence:,
      answered:,
      waiting_for:,
    )
  case answered(frames), silence {
    False, silence.Final -> {
      let #(state, late, have) =
        landing(state, cast_state.queue_window_ms, have)
      #(state, list.append(frames, late), have)
    }
    _, _ -> #(state, frames, have)
  }
}

/// One press of the ability in the bag slot at whatever the unit faces: every frame read for
/// it, after `cast_ms` on the clock, and the bytes beyond. Where `answered` does not hold of
/// them yet, the reads go on as long as the silence waits; the frames are given either way.
/// `heard` is handed the frames of each read `landing` did not make.
pub fn press_once(
  bag_index bag_index: Int,
  cast_ms cast_ms: Int,
  reading reading: quest_bot.Reading,
  state state: state,
  landing landing: Landing(state),
  heard heard: fn(state, List(Frame), BitArray) -> state,
  game game: game_client.Game,
  have have: BitArray,
  cast_id cast_id: Int,
  silence silence: Silence,
  answered answered: fn(List(Frame)) -> Bool,
  waiting_for waiting_for: String,
) -> #(state, List(Frame), BitArray) {
  game_client.press_ability(
    game:,
    client_cast_id: cast_id,
    bag_index:,
    target: 0,
  )
  let #(taken, have) = game_client.read_until_pong(game:, have:, number: 1)
  let state = heard(state, taken, have)
  // Every strike of the press has landed once the clock has run its time, and the settled
  // read gives every frame the server wrote for it, however its processes order them.
  let #(state, went, have) = landing(state, cast_ms, have)
  let pressed = list.append(taken, went)
  use <- bool.guard(when: answered(pressed), return: #(state, pressed, have))
  case
    waited_for_frames(
      reading:,
      game:,
      have:,
      silence:,
      found: fn(more) { answered(list.append(pressed, more)) },
      waiting_for:,
    )
  {
    Ok(#(more, have)) -> #(
      heard(state, more, have),
      list.append(pressed, more),
      have,
    )
    Error(Nil) -> #(state, pressed, have)
  }
}

/// The same, at most `presses` presses: the frames read and the bytes beyond, the
/// target's death among them or not, or the press the server refused.
///
/// A press is answered by a go or a miss on the target, a go that struck as many units as
/// its area may (`answers_the_press`), or a refusal of its client cast id, among the frames
/// read after its 0x9a was sent: its own read and, under an open silence, the reads it waits
/// for. The go (0x7f4) and the miss (0x7fb) carry the server's cast id and never
/// the client id the press sent, and a RapidTap press's damage go is a Proxy child's with an
/// id of its own, so the frames are told apart by when they were read and not by cast id. A go
/// of an earlier press that is read after this press was sent still answers it: a gap, held by
/// no test. The death of the `caster`, the unit that presses, among those frames answers it too:
/// a RapidTap press's damage is a Proxy child (Spell4Effects 177146: tickTime 0, delayTime 266)
/// that a timer starts 266 ms after the base go, and the caster's death cancels that timer
/// (`cast.died`, `cast_tick.left`), so a caster killed in between starts no child and the press
/// strikes nothing. The fight then presses again, the server refuses the dead caster's press
/// (`CasterCannotBeDead`, `unit/cast/press.gleam` `verdict`, Spell4 32078's caster conditions
/// row 43) and the fight ends with that refusal. The deaths and the health the fight reads
/// are of every frame it has read.
pub fn presses_at_most(
  ability ability: Ability,
  aim aim: fn(List(Frame)) -> Nil,
  reading reading: quest_bot.Reading,
  advance advance: fn(Int) -> Nil,
  recharge_ms recharge_ms: Int,
  game game: game_client.Game,
  have have: BitArray,
  caster caster: Int,
  target target: Int,
  cast_id cast_id: Int,
  seen seen: List(Frame),
  presses presses: Int,
  silence silence: Silence,
) -> Result(#(List(Frame), BitArray), Refused) {
  aim(seen)
  // Under an open silence the go, the miss or the refusal of the press may come in a later
  // read: the read that holds none of them is pending until the silence's wait ends.
  let answered = fn(frames) {
    refusals_in(frames:, cast_id:) != []
    || answers_the_press(
      seen: frames,
      started: list.append(seen, frames),
      caster:,
      target:,
      strikes_most: ability.strikes_most,
    )
    || died_in(frames:, unit: caster)
  }
  let #(_, pressed, have) =
    press_once(
      bag_index: ability.bag_index,
      cast_ms: ability.cast_ms,
      reading:,
      state: Nil,
      landing: one_read(game:, reading:, advance:),
      heard: fn(state, _, _) { state },
      game:,
      have:,
      cast_id:,
      silence:,
      answered:,
      waiting_for: "a go or miss on unit "
        <> int.to_string(target)
        <> " from the press with client cast id "
        <> int.to_string(cast_id),
    )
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
  assert answered(pressed)
    as unstruck_message(target:, cast_id:, pressed:, seen:)
  // After a press that is not the last, a target neither dead nor at 0 nor seen to live is
  // pending under an open silence, so a press is not pressed again on a quiet read.
  let #(seen, have) = case
    presses > 1
    && !state_told(frames: pressed, unit: target)
    && !died_in(frames: seen, unit: target)
  {
    False -> #(seen, have)
    True ->
      case
        waited_for_frames(
          reading:,
          game:,
          have:,
          silence:,
          found: fn(more) { state_told(frames: more, unit: target) },
          waiting_for: "a health read or death of unit "
            <> int.to_string(target)
            <> " after the press with client cast id "
            <> int.to_string(cast_id),
        )
      {
        Ok(#(more, have)) -> #(list.append(seen, more), have)
        Error(Nil) -> #(seen, have)
      }
  }
  let dead = died_in(frames: seen, unit: target)
  let at_zero =
    list.any(game_client.health_in(frames: seen), fn(health) {
      health == #(target, 0, True)
    })
  case dead, at_zero {
    True, _ -> Ok(#(seen, have))
    False, True -> {
      // The target's health is 0 and its death frame is still to come. It never comes when
      // the caster itself died (`cast.died`, in the server's cast rule, ends the caster's own
      // casts) or when the server has nothing more to write: the wait ends at the target's
      // death, the caster's, or under `Final` at once, and the caller judges from the frames.
      let ended = fn(frames) {
        died_in(frames:, unit: target) || died_in(frames:, unit: caster)
      }
      let #(more, have) = case
        waited_for_frames(
          reading:,
          game:,
          have:,
          silence:,
          found: fn(more) { ended(list.append(seen, more)) },
          waiting_for: "the death of unit "
            <> int.to_string(target)
            <> " after its health of 0, or of the caster, unit "
            <> int.to_string(caster),
        )
      {
        Ok(read) -> read
        Error(Nil) -> #([], have)
      }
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
        caster:,
        target:,
        cast_id: cast_id + 1,
        seen: list.append(seen, later),
        presses: presses - 1,
        silence:,
      )
    }
  }
}
