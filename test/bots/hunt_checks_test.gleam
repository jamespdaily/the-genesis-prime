//// The five checks a hunting bot prints (`bots/sitting_bot/hunt_checks`): target, weapons,
//// auto-attack, stop and kill, each PASS, FAIL or NOT SEEN from what the bot sent and what the
//// server told it. Times are milliseconds since the sitting began.
////
//// Expected verdicts come from the client's own behaviour and the server's rule for it
//// (`cast.default_attack`): one 0xE3 casts one attack at the held target, and the server
//// repeats nothing. The press is answered within 2 s, the stop is judged 3 s after the last
//// press, and the cooldown results are 14 to 16 (the client's CastResult).

import bots/sitting_bot/cast_checks.{Fail, NotSeen, Pass}
import bots/sitting_bot/hunt
import bots/sitting_bot/hunt_checks.{
  type State, AutoAttack, Kill, Stop, Target, Weapons,
}
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import tools/owned_test

/// The bot's unit id, the creature it hunts and the creature's unit.
const own = 0x3001

const hunted = 24_099

const creature_unit = 11

/// A hunter's checks.
fn hunter() -> State {
  hunt_checks.new(own_unit_id: own, creature_id: Some(hunted), watching: None)
}

/// A watcher's checks of the player named "Hunter".
fn watcher() -> State {
  hunt_checks.new(
    own_unit_id: 0x3002,
    creature_id: None,
    watching: Some("Hunter"),
  )
}

fn targeted(
  state state: State,
  unit_id unit_id: Int,
  at_ms at_ms: Int,
) -> State {
  hunt_checks.sent(state:, sent: hunt_checks.Targeted(unit_id:), at_ms:)
}

fn pressed(state state: State, at_ms at_ms: Int) -> State {
  hunt_checks.sent(state:, sent: hunt_checks.Pressed, at_ms:)
}

/// The bot's own cast start at the unit.
fn started(
  state state: State,
  at_unit at_unit: Int,
  at_ms at_ms: Int,
) -> State {
  hunt_checks.heard(
    state:,
    heard: hunt_checks.CastStart(caster_unit_id: own, target_unit_id: at_unit),
    at_ms:,
  )
}

fn refused(state state: State, result result: Int, at_ms at_ms: Int) -> State {
  hunt_checks.heard(state:, heard: hunt_checks.CastRefused(result:), at_ms:)
}

fn died(state state: State, unit_id unit_id: Int, at_ms at_ms: Int) -> State {
  hunt_checks.heard(state:, heard: hunt_checks.Died(unit_id:), at_ms:)
}

/// What the check says at `now_ms`, as the verdict and whether its reason holds `word`.
fn says(
  state state: State,
  check check: hunt_checks.Check,
  now_ms now_ms: Int,
  word word: String,
) -> #(cast_checks.Verdict, Bool) {
  let outcome = hunt_checks.outcome(state:, check:, now_ms:)
  #(outcome.verdict, string.contains(outcome.reason, word))
}

pub fn the_five_hunt_checks_say_pass_fail_or_not_seen_test() -> Nil {
  use <- owned_test.run(5000)
  // Target: the 0x185 is followed by a cast start of the bot's at that unit.
  let fresh = hunter()
  assert says(fresh, Target, 5000, "24099") == #(NotSeen, True)
    as "no creature shown, no target sent: NOT SEEN, naming the Creature2 id"
  let aimed = targeted(fresh, unit_id: creature_unit, at_ms: 100)
  assert says(aimed, Target, 200, "") == #(NotSeen, True)
    as "a target with no cast yet is not judged"
  assert says(
      started(aimed, at_unit: creature_unit, at_ms: 1100),
      Target,
      1200,
      "",
    )
    == #(Pass, True)
    as "a cast start of the bot's at the target: PASS"
  assert says(refused(aimed, result: 91, at_ms: 1100), Target, 1200, "91")
    == #(Fail, True)
    as "the refusal 91, no target, after the send: FAIL"
  let other_caster =
    hunt_checks.heard(
      state: aimed,
      heard: hunt_checks.CastStart(
        caster_unit_id: 0x9999,
        target_unit_id: creature_unit,
      ),
      at_ms: 1100,
    )
  assert says(other_caster, Target, 1200, "").0 == NotSeen
    as "another unit's cast start says nothing of the bot's target"
  assert says(started(aimed, at_unit: 12, at_ms: 1100), Target, 1200, "").0
    == NotSeen
    as "nor does the bot's cast at another unit"
  // Auto-attack: each press is answered by a cast start, or its refusal.
  assert says(aimed, AutoAttack, 5000, "").0 == NotSeen as "no press: NOT SEEN"
  let one =
    pressed(aimed, at_ms: 1000) |> started(at_unit: creature_unit, at_ms: 1100)
  assert says(one, AutoAttack, 1200, "").0 == Pass
    as "a press with a start: PASS"
  let two =
    one
    |> pressed(at_ms: 2000)
    |> started(at_unit: creature_unit, at_ms: 2100)
  assert says(two, AutoAttack, 2200, "").0 == Pass
    as "each of two presses answered: PASS"
  let waiting = pressed(aimed, at_ms: 1000)
  assert says(waiting, AutoAttack, 2999, "").0 == NotSeen
    as "a press unanswered for 1999 ms is not yet judged"
  assert says(waiting, AutoAttack, 3000, "2 s") == #(Fail, True)
    as "no start and no refusal in 2 s: FAIL"
  let cooled = two |> pressed(at_ms: 3000) |> refused(result: 15, at_ms: 3100)
  assert says(cooled, AutoAttack, 3200, "1 cooldown refusal") == #(Pass, True)
    as "a cooldown refusal is counted and is no FAIL"
  assert says(
      waiting |> refused(result: 285, at_ms: 1100),
      AutoAttack,
      1200,
      "285",
    )
    == #(Fail, True)
    as "a refusal that is no cooldown: FAIL, naming it"
  // The client's own check refuses a press out of the spell's range (105) before it sends, and
  // the bot does not measure the range: the reason says so, and only for that result.
  assert says(
      waiting |> refused(result: 105, at_ms: 1100),
      AutoAttack,
      1200,
      "the client sends nothing out of range",
    )
    == #(Fail, True)
    as "a refusal with 105: FAIL, and its reason says the client would have sent nothing"
  assert says(
      waiting |> refused(result: 285, at_ms: 1100),
      AutoAttack,
      1200,
      "the client sends nothing",
    )
    == #(Fail, False)
    as "a refusal with 285 says nothing of the client's range check"
  assert says(waiting |> refused(result: 14, at_ms: 1100), AutoAttack, 1200, "").0
    == Fail
    as "only cooldown refusals and no start at all: FAIL"
  // Stop: no start in 3 s after the last press.
  assert says(aimed, Stop, 9000, "").0 == NotSeen as "no press sent: NOT SEEN"
  assert says(one, Stop, 3999, "").0 == NotSeen
    as "3 s not yet over after the press"
  assert says(one, Stop, 4000, "no second cast started") == #(Pass, True)
    as "no second start in 3 s after the last press: PASS, and the reason allows the press's own"
  let repeating = one |> started(at_unit: creature_unit, at_ms: 2500)
  assert says(repeating, Stop, 2600, "repeats") == #(Fail, True)
    as "a start after the last press's own: FAIL, the server repeats"
  // Kill: the 0x88C of the hunted unit after a cast of the bot's on it.
  assert says(one |> died(unit_id: creature_unit, at_ms: 1500), Kill, 1600, "").0
    == Pass
    as "the hunted unit dies after the bot's cast: PASS"
  assert says(
      aimed |> died(unit_id: creature_unit, at_ms: 1500),
      Kill,
      1600,
      "",
    ).0
    == NotSeen
    as "it died with no cast of the bot's: NOT SEEN"
  assert says(one |> died(unit_id: 12, at_ms: 1500), Kill, 1600, "").0
    == NotSeen
    as "another unit's death is not the kill"
  assert says(
      hunt_checks.ended(state: one, ending: hunt.TimedOut, at_ms: 120_000),
      Kill,
      120_000,
      "",
    ).0
    == Fail
    as "the deadline with the creature alive: FAIL"
  assert says(
      hunt_checks.ended(state: one, ending: hunt.OwnDeath, at_ms: 5000),
      Kill,
      5000,
      "",
    ).0
    == NotSeen
    as "the bot's own death: NOT SEEN"
  assert says(
      hunt_checks.ended(state: fresh, ending: hunt.TimedOut, at_ms: 120_000),
      Kill,
      120_000,
      "",
    ).0
    == NotSeen
    as "a deadline with no creature ever targeted: NOT SEEN"
  // Weapons: only another player tells it, by the stat of the hunter's unit.
  assert says(hunter(), Weapons, 5000, "the server tells only other players")
    == #(NotSeen, True)
    as "with no --weapons-of: NOT SEEN, and why"
  let shown =
    hunt_checks.heard(
      state: watcher(),
      heard: hunt_checks.Shown(unit_id: 7, name: "Hunter"),
      at_ms: 10,
    )
  let weapons = fn(state, unit_id, sheathed, at_ms) {
    hunt_checks.heard(
      state:,
      heard: hunt_checks.WeaponsOf(unit_id:, sheathed:),
      at_ms:,
    )
  }
  assert says(watcher(), Weapons, 5000, "never shown").0 == NotSeen
    as "a hunter never shown to the watcher: NOT SEEN"
  assert says(
      shown |> weapons(7, 0, 20) |> weapons(7, 1, 900),
      Weapons,
      1000,
      "",
    ).0
    == Pass
    as "drawn, then sheathed: PASS"
  assert says(
      shown |> weapons(7, 0, 20) |> weapons(7, 2, 900),
      Weapons,
      1000,
      "",
    ).0
    == Pass
    as "drawn, then any non-zero value: sheathed, PASS (the client reads any non-zero as sheathed)"
  assert says(shown |> weapons(7, 1, 900), Weapons, 1000, "").0 == Fail
    as "sheathed only: FAIL"
  assert says(shown, Weapons, 1000, "").0 == Fail as "no change at all: FAIL"
  assert says(
      shown |> weapons(8, 0, 20) |> weapons(7, 1, 900),
      Weapons,
      1000,
      "",
    ).0
    == Fail
    as "another unit's draw is not the hunter's"
  // The lines.
  let lines = hunt_checks.lines(state: hunter(), now_ms: 500)
  assert list.map(lines, fn(line) {
      string.split(line, ":") |> list.first |> option.from_result
    })
    == [
      Some("hunt target"),
      Some("hunt weapons"),
      Some("hunt auto-attack"),
      Some("hunt stop"),
      Some("hunt kill"),
    ]
    as "the hunter's five lines in order"
  assert list.all(lines, string.contains(_, ": NOT SEEN. "))
    as "each reads `name: WORD. reason`"
  let watching = hunt_checks.lines(state: watcher(), now_ms: 500)
  assert list.length(watching) == 1
    && list.all(watching, string.starts_with(_, "hunt weapons: "))
    as "a bot that only watches prints the weapons line alone"
}

pub fn a_closed_connection_leaves_the_unfinished_checks_not_seen_with_the_reason_test() -> Nil {
  use <- owned_test.run(5000)
  let reason = "the server closed the connection"
  let closed_at = fn(state, now_ms) {
    let state = hunt_checks.closed(state:, reason:)
    list.map([Target, Weapons, AutoAttack, Stop, Kill], fn(check) {
      hunt_checks.outcome(state:, check:, now_ms:)
    })
  }
  // Each check still open is NOT SEEN with the closing reason; weapons keeps its own reason
  // of a bot that watches no one.
  let assert [target, weapons, press, stop, kill] = closed_at(hunter(), 500)
  assert target.verdict == NotSeen && string.contains(target.reason, reason)
    as "nothing sent: target NOT SEEN with the reason"
  assert weapons.verdict == NotSeen
    && string.contains(weapons.reason, "the server tells only other players")
    as "weapons keeps its own reason"
  assert press.verdict == NotSeen && string.contains(press.reason, reason)
    as "nothing sent: auto-attack NOT SEEN with the reason"
  assert stop.verdict == NotSeen && string.contains(stop.reason, reason)
    as "nothing sent: stop NOT SEEN with the reason"
  assert kill.verdict == NotSeen && string.contains(kill.reason, reason)
    as "nothing sent: kill NOT SEEN with the reason"
  let aimed = targeted(hunter(), unit_id: creature_unit, at_ms: 100)
  let assert [target, _, _, _, _] = closed_at(aimed, 500)
  assert target.verdict == NotSeen && string.contains(target.reason, reason)
    as "a target with no cast yet: NOT SEEN with the reason"
  let waiting = pressed(aimed, at_ms: 1000)
  let assert [_, _, press, stop, _] = closed_at(waiting, 1500)
  assert press.verdict == NotSeen && string.contains(press.reason, reason)
    as "a press unanswered when the connection closed is not a FAIL"
  assert stop.verdict == NotSeen && string.contains(stop.reason, reason)
    as "a stop not yet judged: NOT SEEN with the reason"
  let one = waiting |> started(at_unit: creature_unit, at_ms: 1100)
  let assert [target, _, press, stop, kill] = closed_at(one, 1500)
  assert target.verdict == Pass as "a finished target check keeps its PASS"
  assert press.verdict == Pass as "and the auto-attack its PASS"
  assert stop.verdict == NotSeen && string.contains(stop.reason, reason)
    as "the stop, not yet 3 s on, is NOT SEEN with the reason"
  assert kill.verdict == NotSeen && string.contains(kill.reason, reason)
    as "the kill, the creature not dead, is NOT SEEN with the reason"
  let refused_285 = waiting |> refused(result: 285, at_ms: 1100)
  let assert [_, _, press, _, _] = closed_at(refused_285, 1500)
  assert press.verdict == Fail as "a refusal already read stays a FAIL"
  let killed = one |> died(unit_id: creature_unit, at_ms: 1300)
  let assert [_, _, _, _, kill] = closed_at(killed, 1500)
  assert kill.verdict == Pass as "a kill already read stays a PASS"
  // A watcher whose connection closed before the hunter's weapons moved.
  let shown =
    hunt_checks.heard(
      state: watcher(),
      heard: hunt_checks.Shown(unit_id: 7, name: "Hunter"),
      at_ms: 10,
    )
  let assert [_, weapons, _, _, _] = closed_at(shown, 500)
  assert weapons.verdict == NotSeen && string.contains(weapons.reason, reason)
    as "the hunter shown and no stat read when the connection closed: NOT SEEN with the reason"
  let assert [_, weapons, _, _, _] = closed_at(watcher(), 500)
  assert weapons.verdict == NotSeen && string.contains(weapons.reason, reason)
    as "the hunter never shown: NOT SEEN, and the reason is kept"
}
