//// The combat log options a player's client keeps, and the entries of 0x247 they turn off.
////
//// ```text
//// 0xD5 (every world entry) ─▶ world_entry   ─┐
//// 0x248 (one flag word)    ─▶ flag_chosen   ─┼─▶ Options on the unit ─▶ shows(kind, unit)
//// 0x249 (one kind word)    ─▶ kinds_chosen  ─┘                          the entry is written or not
//// ```
////
//// Evidence: the client's filter `CombatLogFilter` 0x1403c2ee0, which `HandleCombatLog`
//// 0x1403c3190 calls for each 0x247 entry with the entry's unit (`opcode.0x247`,
//// `opcode.0xd5.combat_log_options`). It hides the entry when the bit its kind names in the
//// word at game+0x7ba8 is set. The kinds it has no case for (2, 20, 21, 23, 24, 25 and above)
//// are shown only when the entry's unit is the player's own unit. The flag at game+0x7ba4 is
//// read with the unit's field +0xd50, which the server does not model, so the flag is kept
//// and hides no entry here (`gaps`).

import genesis_prime/data/gap
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/unit/out.{type Out}
import gleam/int

/// The two words the client keeps: the flag (game+0x7ba4, only bit 0 is ever set) and the
/// kind word (game+0x7ba8, the 14 bits of `opcode.0xd5.combat_log_options`).
pub type Options {
  Options(hides_other_players: Int, hidden_kinds: Int)
}

/// The kinds of 0x247 entry the server sends, by the client's number (`opcode.0x247`).
pub const cc_state = 1

pub const modify_interrupt_armor = 14

pub const immunity = 18

pub const interrupted = 19

pub const transference = 15

pub const death = 22

pub const resurrect = 23

pub const stealth = 24

/// The options a unit starts with, before the client's first 0xD5.
pub const none = Options(hides_other_players: 0, hidden_kinds: 0)

/// The options a 0xD5 sets: both words, replacing what was kept.
pub fn world_entry(
  hides_other_players hides_other_players: Int,
  hidden_kinds hidden_kinds: Int,
) -> Options {
  Options(hides_other_players:, hidden_kinds:)
}

/// The options after a 0x248: the flag word replaced, the kind word as it was.
pub fn flag_chosen(options options: Options, word word: Int) -> Options {
  Options(..options, hides_other_players: word)
}

/// The options after a 0x249: the kind word replaced whole, the flag as it was.
pub fn kinds_chosen(options options: Options, word word: Int) -> Options {
  Options(..options, hidden_kinds: word)
}

/// Whether the entry of this 0x247 kind about this unit is shown: the client's filter
/// 0x1403c2ee0 without the flag's part.
pub fn shows(
  options options: Options,
  kind kind: Int,
  unit_id unit_id: Int,
  own_unit_id own_unit_id: Int,
) -> Bool {
  case bit_of(kind) {
    Ok(bit) -> int.bitwise_and(options.hidden_kinds, bit) == 0
    Error(Nil) -> unit_id == own_unit_id
  }
}

/// The write of one 0x247 entry for the player's client: the frame when `shows` says the entry
/// is shown, nothing when the options hide it.
pub fn written(
  options options: Options,
  kind kind: Int,
  unit_id unit_id: Int,
  own_unit_id own_unit_id: Int,
  frame frame: Frame,
) -> List(Out) {
  case shows(options:, kind:, unit_id:, own_unit_id:) {
    True -> [out.Write(frame:)]
    False -> []
  }
}

/// The bit of the kind word that hides the kind: the switch of 0x1403c2ee0.
fn bit_of(kind: Int) -> Result(Int, Nil) {
  case kind {
    0 -> Ok(0x1)
    1 -> Ok(0x2)
    3 | 4 | 5 | 6 | 7 -> Ok(0x4)
    17 -> Ok(0x8)
    10 -> Ok(0x10)
    11 -> Ok(0x20)
    8 -> Ok(0x40)
    9 | 12 | 13 -> Ok(0x80)
    18 -> Ok(0x100)
    19 -> Ok(0x200)
    14 -> Ok(0x400)
    15 -> Ok(0x800)
    16 -> Ok(0x1000)
    22 -> Ok(0x2000)
    _ -> Error(Nil)
  }
}

/// What the options do not reach.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Combat log",
      missing: "The flag that hides the entries of other players (0xD5, 0x248) is kept and hides nothing, because the client's filter reads it with the unit field +0xd50, which the server does not model, so hide other players is not applied and the client hides those entries itself. The entries of kinds 23 and 24 (resurrect, stealth) are written whatever the options say, though the client shows them only for the player's own unit: the server writes them as it did before the options were read.",
    ),
  ]
}
