//// Which units' visibility prerequisites fail for a player: the set of sight keys the
//// connection tells its map, so the map shows the player only the units whose key does
//// not fail (genesis_prime/map/map).
////
//// ```
//// the load                    ─▶ one gate for each prerequisite of a world, with its sight keys
//// world_entry (the Join)      ─▶ hidden_at_entry(world's gates, character, place, quests)
//// the end of each step        ─▶ hidden(world's gates, the cast rule's subject)
//// hidden changed since the last step ─▶ VisibilityChanged told to the map ─▶ the map's VisibilityChanged
//// ```
////
//// - **What hides a unit** is a verdict of `Fails` for the prerequisite named by
////   its Creature2 row's `prerequisiteIdVisibility`. A prerequisite the server does
////   not read (`NotRead`) and a unit with none (0) are shown; a condition of type 47,
////   27, 30, 76, 142, 167, 193 or 203 is one of those, though a cast it gates fails. The
////   client never tests this column itself: it only removes a unit on the server's
////   0x355 or 0x262 flag 128 (`Creature2.prerequisiteIdVisibility`), so the server
////   decides.
//// - **A unit's own answer**: where a condition reads the check's creature (type 94,
////   `Prerequisite.prerequisiteTypeId.94`), the key of a unit a checklist counts holds its
////   checklist index and the check is made with it; any other prerequisite, and a unit on
////   no checklist, has one key for all units, checked with no creature.
//// - **At entry** the connection holds no cast and no unit yet, so the subject is the
////   player as the character and its place give it, with the quest log, the health it
////   enters at and no casts (`prerequisite.entering_subject`); every started spawn's
////   visibility prerequisite of the world reads only the faction, the quest log and
////   the casts on the player. It holds no checker, so a condition on the player's
////   items, ability book or world difficulty is not read there, and the first
////   end-of-step check decides it. It is told of no public event yet, so a condition on an
////   event's goal (type 118) reads it as inactive.
//// - **At a step** the subject is the one the cast rule holds for the player
////   (`cast_tick.subject_of`), with the checker: the items, the ability book and the
////   world difficulty, and with the goals of the public events the player is told of, so a
////   unit can appear and go as its event's goals open and finish.

import genesis_prime/data/table/id.{type PrerequisiteId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/store/store.{type Character}
import genesis_prime/shared/quest/prerequisite.{type Prerequisite, type Subject}
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/quest/quest_view.{type QuestView}
import gleam/int
import gleam/list
import gleam/option.{type Option}
import gleam/set.{type Set}

/// What decides whether one unit is shown: the prerequisite its Creature2 row
/// names and, where a condition of it reads the check's creature, the unit's place
/// on the checklists (its checklist index). Units with one key get one answer.
pub type SightKey {
  /// No condition reads the unit: every unit behind the prerequisite is one.
  EveryUnit(prerequisite_id: PrerequisiteId)
  /// A condition reads the unit (type 94): one answer for each list place.
  ListPlace(prerequisite_id: PrerequisiteId, checklist_index: Int)
}

/// A loaded prerequisite with the sight keys it decides, each of them once.
pub type Gate {
  Gate(prerequisite: Prerequisite, keys: List(SightKey))
}

/// The key of a unit of this checklist index behind the prerequisite.
pub fn key(
  prerequisite prerequisite: Prerequisite,
  checklist_index checklist_index: Int,
) -> SightKey {
  let prerequisite_id = prerequisite.id(prerequisite:)
  case prerequisite.reads_creature(prerequisite:) {
    True -> ListPlace(prerequisite_id:, checklist_index:)
    False -> EveryUnit(prerequisite_id:)
  }
}

/// The gate of a check with no unit in it: a type 94 condition is then decided as
/// the client decides it with no creature.
pub fn of_no_unit(prerequisite prerequisite: Prerequisite) -> Gate {
  Gate(prerequisite:, keys: [EveryUnit(prerequisite.id(prerequisite:))])
}

/// The keys of the gates that fail for the subject: every one whose verdict is
/// `Fails`, a key of a list place judged with that place as the check's creature
/// (`prerequisite.counting`).
pub fn hidden(
  gates gates: List(Gate),
  subject subject: Subject,
) -> Set(SightKey) {
  gates
  |> list.flat_map(failing(gate: _, subject:))
  |> set.from_list
}

/// The gate's keys that fail. Where the keys hold list places, the prerequisite is asked
/// once for all the places it finds none counted at (`prerequisite.counted_places`), and
/// once more for each place it does: type 94 alone reads the place when a unit is shown.
fn failing(gate gate: Gate, subject subject: Subject) -> List(SightKey) {
  let Gate(prerequisite:, keys:) = gate
  case keys {
    // The usual gate: one answer for every unit behind it.
    [EveryUnit(..)] ->
      case fails(prerequisite:, subject:) {
        True -> keys
        False -> []
      }
    _ -> {
      let at = fn(checklist_index) {
        fails(
          prerequisite:,
          subject: prerequisite.counting(subject:, checklist_index:),
        )
      }
      let counted = prerequisite.counted_places(prerequisite:, subject:)
      // No checklist mask has a bit at `mask_bits`, so it stands for every place not counted.
      let at_uncounted = at(quest_row.mask_bits)
      list.filter(keys, fn(key) {
        case key {
          EveryUnit(..) -> fails(prerequisite:, subject:)
          ListPlace(checklist_index:, ..) ->
            case
              int.bitwise_and(
                counted,
                int.bitwise_shift_left(1, checklist_index),
              )
            {
              0 -> at_uncounted
              _ -> at(checklist_index)
            }
        }
      })
    }
  }
}

fn fails(
  prerequisite prerequisite: Prerequisite,
  subject subject: Subject,
) -> Bool {
  case prerequisite.check_for_visibility(prerequisite:, subject:) {
    prerequisite.Fails -> True
    prerequisite.Passes | prerequisite.NotRead(..) -> False
  }
}

/// The keys of the gates that fail for a character entering a world at a
/// place with the quest log it holds, before its unit and casts exist. The
/// character's faction is both its current and its base faction, the level is the
/// character's (a level override stat exists only on the unit). `health` is the
/// health the player enters at against its maximum.
pub fn hidden_at_entry(
  gates gates: List(Gate),
  tables tables: table_store.Tables,
  character character: Character,
  place place: Place,
  quests quests: QuestView,
  health health: Option(prerequisite.Vital),
  open_sets open_sets: List(Int),
) -> Set(SightKey) {
  let player =
    prerequisite.player_of(
      tables:,
      race_id: character.race_id,
      class_id: character.class_id,
      path: character.path,
      gender: character.gender,
      world_id: start_place.world_id(place),
      zone: start_place.world_zone_id(place),
      level: character.level,
      true_level: character.level,
      open_sets:,
    )
  let subject =
    prerequisite.entering_subject(
      player:,
      factions: prerequisite.Factions(
        current: character.faction_id,
        base: character.faction_id,
      ),
      quests:,
      health:,
    )
  hidden(gates:, subject:)
}
