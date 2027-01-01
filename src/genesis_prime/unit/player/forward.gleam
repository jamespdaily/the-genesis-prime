//// The unit's hop of a client intent the character decides (genesis_prime/unit/message
//// `Client`): the unit reads the facts the character's rule needs at the moment it takes the
//// intent, and forwards the intent with them.
////
//// ```
//// Client(seq, intent) ─▶ forwarded ─▶ #(unit, [ToCharacter(Forwarded(seq, intent, facts))])
//// ```
////
//// - **The facts are the ones at the take**, not those of a later news: the character judges the
////   intent against the unit as it was when the client sent it (`unit_state.facts_of`).
//// - **A unit an open talk goal holds is marked** (`event_talk`), from the goals the unit's player
////   is told of, so that the character answers a talk to it with no quest of its own.
//// - **So is the starter a talk starts** (`soldier_event.started_by_talk`), while the player's
////   quest log holds its event's goal open: the character then tells the map of the talk.
//// - **A prop's report carries the unit's own facts alone,** as its entry in the message schema
////   says (`own_facts_alone`): its rule reads no other unit, and the client sends one for each of
////   up to 1,000 props, so a picture in each would grow the load of a plot with the square of its
////   props.

import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/data/kind/objective_kind
import genesis_prime/data/message/client_request
import genesis_prime/data/table/id.{type PathSoldierEventId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/public_event_objective
import genesis_prime/data/world/public_event
import genesis_prime/data/world/soldier_event
import genesis_prime/data/world/target_group
import genesis_prime/platform/step/step.{type Now}
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/public_event/goals
import genesis_prime/shared/quest/quest_view.{type QuestView}
import genesis_prime/shared/unit/unit_facts
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/state as unit_state
import gleam/bool
import gleam/dict
import gleam/list
import gleam/result

/// The unit, unchanged, and the one message for the character: the intent with the facts the unit
/// reads now.
pub fn forwarded(
  entered entered: unit_state.State,
  tables tables: table_store.Tables,
  now now: Now,
  seq seq: Int,
  intent intent: intent_character.Intent,
) -> #(unit_state.State, List(Out)) {
  #(entered, [
    out.ToCharacter(
      message: character_message.Forwarded(
        seq:,
        intent:,
        facts: case
          after_unit(intent:) |> result.map(client_request.own_facts_alone)
        {
          Ok(True) -> unit_state.own_facts_of(entered:)
          Ok(False) | Error(Nil) ->
            talk_marked(
              facts: unit_state.facts_of(entered:, now:),
              goals: entered.goals,
              quests: entered.copies.quests.view,
              tables:,
            )
        },
      ),
    ),
  ])
}

/// The facts with each creature and object marked that an open talk goal holds, a goal of the
/// talk type whose TargetGroup, the row's objectId, holds it, or that starts by talk an event
/// whose goal is open.
fn talk_marked(
  facts facts: unit_facts.Facts,
  goals held: goals.Goals,
  quests quests: QuestView,
  tables tables: table_store.Tables,
) -> unit_facts.Facts {
  let groups =
    list.filter_map(goals.open(goals: held), fn(id) {
      use row <- result.try(public_event_objective.get(tables:, id:))
      case row.public_event_objective_type_enum == public_event.talk_to_type {
        True ->
          Ok(target_group.load(
            group: row.object_id,
            rows: target_group.rows_of(tables:),
          ))
        False -> Error(Nil)
      }
    })
  let awaited = awaited_events(quests:, tables:)
  // Most intents are taken with no such goal open, so no unit is read.
  use <- bool.guard(when: groups == [] && awaited == [], return: facts)
  let marked = fn(talkable: unit_facts.Talkable) {
    let unit =
      spawn.shown_unit(
        creature: spawn.row_of_spawned(
          tables:,
          creature_id: talkable.creature_id,
        ),
        faction_id: talkable.faction_id,
      )
    unit_facts.Talkable(
      ..talkable,
      event_talk: list.any(groups, target_group.holds(_, unit))
        || list.any(
          soldier_event.started_by_talk(
            tables:,
            creature_id: talkable.creature_id,
          ),
          list.contains(awaited, _),
        ),
    )
  }
  unit_facts.Facts(
    ..facts,
    units: dict.map_values(facts.units, fn(_, fact) {
      case fact {
        unit_facts.Creature(talkable:) -> unit_facts.Creature(marked(talkable))
        unit_facts.Object(talkable:) -> unit_facts.Object(marked(talkable))
        unit_facts.AnotherPlayer(..) -> fact
      }
    }),
  )
}

/// The Soldier events whose goals are open in the player's quest log.
fn awaited_events(
  quests quests: QuestView,
  tables tables: table_store.Tables,
) -> List(PathSoldierEventId) {
  use quest_id <- list.flat_map(quest_view.active_ids(view: quests))
  let quest = quest_view.quest_of(tables:, quest_id:)
  use #(_, objective) <- list.filter_map(quest_view.open_objectives(
    view: quests,
    quest:,
  ))
  objective_kind.soldier_event(objective.kind)
}

/// The request, when the message's entry in the message schema names its feature.
fn after_unit(
  intent intent: intent_character.Intent,
) -> Result(client_request.AfterUnit, Nil) {
  case intent {
    intent_character.AfterUnit(request:) -> Ok(request)
    _ -> Error(Nil)
  }
}
