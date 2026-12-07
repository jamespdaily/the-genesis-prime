//// The game connection's rule (`genesis_prime/connection/connection`), run as the
//// pure function it is: inputs in, new state and effects out, with the
//// client's messages built by `game_client`. These tests cover a create's
//// round trip with the store and a play the map refuses to join; every other
//// decision of creating, deleting, renaming and the play that follows is a
//// row at the layer that makes it (`link_rows_l3_test`, `character_select_test`).
////
//// Expected values come from these places.
//// - The create path: 0x025C carries the whole frame of 0x025B (opcode.0x25c),
////   the result is 0x00DC (opcode.0xdc, lua.Character.OnCreateCharacterFailed),
////   and after CreateOk the client's 0x07DD (opcode.0x7dd) gets 0x0162 Failed
////   and then the list again, 0x0036 before 0x0117 (opcode.0x162.after_create,
////   opcode.0x36), the new character selected by the client's own rule
////   (lua.CharacterSelection.OnLoadFromCharacter.preselect).

import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/create_character
import genesis_prime/data/message/create_character_result.{CreateCharacterResult}
import genesis_prime/data/message/create_result
import genesis_prime/data/message/play_character_refused.{PlayCharacterRefused}
import genesis_prime/data/message/play_refusal
import genesis_prime/data/table/id.{
  CharacterCustomizationLabelId, ClassId, RaceId,
}
import genesis_prime/map/message as map_message
import genesis_prime/platform/socket/exchange.{AskStore, FromGame, FromStore} as _
import genesis_prime/platform/socket/frame.{Frame}
import genesis_prime/platform/step/step.{type ConnectionStep, LogWarning}
import genesis_prime/platform/store/store.{
  AccountId, CharacterCreated, Created, ForSelect, ListCharacters, LookEntry,
  NewCharacter, Select,
}
import genesis_prime/unit/exchange.{type Request, FromMap}
import gleam/option.{None}
import support/character_support
import support/character_tables
import support/connection_rule_support as support
import support/game_connection_support
import tools/owned_test

// ---- create and the play that follows ----

/// The connection after a create request, with its ask to the store.
fn creating(
  request: create_character.CreateCharacter,
) -> #(game_connection.State, ConnectionStep(Request)) {
  game_connection_support.read(
    game_connection_support.in_select(),
    game_connection_support.create_message(request),
  )
}

/// The one 0x00DC the step writes, decoded.
fn create_result_of(
  taken: ConnectionStep(Request),
) -> create_character_result.CreateCharacterResult {
  character_support.create_result_in(game_connection_support.heard(
    taken,
    game_connection_support.keyed(),
  ))
}

pub fn message_0x025c_with_a_valid_0x025b_asks_the_store_to_make_the_character_and_its_answer_is_0x00dc_create_ok_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, taken) =
    creating(game_connection_support.a_create_request("Ab Cd"))
  assert game_connection_support.ask_request(taken)
    == AskStore(
      store.Select(store.CreateCharacter(
        account_id: AccountId(7),
        character: NewCharacter(
          name: "Ab Cd",
          gender: 1,
          race_id: RaceId(1),
          class_id: ClassId(1),
          faction_id: 167,
          level: 1,
          experience: 0,
          path: 2,
          place: character_tables.novice_start_place(),
          look: [
            LookEntry(label: CharacterCustomizationLabelId(2), value: 1),
            LookEntry(label: CharacterCustomizationLabelId(22), value: 2),
          ],
          bones: character_support.bones(46),
          starting_items: character_support.row_466_items(),
          starting_credits: 1000,
        ),
        character_slots: 3,
        saved_at_unix_ms: 1_745_526_400_000,
      )),
    )
    as "opcode.0x25b, CharacterCreation row 466; its PreTutorial start is WorldLocation2 row 51596 (World 3460, zone 6009 and its position); the slot count is the settings'; the first saved time is the step's recorded clock, 133,900,000,000,000,000 FILETIME ticks, which is 1,745,526,400,000 Unix ms"
  assert support.writes(taken) == []
    as "nothing is written before the store answers"
  let #(_, taken) =
    game_connection_support.answer(
      state:,
      taken:,
      outcome: step.Answer(
        FromStore(ForSelect(Created(CharacterCreated(store.character_id(11))))),
      ),
    )
  assert create_result_of(taken)
    == CreateCharacterResult(
      character_id: 11,
      unread_2: 0,
      result: create_result.CreateOk,
    )
    as "opcode.0xdc: the new character's id and CreateOk"
  assert !support.stops(taken) as "the connection goes on to the play request"
  assert support.asked(taken) == None
}

// Kept: the host's `refused` (genesis_prime/connection/world) hands the
// refusal to the link and opens no watch; the refusal's warning is `world_entry`'s
// (`departures_rows_1_test`) and the 0x0162 and the new list are the link's (`link_rule_test`).
pub fn a_join_the_map_refuses_hands_the_client_back_to_character_select_with_no_watch_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, taken) = game_connection_support.joining()
  let #(_, taken) =
    game_connection_support.answer(
      state:,
      taken:,
      outcome: step.Answer(
        FromGame(
          FromMap(
            map_message.NotJoined(reason: map_message.NoLoadout(
              class_id: 2,
              faction_id: 166,
            )),
          ),
        ),
      ),
    )
  let assert [Frame(message_id: 0x0162, body:)] =
    game_connection_support.heard(taken, game_connection_support.keyed())
    as "the play is refused as one with no saved place is (opcode.0x162.after_create): the player is in no map"
  assert play_character_refused.decode(body)
    == Ok(PlayCharacterRefused(result: play_refusal.Failed))
  assert game_connection_support.ask_request(taken)
    == AskStore(Select(ListCharacters(AccountId(7))))
    as "the list again, and the client is in character select"
  assert support.watches(taken) == []
    as "no watch is opened on a map that holds no player of this connection"
  let assert [line] = support.logs_of(step: taken, level: LogWarning)
  assert support.says(line, "the map refused the join of character 42")
}
