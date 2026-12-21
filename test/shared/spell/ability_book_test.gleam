//// The abilities a character holds at a level (`genesis_prime/shared/spell/ability_book`), on the
//// client's committed rows. Expected values come from these places.
//// - `SpellLevel.spell4Id.no_prerequisite`: a class's abilities with no prerequisite, by
////   level; `table_rows -- SpellLevel prerequisiteId=0` gives the rows below: Warrior
////   (Class 1) 921 (level 4, Spell4Base 18359), 934 (5, 19778), 929, 933 and 944 (6, 37245,
////   39339, 18578); Medic (Class 4) 614 (4, 26038), 1087 (5, 25692), 1191, 1194 and 1221
////   (6, 25530, 25579, 38210); Spellslinger (Class 7) 1012 (4, 20718), 1270 (5, 30666),
////   1144, 1148 and 1155 (6, 23441, 23479, 23012).
//// - `Prerequisite.prerequisiteTypeId.227`: the Warrior's SpellLevel 928, 932 and 937 (level 16,
////   Spell4Base 35146, 21806 and 18572) name Prerequisite 24580, 24539 and 24564, each an AMP
////   condition (AMP 98, 40 and 66): the bag holds them from level 16, the book shows them
////   locked until the AMP is picked (`table_rows -- SpellLevel 928 932 937`).
//// - `0x1403bb040`: the client's own availability check asks the rows of the player's
////   class for `characterLevel` at or below the unit's level, with the prerequisite passed.
//// - The innate sits at the index the three level-1 abilities number (3): Class
////   `spell4IdInnateAbilityActive00` (Warrior 30828, Medic 46615, Spellslinger 31213); the
////   Recall Ability item is at index 4, so a rise's abilities follow it.
//// - `0x1405c9900`: the Recall frame's button walks the bag from index 0 for the first item of
////   Spell4Base 7575, so the bag of every character holds it; the client holds no rule for who
////   gets it, and every character gets it (guess: the server's own choice).
//// - GCBar entry 19 (`0x14077f8d0`): the recall bar's House button walks the bag the same way for
////   the first item of Spell4Base 22919 (GameFormula 778's Spell4 38408). The client holds no
////   rule for who gets it either: the server's own choice (guess) is a residence owner, whose
////   bag holds it right after the Recall Ability item, and a non-owner's bag does not.

import genesis_prime/data/table/class
import genesis_prime/data/table/id.{type Spell4BaseId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/prerequisite as prerequisite_table
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell_level
import genesis_prime/shared/item/loadout
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/ability_book
import gleam/int
import gleam/list
import gleam/option
import gleam/result
import shared/spell/ability_book_support as support
import support/client_tables
import support/fixture_tables
import support/planted_table.{Integer}
import tools/owned_test
import unitest

/// A class, its innate's Spell4Base, and the abilities after the Recall Ability item at the
/// levels the committed rows hold: (level, the bases the bag holds after the item).
type Case {
  Case(class_id: Int, level: Int, after_the_item: List(Int), why: String)
}

fn cases() -> List(Case) {
  [
    Case(
      1,
      1,
      [],
      "level 1 holds the level-1 abilities, the innate and the Recall Ability item only",
    ),
    Case(1, 3, [], "no row of any class falls in levels 2 and 3"),
    Case(1, 4, [18_359], "SpellLevel 921 is at level 4"),
    Case(
      7,
      4,
      [20_718],
      "Spellslinger SpellLevel 1012 (base 20718) is at level 4",
    ),
    Case(
      1,
      6,
      [18_359, 19_778, 37_245, 39_339, 18_578],
      "by level, then by SpellLevel id: 929, 933, 944 are all level 6",
    ),
    Case(
      4,
      6,
      [26_038, 25_692, 25_530, 25_579, 38_210],
      "Medic 614, 1087, then 1191, 1194, 1221",
    ),
    Case(
      7,
      6,
      [20_718, 30_666, 23_441, 23_479, 23_012],
      "Spellslinger 1012, 1270, then 1144, 1148, 1155",
    ),
  ]
}

fn innate_of(class_id class_id: Int) -> Int {
  case class_id {
    1 -> 30_828
    4 -> 46_615
    _ -> 31_213
  }
}

fn values(bases bases: List(Spell4BaseId)) -> List(Int) {
  list.map(bases, fn(base) { base.value })
}

pub fn the_bag_at_a_level_is_the_bar_the_innate_then_the_rows_up_to_the_level_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  list.each(cases(), fn(case_) {
    let set = support.loadout_of(tables:, class_id: case_.class_id)
    let bag =
      values(bases: ability_book.bag(
        loadout: set,
        level: case_.level,
        house_item: False,
      ))
    assert list.drop(bag, 3)
      == [innate_of(class_id: case_.class_id), 7575, ..case_.after_the_item]
      as case_.why
    assert list.length(bag) == 5 + list.length(case_.after_the_item)
      as case_.why
  })
}

pub fn a_row_with_a_prerequisite_or_above_the_level_is_never_in_the_bag_test() -> Nil {
  use <- owned_test.run(10_000)
  // A copy of Warrior's SpellLevel 929 (level 6, base 37245) that names a prerequisite and
  // a level the character has passed: the client's own check gates it by the prerequisite
  // (0x1403bb040), and a level's grant holds no row with one.
  use tables <- fixture_tables.added(
    table: "SpellLevel",
    copy_of: 929,
    id: 99_001,
    with: [#("prerequisiteId", Integer(227)), #("characterLevel", Integer(4))],
  )
  let set = support.loadout_of(tables:, class_id: 1)
  assert values(bases: ability_book.bag(
      loadout: set,
      level: 50,
      house_item: False,
    ))
    == [
      18_309, 37_968, 38_017, 30_828, 7575, 18_359, 19_778, 37_245, 39_339,
      18_578, 36_860, 23_169, 18_547, 35_146, 21_806, 18_572, 30_896,
    ]
    as "the Warrior's bag at level 50 holds 37245 once, from SpellLevel 929, and nothing from the row whose prerequisite is no AMP condition; the fixture's SpellLevel 948 (level 9, Spell4 57248, base 36860, no prerequisite), 938 (level 10, Spell4 38787, base 23169, no prerequisite), 931 (level 14, Spell4 32320, base 18547, no prerequisite), 928, 932 and 937 (level 16, each gated by a type 227 AMP condition, Prerequisite 24580, 24539 and 24564) and 922 (level 24, Spell4 46935, base 30896, no prerequisite) are the last rows the Warrior's bag holds"
  assert values(bases: ability_book.granted(
      loadout: set,
      from_level: 1,
      to_level: 4,
    ))
    == [18_359]
    as "the rise to level 4 grants 921 only: the planted row is at level 4 but has a prerequisite, and 934 is at level 5, above the level"
  assert values(bases: ability_book.bag(
      loadout: set,
      level: 4,
      house_item: False,
    ))
    == [18_309, 37_968, 38_017, 30_828, 7575, 18_359]
    as "a Warrior at level 4 holds no ability of level 5 or above (0x1403bb040 gates a row by its characterLevel)"
}

pub fn the_bag_at_a_higher_level_is_the_bag_at_a_lower_one_plus_what_the_rise_grants_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  list.each([1, 4, 7], fn(class_id) {
    let set = support.loadout_of(tables:, class_id:)
    list.each(
      int.range(from: 1, to: 51, with: [], run: fn(all, level) {
        [level, ..all]
      }),
      fn(from_level) {
        assert ability_book.granted(
            loadout: set,
            from_level:,
            to_level: from_level,
          )
          == []
          as "a rise to the same level grants nothing"
        list.each(
          int.range(from: from_level, to: 51, with: [], run: fn(all, level) {
            [level, ..all]
          }),
          fn(to_level) {
            assert ability_book.bag(
                loadout: set,
                level: to_level,
                house_item: False,
              )
              == list.append(
                ability_book.bag(
                  loadout: set,
                  level: from_level,
                  house_item: False,
                ),
                ability_book.granted(loadout: set, from_level:, to_level:),
              )
              as {
                "class "
                <> int.to_string(class_id)
                <> ": the bag at level "
                <> int.to_string(to_level)
                <> " is the bag at "
                <> int.to_string(from_level)
                <> " and what the rise grants, so a relog and a session hold one order"
              }
          },
        )
      },
    )
  })
}

pub fn a_character_of_any_class_at_level_50_holds_29_bag_entries_and_the_abilities_its_amps_gate_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  // SpellLevel.spell4Id.no_prerequisite: each class has 3 rows at level 1 and 24 above it,
  // none naming the class's innate base, and no two sharing a base; the bag adds the Recall
  // Ability item (Spell4Base 7575, `0x1405c9900`).
  list.each([1, 2, 3, 4, 5, 7], fn(class_id) {
    let held = support.loadout_of(tables:, class_id:)
    let bag =
      values(bases: ability_book.bag(
        loadout: held,
        level: 50,
        house_item: False,
      ))
    let gated = gated_rows_of(tables:, class_id:)
    assert list.length(bag) == 29 + gated
      as "3 level-1 abilities, the innate, the Recall Ability item, 24 abilities above level 1 and the abilities a type 227 AMP condition gates"
    assert list.length(list.unique(bag)) == 29 + gated
      as "no two bag items share a base, which the client finds the spell by (0x14077dfa0)"
    assert option.map(held.innate, fn(innate) { innate.active_base.value })
      == option.from_result(list.first(list.drop(bag, 3)))
      as "the innate stays at index 3 for every level"
  })
}

/// How many SpellLevel rows of the class a type 227 Prerequisite condition (an AMP held) gates,
/// counted from the Prerequisite and SpellLevel rows.
fn gated_rows_of(
  tables tables: table_store.Tables,
  class_id class_id: Int,
) -> Int {
  let gating =
    prerequisite_table.all(tables)
    |> list.filter(fn(row) { prerequisite.gating_amp(row:) != option.None })
    |> list.map(fn(row) { row.id })
  list.count(spell_level.all(tables), fn(row) {
    row.class_id == class_id && list.contains(gating, row.prerequisite_id)
  })
}

/// The alternates the Spell4 rows name for the bag's abilities: the base of the Spell4 that
/// each bag ability's tier 1 row names as its mechanic alternate
/// (`Spell4.spell4IdMechanicAlternateSpell`), read from the rows and not from the plans.
fn named_alternates(
  tables tables: table_store.Tables,
  bag bag: List(Spell4BaseId),
) -> List(Int) {
  list.filter_map(bag, fn(base) {
    use row <- result.try(
      list.find(spell4.all(tables), fn(row) {
        spell4.spell4_base_id_base_spell(row) == base && row.tier_index == 1
      }),
    )
    case spell4.spell4_id_mechanic_alternate_spell(row).value {
      0 -> Error(Nil)
      named -> {
        use alternate <- result.map(spell4.get(tables:, id: id.Spell4Id(named)))
        spell4.spell4_base_id_base_spell(alternate).value
      }
    }
  })
}

pub fn the_book_at_a_level_holds_the_bag_and_the_alternates_the_plans_add_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  // Spell4Base 52215 is the alternate of Spellslinger 27638's tier 1 (`table_rows
  // Spell4Base 52215`); the book lists it after the whole bag.
  let spellslinger = support.loadout_of(tables:, class_id: 7)
  list.each([1, 4, 10], fn(level) {
    let bag = ability_book.bag(loadout: spellslinger, level:, house_item: False)
    let book =
      ability_book.book(
        tables:,
        loadout: spellslinger,
        level:,
        house_item: False,
      )
    assert list.take(book, list.length(bag)) == bag
      as {
        "level "
        <> int.to_string(level)
        <> ": the book starts with each bag id once, in bag order"
      }
    assert list.contains(
      list.drop(book, list.length(bag)),
      id.Spell4BaseId(52_215),
    )
      as {
        "level "
        <> int.to_string(level)
        <> ": Spell4Base 52215, the alternate of 27638's tier 1, is in the book"
      }
  })
  // Every class and faction at level 50: each bag id is in the book once, and each extra
  // is an alternate a bag id's tier 1 row names.
  list.each([1, 2, 3, 4, 5, 7], fn(class_id) {
    list.each([166, 167], fn(faction_id) {
      let assert Ok(held) =
        loadout.of(tables:, class_id: id.ClassId(class_id), faction_id:)
        as "every class has a loadout in both factions"
      let bag = ability_book.bag(loadout: held, level: 50, house_item: False)
      let book =
        ability_book.book(tables:, loadout: held, level: 50, house_item: False)
      let extras = list.drop(book, list.length(bag))
      let named = named_alternates(tables:, bag:)
      let counts =
        "class "
        <> int.to_string(class_id)
        <> ", faction "
        <> int.to_string(faction_id)
        <> ": "
        <> int.to_string(list.length(bag))
        <> " bag ids, "
        <> int.to_string(list.length(extras))
        <> " alternates in the book, "
        <> int.to_string(list.length(named))
        <> " named by the rows"
      assert list.take(book, list.length(bag)) == bag
        as { counts <> ": the book starts with the bag" }
      assert list.length(list.unique(book)) == list.length(book)
        as { counts <> ": no id twice" }
      list.each(extras, fn(extra) {
        assert list.contains(named, extra.value)
          as {
            counts
            <> ": Spell4Base "
            <> int.to_string(extra.value)
            <> " is no bag id's alternate"
          }
      })
    })
  })
}

pub fn an_owners_bag_holds_the_house_item_after_the_recall_item_and_a_non_owners_does_not_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  list.each(cases(), fn(case_) {
    let set = support.loadout_of(tables:, class_id: case_.class_id)
    let innate = innate_of(class_id: case_.class_id)
    let owner =
      values(bases: ability_book.bag(
        loadout: set,
        level: case_.level,
        house_item: True,
      ))
    let non_owner =
      values(bases: ability_book.bag(
        loadout: set,
        level: case_.level,
        house_item: False,
      ))
    // The owner's bag is the non-owner's with Spell4Base 22919 right after 7575.
    assert list.drop(owner, 3) == [innate, 7575, 22_919, ..case_.after_the_item]
      as case_.why
    assert list.drop(non_owner, 3) == [innate, 7575, ..case_.after_the_item]
      as case_.why
    assert list.take(owner, 3) == list.take(non_owner, 3)
      as "the three level-1 abilities keep their indexes"
    // The next free index counts the item, and the book lists the owner's bag first.
    assert ability_book.size(loadout: set, level: case_.level, house_item: True)
      == list.length(non_owner) + 1
      as "an owner's bag is one item longer"
    assert ability_book.size(
        loadout: set,
        level: case_.level,
        house_item: False,
      )
      == list.length(non_owner)
      as "a non-owner's bag is unchanged"
    assert list.take(
        values(bases: ability_book.book(
          tables:,
          loadout: set,
          level: case_.level,
          house_item: True,
        )),
        list.length(owner),
      )
      == owner
      as "the book of an owner starts with the owner's bag"
  })
}

/// The faction ids of the two factions a character is made in (Exile 166, Dominion 167).
const factions = [166, 167]

pub fn the_ability_bag_holds_the_recall_item_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  // Spell4Base 7575 is the Recall Ability item (`0x1405c9900`): once in the bag of each class
  // and faction at every level, so the button finds it.
  let classes = list.map(class.all(tables), class.id)
  assert classes != [] as "the Class table has rows"
  list.each(classes, fn(class_id) {
    let loadouts =
      list.filter_map(factions, fn(faction_id) {
        loadout.of(tables:, class_id:, faction_id:)
      })
    assert loadouts != []
      as {
        "class "
        <> int.to_string(class_id.value)
        <> " has a loadout in a faction a character is made in"
      }
    list.each(loadouts, fn(held) {
      list.each(
        int.range(from: 1, to: 51, with: [], run: fn(all, level) {
          [level, ..all]
        }),
        fn(level) {
          let recall_items =
            list.filter(
              values(bases: ability_book.bag(
                loadout: held,
                level:,
                house_item: False,
              )),
              fn(base) { base == 7575 },
            )
          assert recall_items == [7575]
            as {
              "class "
              <> int.to_string(class_id.value)
              <> " at level "
              <> int.to_string(level)
              <> ": the bag holds the Recall Ability item once"
            }
        },
      )
    })
  })
}
