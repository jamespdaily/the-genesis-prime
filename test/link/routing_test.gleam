//// The routing table (`genesis_prime/link/routing`). Expected values come
//// from these places.
//// - The ids of the client's messages: the movement messages 0x0637, 0x063A,
////   0x00D5, 0x0248, 0x0249, 0x063B, 0x00F2, 0x00FB and 0x00FC and the camp messages 0x00BF
////   and 0x00C0 are the ones the client sends inside 0x038C with the player in
////   the world (opcode.0x38c; the movement and camp modules' doc comments), and
////   0x058F, 0x07E0, 0x07DD, 0x025C, 0x0352, 0x0786 and 0x038C the ones it
////   sends in its wrapper (the game connection's module doc).
//// - The reports and window requests (`genesis_prime/link/dropped`): those
////   the client sends through SendWorldMessage, so inside 0x038C with the player
////   in the world (`world_sender` of the coverage measure, fact 0x1403f4900), and
////   0x0241, which it sends on its own from character select
////   (`opcode.0x241`), and which is read in the world too.
//// - The owner of each message is where its decision lives, and the facts its
////   rule reads are the unit facts in the signature of the feature's `take`
////   (the map of the design's part 5, section 2): the link owns the hello, 0x038C,
////   character select, the request to play and the dropped messages; the unit owns
////   what moves, casts, camps, dashes and chooses an innate or a way back from
////   death, from its own state; the character owns chat, the level fanfare and the
////   quest log's four messages, which read no unit fact; and the rest are the
////   character's after the unit has taken them, reading the facts listed.
//// - The rule that a message with no row is unhandled: the building-an-engine
////   skill ("Nothing is dropped silently") and the game connection's tests of
////   the log (`an_unhandled_message_id_is_a_warning_the_first_time_on_a_connection_and_a_debug_line_after_test`).

import data/message/client_message_test
import genesis_prime/connection/intent
import genesis_prime/data/message/client_request.{
  ControlFact, LifeFact, PictureFact, PlaceFact,
}
import genesis_prime/link/intent/reader
import genesis_prime/link/routing.{
  AtCharacterSelect, AtWorld, BeforeHelloReply, Character, CharacterAfterUnit,
  InsideWorldMessage, Link, OnItsOwn, Unit,
}
import genesis_prime/platform/socket/client_refusal.{Unwritten}
import gleam/int
import gleam/list
import support/routed_message
import tools/owned_test

const stages = [BeforeHelloReply, AtCharacterSelect, AtWorld]

const movement_rows = [
  #(0x0637, routing.Movement),
  #(0x063A, routing.Movement),
  #(0x00D5, routing.Movement),
  #(0x0248, routing.Movement),
  #(0x0249, routing.Movement),
  #(0x063B, routing.Movement),
  #(0x00F2, routing.Movement),
  #(0x00FB, routing.Movement),
  #(0x00FC, routing.Movement),
  #(0x0635, routing.Movement),
]

const camp_rows = [#(0x00BF, routing.Camp), #(0x00C0, routing.Camp)]

const cast_rows = [
  #(0x009A, routing.Cast),
  #(0x009B, routing.Cast),
  #(0x04DB, routing.Cast),
  #(0x00E3, routing.Cast),
  #(0x0801, routing.Cast),
  #(0x0802, routing.Cast),
  #(0x0805, routing.Cast),
]

pub fn movement_messages_are_rows_taken_inside_0x038c_with_the_player_in_the_world_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(movement_rows, fn(row) {
    let #(id, feature) = row
    assert routing.route(AtWorld, InsideWorldMessage, id) == Ok(feature)
      as { "0x" <> int.to_base16(id) <> " is a movement row in the world" }
    assert routing.route(AtCharacterSelect, InsideWorldMessage, id)
      == Error(Nil)
      as { "0x" <> int.to_base16(id) <> " is not taken in character select" }
    assert routing.route(AtWorld, OnItsOwn, id) == Error(Nil)
      as { "0x" <> int.to_base16(id) <> " is not taken outside 0x038C" }
  })
}

pub fn camp_messages_are_rows_taken_inside_0x038c_with_the_player_in_the_world_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(camp_rows, fn(row) {
    let #(id, feature) = row
    assert routing.route(AtWorld, InsideWorldMessage, id) == Ok(feature)
      as { "0x" <> int.to_base16(id) <> " is a camp row in the world" }
    assert routing.route(AtCharacterSelect, InsideWorldMessage, id)
      == Error(Nil)
      as { "0x" <> int.to_base16(id) <> " is not taken in character select" }
    assert routing.route(AtWorld, OnItsOwn, id) == Error(Nil)
      as { "0x" <> int.to_base16(id) <> " is not taken outside 0x038C" }
  })
}

pub fn the_messages_in_the_clients_wrapper_are_rows_with_the_stages_that_take_them_test() -> Nil {
  use <- owned_test.run(5000)
  assert routing.route(BeforeHelloReply, OnItsOwn, 0x058F) == Ok(routing.Hello)
  assert routing.route(AtCharacterSelect, OnItsOwn, 0x07E0)
    == Ok(routing.CharacterSelect)
  assert routing.route(AtCharacterSelect, OnItsOwn, 0x025C)
    == Ok(routing.CharacterSelect)
  assert routing.route(AtCharacterSelect, OnItsOwn, 0x0352)
    == Ok(routing.CharacterSelect)
  assert routing.route(AtCharacterSelect, OnItsOwn, 0x0786)
    == Ok(routing.CharacterSelect)
  assert routing.route(AtCharacterSelect, OnItsOwn, 0x07DD)
    == Ok(routing.WorldEntry)
  assert routing.route(AtWorld, OnItsOwn, 0x07DD) == Error(Nil)
    as "a play is taken only in character select"
  assert routing.route(BeforeHelloReply, OnItsOwn, 0x07E0) == Error(Nil)
    as "before the hello reply only 0x058F is taken"
  assert routing.route(AtCharacterSelect, OnItsOwn, 0x038C)
    == Ok(routing.WorldMessage)
  assert routing.route(AtWorld, OnItsOwn, 0x038C) == Ok(routing.WorldMessage)
}

pub fn a_message_with_no_row_is_taken_at_no_stage_either_way_test() -> Nil {
  use <- owned_test.run(5000)
  // 0x0825 is a message the game connection's tests log as unhandled.
  list.each([0x0825], fn(id) {
    list.each(stages, fn(stage) {
      assert routing.route(stage, OnItsOwn, id) == Error(Nil)
      assert routing.route(stage, InsideWorldMessage, id) == Error(Nil)
    })
  })
}

pub fn every_message_id_is_in_one_row_test() -> Nil {
  use <- owned_test.run(5000)
  let ids =
    list.append(
      routing.message_ids(OnItsOwn),
      routing.message_ids(InsideWorldMessage),
    )
  assert list.length(ids) == list.length(list.unique(ids))
    as "a message id is one row, so one feature takes it"
}

/// The click on a buff icon goes through `SendWorldMessage` (the sender 0x14039cda0), so it
/// arrives inside 0x038C with the player in the world, and the unit takes it as a cast
/// message (`opcode.0x802`).
pub fn routing_cancel_buff_row_test() -> Nil {
  use <- owned_test.run(5000)
  assert routing.route(AtWorld, InsideWorldMessage, 0x0802) == Ok(routing.Cast)
    as "0x0802 is a cast row in the world"
  assert routing.route(AtCharacterSelect, InsideWorldMessage, 0x0802)
    == Error(Nil)
    as "0x0802 is not taken in character select"
  assert routing.route(AtWorld, OnItsOwn, 0x0802) == Error(Nil)
    as "0x0802 is not taken outside 0x038C"
  let assert Ok(routed) =
    routing.placed(arrival: InsideWorldMessage, message_id: 0x0802)
    as "0x0802 has a row"
  assert routed.owner == Unit as "the unit decides it"
  assert routed.reads == [] as "the cast rule reads no unit fact for it"
}

pub fn the_press_the_hold_and_the_cancel_of_a_cast_are_rows_taken_inside_0x038c_with_the_player_in_the_world_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(cast_rows, fn(row) {
    let #(id, feature) = row
    assert routing.route(AtWorld, InsideWorldMessage, id) == Ok(feature)
      as {
        "0x"
        <> int.to_base16(id)
        <> " is a cast row in the world (opcode.0x9a, opcode.0x4db, opcode.0x801)"
      }
    assert routing.route(AtCharacterSelect, InsideWorldMessage, id)
      == Error(Nil)
      as { "0x" <> int.to_base16(id) <> " is not taken in character select" }
    assert routing.route(AtWorld, OnItsOwn, id) == Error(Nil)
      as { "0x" <> int.to_base16(id) <> " is not taken outside 0x038C" }
  })
}

pub fn item_use_is_taken_in_the_world_only_test() -> Nil {
  use <- owned_test.run(5000)
  assert routing.route(AtWorld, InsideWorldMessage, 0x0943)
    == Ok(routing.ItemUse)
    as "0x0943 is the item-use row in the world (opcode.0x943: the client sends it from inside 0x038C, from StartItemUseCast 0x140398cc0)"
  assert routing.route(AtCharacterSelect, InsideWorldMessage, 0x0943)
    == Error(Nil)
    as "it is not taken in character select"
  assert routing.route(BeforeHelloReply, InsideWorldMessage, 0x0943)
    == Error(Nil)
    as "it is not taken before the hello reply"
  assert routing.route(AtWorld, OnItsOwn, 0x0943) == Error(Nil)
    as "it is not taken outside 0x038C"
}

pub fn the_press_of_an_objective_button_is_a_row_taken_inside_0x038c_with_the_player_in_the_world_test() -> Nil {
  use <- owned_test.run(5000)
  assert routing.route(AtWorld, InsideWorldMessage, 0x009D)
    == Ok(routing.Shortcut)
    as "0x009D is the shortcut row in the world (opcode.0x9d: the client sends it from inside 0x038C like every message of the world)"
  assert routing.route(AtCharacterSelect, InsideWorldMessage, 0x009D)
    == Error(Nil)
    as "it is not taken in character select"
  assert routing.route(AtWorld, OnItsOwn, 0x009D) == Error(Nil)
    as "it is not taken outside 0x038C"
}

pub fn the_level_up_request_is_a_row_taken_inside_0x038c_with_the_player_in_the_world_test() -> Nil {
  use <- owned_test.run(5000)
  assert routing.route(AtWorld, InsideWorldMessage, 0x07A5)
    == Ok(routing.LevelUp)
    as "0x07A5 is the level-up row in the world (opcode.0x7a5: the client sends it from inside 0x038C like every message of the world)"
  assert routing.route(AtCharacterSelect, InsideWorldMessage, 0x07A5)
    == Error(Nil)
    as "it is not taken in character select: the connection logs it as unhandled"
  assert routing.route(AtWorld, OnItsOwn, 0x07A5) == Error(Nil)
    as "it is not taken outside 0x038C"
}

pub fn the_action_set_save_is_a_row_taken_inside_0x038c_with_the_player_in_the_world_test() -> Nil {
  use <- owned_test.run(5000)
  assert routing.route(AtWorld, InsideWorldMessage, 0x00B1)
    == Ok(routing.LimitedActionSet)
    as "0x00B1 is the action set save row in the world (opcode.0xb1: sent by SendActionSetChanges through SendWorldMessage, so inside 0x038C)"
  assert routing.route(AtCharacterSelect, InsideWorldMessage, 0x00B1)
    == Error(Nil)
    as "it is not taken in character select: the connection logs it as unhandled"
  assert routing.route(BeforeHelloReply, InsideWorldMessage, 0x00B1)
    == Error(Nil)
    as "it is not taken before the hello reply"
  assert routing.route(AtWorld, OnItsOwn, 0x00B1) == Error(Nil)
    as "it is not taken outside 0x038C"
}

pub fn the_amp_reset_is_a_row_the_character_takes_after_the_unit_reads_the_life_test() -> Nil {
  use <- owned_test.run(5000)
  assert routing.route(AtWorld, InsideWorldMessage, 0x0151)
    == Ok(routing.AmpReset)
    as "0x0151 is the AMP reset row in the world (opcode.0x151: sent through SendWorldMessage, so inside 0x038C)"
  let assert Ok(routed) =
    routing.placed(arrival: InsideWorldMessage, message_id: 0x0151)
    as "0x0151 has a row inside the carrier"
  assert routed.owner == CharacterAfterUnit
    as "it is the character's after the unit, like the save"
  assert routed.reads == [LifeFact]
    as "it reads the life: the rule refuses a dead player and one in combat"
  assert routing.route(AtCharacterSelect, InsideWorldMessage, 0x0151)
    == Error(Nil)
    as "it is not taken in character select"
  assert routing.route(AtWorld, OnItsOwn, 0x0151) == Error(Nil)
    as "it is not taken outside 0x038C"
}

pub fn the_innate_choice_is_a_row_taken_inside_0x038c_with_the_player_in_the_world_test() -> Nil {
  use <- owned_test.run(5000)
  assert routing.route(AtWorld, InsideWorldMessage, 0x016F)
    == Ok(routing.Innate)
    as "0x016F is the innate row in the world (opcode.0x16f: the client sends it from inside 0x038C like every message of the world)"
  assert routing.route(AtCharacterSelect, InsideWorldMessage, 0x016F)
    == Error(Nil)
    as "it is not taken in character select"
  assert routing.route(AtWorld, OnItsOwn, 0x016F) == Error(Nil)
    as "it is not taken outside 0x038C"
}

pub fn the_target_change_is_a_row_taken_inside_0x038c_with_the_player_in_the_world_test() -> Nil {
  use <- owned_test.run(5000)
  assert routing.route(AtWorld, InsideWorldMessage, 0x0185)
    == Ok(routing.Targeting)
    as "0x0185 is the targeting row in the world (opcode.0x185: the client sends it from inside 0x038C like every message of the world)"
  assert routing.route(AtCharacterSelect, InsideWorldMessage, 0x0185)
    == Error(Nil)
    as "it is not taken in character select: the player has no unit to target with"
  assert routing.route(BeforeHelloReply, InsideWorldMessage, 0x0185)
    == Error(Nil)
    as "it is not taken before the hello reply"
  assert routing.route(AtWorld, OnItsOwn, 0x0185) == Error(Nil)
    as "it is not taken outside 0x038C"
}

const interaction_ids = [0x07EA, 0x0356]

pub fn interaction_messages_route_to_interaction_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(interaction_ids, fn(id) {
    let label = "0x" <> int.to_base16(id)
    assert routing.route(AtWorld, InsideWorldMessage, id)
      == Ok(routing.Interaction)
      as {
        label
        <> " is an interaction row inside 0x038C in the world (opcode.0x7ea, opcode.0x356: the client sends both through SendWorldMessage)"
      }
    assert routing.route(AtCharacterSelect, InsideWorldMessage, id)
      == Error(Nil)
      as { label <> " is not taken in character select" }
    assert routing.route(BeforeHelloReply, InsideWorldMessage, id) == Error(Nil)
      as { label <> " is not taken before the hello reply" }
    list.each(stages, fn(stage) {
      assert routing.route(stage, OnItsOwn, id) == Error(Nil)
        as { label <> " is not taken outside 0x038C" }
    })
  })
}

const dropped_world_ids = [
  0x023C, 0x0240, 0x023F, 0x023E, 0x023D, 0x012B, 0x0180,
]

pub fn each_report_and_window_request_is_taken_at_its_stages_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(dropped_world_ids, fn(id) {
    let label = "0x" <> int.to_base16(id)
    assert routing.route(AtWorld, InsideWorldMessage, id) == Ok(routing.Dropped)
      as { label <> " is a dropped row inside 0x038C in the world" }
    assert routing.route(AtCharacterSelect, InsideWorldMessage, id)
      == Error(Nil)
      as { label <> " is not taken in character select" }
    assert routing.route(BeforeHelloReply, InsideWorldMessage, id) == Error(Nil)
      as { label <> " is not taken before the hello reply" }
    list.each(stages, fn(stage) {
      assert routing.route(stage, OnItsOwn, id) == Error(Nil)
        as { label <> " is not taken outside 0x038C" }
    })
  })
  assert routing.route(AtCharacterSelect, OnItsOwn, 0x0241)
    == Ok(routing.Dropped)
    as "0x0241 is taken on its own in character select (opcode.0x241)"
  assert routing.route(AtWorld, OnItsOwn, 0x0241) == Ok(routing.Dropped)
    as "and in the world, where a 0x0241 read during the store's ask is taken once it is answered"
  assert routing.route(BeforeHelloReply, OnItsOwn, 0x0241) == Error(Nil)
    as "not before the hello reply"
  list.each(stages, fn(stage) {
    assert routing.route(stage, InsideWorldMessage, 0x0241) == Error(Nil)
      as "0x0241 inside 0x038C is not what the client sends"
  })
}

pub fn send_kinds_the_client_writes_are_taken_and_every_other_is_refused_test() -> Nil {
  use <- owned_test.run(5000)
  // `opcode.0x38c.send_kind`: the four senders write 3 (0x1403f4900), 11
  // (0x1403f4740 and 0x140016010) and 19 (0x1400161d0); the field has 5 bits.
  let taken = [3, 11, 19]
  let kinds =
    int.range(from: 0, to: 32, with: [], run: fn(kinds, kind) {
      [kind, ..kinds]
    })
  list.each(kinds, fn(kind) {
    let expected = case list.contains(taken, kind) {
      True -> Ok(Nil)
      False ->
        Error(Unwritten(message_id: 0x038C, field: "the kind", value: kind))
    }
    assert routing.send_kind_written(send_kind: kind) == expected
      as { "0x038C's kind " <> int.to_string(kind) }
  })
}

pub fn the_refusal_says_the_kind_test() -> Nil {
  use <- owned_test.run(5000)
  let assert Error(unwritten) = routing.send_kind_written(send_kind: 4)
  assert client_refusal.describe_unwritten(unwritten:)
    == "0x038C holds the kind 4 (0x4), which the client never writes"
}

pub fn the_dash_press_is_a_row_taken_inside_0x038c_with_the_player_in_the_world_test() -> Nil {
  use <- owned_test.run(5000)
  assert routing.route(AtWorld, InsideWorldMessage, 0x00DE)
    == Ok(routing.DashPress)
    as "0x00DE is the dash press row in the world (opcode.0xde: the client sends it from inside 0x038C like every message of the world)"
  assert routing.route(AtCharacterSelect, InsideWorldMessage, 0x00DE)
    == Error(Nil)
    as "it is not taken in character select: the connection logs it as unhandled"
  assert routing.route(AtWorld, OnItsOwn, 0x00DE) == Error(Nil)
    as "it is not taken outside 0x038C"
}

pub fn the_dash_request_is_a_row_taken_inside_0x038c_with_the_player_in_the_world_test() -> Nil {
  use <- owned_test.run(5000)
  assert routing.route(AtWorld, InsideWorldMessage, 0x015C) == Ok(routing.Dash)
    as "0x015C is the dash row in the world (opcode.0x15c: the client sends it from inside 0x038C like every message of the world)"
  assert routing.route(AtCharacterSelect, InsideWorldMessage, 0x015C)
    == Error(Nil)
    as "it is not taken in character select: the connection logs it as unhandled"
  assert routing.route(AtWorld, OnItsOwn, 0x015C) == Error(Nil)
    as "it is not taken outside 0x038C"
}

/// The add of an ignore or a rival by name and its removal by identity and by name have rows
/// taken inside 0x038C with the player in the world (opcode.0x3b4, opcode.0x3c1, opcode.0x3c2:
/// the client sends each from inside 0x038C like every message of the world), and so does the
/// unlock of a path; so do the answer to an invite, the note and the add by identity
/// (opcode.0x3bc, opcode.0x3c7, opcode.0x3b3) and the invites seen (opcode.0x3bd). Their owner is checked with every other row's, in
/// `routing_rows_name_their_owner_test`.
pub fn routing_table_test() -> Nil {
  use <- owned_test.run(5000)
  // Each row: the messages (opcode.0x3b4 and the rest of the friendship's; opcode.0x168,
  // opcode.0x122, opcode.0x11e, opcode.0x126, opcode.0x127, opcode.0x123, opcode.0x124 and
  // opcode.0x125 for the mail; opcode.0x830,
  // opcode.0x833 and opcode.0x6c5 for the bug report, the suggestion and the report about a
  // player; the seven group requests), the row that takes them and its name.
  list.each(
    [
      #(
        [0x03B4, 0x03C1, 0x03C2, 0x03BC, 0x03BD, 0x03C7, 0x03B3],
        routing.Friendship,
        "friendship",
      ),
      #(
        [0x0168, 0x0122, 0x011E, 0x0126, 0x0127, 0x0123, 0x0124, 0x0125],
        routing.Mail,
        "mail",
      ),
      // opcode.0x192, opcode.0x18c, opcode.0x191, opcode.0x18f, opcode.0x18d, opcode.0x190,
      // opcode.0x194 and opcode.0x197: the client sends each from inside 0x038C.
      #(
        [0x0192, 0x018C, 0x0191, 0x018F, 0x018D, 0x0190, 0x0194, 0x0197],
        routing.AfterUnit("character/trade/trade"),
        "trade",
      ),
      // opcode.0x3ec, opcode.0x93, opcode.0x3e6 and opcode.0x6da.
      #(
        [0x03EC, 0x0093, 0x03E6, 0x06DA],
        routing.AfterUnit("character/market/commodity"),
        "commodity exchange",
      ),
      #(
        [0x03ED, 0x0269, 0x0094, 0x055E, 0x06DC, 0x07DC],
        routing.AfterUnit("character/market/auction"),
        "auction house",
      ),
      #([0x0830, 0x0833, 0x06C5], routing.Report, "report"),
      #([0x0570, 0x056F, 0x0571], routing.Keys, "key bindings"),
      // opcode.0x416, opcode.0x422, opcode.0x41a, opcode.0x42b, opcode.0x428,
      // opcode.0x446 and opcode.0x453: the client sends each from inside 0x038C.
      #(
        [0x0416, 0x0422, 0x041A, 0x042B, 0x0428, 0x0446, 0x0453],
        routing.Group,
        "group",
      ),
      // opcode.0x481, opcode.0x4b1, opcode.0x4b2 and opcode.0x4b3: the founding and the
      // guild operations.
      #([0x0481, 0x0490, 0x04B1, 0x04B2, 0x04B3], routing.Guild, "guild"),
      // opcode.0x477, opcode.0x471 and opcode.0x473: the guild bank's tabs and items.
      #(
        [0x0477, 0x0471, 0x0473],
        routing.AfterUnit("character/guild/guild"),
        "guild bank",
      ),
      // opcode.0xd7: the client sends it from inside 0x038C.
      #([0x00D7], routing.AfterUnit("character/item/conversion"), "conversion"),
      // opcode.0x1ba, opcode.0x1be and opcode.0x1d2: a custom channel's join, leave
      // and list. opcode.0x1bd, opcode.0x1cd, opcode.0x1ce, opcode.0x1cf and
      // opcode.0x1d0: its kick, moderator, silence, new owner and password.
      #(
        [0x01BA, 0x01BD, 0x01BE, 0x01CD, 0x01CE, 0x01CF, 0x01D0, 0x01D2],
        routing.Channel,
        "channel",
      ),
    ],
    fn(row) {
      let #(message_ids, taken_by, name) = row
      list.each(message_ids, fn(message_id) {
        let named = "0x" <> int.to_base16(message_id)
        assert routing.route(AtWorld, InsideWorldMessage, message_id)
          == Ok(taken_by)
          as { named <> " is the " <> name <> " row in the world" }
        assert routing.route(AtCharacterSelect, InsideWorldMessage, message_id)
          == Error(Nil)
          as {
            named
            <> " is not taken in character select: the connection logs it as unhandled"
          }
        assert routing.route(AtWorld, OnItsOwn, message_id) == Error(Nil)
          as { named <> " is not taken outside 0x038C" }
      })
    },
  )
  // The unlock of a path: sent from inside 0x038C like every message of the world
  // (opcode.0x6bd), with the unit's combat fact forwarded with it.
  assert routing.route(AtWorld, InsideWorldMessage, 0x06BD)
    == Ok(routing.PathUnlock)
    as "0x06BD is the path unlock row in the world"
  assert routing.route(AtCharacterSelect, InsideWorldMessage, 0x06BD)
    == Error(Nil)
    as "0x06BD is not taken in character select: the connection logs it as unhandled"
  assert routing.route(AtWorld, OnItsOwn, 0x06BD) == Error(Nil)
    as "0x06BD is not taken outside 0x038C"
  // The change of the active path: the same, with the unit's combat fact forwarded with it
  // (opcode.0x6b2).
  assert routing.route(AtWorld, InsideWorldMessage, 0x06B2)
    == Ok(routing.PathChange)
    as "0x06B2 is the path change row in the world"
  assert routing.route(AtCharacterSelect, InsideWorldMessage, 0x06B2)
    == Error(Nil)
    as "0x06B2 is not taken in character select: the connection logs it as unhandled"
  assert routing.route(AtWorld, OnItsOwn, 0x06B2) == Error(Nil)
    as "0x06B2 is not taken outside 0x038C"
}

pub fn the_two_moves_are_routed_to_the_inventory_after_the_unit_test() -> Nil {
  use <- owned_test.run(5000)
  // Both moves are sent inside the 0x038C carrier like every message of the world, by
  // `SendWorldMessage` (opcode.0x12a, opcode.0x184); the character's rule takes them after the
  // unit has read its facts, as it takes the item moves of 0x0182.
  list.each([#(0x012A, "the move in"), #(0x0184, "the move out")], fn(row) {
    let #(message_id, name) = row
    assert routing.route(AtWorld, InsideWorldMessage, message_id)
      == Ok(routing.Inventory)
      as { name <> " is the inventory's row in the world" }
    let assert Ok(routed) =
      routing.placed(arrival: InsideWorldMessage, message_id:)
      as { name <> " has a row inside the carrier" }
    assert routed.owner == CharacterAfterUnit
      as { name <> " is the character's after the unit" }
    assert routed.reads == [LifeFact]
      as { name <> " reads the life, as the other item rows do" }
    assert routing.route(AtCharacterSelect, InsideWorldMessage, message_id)
      == Error(Nil)
      as { name <> " is not taken in character select" }
    assert routing.route(BeforeHelloReply, InsideWorldMessage, message_id)
      == Error(Nil)
      as { name <> " is not taken before the hello reply" }
    assert routing.route(AtWorld, OnItsOwn, message_id) == Error(Nil)
      as { name <> " is not taken outside 0x038C" }
  })
}

pub fn the_rotation_request_is_taken_by_the_character_inside_the_world_only_test() -> Nil {
  use <- owned_test.run(5000)
  // The recording `2026-12-03-select-gear-session` sends the 14 requests inside the 0x038C
  // carrier after the world entry (opcode.0x7cc).
  assert routing.route(AtWorld, InsideWorldMessage, 0x07CC)
    == Ok(routing.RewardRotation)
    as "0x07CC is the rotation request row in the world"
  let assert Ok(routed) =
    routing.placed(arrival: InsideWorldMessage, message_id: 0x07CC)
    as "0x07CC has a row inside the carrier"
  assert routed.owner == Character as "the character answers it"
  assert routed.reads == [] as "the answer reads no unit fact"
  assert routing.route(BeforeHelloReply, InsideWorldMessage, 0x07CC)
    == Error(Nil)
    as "0x07CC is not taken before the hello reply"
  assert routing.route(AtCharacterSelect, InsideWorldMessage, 0x07CC)
    == Error(Nil)
    as "0x07CC is not taken in character select: the connection logs it as unhandled"
  list.each(stages, fn(stage) {
    assert routing.route(stage, OnItsOwn, 0x07CC) == Error(Nil)
      as "0x07CC is not taken outside 0x038C"
  })
}

pub fn the_random_roll_request_is_taken_by_the_character_inside_the_world_only_test() -> Nil {
  use <- owned_test.run(5000)
  // The client sends 0x071B through SendWorldMessageKind0B, inside the 0x038C carrier
  // (opcode.0x71b).
  assert routing.route(AtWorld, InsideWorldMessage, 0x071B) == Ok(routing.Roll)
    as "0x071B is the roll request row in the world"
  let assert Ok(routed) =
    routing.placed(arrival: InsideWorldMessage, message_id: 0x071B)
    as "0x071B has a row inside the carrier"
  assert routed.owner == Character as "the character answers it"
  assert routed.reads == [] as "the answer reads no unit fact"
  assert routing.route(BeforeHelloReply, InsideWorldMessage, 0x071B)
    == Error(Nil)
    as "0x071B is not taken before the hello reply"
  assert routing.route(AtCharacterSelect, InsideWorldMessage, 0x071B)
    == Error(Nil)
    as "0x071B is not taken in character select"
  list.each(stages, fn(stage) {
    assert routing.route(stage, OnItsOwn, 0x071B) == Error(Nil)
      as "0x071B is not taken outside 0x038C"
  })
}

pub fn the_chair_sit_and_emote_messages_are_taken_by_the_character_inside_the_world_only_test() -> Nil {
  use <- owned_test.run(5000)
  // The client sends 0x014E and 0x037E through SendWorldMessageKind0B, inside the 0x038C
  // carrier (opcode.0x14e, opcode.0x37e).
  assert routing.route(AtWorld, InsideWorldMessage, 0x014E)
    == Ok(routing.ChairSit)
    as "0x014E is the chair sit row in the world"
  assert routing.route(AtWorld, InsideWorldMessage, 0x037E) == Ok(routing.Emote)
    as "0x037E is the emote row in the world"
  let assert Ok(sit) =
    routing.placed(arrival: InsideWorldMessage, message_id: 0x014E)
    as "0x014E has a row inside the carrier"
  assert sit.owner == CharacterAfterUnit
    as "the character decides the sit after the unit read the facts"
  assert sit.reads == [PictureFact, PlaceFact, LifeFact, ControlFact]
    as "the sit reads the chair's picture, the range's place, the life and the control"
  let assert Ok(emote) =
    routing.placed(arrival: InsideWorldMessage, message_id: 0x037E)
    as "0x037E has a row inside the carrier"
  assert emote.owner == Character as "the character answers the emote message"
  assert emote.reads == [] as "the answer reads no unit fact"
  list.each([0x014E, 0x037E], fn(message_id) {
    assert routing.route(BeforeHelloReply, InsideWorldMessage, message_id)
      == Error(Nil)
      as "the message is not taken before the hello reply"
    assert routing.route(AtCharacterSelect, InsideWorldMessage, message_id)
      == Error(Nil)
      as "the message is not taken in character select"
    list.each(stages, fn(stage) {
      assert routing.route(stage, OnItsOwn, message_id) == Error(Nil)
        as "the message is not taken outside 0x038C"
    })
  })
}

pub fn the_flight_purchase_request_is_taken_by_the_character_inside_the_world_only_test() -> Nil {
  use <- owned_test.run(5000)
  // The client sends 0x00FF through SendWorldMessage, inside the 0x038C carrier (0x1403f4900).
  assert routing.route(AtWorld, InsideWorldMessage, 0x00FF)
    == Ok(routing.AfterUnit("character/flight_purchase"))
    as "0x00FF is the flight purchase's in the world"
  let assert Ok(routed) =
    routing.placed(arrival: InsideWorldMessage, message_id: 0x00FF)
    as "0x00FF has a row inside the carrier"
  assert routed.owner == CharacterAfterUnit
    as "the character answers it after the unit"
  assert routed.reads == [PictureFact, LifeFact, PlaceFact]
    as "the answer reads the taxi, the player's life and its place"
  assert routing.route(BeforeHelloReply, InsideWorldMessage, 0x00FF)
    == Error(Nil)
    as "0x00FF is not taken before the hello reply"
  assert routing.route(AtCharacterSelect, InsideWorldMessage, 0x00FF)
    == Error(Nil)
    as "0x00FF is not taken in character select"
  list.each(stages, fn(stage) {
    assert routing.route(stage, OnItsOwn, 0x00FF) == Error(Nil)
      as "0x00FF is not taken outside 0x038C"
  })
}

/// The owner of each message and the unit facts its rule reads, by where the
/// message arrives.
const owners = [
  // The link.
  #(OnItsOwn, 0x058F, Link, []),
  #(OnItsOwn, 0x07E0, Link, []),
  #(OnItsOwn, 0x025C, Link, []),
  #(OnItsOwn, 0x07DD, Link, []),
  #(OnItsOwn, 0x0352, Link, []),
  #(OnItsOwn, 0x0786, Link, []),
  #(OnItsOwn, 0x038C, Link, []),
  #(OnItsOwn, 0x0241, Link, []),
  #(InsideWorldMessage, 0x023C, Link, []),
  #(InsideWorldMessage, 0x0240, Link, []),
  #(InsideWorldMessage, 0x023F, Link, []),
  #(InsideWorldMessage, 0x023E, Link, []),
  #(InsideWorldMessage, 0x023D, Link, []),
  #(InsideWorldMessage, 0x012B, Link, []),
  #(InsideWorldMessage, 0x0180, Link, []),
  // The unit: movement, camp, casts, the dash, the way back from death and the innate.
  #(InsideWorldMessage, 0x0637, Unit, []),
  #(InsideWorldMessage, 0x063A, Unit, []),
  #(InsideWorldMessage, 0x00D5, Unit, []),
  #(InsideWorldMessage, 0x0248, Unit, []),
  #(InsideWorldMessage, 0x0249, Unit, []),
  #(InsideWorldMessage, 0x063B, Unit, []),
  #(InsideWorldMessage, 0x00F2, Unit, []),
  #(InsideWorldMessage, 0x00FB, Unit, []),
  #(InsideWorldMessage, 0x0177, Unit, []),
  #(InsideWorldMessage, 0x00FC, Unit, []),
  #(InsideWorldMessage, 0x0635, Unit, []),
  #(InsideWorldMessage, 0x00BF, Unit, []),
  #(InsideWorldMessage, 0x00C0, Unit, []),
  #(InsideWorldMessage, 0x009A, Unit, []),
  #(InsideWorldMessage, 0x009B, Unit, []),
  #(InsideWorldMessage, 0x04DB, Unit, []),
  #(InsideWorldMessage, 0x00E3, Unit, []),
  // The pet bar: the placed press, a command, a pet's own button and a stance.
  #(InsideWorldMessage, 0x0096, Unit, []),
  #(InsideWorldMessage, 0x0073, Unit, []),
  #(InsideWorldMessage, 0x068A, Unit, []),
  #(InsideWorldMessage, 0x068E, Unit, []),
  #(InsideWorldMessage, 0x0801, Unit, []),
  #(InsideWorldMessage, 0x0802, Unit, []),
  #(InsideWorldMessage, 0x0805, Unit, []),
  #(InsideWorldMessage, 0x0097, Unit, []),
  #(InsideWorldMessage, 0x0098, Unit, []),
  #(InsideWorldMessage, 0x0831, Unit, []),
  #(InsideWorldMessage, 0x0141, Unit, []),
  #(InsideWorldMessage, 0x0852, Unit, []),
  #(InsideWorldMessage, 0x084F, Unit, []),
  #(InsideWorldMessage, 0x0850, Unit, []),
  #(InsideWorldMessage, 0x0851, CharacterAfterUnit, [PictureFact, PlaceFact]),
  #(InsideWorldMessage, 0x084A, CharacterAfterUnit, [PictureFact, PlaceFact]),
  #(InsideWorldMessage, 0x084D, CharacterAfterUnit, []),
  #(InsideWorldMessage, 0x009D, Unit, []),
  #(InsideWorldMessage, 0x00B3, Unit, []),
  #(InsideWorldMessage, 0x0185, Unit, []),
  #(InsideWorldMessage, 0x0943, Unit, []),
  #(InsideWorldMessage, 0x015A, Unit, []),
  #(InsideWorldMessage, 0x015C, Unit, []),
  #(InsideWorldMessage, 0x00DE, Unit, []),
  #(InsideWorldMessage, 0x017E, Unit, []),
  #(InsideWorldMessage, 0x016F, Unit, []),
  // The answer to the dialog of a dungeon's entrance, and its close.
  #(InsideWorldMessage, 0x0163, Unit, []),
  #(InsideWorldMessage, 0x00D2, Unit, []),
  #(InsideWorldMessage, 0x0153, Unit, []),
  // The fanfare of a level reads only the level, the unit's stat 10: the unit's.
  #(InsideWorldMessage, 0x07A5, Unit, []),
  // The character, reading no unit fact: chat and four quest messages.
  #(InsideWorldMessage, 0x01C3, Character, []),
  #(InsideWorldMessage, 0x01D4, Character, []),
  #(InsideWorldMessage, 0x01BA, Character, []),
  #(InsideWorldMessage, 0x01BE, Character, []),
  #(InsideWorldMessage, 0x01D2, Character, []),
  #(InsideWorldMessage, 0x01BD, Character, []),
  #(InsideWorldMessage, 0x01CD, Character, []),
  #(InsideWorldMessage, 0x01CE, Character, []),
  #(InsideWorldMessage, 0x01CF, Character, []),
  #(InsideWorldMessage, 0x01D0, Character, []),
  #(InsideWorldMessage, 0x035A, Character, []),
  #(InsideWorldMessage, 0x0360, Character, []),
  #(InsideWorldMessage, 0x0364, Character, []),
  #(InsideWorldMessage, 0x035E, Character, []),
  // The learn of a tradeskill reads no unit fact: the character holds the trainer window.
  #(InsideWorldMessage, 0x0857, Character, []),
  // A talent pick or reset reads no unit fact: the client needs no station.
  #(InsideWorldMessage, 0x084E, Character, []),
  #(InsideWorldMessage, 0x0858, Character, []),
  // The request for a character's info reads no unit fact: the character's table and the
  // directory answer it.
  #(InsideWorldMessage, 0x0597, Character, []),
  #(InsideWorldMessage, 0x0570, Character, []),
  #(InsideWorldMessage, 0x056F, Character, []),
  #(InsideWorldMessage, 0x0571, Character, []),
  // The add of an ignore or a rival by name, and its removal by identity and by name.
  #(InsideWorldMessage, 0x03B4, Character, []),
  #(InsideWorldMessage, 0x03C1, Character, []),
  #(InsideWorldMessage, 0x03C2, Character, []),
  #(InsideWorldMessage, 0x03BC, Character, []),
  #(InsideWorldMessage, 0x03BD, Character, []),
  #(InsideWorldMessage, 0x03C7, Character, []),
  #(InsideWorldMessage, 0x03B3, Character, []),
  // The mail messages go to the character through the unit, so none passes another: the send,
  // the open, the delete, the takes of an item and of the credits, the payment on delivery,
  // the return and the take of everything.
  #(InsideWorldMessage, 0x0168, CharacterAfterUnit, []),
  #(InsideWorldMessage, 0x0122, CharacterAfterUnit, []),
  #(InsideWorldMessage, 0x011E, CharacterAfterUnit, []),
  #(InsideWorldMessage, 0x0126, CharacterAfterUnit, []),
  #(InsideWorldMessage, 0x0127, CharacterAfterUnit, []),
  #(InsideWorldMessage, 0x0123, CharacterAfterUnit, []),
  #(InsideWorldMessage, 0x0124, CharacterAfterUnit, []),
  #(InsideWorldMessage, 0x0125, CharacterAfterUnit, []),
  // The request for the reward rotation of a content type reads no unit fact: the character's
  // quest log and tables answer it.
  #(InsideWorldMessage, 0x07CC, Character, []),
  // The claim of a reward track milestone reads no unit fact: the character's rows, the tables
  // and the store answer it.
  #(InsideWorldMessage, 0x07CE, Character, []),
  // The request for a random roll reads no unit fact: the character draws the number and writes
  // the answer under its own identity.
  #(InsideWorldMessage, 0x071B, Character, []),
  // A trade invite reads the picture, the place and the life: the character judges the partner,
  // the range and its own state. The accept, the decline and the cancel read no unit fact: the
  // character's record of the invite answers them.
  #(InsideWorldMessage, 0x0192, CharacterAfterUnit, [
    PictureFact,
    PlaceFact,
    LifeFact,
  ]),
  #(InsideWorldMessage, 0x018C, CharacterAfterUnit, []),
  #(InsideWorldMessage, 0x0191, CharacterAfterUnit, []),
  #(InsideWorldMessage, 0x018F, CharacterAfterUnit, []),
  // The offers and the commit read the picture, the place and the life: the character judges
  // that the partner still stands in range (genesis_prime/character/trade/trade
  // `beside_partner`). The removal of an item reads no unit fact.
  #(InsideWorldMessage, 0x018D, CharacterAfterUnit, [
    PictureFact,
    PlaceFact,
    LifeFact,
  ]),
  #(InsideWorldMessage, 0x0190, CharacterAfterUnit, [
    PictureFact,
    PlaceFact,
    LifeFact,
  ]),
  #(InsideWorldMessage, 0x0194, CharacterAfterUnit, []),
  #(InsideWorldMessage, 0x0197, CharacterAfterUnit, [
    PictureFact,
    PlaceFact,
    LifeFact,
  ]),
  // A commodity post reads the picture and the place, for the broker's window. A cancel reads
  // them for the quests its store answer counts at a place; the prices and the own orders read
  // no unit fact.
  #(InsideWorldMessage, 0x06DA, CharacterAfterUnit, [PictureFact, PlaceFact]),
  #(InsideWorldMessage, 0x0093, CharacterAfterUnit, [PictureFact, PlaceFact]),
  #(InsideWorldMessage, 0x03E6, CharacterAfterUnit, []),
  #(InsideWorldMessage, 0x03EC, CharacterAfterUnit, []),
  #(InsideWorldMessage, 0x03ED, CharacterAfterUnit, []),
  #(InsideWorldMessage, 0x0269, CharacterAfterUnit, []),
  #(InsideWorldMessage, 0x0094, CharacterAfterUnit, [PictureFact, PlaceFact]),
  #(InsideWorldMessage, 0x055E, CharacterAfterUnit, [PictureFact, PlaceFact]),
  #(InsideWorldMessage, 0x06DC, CharacterAfterUnit, [PictureFact, PlaceFact]),
  #(InsideWorldMessage, 0x07DC, CharacterAfterUnit, []),
  // The AMP reset request reads the life: the character judges it against the dead and the fight.
  #(InsideWorldMessage, 0x0151, CharacterAfterUnit, [LifeFact]),
  #(InsideWorldMessage, 0x0174, CharacterAfterUnit, [LifeFact]),
  // The request to sit reads the picture, the place, the life and what controls the player;
  // the emote message reads no unit fact: the character's seat answers it.
  #(InsideWorldMessage, 0x014E, CharacterAfterUnit, [
    PictureFact,
    PlaceFact,
    LifeFact,
    ControlFact,
  ]),
  #(InsideWorldMessage, 0x037E, Character, []),
  // The flight purchase request reads the picture for its taxi, the life and the place.
  #(InsideWorldMessage, 0x00FF, CharacterAfterUnit, [
    PictureFact,
    LifeFact,
    PlaceFact,
  ]),
  // The unlock request of the item at a place reads no unit fact: the character's bags and
  // the account's unlocks answer it.
  #(InsideWorldMessage, 0x0400, Character, []),
  // The character after the unit, reading the picture and the place: the talk to a
  // unit and the accept and retry of a quest.
  #(InsideWorldMessage, 0x07EA, CharacterAfterUnit, [
    PictureFact,
    PlaceFact,
    ControlFact,
  ]),
  #(InsideWorldMessage, 0x0356, CharacterAfterUnit, [PictureFact, PlaceFact]),
  #(InsideWorldMessage, 0x035B, CharacterAfterUnit, [PictureFact, PlaceFact]),
  #(InsideWorldMessage, 0x0365, CharacterAfterUnit, [PictureFact, PlaceFact]),
  // The turn-in of a quest and the four messages of the vendor, which read the life too.
  #(InsideWorldMessage, 0x035D, CharacterAfterUnit, [
    PictureFact,
    LifeFact,
    PlaceFact,
  ]),
  #(InsideWorldMessage, 0x00BE, CharacterAfterUnit, [
    PictureFact,
    LifeFact,
    PlaceFact,
    ControlFact,
  ]),
  #(InsideWorldMessage, 0x00BB, CharacterAfterUnit, [
    PictureFact,
    LifeFact,
    PlaceFact,
    ControlFact,
  ]),
  #(InsideWorldMessage, 0x0166, CharacterAfterUnit, [
    PictureFact,
    LifeFact,
    PlaceFact,
    ControlFact,
  ]),
  #(InsideWorldMessage, 0x0167, CharacterAfterUnit, [
    PictureFact,
    LifeFact,
    PlaceFact,
    ControlFact,
  ]),
  // The take and the vacuum of held loot, which read the life and the place.
  #(InsideWorldMessage, 0x014F, CharacterAfterUnit, [LifeFact, PlaceFact]),
  #(InsideWorldMessage, 0x01AD, CharacterAfterUnit, [LifeFact, PlaceFact]),
  // The held items, which also read the picture and the place to find a banker near the player.
  #(InsideWorldMessage, 0x0182, CharacterAfterUnit, [
    PictureFact,
    LifeFact,
    PlaceFact,
  ]),
  #(InsideWorldMessage, 0x017D, CharacterAfterUnit, [
    PictureFact,
    LifeFact,
    PlaceFact,
  ]),
  #(InsideWorldMessage, 0x0149, CharacterAfterUnit, [
    PictureFact,
    LifeFact,
    PlaceFact,
  ]),
  #(InsideWorldMessage, 0x00B6, CharacterAfterUnit, [
    PictureFact,
    LifeFact,
    PlaceFact,
  ]),
  // The two moves of material between the bags and the supply satchel and the ability builder's save, which read the life only.
  #(InsideWorldMessage, 0x012A, CharacterAfterUnit, [LifeFact]),
  #(InsideWorldMessage, 0x0184, CharacterAfterUnit, [LifeFact]),
  #(InsideWorldMessage, 0x00B1, CharacterAfterUnit, [LifeFact]),
  // The unlock of a path, which reads the life for the combat flag.
  // The choice of the shown title and the claim of the daily login rewards, which the character takes with no unit fact.
  #(InsideWorldMessage, 0x078E, Character, []),
  #(InsideWorldMessage, 0x078F, Character, []),
  #(InsideWorldMessage, 0x00C5, Character, []),
  // The bug report and the suggestion, which the character takes with no unit fact.
  #(InsideWorldMessage, 0x0830, Character, []),
  #(InsideWorldMessage, 0x0833, Character, []),
  #(InsideWorldMessage, 0x06C5, Character, []),
  // The salvage of a held item, which the character takes with no unit fact.
  #(InsideWorldMessage, 0x015E, Character, []),
  #(InsideWorldMessage, 0x0416, Character, []),
  #(InsideWorldMessage, 0x0422, Character, []),
  #(InsideWorldMessage, 0x041A, Character, []),
  #(InsideWorldMessage, 0x042B, Character, []),
  #(InsideWorldMessage, 0x0428, Character, []),
  #(InsideWorldMessage, 0x0446, Character, []),
  #(InsideWorldMessage, 0x0453, Character, []),
  // The claim of a place of a path mission, which reads the life and where the player stands.
  #(InsideWorldMessage, 0x00F3, CharacterAfterUnit, [LifeFact, PlaceFact]),
  #(InsideWorldMessage, 0x0481, CharacterAfterUnit, [PictureFact, PlaceFact]),
  #(InsideWorldMessage, 0x0490, Character, []),
  #(InsideWorldMessage, 0x04B1, Character, []),
  #(InsideWorldMessage, 0x04B2, Character, []),
  #(InsideWorldMessage, 0x04B3, Character, []),
  // The guild bank's tab and item moves, which read the banker and where the player stands.
  #(InsideWorldMessage, 0x0477, CharacterAfterUnit, [PictureFact, PlaceFact]),
  #(InsideWorldMessage, 0x0471, CharacterAfterUnit, [PictureFact, PlaceFact]),
  #(InsideWorldMessage, 0x0473, CharacterAfterUnit, [PictureFact, PlaceFact]),
  #(InsideWorldMessage, 0x06BD, CharacterAfterUnit, [LifeFact]),
  // The change of the active path, which reads the life for the combat flag and the place for the
  // path log of the zone the player stands in.
  #(InsideWorldMessage, 0x06B2, CharacterAfterUnit, [LifeFact, PlaceFact]),
  // The read of the store's purchase history, which reads no unit fact.
  #(InsideWorldMessage, 0x082E, CharacterAfterUnit, []),
  // The take of an account inventory entry, whose prerequisite reads whether the player is dead
  // and where the player stands.
  #(InsideWorldMessage, 0x0839, CharacterAfterUnit, [LifeFact, PlaceFact]),
  #(InsideWorldMessage, 0x0959, Character, []),
  // The client's request to leave its mount.
  #(InsideWorldMessage, 0x01AF, Unit, []),
  #(InsideWorldMessage, 0x082F, Unit, []),
  // The challenge to a duel, the yes and the no to one, and the give-up.
  #(InsideWorldMessage, 0x00EC, Unit, []),
  #(InsideWorldMessage, 0x00E9, Unit, []),
  #(InsideWorldMessage, 0x00E8, Unit, []),
  #(InsideWorldMessage, 0x00EA, Unit, []),
]

pub fn routing_rows_name_their_owner_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(owners, fn(row) {
    let #(arrival, message_id, owner, reads) = row
    let named = "0x" <> int.to_base16(message_id)
    let assert Ok(routed) = routing.placed(arrival:, message_id:)
      as { named <> " has a row" }
    assert routed.owner == owner as { named <> " is taken by its owner" }
    assert routed.reads == reads as { named <> " reads these unit facts" }
    // The row's owner is the one the intent modules' shared list gives the
    // message: the character's two kinds are one owner there.
    let assert Ok(#(_, message)) =
      list.find(client_message_test.client_samples(), fn(sample) {
        sample.0 == message_id
      })
      as { named <> " is a message the client sends" }
    assert intent.owner_of(message)
      == case owner {
        Link -> reader.Link
        Unit -> reader.Unit
        Character | CharacterAfterUnit -> reader.Character
      }
      as { named <> " has the same owner in the shared list" }
  })
  // The rows here are the table's rows, no more and no fewer; a message whose entry in the
  // schema names its feature needs none.
  let listed =
    list.map(owners, fn(row) { #(row.0, row.1) })
    |> list.sort(fn(first, second) { int.compare(first.1, second.1) })
  let in_table =
    list.flat_map([OnItsOwn, InsideWorldMessage], fn(arrival) {
      list.map(routing.message_ids(arrival:), fn(id) { #(arrival, id) })
    })
    |> list.sort(fn(first, second) { int.compare(first.1, second.1) })
  assert listed
    == routed_message.needing_an_entry(
      required: in_table,
      written: listed,
      message_id: fn(row) { row.1 },
    )
    as "every row of the routing table has its owner here, and the other way"
}
