//// The out-of-combat sprint of a player: when the server's own cast of Spell4 80529 runs, which
//// raises the client's speed multiplier (property 100) by 0.5 (`sprint.spell_effects`).
////
//// ```
//// 0x63B setting ─┐
//// 0x17E key ─────┤
//// combat flag ───┼─▶ take(state, input) ─▶ new state, [StartCast | EndCast]
//// death, arrival ┘
//// ```
////
//// - **The setting.** Until the connection's first 0x63B the setting is the client's own default,
////   Sprint (2); 0 is Walk and 1 is Run (`opcode.0x63b`). It is the connection's: a unit leaves
////   it for the next stay (`unit_carried`), so a map change does not reset it.
//// - **When the cast runs.** The unit is alive and out of combat, and the setting is Sprint, or
////   Run with the key down. In combat the client's key casts Spell4 1316 itself and text 687255
////   says combat stops the free sprint (`sprint.out_of_combat`).
//// - **The key.** At Run the client sends 0x17E 1 when the key goes down and 0 when it goes up;
////   at Sprint out of combat it sends none (`opcode.0x17e`), so a key frame at any other
////   setting is ignored and never held for a later setting.
//// - **A guess.** Which of these moments the server starts and ends its own cast at is this
////   project's marked guess: the client does not say who casts Spell4 80529, nor when.
//// - **One cast.** The rule remembers whether its cast runs, so an input that changes nothing
////   asks for nothing: two presses give one `StartCast`.

/// What the rule holds.
pub opaque type State {
  State(
    setting: Int,
    key_down: Bool,
    in_combat: Bool,
    alive: Bool,
    running: Bool,
  )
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
  /// The combat cast ended by itself, or never started.
  CombatCastGone
}

/// What the shell does.
pub type Effect {
  /// Start the cast of Spell4 80529.
  StartCast
  /// End it.
  EndCast
  /// Start the cast of Spell4 1316, the sprint of the client's key in combat.
  StartCombatCast
  /// End it.
  EndCombatCast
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
  )
}

const run_setting = 1

/// The Sprint setting, the client's own default (`opcode.0x63b`).
pub const sprint_setting = 2

/// Whether the combat cast of Spell4 1316 stands, as the rule holds it.
pub fn combat_cast(state _state: State) -> Bool {
  False
}

/// The move speed setting the rule holds.
pub fn setting(state state: State) -> Int {
  state.setting
}

/// The rule: state and input in, new state and effects out.
pub fn take(state state: State, input input: Input) -> #(State, List(Effect)) {
  let next = case input {
    SettingChosen(setting:) -> State(..state, setting:, key_down: False)
    KeyChanged(start:) ->
      case state.setting == run_setting {
        True -> State(..state, key_down: start)
        False -> state
      }
    CombatChanged(in_combat:) -> State(..state, in_combat:)
    Died -> State(..state, alive: False, key_down: False)
    Arrived(in_combat:) ->
      State(..state, in_combat:, alive: True, key_down: False)
    CombatCastGone -> state
  }
  let wanted =
    next.alive
    && !next.in_combat
    && { next.setting == sprint_setting || next.key_down }
  case wanted == state.running {
    True -> #(next, [])
    False -> #(State(..next, running: wanted), [effect(start: wanted)])
  }
}

fn effect(start start: Bool) -> Effect {
  case start {
    True -> StartCast
    False -> EndCast
  }
}
