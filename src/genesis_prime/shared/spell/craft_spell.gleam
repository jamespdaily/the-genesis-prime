//// The craft cast: what the client's Craft button starts for a plain recipe at a station.
////
//// - The spell is the dataint0 of GameFormula 417 (`0x1405a3ca0`), Spell4 70386, a cast of
////   2.5 s whose one effect is the CraftItem of Spell4Effects type 49.
//// - A recipe is plain when its TradeskillSchematic2 flags hold bit 8 and its tradeskill is
////   not 22 (`0x1405a1970`: the client casts for such a recipe and sends 0x852 with the cast's
////   id; the other recipes it sends as 0x851 or as 0x852 with cast id 0).

import genesis_prime/data/table/loader/store as table_store

/// What the cast rule needs to know of the recipe a press names: whether the server builds its
/// craft, and why not when it does not.
pub type Verdict {
  Buildable
  NotBuilt(why: String)
}

/// The verdict on a press of `schematic_id` for `count` crafts.
pub fn verdict(
  tables _tables: table_store.Tables,
  schematic_id _schematic_id: Int,
  count _count: Int,
) -> Verdict {
  NotBuilt(why: "")
}
