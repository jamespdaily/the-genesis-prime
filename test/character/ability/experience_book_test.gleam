//// The ability book on a level rise (`genesis_prime/character/character_rule`,
//// `genesis_prime/shared/spell/ability_book`), on the game connection and the client's committed
//// rows: the order of the frames of each rise. The abilities a later rise grants, the press of
//// an ability with no plan and the bag of the next level are rows of `character_rows_c4_test`. Expected values come from these places.
//// - `opcode.0x111.ability_level_up`: an ability is added by a 0x0111 of location 4 whose
////   bag index is the slot a press names; reason 49 raises no event, as the entry's does.
////   The next slot is the one after the bag the old level held, which is the entry's
////   order for the new level, so a relog agrees.
//// - `opcode.0x1a0`: the book entry of a base and the alternate it names, tier 1 in each of
////   the four action sets; 0x017B cannot add an entry for a base the book lacks.
//// - `0x1403bb040`: the client's own availability check of an ability reads the unit's
////   level, so 0x0938 stat 10 comes before the first 0x0111.

import gleam/list
import shared/spell/ability_book_support as support
import support/game_connection_support as connection_support
import tools/owned_test

/// A rise of a class from one level to another, the 0x0111 the rise writes (bag index and
/// base) and the bases the one 0x01A0 holds.
type Rise {
  Rise(
    class_id: Int,
    from: Int,
    to: Int,
    ids: List(Int),
    added: List(#(Int, Int)),
    book: List(Int),
    why: String,
  )
}

fn rises() -> List(Rise) {
  [
    Rise(
      4,
      3,
      4,
      [0x01AC, 0x0938, 0x0111, 0x01A0, 0x093A],
      [#(5, 26_038)],
      [26_038],
      "Medic: SpellLevel 614 is the level 4 row, slot 5 after the bag of 5 items (three abilities, the innate, the Recall Ability item)",
    ),
    Rise(
      7,
      3,
      4,
      [0x01AC, 0x0938, 0x0111, 0x01A0, 0x093A],
      [#(5, 20_718)],
      [20_718, 54_909],
      "Spellslinger: 1012's base and the alternate Spell4 34756 names, base 54909, in the one 0x01A0",
    ),
    Rise(
      4,
      5,
      6,
      [0x01AC, 0x0938, 0x0111, 0x0111, 0x0111, 0x01A0, 0x093A],
      [#(7, 25_530), #(8, 25_579), #(9, 38_210)],
      [25_530, 25_579, 38_210],
      "Medic 5 to 6: 1191, 1194 and 1221 by SpellLevel id, slots 7 to 9 after the 7 items of level 5",
    ),
    Rise(
      1,
      3,
      5,
      [0x01AC, 0x0938, 0x0111, 0x0111, 0x01A0, 0x093A],
      [#(5, 18_359), #(6, 19_778)],
      [18_359, 19_778],
      "Warrior 3 to 5: two levels in one gain grant both, slots 5 and 6, one 0x01A0",
    ),
    Rise(
      2,
      1,
      2,
      [0x01AC, 0x0938, 0x093A],
      [],
      [],
      "Engineer 1 to 2: no row falls at level 2, so nothing is added and no 0x01A0 is sent",
    ),
  ]
}

pub fn a_level_rise_writes_the_level_the_new_items_and_one_book_message_in_order_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(rises(), fn(rise) {
    let #(_, taken) =
      support.level_up(class_id: rise.class_id, from: rise.from, to: rise.to)
    let frames = support.written(taken:)
    assert connection_support.written_ids(taken) == rise.ids as rise.why
    assert list.map(support.added_in(frames:), fn(added) {
        #(added.bag_index, added.base)
      })
      == rise.added
      as rise.why
    assert list.all(support.added_in(frames:), fn(added) { added.reason == 49 })
      as "opcode.0x111.ability_level_up: reason 49, as the entry's"
    assert support.tiers_in(frames:) == support.tiers_of(bases: rise.book)
      as rise.why
    // The unit's level reaches the client before the first ability is added: the client's own
    // availability check of the new ability reads it (0x1403bb040).
    assert list.take(connection_support.written_ids(taken), 2)
      == [0x01AC, 0x0938]
      as "0x0938 stat 10 comes before the first 0x0111"
  })
}
