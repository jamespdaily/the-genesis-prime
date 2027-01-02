//// Which unlinked type 32 slots count by the creatures of their reward pane
//// (`genesis_prime/character/quest/virtual_pane`). Expected values come from these places.
//// - Jim's decision of 2026-12-06 on the issue: the server may count a type 32 slot no
////   creature links by the creatures of its reward pane, only where every such slot of the
////   quest has a pane creature that stands (a stored `spawn` row) and that the server fights
////   (creation type 0); a slot a spell effect already advances stays with the cast; a pane
////   that lists its creatures through a type 11 sub-group counts as the pane's creatures.
//// - `0x140550c50`: the client counts a unit of the reward pane TargetGroup for an objective of
////   any type (sure). The client counts no virtual item, so the kill as the event is the
////   server's marked guess (`QuestObjective.type.32.sources`).
//// - Quest 3486 (rows of the fixture): objective 4485 is its slot 1 (index 1 of `objective0..`:
////   4987, 4485), type 32, virtual item 206, count 5, reward pane TargetGroup 4985 = Creature2
////   11924 and 11925 (the fixture holds only 11925, creation type 0).
//// - Quest 9161: objectives 16574 (slot 1) and 18168 (slot 3) are type 32 with pane 0, and no
////   creature links them. Both are hidden (flags 264), so each is done with the quest; the
////   edit to flags 256 makes one visible, which leaves it a slot with no pane.
//// - Quest 7380: objective 13678 (slot 0, type 32, count 12) has the reward pane 4447, which
////   lists Creature2 35916 through a sub-group; 13839 to 13842 (slots 1 to 4) are hidden type
////   32 slots of the same virtual item with no pane.
//// - Quest 3741: objective 4813 (type 32, virtual item 363) is linked by a creature row, so
////   the rule leaves it to the use.
//// - Quest 5444: objective 8010 (slot 1) is type 5 with the pane 2451, a type 11 union of
////   2452 (Creature2 9633, 9634, 15756, 23427, 23588) and 9152 (61532); the edit makes it a
////   type 32 slot to show that a pane listed through a sub-group counts.
//// - Quest 5348: objective 7911 (slot 0) is type 32, count 10, with the reward pane
////   TargetGroup 6209, a type 9 group of the sets 22680 and 22681; no creature links it.
////   Creature2 23301 (Toxic Fraz, creation type 0) carries 22680 in the creature_set rows.
////   TargetGroup 1584 is type 9 too and holds 16040, which 6209 does not.
//// - TargetGroup 959 is type 9, 847 type 3 and 1160 type 11 (a union of the type 9 groups 1159
////   and 959): they list no creature.
//// - Spell4Effects 89873 is an effectType 42 row (`dataBits00` a quest, `dataBits01` an
////   objective index): the edit points it at quest 3486 index 1, as `objective_action` reads it.
//// - Item2 `quest2IdActivationRequired` and `questObjectiveActivationRequired` name an
////   objective an item needs open; the client does nothing for a use of such an item on a
////   type 32 slot (`Item2.questObjectiveActivationRequired.type_32`), so the item does not stop
////   the slot.
//// - Quests 7742 and 7743 (the desert plants of Farside): objectives 14217 and 14218 are slot
////   0 with pane 4929 (Creature2 38681), 14250 and 14251 slot 1 with pane 4930 (38682), each
////   type 32, count 20, virtual items 467 and 468. Both creatures are CreationTypeEnum 5
////   with a TradeskillHarvestingInfo row of no tier and no prerequisite.

import genesis_prime/character/quest/objective
import genesis_prime/character/quest/virtual_pane.{
  type Class, ByTouch, Counted, DoneWithTheQuest, NamedByCast, NoPane,
  NoPaneCreatureStands, NotFought, PaneListsNoCreature, QuestHasAStoppedSlot,
  Stopped,
}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2DifficultyId, Creature2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/root/content/creature_set as content_creature_set
import genesis_prime/shared/creature/creature_set.{type Sets, Sets}
import genesis_prime/shared/creature/harvest_node
import genesis_prime/shared/quest/objective_event
import gleam/dict
import gleam/list
import gleam/result
import gleam/set
import support/collect_placement_support as collect
import support/content_support
import support/fixture_tables
import support/planted_table.{type Cell, Integer}
import support/quest_support
import support/touch_support
import support/whole_data
import tools/owned_test
import unitest

/// One scene: the edits to the fixture's rows, the Creature2 ids that stand, the slot looked
/// at (its quest and its QuestObjective id) and the class it must have (`Error(Nil)`: the rule
/// does not list it).
type Scene {
  Scene(
    name: String,
    edits: List(#(String, Int, List(#(String, Cell)))),
    standing: List(Int),
    quest_id: Int,
    objective_id: Int,
    class: Result(Class, Nil),
  )
}

fn pane_of(
  objective objective: Int,
  group group: Int,
) -> #(String, Int, List(#(String, Cell))) {
  #("QuestObjective", objective, [#("targetGroupIdRewardPane", Integer(group))])
}

/// The edit that shows a hidden slot of flags 264 to the player.
fn visible(objective objective: Int) -> #(String, Int, List(#(String, Cell))) {
  #("QuestObjective", objective, [#("flags", Integer(256))])
}

/// The class `virtual_pane.counted` gives the slot of the quest, or Error(Nil) when the slot is
/// not listed.
fn class_of(
  tables tables: table_store.Tables,
  standing standing: List(Int),
  sets sets: Sets,
  quest_id quest_id: Int,
  objective_id objective_id: Int,
) -> Result(Class, Nil) {
  let found =
    virtual_pane.counted(
      tables:,
      standing: set.from_list(standing),
      sets:,
      touched: set.new(),
    )
    |> list.find(fn(slot) {
      slot.quest_id == quest_id && slot.objective_id == objective_id
    })
  case found {
    Ok(slot) -> Ok(slot.class)
    Error(Nil) -> Error(Nil)
  }
}

const crystal_guardian = 11_925

const toxic_fraz = 23_301

/// The sets of one creature of the value.
fn one_member(creature creature: Int, value value: Int) -> Sets {
  Sets(by_creature: dict.from_list([#(creature, value)]))
}

/// The class of quest 5348's slot, whose pane 6209 is a creature set.
fn neurotoxin_class(
  standing standing: List(Int),
  sets sets: Sets,
) -> Result(Class, Nil) {
  class_of(
    tables: fixture_tables.shared(),
    standing:,
    sets:,
    quest_id: 5348,
    objective_id: 7911,
  )
}

pub fn a_pane_that_is_a_creature_set_is_counted_when_a_member_stands_test() -> Nil {
  use <- owned_test.run(60_000)
  assert neurotoxin_class(
      standing: [toxic_fraz],
      sets: one_member(creature: toxic_fraz, value: 22_680),
    )
    == Ok(Counted)
    as "a creature that carries a word of the pane stands and is fought"
}

pub fn a_pane_that_is_a_creature_set_with_no_member_is_stopped_as_listing_no_creature_test() -> Nil {
  use <- owned_test.run(60_000)
  assert neurotoxin_class(standing: [toxic_fraz], sets: creature_set.none())
    == Ok(Stopped(PaneListsNoCreature))
    as "no creature has a set, so the pane has no member"
  assert neurotoxin_class(
      standing: [toxic_fraz],
      sets: one_member(creature: toxic_fraz, value: 16_040),
    )
    == Ok(Stopped(PaneListsNoCreature))
    as "a set the pane does not hold makes its creature no member"
}

pub fn a_pane_that_is_a_creature_set_whose_members_stand_nowhere_is_stopped_for_that_test() -> Nil {
  use <- owned_test.run(60_000)
  assert neurotoxin_class(
      standing: [crystal_guardian],
      sets: one_member(creature: toxic_fraz, value: 22_680),
    )
    == Ok(Stopped(NoPaneCreatureStands))
    as "the pane has a member and no member stands"
}

pub fn an_unlinked_type_32_slot_counts_by_its_pane_only_where_every_such_slot_of_its_quest_has_a_standing_creature_the_server_fights_test() -> Nil {
  use <- owned_test.run(60_000)
  let scenes = [
    Scene(
      name: "a creature of the pane stands and is fought, though the pane's other creature (11924) has no stored row",
      edits: [],
      standing: [crystal_guardian],
      quest_id: 3486,
      objective_id: 4485,
      class: Ok(Counted),
    ),
    Scene(
      name: "no creature stands",
      edits: [],
      standing: [],
      quest_id: 3486,
      objective_id: 4485,
      class: Ok(Stopped(NoPaneCreatureStands)),
    ),
    Scene(
      name: "only a creature outside the pane stands",
      edits: [],
      standing: [9633],
      quest_id: 3486,
      objective_id: 4485,
      class: Ok(Stopped(NoPaneCreatureStands)),
    ),
    Scene(
      name: "the slot has no reward pane",
      edits: [pane_of(objective: 4485, group: 0)],
      standing: [crystal_guardian],
      quest_id: 3486,
      objective_id: 4485,
      class: Ok(Stopped(NoPane)),
    ),
    Scene(
      name: "the pane is a type 9 test, which lists no creature",
      edits: [pane_of(objective: 4485, group: 959)],
      standing: [crystal_guardian],
      quest_id: 3486,
      objective_id: 4485,
      class: Ok(Stopped(PaneListsNoCreature)),
    ),
    Scene(
      name: "the pane is a type 11 union of type 9 tests, which lists no creature",
      edits: [pane_of(objective: 4485, group: 1160)],
      standing: [crystal_guardian],
      quest_id: 3486,
      objective_id: 4485,
      class: Ok(Stopped(PaneListsNoCreature)),
    ),
    Scene(
      name: "the pane is a type 3 test, which lists no creature",
      edits: [pane_of(objective: 4485, group: 847)],
      standing: [crystal_guardian],
      quest_id: 3486,
      objective_id: 4485,
      class: Ok(Stopped(PaneListsNoCreature)),
    ),
    Scene(
      name: "the creature that stands has creation type 8, which the server does not fight",
      edits: [
        #("Creature2", crystal_guardian, [#("CreationTypeEnum", Integer(8))]),
      ],
      standing: [crystal_guardian],
      quest_id: 3486,
      objective_id: 4485,
      class: Ok(Stopped(NotFought)),
    ),
    Scene(
      name: "a spell effect advances the slot, so the cast counts it",
      edits: [
        #("Spell4Effects", 89_873, [
          #("dataBits00", Integer(3486)),
          #("dataBits01", Integer(1)),
        ]),
      ],
      standing: [crystal_guardian],
      quest_id: 3486,
      objective_id: 4485,
      class: Ok(Stopped(NamedByCast)),
    ),
    Scene(
      name: "an item that needs the slot open does not stop it",
      edits: [
        #("Item2", 4861, [
          #("quest2IdActivationRequired", Integer(3486)),
          #("questObjectiveActivationRequired", Integer(1)),
        ]),
      ],
      standing: [crystal_guardian],
      quest_id: 3486,
      objective_id: 4485,
      class: Ok(Counted),
    ),
    Scene(
      name: "a creature links the slot",
      edits: [],
      standing: [crystal_guardian, 12_919],
      quest_id: 3741,
      objective_id: 4813,
      class: Error(Nil),
    ),
    Scene(
      name: "a pane that lists its creatures through a type 11 sub-group counts",
      edits: [
        #("QuestObjective", 8010, [
          #("type", Integer(32)),
          #("data", Integer(206)),
        ]),
      ],
      standing: [23_427],
      quest_id: 5444,
      objective_id: 8010,
      class: Ok(Counted),
    ),
    Scene(
      name: "quest 9161: a slot with a pane and a standing creature stops with the quest's other slot",
      edits: [
        pane_of(objective: 16_574, group: 4985),
        visible(objective: 18_168),
      ],
      standing: [crystal_guardian],
      quest_id: 9161,
      objective_id: 16_574,
      class: Ok(Stopped(QuestHasAStoppedSlot)),
    ),
    Scene(
      name: "quest 9161: the other slot, visible, has no pane",
      edits: [
        pane_of(objective: 16_574, group: 4985),
        visible(objective: 18_168),
      ],
      standing: [crystal_guardian],
      quest_id: 9161,
      objective_id: 18_168,
      class: Ok(Stopped(NoPane)),
    ),
    Scene(
      name: "quest 9161: a hidden slot with no pane is done with the quest",
      edits: [pane_of(objective: 16_574, group: 4985)],
      standing: [crystal_guardian],
      quest_id: 9161,
      objective_id: 18_168,
      class: Ok(DoneWithTheQuest),
    ),
    Scene(
      name: "quest 9161: a slot beside one done with the quest counts",
      edits: [pane_of(objective: 16_574, group: 4985)],
      standing: [crystal_guardian],
      quest_id: 9161,
      objective_id: 16_574,
      class: Ok(Counted),
    ),
    Scene(
      name: "quest 9161: a slot whose pane lists a creature that does not stand stops with its own reason",
      edits: [
        pane_of(objective: 16_574, group: 4985),
        pane_of(objective: 18_168, group: 2452),
      ],
      standing: [crystal_guardian],
      quest_id: 9161,
      objective_id: 18_168,
      class: Ok(Stopped(NoPaneCreatureStands)),
    ),
    Scene(
      name: "quest 9161: the slot that stands stops with the quest's slot whose pane has no standing creature",
      edits: [
        pane_of(objective: 16_574, group: 4985),
        pane_of(objective: 18_168, group: 2452),
      ],
      standing: [crystal_guardian],
      quest_id: 9161,
      objective_id: 16_574,
      class: Ok(Stopped(QuestHasAStoppedSlot)),
    ),
    Scene(
      name: "quest 9161: an optional slot (flag 0x20) with no pane stops the quest's other slot too",
      edits: [
        pane_of(objective: 16_574, group: 4985),
        #("QuestObjective", 18_168, [#("flags", Integer(32))]),
      ],
      standing: [crystal_guardian],
      quest_id: 9161,
      objective_id: 16_574,
      class: Ok(Stopped(QuestHasAStoppedSlot)),
    ),
    Scene(
      name: "quest 9161: both slots have a pane with a creature that stands, so both count",
      edits: [
        pane_of(objective: 16_574, group: 4985),
        pane_of(objective: 18_168, group: 4985),
      ],
      standing: [crystal_guardian],
      quest_id: 9161,
      objective_id: 18_168,
      class: Ok(Counted),
    ),
  ]
  list.each(scenes, fn(scene) {
    use tables <- fixture_tables.changes(edits: scene.edits)
    assert class_of(
        tables:,
        standing: scene.standing,
        sets: creature_set.none(),
        quest_id: scene.quest_id,
        objective_id: scene.objective_id,
      )
      == scene.class
      as scene.name
  })
}

pub fn the_scrolls_of_quest_7380_count_beside_its_four_hidden_goals_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let scroll_seller = 35_916
  let slots =
    virtual_pane.counted(
      tables:,
      standing: set.from_list([scroll_seller]),
      sets: creature_set.none(),
      touched: set.new(),
    )
  let rows =
    objective.ScriptRows(
      ..objective.no_rows(),
      virtual_panes: virtual_pane.objectives(slots:),
    )
  let killed =
    objective.advance(
      reused: set.new(),
      log: quest_support.fresh(quest_id: 7380),
      tables:,
      event: objective_event.Killed(
        target: quest_support.unit_of(creature: scroll_seller),
        checklist_index: -1,
        difficulty: Creature2DifficultyId(0),
        hostile: False,
      ),
      now_ms: 0,
      scripts: rows,
    )
  assert killed.effects
    == [
      objective.SendProgress(quest_id: 7380, objective_index: 0, progress: 1),
    ]
    as "13678: a kill of a creature of pane 4447 is a scroll"
  list.each([13_839, 13_840, 13_841, 13_842], fn(objective_id) {
    assert class_of(
        tables:,
        standing: [scroll_seller],
        sets: creature_set.none(),
        quest_id: 7380,
        objective_id:,
      )
      == Ok(DoneWithTheQuest)
      as "a hidden slot with no pane is done with the quest, not stopped"
  })
}

pub fn a_goal_a_move_counts_needs_no_pane_test() -> Nil {
  use <- owned_test.run(60_000)
  let class = fn(touched) {
    virtual_pane.counted(
      tables: fixture_tables.shared(),
      standing: set.new(),
      sets: Sets(by_creature: dict.new()),
      touched: set.from_list(touched),
    )
    |> list.find(fn(slot) { slot.objective_id == touch_support.objective })
    |> result.map(fn(slot) { slot.class })
  }
  assert class([touch_support.objective]) == Ok(ByTouch)
  assert class([]) == Ok(Stopped(NoPane)) as "18016 has no reward pane"
}

const prickly_cactus = 38_681

const valo_alera = 38_682

/// The desert plants' slots: each quest with its QuestObjective id.
const plant_slots = [
  #(7742, 14_217),
  #(7742, 14_250),
  #(7743, 14_218),
  #(7743, 14_251),
]

pub fn a_standing_plant_lets_its_goal_count_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let class = fn(standing, slot: #(Int, Int)) {
    class_of(
      tables:,
      standing:,
      sets: creature_set.none(),
      quest_id: slot.0,
      objective_id: slot.1,
    )
  }
  list.each(plant_slots, fn(slot) {
    assert class([prickly_cactus, valo_alera], slot) == Ok(Counted)
      as "its plant stands"
    assert class([], slot) == Ok(Stopped(NoPaneCreatureStands))
      as "no plant stands"
  })
}

pub fn a_plant_counts_its_own_fruit_only_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let scripts =
    objective.ScriptRows(
      ..objective.no_rows(),
      virtual_panes: virtual_pane.objectives(virtual_pane.counted(
        tables:,
        standing: set.from_list([prickly_cactus, valo_alera]),
        sets: creature_set.none(),
        touched: set.new(),
      )),
    )
  let counts = fn(creature, index) {
    objective.counts(
      tables:,
      event: objective_event.Killed(
        target: quest_support.unit_of(creature:),
        checklist_index: -1,
        difficulty: Creature2DifficultyId(1),
        hostile: False,
      ),
      quest_id: 7742,
      index:,
      objective: quest_support.objective_at(tables:, quest_id: 7742, index:),
      scripts:,
    )
  }
  assert counts(prickly_cactus, 0) as "a cactus counts its fruit, 14217"
  assert !counts(prickly_cactus, 1) as "and not the Valo Alera's, 14250"
  assert counts(valo_alera, 1)
  assert !counts(valo_alera, 0)
}

pub fn only_the_goals_of_the_desert_plants_become_counted_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [
    whole_data.client_tables(),
    whole_data.world_database(),
  ])
  let world = collect.places_and_world_database()
  let tables = world.tables
  let standing =
    set.from_list(list.map(world.stored, fn(row) { row.creature_id }))
  let plants =
    set.filter(standing, fn(id) {
      case creature2.get(tables:, id: Creature2Id(id)) {
        Ok(creature) -> harvest_node.is_plant(tables:, creature:)
        Error(Nil) -> False
      }
    })
  let assert Ok(rows) =
    content_creature_set.rows(db: content_support.connect(world.database))
    as "the creature_set rows read back"
  let assert Ok(sets) = creature_set.select(rows:, tables:)
    as "the creature sets are valid"
  let counted = fn(standing) {
    virtual_pane.objectives(virtual_pane.counted(
      tables:,
      standing:,
      sets:,
      touched: set.new(),
    ))
  }
  // The primal crystals of quests 7728 and 7729 are plants too, and stand by the place file.
  let crystal_goals = [14_080, 14_081, 14_088, 14_090, 14_091, 14_092]
  assert set.difference(
      counted(standing),
      counted(set.difference(standing, plants)),
    )
    == set.from_list(list.append(
      list.map(plant_slots, fn(slot) { slot.1 }),
      crystal_goals,
    ))
    as "the plants that stand open the four desert goals, the six crystal goals and no other"
}
