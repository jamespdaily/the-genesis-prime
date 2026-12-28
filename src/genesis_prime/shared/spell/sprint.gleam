//// The sprint of a player, in two forms. Out of combat the server's own cast of Spell4 80529
//// runs, which raises the client's speed multiplier (property 100) by 0.5
//// (`sprint.spell_effects`); in combat the client's key casts Spell4 1316 and the server starts
//// that cast for it.
////
//// ```
//// 0x63B setting ───┐
//// 0x17E key ───────┤                                ┌▶ StartCast | EndCast (80529)
//// combat flag ─────┼─▶ take(state, input) ─▶ state, ┤
//// death, arrival ──┤                                └▶ StartCombatCast | EndCombatCast (1316)
//// combat cast gone ┘
//// ```
////
//// - **The setting.** Until the connection's first 0x63B the setting is the client's own default,
////   Sprint (2); 0 is Walk and 1 is Run (`opcode.0x63b`). It is the connection's: a unit leaves
////   it for the next stay (`unit_carried`), so a map change does not reset it.
//// - **When the cast runs.** The unit is alive and out of combat, and the setting is Sprint, or
////   Run with the key down. Text 687255 says combat stops the free sprint
////   (`sprint.out_of_combat`).
//// - **The key out of combat.** At Run the client sends 0x17E 1 when the key goes down and 0
////   when it goes up; at Sprint out of combat it sends none (`opcode.0x17e`), so a key frame at
////   any other setting is ignored and never held for a later setting.
//// - **The key in combat.** At every setting the client sends 0x17E 1 when the key goes down
////   and 0 when it goes up (`sprint.in_combat`: the setting is not checked). The press asks for
////   the combat cast (`StartCombatCast`) once, a second press while it stands asks for nothing,
////   and the release ends it (`EndCombatCast`). A key already down when combat starts sends no
////   press, so no combat cast starts until the next one.
//// - **The combat cast's end.** The cast also ends when combat ends or the unit dies, and the
////   cast rule can end it on its own (a refused press, or its persistence: `CombatCastGone`
////   tells the rule it is gone). A marked guess: when combat ends while the key is held and the
////   cast lives, the server ends it at once and the free sprint follows by the setting and the
////   key, since the client's own rule for that moment is not known (Jim's decision of
////   2026-12-04).
//// - **A guess.** Which of these moments the server starts and ends its own cast at is this
////   project's marked guess: the client does not say who casts Spell4 80529, nor when.
//// - **One cast of each.** The rule remembers whether each cast runs, so an input that changes
////   nothing asks for nothing: two presses give one `StartCast` or one `StartCombatCast`.

import genesis_prime/data/gap
import gleam/bool
import gleam/list

/// What the rule holds.
pub opaque type State {
  State(
    setting: Int,
    key_down: Bool,
    in_combat: Bool,
    alive: Bool,
    running: Bool,
    combat_cast: Bool,
  )
}

/// What the player rides, which picks the sprint's spell.
pub type Riding {
  OnFoot
  OnHoverboard
  OnMount
}

/// What happens to the sprint.
pub type Input {
  /// The client chose a move speed setting (0x63B).
  SettingChosen(setting: Int)
  /// The client pressed (True) or released (False) the sprint key (0x17E).
  KeyChanged(start: Bool)
  /// The unit entered or left a fight.
  CombatChanged(in_combat: Bool)
  /// The unit died.
  Died
  /// The unit arrived in the world or came back from death, with its combat flag.
  Arrived(in_combat: Bool)
  /// The combat cast ended by itself (its persistence), or never started (its press was
  /// refused): the rule holds it no longer and starts no effect for that.
  CombatCastGone
  /// The player got on a ride, off it, or onto another kind.
  RideChanged(riding: Riding)
}

/// What the shell does.
pub type Effect {
  /// Start the server's own cast of the ride's sprint.
  StartCast(riding: Riding)
  /// End it.
  EndCast(riding: Riding)
  /// Start the cast of the ride's sprint of the client's key in combat.
  StartCombatCast(riding: Riding)
  /// End it.
  EndCombatCast(riding: Riding)
}

/// A unit before its arrival and its client's 0x63B: the setting is Sprint, as the client's own
/// default is (`opcode.0x63b`).
pub fn new() -> State {
  starting(setting: sprint_setting)
}

/// A unit before its arrival that goes on from the setting its connection's last unit left
/// (`setting`): the setting is the connection's, and 0x63B changes it.
pub fn starting(setting setting: Int) -> State {
  State(
    setting:,
    key_down: False,
    in_combat: False,
    alive: False,
    running: False,
    combat_cast: False,
  )
}

const run_setting = 1

/// The Sprint setting, the client's own default (`opcode.0x63b`).
pub const sprint_setting = 2

/// Whether the combat cast of Spell4 1316 stands, as the rule holds it.
pub fn combat_cast(state state: State) -> Bool {
  state.combat_cast
}

/// The move speed setting the rule holds.
pub fn setting(state state: State) -> Int {
  state.setting
}

/// The rule: state and input in, new state and effects out. The combat cast's effect comes
/// before the free sprint's.
pub fn take(state state: State, input input: Input) -> #(State, List(Effect)) {
  let next = case input {
    SettingChosen(setting:) -> State(..state, setting:, key_down: False)
    KeyChanged(start:) ->
      case state.setting == run_setting || state.in_combat {
        True -> State(..state, key_down: start)
        False -> state
      }
    CombatChanged(in_combat:) -> State(..state, in_combat:)
    Died -> State(..state, alive: False, key_down: False)
    Arrived(in_combat:) ->
      State(
        ..state,
        in_combat:,
        alive: True,
        key_down: False,
        combat_cast: False,
      )
    CombatCastGone -> State(..state, combat_cast: False)
    RideChanged(..) -> state
  }
  let #(next, combat_effects) = combat_cast_taken(before: state, next:, input:)
  let wanted =
    next.alive
    && !next.in_combat
    && {
      next.setting == sprint_setting
      || { next.setting == run_setting && next.key_down }
    }
  case wanted == state.running {
    True -> #(next, combat_effects)
    False -> #(
      State(..next, running: wanted),
      list.append(combat_effects, [effect(start: wanted)]),
    )
  }
}

/// The combat cast after the input: a press of an alive unit in combat starts it unless it
/// stands, and the release, the end of combat and death end it when it stands.
fn combat_cast_taken(
  before before: State,
  next next: State,
  input input: Input,
) -> #(State, List(Effect)) {
  case input {
    KeyChanged(start: True) ->
      case next.alive && next.in_combat && !before.combat_cast {
        True -> #(State(..next, combat_cast: True), [StartCombatCast(OnFoot)])
        False -> #(next, [])
      }
    KeyChanged(start: False) | CombatChanged(in_combat: False) | Died ->
      case before.combat_cast {
        True -> #(State(..next, combat_cast: False), [EndCombatCast(OnFoot)])
        False -> #(next, [])
      }
    SettingChosen(..)
    | CombatChanged(in_combat: True)
    | Arrived(..)
    | CombatCastGone
    | RideChanged(..) -> #(next, [])
  }
}

fn effect(start start: Bool) -> Effect {
  use <- bool.guard(when: start, return: StartCast(OnFoot))
  EndCast(OnFoot)
}

/// What the sprint leaves undone, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Combat sprint",
      missing: "two effects of Spell4 1316 are not carried out: the Proc 89378, which casts the Daze sprint Spell4 40364 and is left out because its aim is not read (dataBits03 33), and Spell4Effects 136625, whose type 2 the client's effect switch has no case for; nothing is sent for either, as the client cannot say what they would do",
    ),
    gap.Entry(
      area: "Sprint",
      missing: "the sprint of a mounted player and of a hoverboard (the spells GameFormula 415 and 1227 name) is not read, a press while mounted is not refused, and the passive abilities that trigger on a sprint are not handled: no event of the cast rule fires a sprint's procs",
    ),
  ]
}
