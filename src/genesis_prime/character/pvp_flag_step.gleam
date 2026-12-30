//// The character's side of the PvP flag: the client's wish and the flag's timer, decided by
//// genesis_prime/character/pvp_flag and carried out.
////
//// ```
//// 0x173 ─▶ pvp_flag ─▶ 0x13E or 0x13D, the timer; the flags, when they change, to the unit
//// timer ─▶ pvp_flag ─▶ the flags to the unit, which writes 0x8BD
//// ```
////
//// - **The character holds the flag** since it lives through a map change, which ends the unit.
//// - **The flags are written into `character.loaded`** at each change, since the next stay's
////   unit is built from there.

import genesis_prime/character/barrier.{type Wait}
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_out.{
  type Out, Log, MovesDeadline, OfPvpFlag,
}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step
import genesis_prime/character/pvp_flag
import genesis_prime/data/message/pvp_flag_asked.{type PvpFlagAsked}
import genesis_prime/platform/step/step.{type Now, LogDebug}
import genesis_prime/platform/store/store
import genesis_prime/shared/unit/copy.{PvpFlagChanged}
import genesis_prime/shared/unit/unit_facts
import gleam/bool
import gleam/list
import gleam/option.{None, Some}

/// The player asked for its PvP flag on or off (0x173). A wish in combat is dropped: the
/// client sends none then (`opcode.0x173`, its own unit's word 0x2ac of `opcode.0x89a`).
pub fn asked(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  asked asked: PvpFlagAsked,
) -> #(State, List(Out)) {
  use <- bool.lazy_guard(when: facts.life.in_combat, return: fn() {
    dropped(state:, seq:, text: "a wish for the PvP flag in combat")
  })
  let pvp_flag_asked.PvpFlagSet(message:) = asked
  case
    pvp_flag.wished(
      flag: state.pvp_flag,
      on: message.on == 1,
      now_ms: now.monotonic_ms,
      off_ms: rules.numbers.pvp_flag_off_ms,
    )
  {
    None ->
      dropped(
        state:,
        seq:,
        text: "a wish for the PvP flag that changes nothing",
      )
    Some(decided) -> {
      let #(state, outs, copied) = carried(state:, decided:)
      character_step.intent_settled(
        state:,
        seq:,
        before: outs,
        frames: decided.frames,
        told: character_step.quiet,
        copied:,
      )
    }
  }
}

/// The intent is settled with a debug line and nothing else.
fn dropped(
  state state: State,
  seq seq: Int,
  text text: String,
) -> #(State, List(Out)) {
  character_step.answered_intent(
    state:,
    seq:,
    logged: [Log(level: LogDebug, text:)],
    frames: [],
  )
}

/// The flag's timer fired.
pub fn timer_fired(state state: State, now now: Now) -> #(State, List(Out)) {
  let #(state, outs, _) =
    carried(
      state:,
      decided: pvp_flag.due(flag: state.pvp_flag, now_ms: now.monotonic_ms),
    )
  #(state, outs)
}

/// The decision but its frames: the flag is held, its timer moved and, when the flags changed,
/// the character's row takes them and the unit is copied them, with the wait an intent has on
/// that copy.
fn carried(
  state state: State,
  decided decided: pvp_flag.Decided,
) -> #(State, List(Out), List(Wait)) {
  let moves =
    list.map(decided.moves, fn(move) { MovesDeadline(timer: OfPvpFlag, move:) })
  let pvp_flags = pvp_flag.bits(flag: decided.flag)
  let state = State(..state, pvp_flag: decided.flag)
  case pvp_flags == state.loaded.pvp_flags {
    True -> #(state, moves, [])
    False -> {
      let #(state, copied, wait) =
        character_step.copy_sent(
          state: State(
            ..state,
            loaded: store.Character(..state.loaded, pvp_flags:),
          ),
          change: PvpFlagChanged(pvp_flags:),
          before: [],
        )
      #(state, [copied, ..moves], [wait])
    }
  }
}
