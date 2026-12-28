//// What the client asks to know: a character's information, a friend's presence and a content
//// type's reward rotation.

import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out, Log, Online, ReadFriends}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step
import genesis_prime/character/friendship/friend_status
import genesis_prime/character/info/info
import genesis_prime/character/reward/reward_rotation
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/character_info_request.{
  type CharacterInfoRequest,
}
import genesis_prime/platform/step/step.{type Now, LogWarning}
import genesis_prime/platform/store/store
import genesis_prime/platform/who_table
import gleam/int
import gleam/list

/// The answer to an ask of this feature (`character_ask.InfoReading`).
pub fn answered(
  state state: State,
  rules _rules: Rules,
  now _now: Now,
  reading reading: character_ask.InfoReading,
) -> #(State, List(Out)) {
  case reading {
    character_ask.ReadInfo(asked:, answer:) ->
      info_read(state:, asked:, answer:)
  }
}

/// The client asked who the character `asked.character_id` of `asked.realm` is. A realm that is
/// not this server's holds no such character here: it is answered not found with no ask. A
/// friend's or a neighbour's is answered from the who table's row or what is held of them
/// (`friends_read`); any other request asks the store for the row, and `info_read` writes the
/// answer. Every kind is answered alike (`opcode.0x599`).
pub fn info_asked(
  state state: State,
  rules _rules: Rules,
  now _now: Now,
  asked asked: CharacterInfoRequest,
  own_realm own_realm: Int,
) -> #(State, List(Out)) {
  case
    asked.realm == own_realm,
    friend_status.is_watched(
      held: state.friendships,
      neighbours: state.neighbouring.neighbours,
      character_id: asked.character_id,
    )
  {
    False, _ -> character_step.writing(state:, frames: [info.not_found(asked:)])
    True, True -> #(state, [
      ReadFriends(
        named: who_table.Characters(ids: [asked.character_id]),
        reading: friend_status.ForInfo(asked:),
      ),
    ])
    True, False -> info_stored(state:, asked:)
  }
}

/// The store is asked for the row of the character the client's 0x597 `asked` names.
pub fn info_stored(
  state state: State,
  asked asked: CharacterInfoRequest,
) -> #(State, List(Out)) {
  character_step.asks_store(
    state:,
    request: store.Info(
      request: store.ReadInfo(character_id: store.character_id(
        number: asked.character_id,
      )),
    ),
    kind: character_ask.Informing(asked:),
  )
}

/// The client's request for the rotation of `content_type`: the frame of the rotation it is
/// told, or nothing (`reward_rotation`).
pub fn rotation_asked(
  state state: State,
  rules rules: Rules,
  now now: Now,
  content_type content_type: Int,
) -> #(State, List(Out)) {
  character_step.writing(
    state:,
    frames: reward_rotation.frames_at(
      tables: rules.tables,
      numbers: rules.numbers,
      quests: state.quests,
      level: state.loaded.level,
      at_ms: step.unix_milliseconds(now:),
      content_type:,
    ),
  )
}

/// The store's answer of a character's row, read for the info request `asked`. The ask ends here.
/// A row found is looked up in the registry (`Online`), and `presence_read` writes the answer; a
/// row that is not found is answered not found at once, and a row whose name the answer cannot
/// hold is not cut: it is answered not found too, and the row is logged.
pub fn info_read(
  state state: State,
  asked asked: CharacterInfoRequest,
  answer answer: store.InfoAnswer,
) -> #(State, List(Out)) {
  case answer {
    store.InfoNotFound ->
      character_step.writing(state:, frames: [info.not_found(asked:)])
    store.InfoFound(info: row) ->
      case list.length(bit_stream.utf16_units(row.name)) > info.name_limit {
        True -> {
          let #(state, outs) =
            character_step.writing(state:, frames: [info.not_found(asked:)])
          #(state, [
            Log(
              level: LogWarning,
              text: "the character info lookup: the name of character "
                <> int.to_string(store.character_id_number(row.character_id))
                <> " is over "
                <> int.to_string(info.name_limit)
                <> " units and is not sent",
            ),
            ..outs
          ])
        }
        False -> #(state, [Online(row:, asked:)])
      }
  }
}

/// The shell read whether the character of `row` is online: the 0x0599 is written, and for a
/// friend the client is held to have been told it.
pub fn presence_read(
  state state: State,
  rules _rules: Rules,
  now now: Now,
  row row: store.CharacterInfo,
  asked asked: CharacterInfoRequest,
  online online: Bool,
) -> #(State, List(Out)) {
  let friends =
    friend_status.presented(
      state: state.friends,
      held: state.friendships,
      neighbours: state.neighbouring.neighbours,
      asked:,
      row:,
      online:,
    )
  character_step.writing(state: State(..state, friends:), frames: [
    info.answer(
      row:,
      realm: asked.realm,
      online:,
      now_ms: step.unix_milliseconds(now:),
    ),
  ])
}
