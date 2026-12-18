//// A click on a flight path creature: the request 0x7EA {unit, kind} (`interaction.take`) and what
//// the character does with its result. Expected values come from these places.
//// - `0x140479560` (the client's choice of the kind): a node in the taxi graph that is a shuttle
////   (`flightPathTypeEnum` 1) is kind 45; a settler node (`flags` bit 4) is kind 46; a node the
////   player's faction fits that `IsTaxiNodeOpen` says is not open is kind 47; a node it fits that
////   is open is kind 48. The client sends no other kind for the unit.
//// - `0x1404ad9b0` (`IsTaxiNodeOpen`): node 0 is never open; a node is open when the player holds
////   it, when its type is below 2 and `flags` has bit 1, or when `autoUnlockLevel` is not 0, its
////   type is 0 or 1 and the player's level is at least `autoUnlockLevel` (`0x1404af6b0`).
//// - `0x1404adb70` (`TaxiNodeFactionFits`): `taxiNodeFactionEnum` 0 fits every player, 1 fits an
////   Exile (faction 167), 2 a Dominion (faction 166).
//// - `0x1404ae270` (the taxi graph): a node with no row or of type 2 is not in it.
//// - `0x1403edfba` and `0x1404aceb0` (the handler of 0x0186): the client adds the node to its set
////   and nothing else, so the server writes 0x0186 only for a node it saves.
//// - `0x140c48150` (kinds 45 to 48): the reach is 6.0 plus the 3.0 a request may add, between the
////   two bodies' edges, the trainer's.
//// - The rows (`taxi_unlock_rule_test`'s fixture): TaxiNode 1 (type 0, flags 56, any faction, no
////   level) of Creature2 23382 (faction 219); 5 (Exile, level 3) of 3107 (faction 171); 68
////   (Dominion, level 3) of 10892 (faction 170); 9 (a shuttle) of 23531; 12 (a settler, Exile) of
////   14156; 39 (flags 1) of 27337; 106 (level 39) of 35913. Creature2 19938 has no node.

import genesis_prime/character/character
import genesis_prime/character/character_rule.{type Out}
import genesis_prime/character/interaction
import genesis_prime/data/message/taxi_node_unlocked
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{LogDebug}
import genesis_prime/platform/store/store
import genesis_prime/shared/unit/player_faction.{
  type PlayerFaction, Dominion, Exile,
}
import gleam/int
import gleam/list
import gleam/set
import gleam/string
import support/character_rule_driver_support as driver
import support/character_tables
import support/fixture_tables
import support/mail_support as mail
import support/path_unlock_support as path_support
import support/planted_table.{Integer}
import support/trainer_support as trainers
import tools/owned_test

const shuttle = 45

const settler = 46

const new_node = 47

const known_node = 48

/// The edge gap a request is answered up to: 6.0 for the kinds plus the 3.0 a request may add.
const reach = 9.0

/// What the rule says of a request of `kind` on the creature, `gap` from the player's edge, for a
/// player holding these nodes.
fn click(
  tables tables: table_store.Tables,
  creature_id creature_id: Int,
  kind kind: Int,
  faction faction: PlayerFaction,
  level level: Int,
  held held: List(Int),
  gap gap: Float,
) -> interaction.Taken {
  trainers.taken_over(
    tables:,
    player: trainers.player(faction:, level:),
    picture: trainers.picture(creature_id:, gap:, alive: True),
    unit_id: trainers.unit,
    kind:,
    held: [],
    taxi_nodes: held,
    logged: set.new(),
  )
}

/// `click` in reach for a player who holds no node.
fn plain_click(
  tables tables: table_store.Tables,
  creature_id creature_id: Int,
  kind kind: Int,
  faction faction: PlayerFaction,
  level level: Int,
) -> interaction.Taken {
  click(tables:, creature_id:, kind:, faction:, level:, held: [], gap: 1.0)
}

/// Asserts the click unlocks `node_id`: the one effect, and no window.
fn assert_unlocks(
  taken taken: interaction.Taken,
  node_id node_id: Int,
  why why: String,
) -> Nil {
  assert taken.effects == [interaction.UnlockTaxiNode(node_id:)]
    as { why <> ": the click unlocks the node" }
  assert taken.window == interaction.Closes as { why <> ": nothing is held" }
}

/// Asserts the click is taken and writes and saves nothing.
fn assert_nothing_to_do(
  taken taken: interaction.Taken,
  why why: String,
) -> Nil {
  assert taken.effects == []
    as { why <> ": the click is taken and answers nothing" }
  assert taken.window == interaction.Closes as { why <> ": nothing is held" }
}

fn assert_declined(
  taken taken: interaction.Taken,
  words words: List(String),
  why why: String,
) -> Nil {
  trainers.assert_declined(taken:, words:, why:)
}

fn shared() -> table_store.Tables {
  character_tables.shared()
}

/// Every frame the outs write, in order: those sent at once and those that settle an intent.
fn written(outs outs: List(Out)) -> List(Frame) {
  list.append(driver.link_frames(outs:), driver.settled_frames(outs:))
}

pub fn taxi_click_on_new_node_unlocks_and_writes_0x186_test() -> Nil {
  use <- owned_test.run(10_000)
  // A Dominion character of level 1 clicks Flight Master Nathan (node 1, faction 219).
  let #(player, rules) =
    driver.a_player_of_faction(
      tables: shared(),
      faction: driver.player_faction,
      level: 1,
      quests: [],
    )
  assert !trainers.hostile_to(faction_id: trainers.faction_of(
    creature_id: 23_382,
  )).dominion
    as "precondition: the creature is not Hostile to a Dominion player"
  let #(asking, outs) =
    trainers.clicked(
      state: player.character,
      rules:,
      unit_id: trainers.unit,
      kind: new_node,
      picture: trainers.picture(creature_id: 23_382, gap: 1.0, alive: True),
    )
  let assert [
    store.TaxiNodes(store.SaveTaxiNode(
      taxi_node_id: 1,
      session_epoch:,
      character_id:,
      ..,
    )),
  ] = path_support.asked(outs:)
    as "a click on a new node asks the store to save node 1"
  assert session_epoch == player.character.saves.session_epoch
    as "the save names the character's session"
  assert character_id == player.character.character_id
    as "the save names the character"
  assert written(outs:) == [] as "nothing is written before the store answers"
  assert asking.taxi_nodes == []
    as "the node is not held before the store answers"
  let #(after, outs) =
    mail.answered(
      state: asking,
      rules:,
      answer: store.ForTaxiNodes(store.TaxiNodeSaved),
    )
  let assert [frame] = written(outs:)
    as "the saved node is written as one frame"
  assert frame.message_id == 0x0186 as "the frame is 0x0186"
  assert taxi_node_unlocked.decode(frame.body)
    == Ok(taxi_node_unlocked.TaxiNodeUnlocked(taxi_node_id: 1))
    as "the frame holds node 1"
  assert after.taxi_nodes == [1] as "the character holds the node"
  assert driver.warnings(outs) == [] as "nothing is logged"
}

pub fn taxi_click_on_held_node_writes_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(player, rules) =
    driver.a_player_of_faction(
      tables: shared(),
      faction: driver.player_faction,
      level: 1,
      quests: [],
    )
  let holding = character.State(..player.character, taxi_nodes: [1])
  let picture = trainers.picture(creature_id: 23_382, gap: 1.0, alive: True)
  // The client marks a node the player holds with kind 48, which opens the window and sends 0x7ea.
  let #(after, outs) =
    trainers.clicked(
      state: holding,
      rules:,
      unit_id: trainers.unit,
      kind: known_node,
      picture:,
    )
  assert path_support.asked(outs:) == []
    as "a click on a held node asks nothing"
  assert written(outs:) == [] as "and writes nothing"
  assert driver.warnings(outs:) == [] as "and is not a warning"
  assert after.taxi_nodes == [1] as "the set is as it was"
  // The client may keep kind 47 on a unit already in view after the node is unlocked
  // (`0x140479560.taxi_kinds` leaves open whether the unit is rebuilt), so a kind 47 click on a
  // held node is taken as a no-op and logged at debug level, not as a client fault.
  let #(after, outs) =
    trainers.clicked(
      state: holding,
      rules:,
      unit_id: trainers.unit,
      kind: new_node,
      picture:,
    )
  assert path_support.asked(outs:) == []
    as "a kind 47 click on a held node asks nothing"
  assert written(outs:) == [] as "and writes nothing"
  assert driver.warnings(outs:) == [] as "and is not a warning"
  assert list.any(driver.logs(outs:), fn(line) {
    line.0 == LogDebug && string.contains(line.1, "kind 47")
  })
    as "it is one debug line that names the kind"
  assert after.taxi_nodes == [1] as "the set is as it was"
}

pub fn taxi_click_on_a_type_two_node_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  // Node 1 as a type 2 node: the client puts none in its taxi graph, so it marks no taxi kind.
  use tables <- fixture_tables.changed(table: "TaxiNode", id: 1, with: [
    #("taxiNodeTypeEnum", Integer(2)),
  ])
  list.each([new_node, known_node], fn(kind) {
    assert_declined(
      plain_click(
        tables:,
        creature_id: 23_382,
        kind:,
        faction: Dominion,
        level: 1,
      ),
      ["type 2"],
      "a type 2 node",
    )
  })
}

pub fn taxi_unlock_refuses_node_of_other_faction_test() -> Nil {
  use <- owned_test.run(60_000)
  // Node 1 with each faction value, over a creature Friendly to both players.
  list.each(
    [
      #(0, Dominion, True),
      #(0, Exile, True),
      #(1, Dominion, False),
      #(1, Exile, True),
      #(2, Dominion, True),
      #(2, Exile, False),
    ],
    fn(row) {
      let #(node_faction, player, fits) = row
      use tables <- fixture_tables.changed(table: "TaxiNode", id: 1, with: [
        #("taxiNodeFactionEnum", Integer(node_faction)),
      ])
      let why =
        "a node of faction value "
        <> int.to_string(node_faction)
        <> " for the "
        <> case player {
          Dominion -> "Dominion"
          Exile -> "Exile"
        }
      case fits {
        True ->
          assert_unlocks(
            plain_click(
              tables:,
              creature_id: 23_382,
              kind: new_node,
              faction: player,
              level: 1,
            ),
            node_id: 1,
            why:,
          )
        False ->
          list.each([new_node, known_node], fn(kind) {
            assert_declined(
              plain_click(
                tables:,
                creature_id: 23_382,
                kind:,
                faction: player,
                level: 1,
              ),
              ["faction"],
              why,
            )
          })
      }
    },
  )
}

pub fn taxi_click_of_kind_47_on_a_held_node_is_taken_as_a_debug_no_op_test() -> Nil {
  use <- owned_test.run(10_000)
  // Node 1 is held, so the client would mark kind 48, but may keep kind 47 on a unit in view.
  let taken =
    click(
      tables: shared(),
      creature_id: 23_382,
      kind: new_node,
      faction: Exile,
      level: 1,
      held: [1],
      gap: 1.0,
    )
  let assert [interaction.Log(level: LogDebug, text:)] = taken.effects
    as "the click is one debug line and no unlock"
  assert string.contains(text, "kind 47") && string.contains(text, "node 1")
    as "the line names the kind and the node"
  assert taken.window == interaction.Closes as "nothing is held"
  // A node the player does not hold that is open by its flag is not excused: the client marks 48
  // for it from the start, so kind 47 stays a refusal.
  assert_declined(
    taken: click(
      tables: shared(),
      creature_id: 27_337,
      kind: new_node,
      faction: Exile,
      level: 1,
      held: [],
      gap: 1.0,
    ),
    words: ["kind 47", "kind 48"],
    why: "kind 47 on an open node the player does not hold",
  )
}

pub fn taxi_node_open_by_level_below_type_two_needs_no_unlock_test() -> Nil {
  use <- owned_test.run(60_000)
  // Node 5 opens at level 3 for an Exile, node 68 for a Dominion, node 106 at level 39; node 1
  // has no level. A node open by level is kind 48 and needs no save.
  list.each(
    [
      #(3107, 5, Exile, 2, False),
      #(3107, 5, Exile, 3, True),
      #(3107, 5, Exile, 10, True),
      #(10_892, 68, Dominion, 2, False),
      #(10_892, 68, Dominion, 3, True),
      #(35_913, 106, Exile, 38, False),
      #(35_913, 106, Exile, 39, True),
      #(23_382, 1, Exile, 50, False),
    ],
    fn(row) {
      let #(creature_id, node_id, faction, level, open) = row
      let why =
        "node "
        <> int.to_string(node_id)
        <> " at level "
        <> int.to_string(level)
      assert !trainers.hostile_to(faction_id: trainers.faction_of(creature_id:)).exile
        || faction == Dominion
        as "precondition: the creature is not Hostile to the player"
      case open {
        True -> {
          assert_nothing_to_do(
            plain_click(
              tables: shared(),
              creature_id:,
              kind: known_node,
              faction:,
              level:,
            ),
            why:,
          )
          assert_declined(
            plain_click(
              tables: shared(),
              creature_id:,
              kind: new_node,
              faction:,
              level:,
            ),
            ["kind 47"],
            why <> " asked as new",
          )
        }
        False -> {
          assert_unlocks(
            plain_click(
              tables: shared(),
              creature_id:,
              kind: new_node,
              faction:,
              level:,
            ),
            node_id:,
            why:,
          )
          assert_declined(
            plain_click(
              tables: shared(),
              creature_id:,
              kind: known_node,
              faction:,
              level:,
            ),
            ["kind 48"],
            why <> " asked as known",
          )
        }
      }
    },
  )
}

pub fn taxi_node_open_by_flag_bit_one_below_type_two_needs_no_unlock_test() -> Nil {
  use <- owned_test.run(60_000)
  // Node 39 holds flags 1: open for everyone, never saved.
  assert_nothing_to_do(
    plain_click(
      tables: shared(),
      creature_id: 27_337,
      kind: known_node,
      faction: Exile,
      level: 1,
    ),
    why: "node 39, flags bit 1",
  )
  assert_declined(
    plain_click(
      tables: shared(),
      creature_id: 27_337,
      kind: new_node,
      faction: Exile,
      level: 1,
    ),
    ["kind 47"],
    "node 39 asked as new",
  )
  // Node 1 with bit 1 set is open; with it clear it is not; as a type 1 node it is open too.
  use tables <- fixture_tables.changed(table: "TaxiNode", id: 1, with: [
    #("flags", Integer(57)),
  ])
  assert_nothing_to_do(
    plain_click(
      tables:,
      creature_id: 23_382,
      kind: known_node,
      faction: Exile,
      level: 1,
    ),
    why: "node 1 with flags 57",
  )
  use tables <- fixture_tables.changed(table: "TaxiNode", id: 1, with: [
    #("flags", Integer(57)),
    #("taxiNodeTypeEnum", Integer(1)),
  ])
  assert_nothing_to_do(
    plain_click(
      tables:,
      creature_id: 23_382,
      kind: known_node,
      faction: Exile,
      level: 1,
    ),
    why: "node 1 of type 1 with flags 57",
  )
}

pub fn taxi_click_kind_the_client_would_not_choose_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  // Each creature, the node it names and the one kind the client marks it with, for a player who
  // holds nothing: the click is taken for that kind and refused for the others.
  list.each(
    [
      #(23_531, 9, shuttle, "a shuttle node"),
      #(14_156, 12, settler, "a settler node"),
      #(23_382, 1, new_node, "a node that is not open"),
      #(27_337, 39, known_node, "a node that is open"),
    ],
    fn(row) {
      let #(creature_id, node_id, chosen, name) = row
      list.each([shuttle, settler, new_node, known_node], fn(kind) {
        let taken =
          plain_click(
            tables: shared(),
            creature_id:,
            kind:,
            faction: Exile,
            level: 1,
          )
        let why = name <> ", asked as kind " <> int.to_string(kind)
        case kind == chosen, kind == new_node {
          True, True -> assert_unlocks(taken:, node_id:, why:)
          True, False -> assert_nothing_to_do(taken:, why:)
          False, _ ->
            assert_declined(
              taken:,
              words: [
                "kind " <> int.to_string(kind),
                "kind " <> int.to_string(chosen),
              ],
              why:,
            )
        }
      })
    },
  )
}

pub fn taxi_click_out_of_range_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  assert_unlocks(
    click(
      tables: shared(),
      creature_id: 23_382,
      kind: new_node,
      faction: Dominion,
      level: 1,
      held: [],
      gap: reach -. 0.1,
    ),
    node_id: 1,
    why: "a gap just inside 9.0",
  )
  list.each([reach +. 0.1, 40.0], fn(gap) {
    assert_declined(
      click(
        tables: shared(),
        creature_id: 23_382,
        kind: new_node,
        faction: Dominion,
        level: 1,
        held: [],
        gap:,
      ),
      ["too far"],
      "a gap beyond 9.0",
    )
  })
}

pub fn taxi_click_on_node_with_no_row_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  // A creature whose taxiNodeId names no TaxiNode row.
  use tables <- fixture_tables.changed(table: "Creature2", id: 23_382, with: [
    #("taxiNodeId", Integer(9999)),
  ])
  list.each([new_node, known_node], fn(kind) {
    assert_declined(
      plain_click(
        tables:,
        creature_id: 23_382,
        kind:,
        faction: Dominion,
        level: 1,
      ),
      ["no TaxiNode row"],
      "a node with no row",
    )
  })
  // A creature with no node at all (Crafting Trainer Thorpe).
  list.each([shuttle, settler, new_node, known_node], fn(kind) {
    assert_declined(
      plain_click(
        tables: shared(),
        creature_id: trainers.thorpe,
        kind:,
        faction: Exile,
        level: 1,
      ),
      ["not a flight path"],
      "a creature with no node",
    )
  })
}
