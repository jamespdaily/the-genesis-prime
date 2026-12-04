//// The out-of-combat sprint of a player: when the server's own cast of Spell4 80529 runs.
//// A stub: it decides nothing yet.

/// What the rule holds.
pub opaque type State {
  State(setting: Int)
}

/// What happens to the sprint.
pub type Input {
  /// The client chose a move speed setting (0x63B).
  SettingChosen(setting: Int)
  /// The client pressed (True) or released the sprint key (0x17E).
  KeyChanged(start: Bool)
  /// The unit entered or fought: the combat flag changed.
  CombatChanged(in_combat: Bool)
  /// The unit died.
  Died
  /// The unit arrived in the world or came back from death, with its combat flag.
  Arrived(in_combat: Bool)
}

/// What the shell does.
pub type Effect {
  StartCast
  EndCast
}

/// A unit before its client's 0x63B.
pub fn new() -> State {
  State(setting: 0)
}

/// The move speed setting the rule holds.
pub fn setting(state state: State) -> Int {
  state.setting
}

/// The rule: state and input in, new state and effects out.
pub fn take(state state: State, input _input: Input) -> #(State, List(Effect)) {
  #(state, [])
}
