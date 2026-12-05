//// The bind point at world entry. Expected values come from these places.
//// - `opcode.0x25e`: the login's 0x025E carries the bind point in its 16-bit `bind_point` field,
////   and the client's `HasBindPoint` (0x1406fbe80) finds a BindPoint row for it, or the character
////   has none (`interaction.kind_4.offer`: no row, no offer). An id with no BindPoint row is
////   therefore sent as 0 and the entry logs it.
//// - The entry only reads the saved id: it asks the store to write nothing, so the saved value
////   stays what the store holds (`genesis_prime/character/bind_point_held`).
//// - BindPoint 6 and 25 are in the committed rows (the fixture's, all 62 of the client's); 1000 has
////   none. A map change inside the stay carries what the stay holds (`world_entry.rejoining`).

import character/world_entry_support as support
import genesis_prime/character/world_entry.{AskStore, Warn}
import genesis_prime/data/message/player_character_state
import gleam/int
import gleam/list
import gleam/string
import support/character_tables
import tools/owned_test

/// The warnings among the effects.
fn warnings_of(effects effects: List(world_entry.Effect)) -> List(String) {
  list.filter_map(effects, fn(effect) {
    case effect {
      Warn(text:) -> Ok(text)
      _ -> Error(Nil)
    }
  })
}

pub fn the_entry_drops_a_bind_point_with_no_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let character = support.character(class: 4, faction: 166, level: 3)
  let #(none, _) =
    support.entry_with_bind_point(tables:, character:, bind_point_id: 0)
  list.each(
    [
      #(0, 0, "a character that never bound enters with none"),
      #(6, 6, "an id with a BindPoint row is kept"),
      #(25, 25, "so is another"),
      #(1000, 0, "an id with no BindPoint row is sent and held as 0"),
    ],
    fn(row) {
      let #(stored, held, why) = row
      let #(effects, played) =
        support.entry_with_bind_point(
          tables:,
          character:,
          bind_point_id: stored,
        )
      assert played.bind_point_id == held
        as { why <> ": the character holds " <> int.to_string(held) }
      let assert [frame] =
        list.filter(support.frames_of(effects:), fn(frame) {
          frame.message_id == player_character_state.message_id
        })
        as { why <> ": one 0x025E" }
      let assert Ok(state) = player_character_state.decode(frame.body)
        as { why <> ": it decodes" }
      assert state.bind_point == held
        as { why <> ": 0x025E carries " <> int.to_string(held) }
      let asks = fn(effects) {
        list.filter(effects, fn(effect) {
          case effect {
            AskStore(..) -> True
            _ -> False
          }
        })
      }
      assert asks(effects) == asks(none)
        as {
          why
          <> ": the entry asks the store nothing for a bind, whatever it holds: the saved value is left alone"
        }
      let warnings = warnings_of(effects:)
      case stored == held {
        True -> {
          assert warnings == [] as { why <> ": no warning" }
          Nil
        }
        False -> {
          let assert [text] = warnings as { why <> ": one warning" }
          assert string.contains(text, int.to_string(stored))
            as { why <> ": the warning names the id" }
        }
      }
    },
  )
}
