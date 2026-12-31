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
////   creature links them.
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

import genesis_prime/character/quest/virtual_pane.{
  type Class, Counted, NamedByCast, NoPane, NoPaneCreatureStands, NotFought,
  PaneListsNoCreature, QuestHasAStoppedSlot, Stopped,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/creature/creature_set.{type Sets, Sets}
import gleam/dict
import gleam/list
import gleam/set
import support/fixture_tables
import support/planted_table.{type Cell, Integer}
import tools/owned_test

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
    virtual_pane.counted(tables:, standing: set.from_list(standing), sets:)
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
      edits: [pane_of(objective: 16_574, group: 4985)],
      standing: [crystal_guardian],
      quest_id: 9161,
      objective_id: 16_574,
      class: Ok(Stopped(QuestHasAStoppedSlot)),
    ),
    Scene(
      name: "quest 9161: the other slot has no pane",
      edits: [pane_of(objective: 16_574, group: 4985)],
      standing: [crystal_guardian],
      quest_id: 9161,
      objective_id: 18_168,
      class: Ok(Stopped(NoPane)),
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
