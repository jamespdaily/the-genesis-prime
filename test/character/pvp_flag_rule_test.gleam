//// How the player's wish for the PvP flag (0x173) and the time until it goes off are decided
//// (`character/pvp_flag`, `pvp_flag_step`). Expected values come from these places.
//// - `opcode.0x173`: the client sends 0 only while flagged with no time running, else 1; a 1
////   while the time runs keeps the flag, and nothing is sent in combat.
//// - `opcode.0x13e`, `opcode.0x13d`: the client counts the time down and does not clear the
////   flag itself, so the server sends 0x8bd at the end; 0x13d ends the time shown.
//// - The length of the time is the server's marked guess, 300,000 ms
////   (`game_number.pvp_flag_off_ms`).

import character/quest/dorian_support
import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_out.{
  type Out, MovesDeadline, OfPvpFlag, ToUnit,
}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/character/pvp_flag.{type Flag, GoingOff, Off, On}
import genesis_prime/data/message/client_request
import genesis_prime/data/message/pvp_flag_asked
import genesis_prime/data/message/pvp_flag_set.{PvpFlagSet}
import genesis_prime/platform/socket/frame.{Frame}
import genesis_prime/platform/step/step
import genesis_prime/shared/deadline_timer.{
  CancelDeadlineTimer, StartDeadlineTimer,
}
import genesis_prime/shared/unit/copy
import genesis_prime/shared/unit/unit_facts
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/out as unit_out
import gleam/list
import gleam/option.{None}
import root/unit_take_support
import support/facts_support
import support/friendship_support
import support/message_support
import support/path_change_support
import support/path_unlock_support
import tools/owned_test

/// The message by which the unit hands the client's 0x173 to its character.
fn wish(on on: Int) -> character_message.Message {
  wish_with(on:, facts: facts_support.none())
}

/// The same with the facts the unit read.
fn wish_with(
  on on: Int,
  facts facts: unit_facts.Facts,
) -> character_message.Message {
  character_message.Forwarded(
    seq: 1,
    intent: intent_character.AfterUnit(
      client_request.PvpFlag(
        asked: pvp_flag_asked.PvpFlagSet(message: PvpFlagSet(on:)),
      ),
    ),
    facts:,
  )
}

/// The character's step for `message`, `after_ms` after the tests' clock.
fn stepped(
  state state: State,
  rules rules: Rules,
  message message: character_message.Message,
  after_ms after_ms: Int,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.after(ms: after_ms),
    message:,
  )
}

fn timer_moves(outs outs: List(Out)) -> List(deadline_timer.DeadlineTimer) {
  list.filter_map(outs, fn(out) {
    case out {
      MovesDeadline(timer: OfPvpFlag, move:) -> Ok(move)
      _ -> Error(Nil)
    }
  })
}

fn copies(outs outs: List(Out)) -> List(#(Int, copy.Change)) {
  list.filter_map(outs, fn(out) {
    case out {
      ToUnit(unit_message.Copy(revision:, change:, ..)) ->
        Ok(#(revision, change))
      _ -> Error(Nil)
    }
  })
}

pub fn the_flag_goes_on_at_once_and_off_after_its_time_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = friendship_support.a_player()
  let #(on, outs) = stepped(state:, rules:, message: wish(on: 1), after_ms: 0)
  assert copies(outs:) == [#(1, copy.PvpFlagChanged(pvp_flags: 1))]
    as "on at once: the unit is copied the flags"
  assert timer_moves(outs:) == [] as "no time runs while the flag is on"
  assert dorian_support.frames_of(outs:) == []
  assert on.loaded.pvp_flags == 1 as "the character holds the flags"
  // Turned off: the client is given the time, and the flag stays.
  let #(going, outs) =
    stepped(state: on, rules:, message: wish(on: 0), after_ms: 1000)
  assert dorian_support.frames_of(outs:)
    == [
      Frame(message_id: 0x013E, body: message_support.packed([#(32, 300_000)])),
    ]
    as "0x13e at the ask"
  assert copies(outs:) == [] as "still flagged"
  assert timer_moves(outs:) == [StartDeadlineTimer(after_ms: 300_000)]
  // 1 ms before the time: still on, and the timer waits for what is left.
  let fired = character_message.Timer(timer: character_message.PvpFlagTimer)
  let #(early, outs) =
    stepped(state: going, rules:, message: fired, after_ms: 300_999)
  assert copies(outs:) == [] as "still on 1 ms before"
  assert timer_moves(outs:) == [StartDeadlineTimer(after_ms: 1)]
  assert early.loaded.pvp_flags == 1
  // At the time: off, and the unit writes 0x8bd with 0.
  let #(off, outs) =
    stepped(state: early, rules:, message: fired, after_ms: 301_000)
  assert off.loaded.pvp_flags == 0
  assert timer_moves(outs:) == []
  let assert [#(revision, change)] = copies(outs:) as "one copy at the end"
  assert change == copy.PvpFlagChanged(pvp_flags: 0)
  assert revision == 2
  let unit = unit_take_support.entered()
  let #(_, unit_outs) =
    path_change_support.told_copy(
      unit:,
      unit_settings: unit_take_support.the_unit_settings(),
      revision:,
      change:,
    )
  let assert [frame] =
    list.filter_map(unit_outs, fn(out) {
      case out {
        unit_out.Write(frame) -> Ok(frame)
        _ -> Error(Nil)
      }
    })
    as "one frame to the player's client"
  assert frame
    == Frame(
      message_id: 0x08BD,
      body: message_support.packed([#(32, unit.unit_id), #(3, 0)]),
    )
    as "0x8bd with 0 at the time"
}

pub fn asking_again_keeps_the_flag_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = friendship_support.a_player()
  let #(on, _) = stepped(state:, rules:, message: wish(on: 1), after_ms: 0)
  let #(going, _) =
    stepped(state: on, rules:, message: wish(on: 0), after_ms: 1000)
  let #(kept, outs) =
    stepped(state: going, rules:, message: wish(on: 1), after_ms: 2000)
  assert dorian_support.frames_of(outs:)
    == [Frame(message_id: 0x013D, body: <<>>)]
    as "0x13d ends the time shown"
  assert timer_moves(outs:) == [CancelDeadlineTimer]
  assert copies(outs:) == [] as "the flag never left"
  assert kept.loaded.pvp_flags == 1
  // Each off starts a full time.
  let #(_, outs) =
    stepped(state: kept, rules:, message: wish(on: 0), after_ms: 200_000)
  assert timer_moves(outs:) == [StartDeadlineTimer(after_ms: 300_000)]
}

/// The client's senders (`0x140701090`, `0x1403b5ef0`) send nothing while its own unit is in
/// combat (word 0x2ac, `opcode.0x89a`), so a wish in combat changes nothing.
pub fn a_wish_in_combat_is_dropped_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, rules) = friendship_support.a_player()
  let #(on, _) = stepped(state:, rules:, message: wish(on: 1), after_ms: 0)
  let #(after, outs) =
    stepped(
      state: on,
      rules:,
      message: wish_with(
        on: 0,
        facts: path_unlock_support.facts(in_combat: True),
      ),
      after_ms: 1000,
    )
  assert after.pvp_flag == On && after.loaded.pvp_flags == 1
  assert dorian_support.frames_of(outs:) == []
    && copies(outs:) == []
    && timer_moves(outs:) == []
  assert list.any(outs, fn(out) {
    case out {
      character_out.Log(level: step.LogDebug, ..) -> True
      _ -> False
    }
  })
    as "a debug line"
}

type Wish {
  Wish(why: String, flag: Flag, on: Bool)
}

pub fn a_wish_that_changes_nothing_sends_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(
    [
      Wish("off and asked off, a wish that crossed with the timer", Off, False),
      Wish("on and asked on", On, True),
      Wish("going off and asked off", GoingOff(until_ms: 9000), False),
    ],
    fn(row) {
      assert pvp_flag.wished(
          flag: row.flag,
          on: row.on,
          now_ms: 1000,
          off_ms: 300_000,
        )
        == None
        as row.why
    },
  )
  // The same through the character: the intent is settled, with nothing for the client, the
  // unit or a timer.
  let #(state, rules) = friendship_support.a_player()
  let #(after, outs) =
    stepped(state:, rules:, message: wish(on: 0), after_ms: 0)
  assert after.pvp_flag == Off
  assert dorian_support.frames_of(outs:) == []
    && copies(outs:) == []
    && timer_moves(outs:) == []
  assert list.any(outs, fn(out) {
    case out {
      character_out.Log(level: step.LogDebug, ..) -> True
      _ -> False
    }
  })
    as "a debug line"
}
