//// The type 32 objectives (a virtual item) no creature links, and which of them a kill or a
//// press of a creature of their reward pane counts.
////
//// ```
//// each Quest2 slot of type 32 no creature row links ─▶ its own stop, Counted or CountedByPress
//// a quest where one such slot is stopped             ─▶ its other such slots stop too
//// the counted slots ─▶ objectives ─▶ ScriptRows.virtual_panes ─▶ objective.counts (a kill)
////                  └─▶ presses    ─▶ ScriptRows.virtual_presses ─▶ objective.counts (a press)
////
//// pane ─▶ listed creatures ─────────────┐
////      └▶ set words ─▶ creatures of Sets ┴▶ one stands? ─▶ one stands fought or a plant? ─▶ Counted
////                                          else none listed is, one that stands is pressed ─▶ CountedByPress
//// ```
////
//// - **The client counts no virtual item.** A type 32 objective is done only by the server's
////   0x35f and 0x361 (`QuestObjective.type.32.count_source`), and the client counts a unit of
////   the objective's reward pane TargetGroup for an objective of any type (`0x140550c50`).
////   Which event feeds a type 32 objective no creature links is the server's choice, marked as
////   a guess: a kill of a pane creature, as the type 4 objectives are fed
////   (genesis_prime/character/quest/collect_source), with a retail record (Jabbithole's text
////   of quest 3486) behind it. So one broken plant of the desert of Farside
////   (`harvest_node.is_plant`) counts one fruit; a primal crystal counts more
////   (`objective.gleam`).
//// - **Where nothing of the pane is fought or broken, a press counts** (a server choice,
////   bezgelor counts the use too): the use of a creature that stands and that a player
////   presses, which is one whose own activate spell the client offers (`0x140479560`), at once
////   or once its link lifts its path lock (`Creature2.objective_link`). A pane that lists a
////   creature the server fights is not counted by a press, even while none of them stands, so
////   no goal its kills feed is finished by pressing (quests 8994 and 9002, whose pane also
////   holds the Grimwort).
//// - **A slot a player meets by moving through a creature is counted by that move**
////   (genesis_prime/data/world/touch_goal): no kill counts it and it stops no other slot.
//// - **A hidden slot with no reward pane is done with the quest**
////   (`objective.names_nothing_to_count`, a server guess): no kill counts it and it stops no
////   other slot.
//// - **A slot counts only where every such slot of its quest can be finished.** A quest with
////   one slot that counts and one that cannot be finished would count a slot and never
////   complete, so each such slot of a quest is Counted or none is.
//// - **A pane's creatures** are those its rows list and those whose creature_set value is one
////   of its words (`TargetGroup.type.9`).
//// - **A slot is stopped** when it has no reward pane (`NoPane`), its pane has no creature
////   (`PaneListsNoCreature`: a test of a faction, a race or a creature set no creature
////   carries), none of them stands (`NoPaneCreatureStands`: a stored `spawn` row of any
////   world), no creature that stands is one the server fights (creation type 0) or a plant,
////   which it strikes (`harvest_node.is_plant`), and none is pressed (`NotFought`), or a spell
////   effect advances it (`NamedByCast`, so a kill would count it twice). An item
////   that names the slot does not stop it: using such an item does nothing in the client
////   (`Item2.questObjectiveActivationRequired.type_32`).

import genesis_prime/character/quest/kill_objective
import genesis_prime/character/quest/objective
import genesis_prime/character/quest/quest_log
import genesis_prime/data/gap
import genesis_prime/data/kind/objective_kind
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/target_group
import genesis_prime/shared/creature/creature_set.{type Sets}
import genesis_prime/shared/creature/harvest_node
import genesis_prime/shared/quest/objective_action
import genesis_prime/shared/quest/objective_link
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/spell/activate
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/result
import gleam/set.{type Set}

/// Why a slot is not counted.
pub type Stop {
  NoPane
  PaneListsNoCreature
  NoPaneCreatureStands
  NotFought
  NamedByCast
  QuestHasAStoppedSlot
}

/// Every stop, in the order the coverage prints them.
pub const every_stop = [
  NoPane,
  PaneListsNoCreature,
  NoPaneCreatureStands,
  NotFought,
  NamedByCast,
  QuestHasAStoppedSlot,
]

/// What the rule does with a slot.
pub type Class {
  Counted
  /// A press of a creature of its pane, by the creature's own activate spell, counts it.
  CountedByPress
  /// The server finishes it with its quest (`objective.uncountable_hidden`), so no kill
  /// counts it; it is no stop, and stops none of the quest's other slots.
  DoneWithTheQuest
  /// A move through its creature counts it (`touch_goal`), so no kill counts it; it is no
  /// stop, and stops none of the quest's other slots.
  ByTouch
  Stopped(reason: Stop)
}

/// One type 32 slot no creature links: its quest, its index in the quest's objectives, the
/// QuestObjective id and its class.
pub type Slot {
  Slot(quest_id: Int, index: Int, objective_id: Int, class: Class)
}

/// The class of each type 32 slot of the quests that no creature links (`objective_link`), where
/// `standing` holds the Creature2 ids that have a stored spawn row and `sets` the creature set of
/// each creature that has one.
pub fn counted(
  tables tables: table_store.Tables,
  standing standing: Set(Int),
  sets sets: Sets,
  touched touched: Set(Int),
) -> List(Slot) {
  quest_log.quests(tables:)
  |> list.flat_map(slots_of(
    tables:,
    quest: _,
    stands: set.contains(standing, _),
    sets:,
    touched:,
  ))
}

/// The unlinked type 32 slots of one quest with their classes: each is counted by a move
/// (`touched`, the QuestObjective ids of the touch goals), done with the quest, has its own
/// stop, or is Counted; where one of them is stopped, the others that would count
/// stop with the quest.
fn slots_of(
  tables tables: table_store.Tables,
  quest quest: quest_row.Quest,
  stands stands: fn(Int) -> Bool,
  sets sets: Sets,
  touched touched: Set(Int),
) -> List(Slot) {
  let own =
    list.index_map(quest.objectives, fn(goal, index) { #(index, goal) })
    |> list.filter_map(fn(slot) {
      let #(index, goal) = slot
      case
        objective_kind.is_virtual_item(goal.kind)
        && !objective_link.is_linked(tables:, quest_id: quest.id, index:)
      {
        True -> {
          let class = fn() {
            use <- bool.guard(set.contains(touched, goal.objective_id), ByTouch)
            use <- bool.guard(
              objective.names_nothing_to_count(
                tables:,
                quest_id: quest.id,
                index:,
                objective: goal,
              ),
              DoneWithTheQuest,
            )
            own_class(
              tables:,
              quest_id: quest.id,
              index:,
              pane: goal.reward_pane,
              stands:,
              sets:,
            )
          }
          Ok(Slot(
            quest_id: quest.id,
            index:,
            objective_id: goal.objective_id,
            class: class(),
          ))
        }
        False -> Error(Nil)
      }
    })
  let every_slot_counts =
    list.all(own, fn(slot) {
      case slot.class {
        Counted | CountedByPress | DoneWithTheQuest | ByTouch -> True
        Stopped(..) -> False
      }
    })
  case every_slot_counts {
    True -> own
    False ->
      list.map(own, fn(slot) {
        case slot.class {
          Counted | CountedByPress ->
            Slot(..slot, class: Stopped(QuestHasAStoppedSlot))
          DoneWithTheQuest | ByTouch | Stopped(..) -> slot
        }
      })
  }
}

/// What the slot alone allows: the first stop that holds, or Counted. A slot a spell effect
/// advances is stopped before its pane is read, so a cast counts it and a kill never does; an
/// item that names the slot does not stop it.
fn own_class(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
  index index: Int,
  pane pane: Int,
  stands stands: fn(Int) -> Bool,
  sets sets: Sets,
) -> Class {
  let listed = creatures_of(tables:, pane:, sets:)
  let standing = list.filter(listed, stands)
  case
    objective_action.by_effect(tables:, quest_id:, index:),
    pane,
    listed,
    standing
  {
    True, _, _, _ -> Stopped(NamedByCast)
    False, 0, _, _ -> Stopped(NoPane)
    False, _, [], _ -> Stopped(PaneListsNoCreature)
    False, _, _, [] -> Stopped(NoPaneCreatureStands)
    False, _, _, _ -> {
      let struck = fn(creature_id) {
        kill_objective.fights(tables:, creature_id:)
        || is_plant(tables:, creature_id:)
      }
      use <- bool.guard(list.any(standing, struck), Counted)
      case
        !list.any(listed, struck) && list.any(standing, is_pressed(tables, _))
      {
        True -> CountedByPress
        False -> Stopped(NotFought)
      }
    }
  }
}

/// Whether a player presses the creature of the id: its row names an activate spell the client
/// offers (`activate.offers_its_spell`), and no path lock holds it for good, as a link of its
/// own lifts the lock while the player's quest log opens it (`Creature2.objective_link`).
fn is_pressed(tables: table_store.Tables, creature_id: Int) -> Bool {
  case creature2.get(tables, Creature2Id(creature_id)) {
    Ok(row) ->
      activate.offers_its_spell(row:)
      && { !activate.path_locked(row) || objective_link.has_link(row:) }
    Error(Nil) -> False
  }
}

/// Whether the creature of the id is a plant (`harvest_node.is_plant`).
fn is_plant(
  tables tables: table_store.Tables,
  creature_id creature_id: Int,
) -> Bool {
  case creature2.get(tables, Creature2Id(creature_id)) {
    Ok(creature) -> harvest_node.is_plant(tables:, creature:)
    Error(Nil) -> False
  }
}

/// The Creature2 ids of a pane, each once: those its rows list, and those whose creature set
/// is one of its words.
fn creatures_of(
  tables tables: table_store.Tables,
  pane pane: Int,
  sets sets: Sets,
) -> List(Int) {
  let words = target_group.set_words_of(tables:, group: pane)
  let members =
    dict.filter(sets.by_creature, fn(_, value) { list.contains(words, value) })
  target_group.listed_creatures(tables:, group: pane)
  |> list.append(dict.keys(members))
  |> list.unique
}

/// The QuestObjective ids of the slots that are Counted.
pub fn objectives(slots slots: List(Slot)) -> Set(Int) {
  ids_of(slots:, class: Counted)
}

/// The QuestObjective ids of the slots that are CountedByPress.
pub fn presses(slots slots: List(Slot)) -> Set(Int) {
  ids_of(slots:, class: CountedByPress)
}

fn ids_of(slots slots: List(Slot), class class: Class) -> Set(Int) {
  list.filter(slots, fn(slot) { slot.class == class })
  |> list.map(fn(slot) { slot.objective_id })
  |> set.from_list
}

/// The pressed goals whose pane's creatures have at least as many spawns in `spawn_counts` (the
/// rows of each Creature2 id) as the goal's count, so that each unit counts once.
/// `objective_units.reused` holds every unlinked type 32 goal of a count above 1, since no
/// creature row links it one.
pub fn supplied_presses(
  tables tables: table_store.Tables,
  slots slots: List(Slot),
  spawn_counts spawn_counts: Dict(Int, Int),
  sets sets: Sets,
) -> Set(Int) {
  list.filter(slots, fn(slot) {
    let assert Ok(quest) = quest_row.quest_of(tables:, id: slot.quest_id)
      as "a slot's quest has its rows in the tables"
    let assert [goal, ..] = list.drop(quest.objectives, slot.index)
      as "a slot's index is one of its quest's objectives"
    let spawns =
      creatures_of(tables:, pane: goal.reward_pane, sets:)
      |> list.map(fn(creature) {
        result.unwrap(dict.get(spawn_counts, creature), 0)
      })
      |> int.sum
    slot.class == CountedByPress && spawns >= goal.count
  })
  |> list.map(fn(slot) { slot.objective_id })
  |> set.from_list
}

/// Why the slot is stopped from the tables alone, taking every creature to stand and none to
/// have a creature set: the stop a reader without the stored spawns and set rows (the bot's
/// plan) can name. A slot the tables alone leave counted is reported as
/// `NoPaneCreatureStands`, the one stop only the spawns decide, and so is a slot the rule does
/// not list (a linked one, or one that is not type 32). One done with its quest has no pane.
pub fn stop_of(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
  index index: Int,
) -> Stop {
  let found = {
    use quest <- result.try(
      quest_row.quest_of(tables:, id: quest_id) |> result.replace_error(Nil),
    )
    slots_of(
      tables:,
      quest:,
      stands: fn(_) { True },
      sets: creature_set.none(),
      touched: set.new(),
    )
    |> list.find(fn(slot) { slot.index == index })
  }
  case found {
    Ok(Slot(class: Stopped(reason), ..)) -> reason
    Ok(Slot(class: DoneWithTheQuest, ..)) | Ok(Slot(class: ByTouch, ..)) ->
      NoPane
    Ok(Slot(class: CountedByPress, ..)) -> NotFought
    Ok(Slot(class: Counted, ..)) | Error(Nil) -> NoPaneCreatureStands
  }
}

/// What a stop says, in the words the bot's plan and the coverage measure print.
pub fn label(stop stop: Stop) -> String {
  case stop {
    NoPane -> "its reward pane is not set, so no creature is named"
    PaneListsNoCreature ->
      "its reward pane lists no creature (it tests a faction, a race or a creature set no creature carries)"
    NoPaneCreatureStands ->
      "no creature of its reward pane has a stored spawn row, here or in another unlinked virtual-item slot of the quest"
    NotFought ->
      "no creature of its reward pane that stands is one the server fights (creation type 0) or a plant"
    NamedByCast ->
      "a spell effect advances it, so a cast counts it and a kill would count it twice"
    QuestHasAStoppedSlot ->
      "another unlinked virtual-item slot of its quest is stopped, so the quest would never complete"
  }
}

/// What the rule leaves undone, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Virtual-item objectives",
      missing: "what feeds a virtual-item objective that no creature links: the client's tables and code name no event for it, so the server counts a kill of a creature of the objective's reward pane, and where the pane lists nothing it fights or breaks a press of one, each a guess of its own",
    ),
    gap.Entry(
      area: "Virtual-item objectives",
      missing: "a quest with a virtual-item objective that no creature links and that the server stops (no reward pane, a pane that lists no creature and has no creature of a creature set, no pane creature with a stored spawn, none of those that stand fought by the server, a plant or pressed, or a spell effect that advances it): its other such objectives stop with it, so the quest cannot be finished here (the coverage measure counts each stop)",
    ),
    gap.Entry(
      area: "Virtual-item objectives",
      missing: "a quest with a virtual-item objective that a spell effect advances beside one that would count: the second stops too, although the cast can finish the first",
    ),
  ]
}
