//// The items a sitting bot probes with, picked from the sweep the client's own equip answers were
//// saved in, and the places it moves them to.
////
//// ```
//// save file ─▶ read_sweep ─▶ check_profile ─▶ picks (tables) ─▶ probes_in (the bag the server gave)
//// ```

import bots/sitting_bot/probe_checks.{type Kind, type Probe}
import genesis_prime/data/message/shared_item.{type SharedItem}
import genesis_prime/data/table/loader/store as table_store

/// The facts of a character the client's answers depend on.
pub type Profile {
  Profile(race_id: Int, class_id: Int, faction_id: Int, level: Int)
}

/// A saved sweep: the character it was made for, the first Item2 id and one answer character
/// for each id from it.
pub type Sweep {
  Sweep(profile: Profile, first_id: Int, answers: String)
}

/// Why a save is not used.
pub type Refusal {
  Unreadable(why: String)
  ProfileDiffers(field: String, saved: Int, bot: Int)
}

/// An item the bot probes with, and the slot flags of its row.
pub type Pick {
  Pick(kind: Kind, item2_id: Int, slot_flags: Int)
}

/// What the picker chose, and the reason for each kind it found nothing of.
pub type Picked {
  Picked(picks: List(Pick), unseen: List(#(Kind, String)))
}

/// Reads the text of a save.
pub fn read_sweep(text _text: String) -> Result(Sweep, Refusal) {
  Error(Unreadable(why: "not built"))
}

/// Whether the save was made for a character like the bot.
pub fn check_profile(
  sweep _sweep: Sweep,
  bot _bot: Profile,
) -> Result(Nil, Refusal) {
  Ok(Nil)
}

/// What a refusal says.
pub fn describe(refusal _refusal: Refusal) -> String {
  "not built"
}

/// The lowest id of each kind the probe can judge.
pub fn picks(
  tables _tables: table_store.Tables,
  sweep _sweep: Sweep,
) -> Picked {
  Picked(picks: [], unseen: [])
}

/// The bag index the client's AutoEquip names for an item.
pub fn destination(slot_flags _slot_flags: Int, worn _worn: List(Int)) -> Int {
  -1
}

/// The probes the bag the server gave holds for the picks.
pub fn probes_in(
  picks _picks: List(Pick),
  items _items: List(SharedItem),
) -> #(List(Probe), List(#(Kind, String))) {
  #([], [])
}
