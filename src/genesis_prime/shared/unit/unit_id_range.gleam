//// The unit ids of a map: how many a map gives, the id of a player's ghost, the loot ids
//// and the ids of a creature's field units and a player's bots, vanity pet and mounts.

import gleam/result

/// The most unit ids a map gives: 2^20 (the cast id of a unit is built from its
/// id, in 2^20 values below the client's 32 bits, `0x140561c30`). Ids 1 up to
/// but not including this one are given.
pub const unit_id_limit = 1_048_576

/// The unit id of the ghost of the player whose unit is `unit_id`: `unit_id_limit`
/// plus the player's id, so it is never an id a map gives (all are below the
/// limit), each player has one, and no map is asked for it. The server's choice:
/// the client takes any 32-bit id for a ghost's 0x262
/// (`0x140096970`), and a ghost never casts, so its id need not fit the cast id's
/// 2^20 (`0x140561c30`).
pub fn ghost_unit_id(unit_id unit_id: Int) -> Int {
  unit_id_limit + unit_id
}

/// The first loot id of a kill's drop: above every ghost's
/// id (`ghost_unit_id` stays below `2 * unit_id_limit`) and below the ids the client makes for
/// its own units (0xC0000000, `0x14047f0c0`), so a loot id is neither a unit of the map nor a
/// ghost nor a unit the client made.
pub const loot_id_first = 2_097_152

/// The loot id of the `counter`th drop of a character's holder.
pub fn loot_id(counter counter: Int) -> Int {
  loot_id_first + counter
}

/// The first id of a player's bot: 0x40000000, above every ghost and loot id and below the
/// ids the client makes for its own units (0xC0000000, `0x14047f0c0`).
pub const bot_id_first = 1_073_741_824

/// The ids each owner has for its bots and pets, and for their casts.
const ids_per_owner = 1024

/// Where an owner's pet ids start among its `ids_per_owner`: the bots take the lower half.
/// The client's pet bar reads the stance of the first of the player's pets by unit id
/// (`Pet_GetStance(0)`), which so stays a bot's while one is out.
const first_pet_offset = 512

/// The unit id of the `count`th bot of the player whose unit is `owner`: 0x40000000 + owner's
/// id x 1,024 + count mod 512. Worked out, not granted: a map gives 1,048,576 ids and never
/// gives one again, and 16 more for each join would use them up in under 3 days at 1,000 joins
/// an hour. The server's choice. The client never takes a dead pet's id out of its owner's
/// owned list (`0x14047c1e0`), so an id comes back only after 512 more summons of one stay.
pub fn bot_unit_id(owner owner: Int, count count: Int) -> Int {
  of_owner(first: bot_id_first, owner:, count: count % first_pet_offset)
}

/// The unit id of the `count`th vanity pet of the player whose unit is `owner`, in the upper
/// half of the owner's ids, worked out as a bot's is (`bot_unit_id`).
pub fn pet_unit_id(owner owner: Int, count count: Int) -> Int {
  of_owner(
    first: bot_id_first,
    owner:,
    count: first_pet_offset + count % first_pet_offset,
  )
}

/// The cast id of the `count`th cast of the bots of the player whose unit is `owner`, made as
/// a bot's unit id is. The client keeps one table of casts for every caster, by the 32-bit id
/// alone (`0x140561c30`), and a player's and a creature's cast ids start at 2^31
/// (genesis_prime/unit/cast/state `cast_id`), so this range meets neither.
pub fn bot_cast_id(owner owner: Int, count count: Int) -> Int {
  of_owner(first: bot_id_first, owner:, count:)
}

/// The first id of a field's unit: 0x20000000, above every ghost and loot id (loot ids
/// reach it after 534,773,760 drops of one character) and below the bots', whose range
/// begins where this one ends.
const field_id_first = 536_870_912

/// The ids each creature has for its fields' units.
const fields_per_creature = 512

/// The unit id of the unit of the field the creature whose unit is `creature` casts with its
/// cast number `cast_number`: 0x20000000 + the creature's unit id x 512 + the number mod
/// 512. Worked out from the cast, as no map gives it. The server's choice: an id comes back
/// after 512 more casts of the creature, and no field lasts that many.
pub fn field_unit_id(
  creature creature: Int,
  cast_number cast_number: Int,
) -> Int {
  field_id_first
  + creature
  * fields_per_creature
  + cast_number
  % fields_per_creature
}

/// Whether `unit_id` is a vanity pet's.
pub fn is_pet(unit_id unit_id: Int) -> Bool {
  result.is_ok(bot_owner(unit_id:))
  && { unit_id - bot_id_first } % ids_per_owner >= first_pet_offset
}

/// The unit id of the owner of the bot or vanity pet `unit_id`, or `Error(Nil)` for an id that
/// is neither's.
pub fn bot_owner(unit_id unit_id: Int) -> Result(Int, Nil) {
  let owner = { unit_id - bot_id_first } / ids_per_owner
  case unit_id >= bot_id_first && owner < unit_id_limit {
    True -> Ok(owner)
    False -> Error(Nil)
  }
}

fn of_owner(first first: Int, owner owner: Int, count count: Int) -> Int {
  first + owner * ids_per_owner + count % ids_per_owner
}

/// The first id of a rider's mount: 0x80000000, above every bot's (`bot_owner` refuses it) and,
/// with 1,024 for each of the 1,048,576 units a map gives, below the ids the client makes for
/// its own units (0xC0000000, `0x14047f0c0`).
const mount_id_first = 2_147_483_648

/// The unit id of the `count`th mount of the rider whose unit is `rider`: 0x80000000 + rider's
/// id x 1,024 + count mod 1,024, worked out as a bot's is (`bot_unit_id`).
pub fn mount_unit_id(rider rider: Int, count count: Int) -> Int {
  of_owner(first: mount_id_first, owner: rider, count:)
}

/// Whether `unit_id` is a mount's.
pub fn is_mount(unit_id unit_id: Int) -> Bool {
  unit_id >= mount_id_first
  && unit_id < mount_id_first + unit_id_limit * ids_per_owner
}
