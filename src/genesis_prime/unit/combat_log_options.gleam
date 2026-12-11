//// Stub of the first commit of the step: the combat log options of a player's
//// client, which the step's rule replaces.

/// The two words the client keeps.
pub type Options {
  Options(hides_other_players: Int, hidden_kinds: Int)
}

/// The kinds of 0x247 entry the server sends, by the client's number (`opcode.0x247`).
pub const cc_state = 1

pub const modify_interrupt_armor = 14

pub const immunity = 18

pub const interrupted = 19

pub const death = 22

pub const resurrect = 23

pub const stealth = 24

/// The options a unit starts with.
pub const none = Options(hides_other_players: 0, hidden_kinds: 0)

/// The options a 0xD5 sets.
pub fn world_entry(
  hides_other_players _hides_other_players: Int,
  hidden_kinds _hidden_kinds: Int,
) -> Options {
  panic as "stub"
}

/// The options a 0x248 sets.
pub fn flag_chosen(options _options: Options, word _word: Int) -> Options {
  panic as "stub"
}

/// The options a 0x249 sets.
pub fn kinds_chosen(options _options: Options, word _word: Int) -> Options {
  panic as "stub"
}

/// Whether the entry of this 0x247 kind about this unit is shown.
pub fn shows(
  options _options: Options,
  kind _kind: Int,
  unit_id _unit_id: Int,
  own_unit_id _own_unit_id: Int,
) -> Bool {
  panic as "stub"
}
