//// What the client's tables say of the auction house. Expected values come from these places.
//// - `Creature2.activationFlags.market`: flag 0x40000 marks an auctioneer, and the client's
////   table has 14 rows with it. A click on one carries kind 76 (`opcode.0x7ea`).
//// - `0x1406198c0`: the row rule of an auctionable item: bindFlags without 0x8, Item2.flags
////   without 0x40 and 0x80, no expiry time, and joined type, category and family flags with
////   0x80 and neither 0x8000 nor 0x10000. No row of the client's 72,106 fails only the 0x40,
////   the 0x80 or the expiry test, so each of the others has a row here. A proxy row (flags
////   0x4000) is read as bound on pickup (`0x1404445d0.proxy`).

import genesis_prime/character/interaction.{Auctioneer, Opens}
import genesis_prime/shared/creature/creature_combat.{Hostile}
import genesis_prime/shared/item/item_property
import genesis_prime/shared/unit/player_faction.{Exile}
import genesis_prime/unit/sight/shown
import gleam/dict
import gleam/list
import gleam/set
import support/character_tables
import support/trainer_support as trainers
import tools/owned_test

/// The kind the client sends for an auctioneer (`Creature2.activationFlags.market`).
const auction_kind = 76

const auctioneers = [
  40_537, 41_799, 41_800, 41_801, 41_802, 45_058, 45_059, 48_538, 48_539, 58_580,
  59_288, 59_290, 59_452, 71_191,
]

/// The auctioneer as unit 40, friendly to both factions and a yard from the player's edge.
fn picture(creature_id creature_id: Int) -> shown.Picture {
  let creatures = trainers.picture(creature_id:, gap: 1.0, alive: True)
  let assert Ok(shown.ShownCreature(..) as creature) =
    dict.get(creatures, trainers.unit)
    as "the picture holds the auctioneer"
  dict.insert(
    creatures,
    trainers.unit,
    shown.ShownCreature(
      ..creature,
      hostile_to: Hostile(exile: False, dominion: False),
    ),
  )
}

pub fn every_creature_with_the_auction_flag_gives_kind_76_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(auctioneers, fn(creature_id) {
    let taken =
      trainers.taken(
        player: trainers.player(faction: Exile, level: 10),
        picture: picture(creature_id:),
        unit_id: trainers.unit,
        kind: auction_kind,
        logged: set.new(),
      )
    assert taken.window == Opens(opened: Auctioneer(unit_id: trainers.unit))
  })
}

pub fn auctionable_rows_follow_the_client_rule_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  list.each(
    [
      #("an armor piece", 1139, True),
      #("a weapon", 13_394, True),
      #("an item that stacks", 15_869, True),
      #("a commodity: joined flags with 0x8000", 3908, False),
      #("joined flags with 0x10000", 175, False),
      #("joined flags without 0x80", 15_049, False),
      #("bound on pickup: bindFlags 0x8", 11_539, False),
      #("a proxy row: Item2.flags 0x4000", 7343, False),
      #("an id no row holds", 999_999, False),
    ],
    fn(row) {
      let #(what, item2_id, expected) = row
      assert item_property.is_auctionable(tables:, item2_id:) == expected
        as what
    },
  )
}
