//// The link from a creature to a quest objective, and whether the player's quest log
//// opens it.
////
//// ```
//// Creature2.questAnimStateId + questAnimObjectiveIndex ──────────┐
//// Creature2.prerequisiteIdAnimState (type 43 conditions, nested) ┴▶ links ─▶ [(quest, index)]
//// the columns + the player's log ─▶ of ─▶ NoLink | OpenLink | ClosedLink | UnreadLink
//// ```
////
//// - **The links** (`Creature2.objective_link`): `questAnimStateId` names a Quest2 and
////   `questAnimObjectiveIndex` the objective's index in it (-1 names the quest alone);
////   `prerequisiteIdAnimState` names a Prerequisite whose type 43 conditions of
////   comparison 1 each name a Quest2 (`objectId`) and an objective index (`value`), in
////   the rows its type 11 conditions of comparison 1 nest too
////   (`Prerequisite.prerequisiteTypeId.11`). The client reads both columns the same way
////   whatever the objective's type, and the server counts a use for the objectives of
////   type 5 and 32 these name (`objective.counts`).
//// - **Whether the link is open** (`SetAnimStatePrerequisiteState`, `0x14046c4d0`): a
////   creature with neither column has no link. A questAnim column is open while its quest
////   is Accepted and, for an index other than -1, the objective is open and the unit's
////   checklist bit is not marked (`QuestAnimInteractKind`, `0x1405a8b30`); when it is
////   closed the check ends there and the prerequisite column is not read. Otherwise a
////   prerequisite column, when set, decides: it is open when the prerequisite passes. A
////   prerequisite the table has no row for fails in the client (`Prerequisite.flags`), so
////   it is closed; the client's offer of a closed link is nothing at all
////   (`0x140479560.anim_state_exit`).

import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{type Creature2Id, PrerequisiteId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/quest/quest_view.{type QuestView}
import genesis_prime/shared/spell/activate
import gleam/bool
import gleam/dict.{type Dict}
import gleam/list
import gleam/option
import gleam/result

/// The index a questAnim column holds to name the quest alone.
const quest_alone = -1

/// The objectives a creature's row links it to, as (quest id, objective index), the
/// questAnim pair first. A creature the tables lack has none.
pub fn links(
  tables tables: table_store.Tables,
  creature_id creature_id: Creature2Id,
) -> List(#(Int, Int)) {
  case creature2.get(tables:, id: creature_id) {
    Error(Nil) -> []
    Ok(row) ->
      list.append(
        quest_anim_links(row:),
        prerequisite_links(
          activations: activate.activations(tables:),
          prerequisite_id: row.prerequisite_id_anim_state,
        ),
      )
  }
}

/// The objectives the creature's `prerequisiteIdVisibility` names as open, as (quest id,
/// objective index): the client is shown the creature while they are
/// (genesis_prime/shared/quest/visibility). A link of another kind than `links`, which the
/// client offers a use by.
/// None where the creature names no row the tables can load.
pub fn visibility_links(
  tables tables: table_store.Tables,
  row row: creature2.Creature2,
) -> List(#(Int, Int)) {
  links_named(by: prerequisite.load(
    id: PrerequisiteId(row.prerequisite_id_visibility),
    lookups: prerequisite.lookups_of(tables:),
  ))
}

/// The key of the linked objectives in the tables' store: for each (quest id, objective
/// index) the creatures whose rows link it, each once, in Creature2 id order.
const linked_key: table_store.DerivedKey(Dict(#(Int, Int), List(Creature2Id))) =
  table_store.DerivedKey("LinkedObjectives")

/// The creatures that link each objective, as a value the tables' load builds once,
/// under the tables' key, after the activations whose prerequisites it reads.
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key: linked_key, build: fn(tables) {
    Ok(
      creature2.all(tables)
      |> list.filter(has_link)
      |> list.fold(dict.new(), fn(linked, row) {
        let creature_id = creature2.id(row)
        list.fold(
          list.unique(links(tables:, creature_id:)),
          linked,
          fn(linked, pair) {
            dict.upsert(linked, pair, fn(creatures) {
              [creature_id, ..option.unwrap(creatures, [])]
            })
          },
        )
      })
      |> dict.map_values(fn(_, creatures) { list.reverse(creatures) }),
    )
  })
}

/// Whether some creature's row links the quest's objective at `index` (`links`).
pub fn is_linked(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
  index index: Int,
) -> Bool {
  dict.has_key(table_store.derived(tables:, key: linked_key), #(quest_id, index))
}

/// The creatures whose rows link the quest's objective at `index` (`links`), each once, in
/// Creature2 id order; none for an objective no creature links.
pub fn creatures_linked(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
  index index: Int,
) -> List(Creature2Id) {
  dict.get(table_store.derived(tables:, key: linked_key), #(quest_id, index))
  |> result.unwrap([])
}

/// Whether the creature's row names a quest animation or an animation prerequisite
/// (`Creature2.objective_link`): the client builds and offers such a creature whatever
/// its faction, while the objective it serves is open (`0x140456960.faction`,
/// `0x140479560.faction`, `0x14039d4a0.faction`).
pub fn has_link(row row: creature2.Creature2) -> Bool {
  row.quest_anim_state_id != 0 || row.prerequisite_id_anim_state != 0
}

fn quest_anim_links(row row: creature2.Creature2) -> List(#(Int, Int)) {
  case
    row.quest_anim_state_id != 0
    && row.quest_anim_objective_index != quest_alone
  {
    True -> [#(row.quest_anim_state_id, row.quest_anim_objective_index)]
    False -> []
  }
}

/// The (quest, index) pairs a Prerequisite row names as open (`prerequisite.objective_links`);
/// none for 0 or for an id the table has no row for.
fn prerequisite_links(
  activations activations: activate.Activations,
  prerequisite_id prerequisite_id: Int,
) -> List(#(Int, Int)) {
  links_named(by: dict.get(activations.prerequisites, prerequisite_id))
}

/// The (quest, index) pairs the loaded prerequisite names as open; none for one the tables
/// cannot load.
fn links_named(
  by loaded: Result(prerequisite.Prerequisite, refusal),
) -> List(#(Int, Int)) {
  loaded
  |> result.map(fn(held) { prerequisite.objective_links(prerequisite: held) })
  |> result.unwrap([])
}

/// Whether the quest log opens the creature's link, as the client's offer of its
/// activation reads it, for the subject the creature's prerequisite is checked for (the
/// player, with the creature as the second unit). The checklist index is the creature's
/// bit in a checklist objective's mask.
pub fn of(
  tables tables: table_store.Tables,
  activations activations: activate.Activations,
  subject subject: prerequisite.Subject,
  quests quests: QuestView,
  row row: creature2.Creature2,
  checklist_index checklist_index: Int,
) -> activate.Link {
  use <- bool.guard(when: !has_link(row:), return: activate.NoLink)
  let quest_anim_open = case row.quest_anim_state_id {
    0 -> True
    quest_id ->
      quest_anim_is_open(
        tables:,
        quests:,
        quest_id:,
        index: row.quest_anim_objective_index,
        checklist_index:,
      )
  }
  case quest_anim_open, row.prerequisite_id_anim_state {
    False, _ -> activate.ClosedLink
    True, 0 -> activate.OpenLink
    True, prerequisite_id ->
      prerequisite_link(activations:, subject:, prerequisite_id:)
  }
}

/// The link a prerequisite column decides: open when the prerequisite passes, closed when
/// it fails or the table has no row for it (`Prerequisite.flags`: a missing id fails),
/// unread when a condition the server does not read decides it.
fn prerequisite_link(
  activations activations: activate.Activations,
  subject subject: prerequisite.Subject,
  prerequisite_id prerequisite_id: Int,
) -> activate.Link {
  case dict.get(activations.prerequisites, prerequisite_id) {
    Error(Nil) -> activate.ClosedLink
    Ok(held) ->
      case prerequisite.check(prerequisite: held, subject:) {
        prerequisite.Passes -> activate.OpenLink
        prerequisite.Fails -> activate.ClosedLink
        prerequisite.NotRead(prerequisite_type:) ->
          activate.UnreadLink(prerequisite_type:)
      }
  }
}

/// `QuestAnimInteractKind` answers Interact: the quest is Accepted and the index is -1,
/// or the objective at the index is open and its unit's bit is not marked.
fn quest_anim_is_open(
  tables tables: table_store.Tables,
  quests quests: QuestView,
  quest_id quest_id: Int,
  index index: Int,
  checklist_index checklist_index: Int,
) -> Bool {
  quest_row.quest_of(tables:, id: quest_id)
  |> result.map(fn(quest) {
    quest_view.state(view: quests, quest:) == accepted
    && {
      index == quest_alone
      || {
        quest_view.objective_open(view: quests, quest:, index:)
        && !quest_view.is_marked(
          view: quests,
          quest:,
          index:,
          bit: checklist_index,
        )
      }
    }
  })
  |> result.unwrap(False)
}

/// The state number of an Accepted quest (`quest_view.state`).
const accepted = 1
