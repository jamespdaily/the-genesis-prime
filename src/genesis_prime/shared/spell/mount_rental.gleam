//// The rented mounts: Spell4 77358, 77504 and 80222, which the licences 77357, 77503 and 80223
//// give for a time (`Spell4Effects.effectType.125`, an UnlockMount row with a durationTime).
//// Each is summoned only while a spell of group 576 stands (`Prerequisite` 36098 to 36100),
//// which the licence and its buff are in (Spell4GroupList 1378).

/// The spell group of the licences and their buffs.
pub const licence_group = 576

/// The condition the item of each licence names (`ItemSpecial.prerequisiteIdGeneric00`): the
/// player is under no spell of the licences' group, so one licence runs at a time.
pub const no_licence_runs = 36_102

/// The spell that is the buff of the rented mount `mount` after the use that gave it, or none
/// for a mount that is not rented. Spell4's description names 77501 the rented Velocirex's
/// "Buff Only" and 77505 the rented Equivar's; the Arcterra mount has no such spell, and its
/// licence 80223 is described as "Unlock Arcterra Mount/Buff".
pub fn buff_of(mount spell4_id: Int) -> Result(Int, Nil) {
  case spell4_id {
    77_358 -> Ok(77_501)
    77_504 -> Ok(77_505)
    80_222 -> Ok(80_223)
    _ -> Error(Nil)
  }
}
