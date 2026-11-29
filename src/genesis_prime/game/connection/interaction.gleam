//// The player's request to talk to a unit on the game connection
//// (genesis_prime/game/interaction): the rule decides, and this carries out its
//// effects in order, a log line, the 0x0357 that opens the unit's dialog, the 0x090B
//// and 0x00BC that open a vendor's window, or the 0x0106 and refusing 0x090B of a
//// vendor request the client would refuse, and the count of a talk to a creature an
//// objective names (genesis_prime/game/connection/objective). The rule's result for the vendor window is
//// held on the player, which a purchase reads.

import genesis_prime/client_connection.{Continue}
import genesis_prime/game/character
import genesis_prime/game/connection/frames as connection_frames
import genesis_prime/game/connection/objective as connection_objective
import genesis_prime/game/connection/quest as connection_quest
import genesis_prime/game/connection/state.{type Session, Session} as connection_state
import genesis_prime/game/interaction
import genesis_prime/game/movement
import genesis_prime/game/objective
import genesis_prime/game/quest
import genesis_prime/game/shown.{type Facts}
import genesis_prime/game/world_entry
import genesis_prime/step.{type Now}
import gleam/list
import gleam/option.{None, Some}

/// What a message of the interaction feature does, taken from inside 0x038C with
/// the player in the world.
pub fn interaction_message(
  session session: Session,
  now now: Now,
  entered entered: world_entry.Entered,
  facts facts: Facts,
  asked asked: interaction.Asked,
) -> client_connection.Handled(Session) {
  let assert Ok(faction) = shown.faction_of(entered.unit.tail.faction_id)
    as "a character's faction is Exile or Dominion (start_place)"
  let taken =
    interaction.take(
      asked:,
      player: interaction.Player(
        race_id: entered.character.loaded.race_id,
        faction: faction,
        place: movement.place(state: entered.movement),
      ),
      facts:,
      tables: session.settings.tables,
      vendors: session.settings.vendors,
      offers: fn(creature) {
        quest.offers(
          tables: session.settings.tables,
          asker: connection_quest.asker(session:, entered:),
          creature:,
        )
      },
      talk_targets: objective.talk_targets(
        log: entered.character.quests,
        tables: session.settings.tables,
      ),
      logged: session.interaction_logged,
    )
  let session =
    Session(
      ..connection_state.with_entered(session:, change: fn(entered) {
        case taken.window {
          interaction.Opens(opened:) ->
            world_entry.Entered(
              ..entered,
              character: character.State(
                ..entered.character,
                vendor: Some(opened),
              ),
            )
          interaction.Closes ->
            world_entry.Entered(
              ..entered,
              character: character.State(..entered.character, vendor: None),
            )
          interaction.Keeps -> entered
        }
      }),
      interaction_logged: taken.logged,
    )
  let #(session, written) =
    list.fold(taken.effects, #(session, []), fn(so_far, effect) {
      let #(session, written) = so_far
      let #(session, more) = case effect {
        interaction.Log(level:, text:) -> #(session, [
          connection_state.log(session:, level:, text:),
        ])
        interaction.OpenDialog(unit_id:) -> #(session, [
          connection_state.to_client(
            session,
            connection_frames.dialog_open_frame(unit_id:),
          ),
        ])
        interaction.TalkedTo(target:, checklist_index:) ->
          connection_objective.counted(
            session:,
            now:,
            event: objective.TalkedTo(target:, checklist_index:),
          )
        interaction.OpenVendor(unit_id:, vendor:) -> #(session, [
          connection_state.to_client(
            session,
            connection_frames.vendor_items_frame(unit_id:, vendor:),
          ),
          connection_state.to_client(
            session,
            connection_frames.buyback_list_frame(
              entries: entered.character.buyback.entries,
            ),
          ),
        ])
        interaction.RefuseVendor(unit_id:, code:) -> #(session, [
          connection_state.to_client(
            session,
            connection_frames.generic_error_frame(code:),
          ),
          connection_state.to_client(
            session,
            connection_frames.vendor_refused_frame(unit_id:),
          ),
        ])
      }
      #(session, list.append(written, more))
    })
  Continue(session, written)
}
