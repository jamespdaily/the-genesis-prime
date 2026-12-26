//// What the client's tables make of the commodity exchange: which items are commodities, which
//// creatures are brokers and what a click on one does. Expected values come from these places.
//// - `0x1406197b0`: the client takes an item as a commodity when its joined type, category and
////   family flags hold 0x8000 and 0x80, bindFlags bit 3 and Item2.flags 0xC0 are clear and it
////   has no expiry time. A proxy row is read as a row that binds on pickup
////   (`0x1404445d0.proxy`). The client's tables hold 1,257 such items, a count of its fixed
////   Item2 build.
//// - `Creature2.activationFlags.market`: the flag 0x20000 marks a commodity broker, and a click
////   on one is the interaction of kind 75.
//// - `0x1403a71f0`: the client opens its own window for kind 75, so the server writes nothing.

import genesis_prime/character/interaction.{Broker, Opens}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/item2
import genesis_prime/shared/creature/creature_combat.{type Hostile, Hostile}
import genesis_prime/shared/item/item_property
import genesis_prime/shared/unit/player_faction.{Exile}
import genesis_prime/unit/sight/shown
import gleam/dict
import gleam/int
import gleam/list
import gleam/set
import support/client_tables
import support/fixture_tables
import support/planted_table.{Integer}
import support/trainer_support as trainers
import support/whole_data
import tools/owned_test
import unitest

/// The kind the client sends for a commodity broker.
const broker_kind = 75

/// The client's Creature2 rows with the flag 0x20000.
const brokers = [
  25_209, 35_104, 35_219, 35_220, 45_060, 45_062, 45_338, 58_576, 58_577, 58_578,
  59_285, 59_287, 59_451, 71_193,
]

/// Creature2 18838, a banker: a creature without the flag.
const banker = 18_838

const friendly = Hostile(exile: False, dominion: False)

/// The creature as unit 40, `gap` from the player's edge, alive or not, hostile as said.
fn picture(
  creature_id creature_id: Int,
  gap gap: Float,
  alive alive: Bool,
  hostile hostile: Hostile,
) -> shown.Picture {
  let creatures = trainers.picture(creature_id:, gap:, alive:)
  let assert Ok(shown.ShownCreature(..) as creature) =
    dict.get(creatures, trainers.unit)
    as "the picture holds the creature"
  dict.insert(
    creatures,
    trainers.unit,
    shown.ShownCreature(..creature, hostile_to: hostile),
  )
}

fn click(picture picture: shown.Picture) -> interaction.Taken {
  trainers.taken(
    player: trainers.player(faction: Exile, level: 10),
    picture:,
    unit_id: trainers.unit,
    kind: broker_kind,
    logged: set.new(),
  )
}

pub fn commodity_window_opens_for_kind_75_test() -> Nil {
  use <- owned_test.run(60_000)
  let open = Opens(opened: Broker(unit_id: trainers.unit))
  let taken =
    click(picture(creature_id: 25_209, gap: 1.0, alive: True, hostile: friendly))
  assert taken.window == open
  assert taken.effects == [] as "the client opens its own window"
  list.each(
    [
      #(
        "a creature without the flag",
        picture(creature_id: banker, gap: 1.0, alive: True, hostile: friendly),
      ),
      #(
        "a broker out of reach",
        picture(creature_id: 25_209, gap: 100.0, alive: True, hostile: friendly),
      ),
      #(
        "a broker Hostile to the player",
        picture(
          creature_id: 25_209,
          gap: 1.0,
          alive: True,
          hostile: Hostile(exile: True, dominion: True),
        ),
      ),
      #(
        "a dead broker",
        picture(creature_id: 25_209, gap: 1.0, alive: False, hostile: friendly),
      ),
    ],
    fn(row) {
      let #(what, picture) = row
      assert click(picture).window != open as what
    },
  )
}

pub fn every_creature_with_the_commodity_flag_is_a_broker_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(brokers, fn(creature_id) {
    let taken =
      click(picture(creature_id:, gap: 1.0, alive: True, hostile: friendly))
    assert taken.window == Opens(opened: Broker(unit_id: trainers.unit))
      as { "Creature2 " <> int.to_string(creature_id) }
  })
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let flagged =
    creature2.all(client_tables.shared())
    |> list.filter(fn(row) {
      int.bitwise_and(row.activation_flags, 0x20000) != 0
    })
    |> list.map(fn(row) { row.id })
    |> list.sort(int.compare)
  assert flagged == brokers
}

pub fn a_commodity_is_what_the_client_says_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  list.each(
    [
      #("a commodity that stacks to 250", 3908, True),
      #("a commodity that does not stack", 23_309, True),
      #("bound on pickup", 11_539, False),
      #("joined flags without 0x8000", 1175, False),
      #("a proxy whose family would make one", 6964, False),
      #("no Item2 row", 999_999, False),
    ],
    fn(row) {
      let #(what, item, commodity) = row
      assert item_property.is_commodity(tables:, item2_id: item) == commodity
        as what
    },
  )
  // Each mark alone, on the rows of 3908 (type 221, category 104, family 27). The type's and the
  // family's flags are both 0x80E4 and the category's 0, so a joined flag is taken off both rows.
  let item = fn(column, value) {
    [#("Item2", 3908, [#(column, Integer(value))])]
  }
  let joined = fn(flags) {
    [
      #("Item2Type", 221, [#("flags", Integer(flags))]),
      #("Item2Family", 27, [#("flags", Integer(flags))]),
    ]
  }
  list.each(
    [
      #("Item2.flags 0x40", item("flags", 0x41)),
      #("Item2.flags 0x80", item("flags", 0x81)),
      #("a proxy", item("flags", 0x4001)),
      #("bindFlags bit 3", item("bindFlags", 8)),
      #("an expiry time", item("expirationTimeMinutes", 60)),
      #("no flag 0x8000", joined(0x00E4)),
      #("no flag 0x80", joined(0x8064)),
    ],
    fn(row) {
      let #(what, edits) = row
      use edited <- fixture_tables.changes(edits:)
      assert !item_property.is_commodity(tables: edited, item2_id: 3908) as what
    },
  )
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.shared()
  assert list.count(item2.all(tables), fn(row) {
      item_property.is_commodity(tables:, item2_id: row.id)
    })
    == 1257
}
