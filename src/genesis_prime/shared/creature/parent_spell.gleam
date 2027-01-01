//// The spells an ordinary creature's special is cast through. A creature's list, which comes
//// from what struck a player, names the follow-up strike (the child); the client's warning for
//// it belongs to the spell whose Proxy row starts it (the parent), so the creature casts the
//// parent and the parent starts the child.
////
//// ```
//// creature_special row: a child ─▶ creature_special.through_parent ─▶ the parent, read as a kit
////                                                                      (creature_attack.Kit)
//// ```
////
//// The pairs are checked one by one against the client's Proxy rows (Spell4Effects, type 26),
//// each row's dataBits00 the spell it starts: 139878 (46152 starts 58390), 112279 (39037
//// starts 74369), 167036 (57626 starts 57659), and 122853 and 122851 (51960 starts 52010,
//// which starts 65459). A child with a second parent keeps the one the client's text does not
//// mark deprecated (58056 also starts 58390).

import genesis_prime/data/gap
import genesis_prime/shared/creature/creature_attack
import gleam/list
import gleam/result

/// Each child a creature may list, with the spell at the top of its chain that it is cast
/// through.
const pairs = [
  #(58_390, 46_152),
  #(74_369, 39_037),
  #(57_659, 57_626),
  #(65_459, 51_960),
  #(52_010, 51_960),
]

/// The parent a listed child is cast through, or `Error(Nil)` for a spell with none.
pub fn parent_of(spell4_id: Int) -> Result(Int, Nil) {
  list.key_find(pairs, spell4_id)
}

/// The spell a special listed as `spell4_id` casts: the parent of a child, else itself.
pub fn cast_of(spell4_id: Int) -> Int {
  parent_of(spell4_id) |> result.unwrap(spell4_id)
}

/// How an ordinary creature's special of this spell is read: a parent as a kit, so that it
/// starts its children; any other as ordinary, with all its refusals.
pub fn reading_of(spell4_id: Int) -> creature_attack.Reading {
  case list.any(pairs, fn(pair) { pair.1 == spell4_id }) {
    True -> creature_attack.Kit(casts: [spell4_id])
    False -> creature_attack.Ordinary
  }
}

/// What the parents leave undone, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Creature specials",
      missing: "Plasma Barrage (47284) and Electrified Field (70412) are cast without their wind-up and their sweep: their parents' turn and choice of side are not built",
    ),
    gap.Entry(
      area: "Creature specials",
      missing: "other children that a creature's list names are cast alone, with no warning: the server casts through the parent only for the pairs that were checked, and how many children are left is not measured",
    ),
    gap.Entry(
      area: "Creature specials",
      missing: "the marker rows of a parent's and a child's cast (Spell4Effects type 17) are not sent, as for a boss",
    ),
  ]
}
