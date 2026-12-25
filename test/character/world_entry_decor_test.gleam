//// The crate's decor an entry onto the owner's plot sends
//// (`genesis_prime/character/world_entry`). Expected values come from these places.
//// - `opcode.0x4de`: a 32-bit count, a 32-bit count of the messages that follow, then the decor;
////   a remaining above 0 holds the loading screen, and a count of 0 must not be sent
////   (`opcode.0x4de.count_zero`).
//// - `opcode.0x4de.decor_entry`: a decor in the crate has type 0, the info id and the colour; the
////   plot index 0x7fffffff names no plot.
//// - `housing.entry_order`: 0x04DF, 0x04E1 and then the decor of the residence.
//// - 100 decor to a message is bezgelor's size, a marked guess.

import character/world_entry_support as support
import genesis_prime/data/message/decor_entry.{type DecorEntry, DecorEntry}
import genesis_prime/data/message/housing_decor.{type HousingDecor, HousingDecor}
import genesis_prime/data/table/id.{HousingDecorInfoId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store.{type HeldDecor, HeldDecor}
import gleam/int
import gleam/list
import gleam/option.{Some}
import support/character_tables
import tools/owned_test
import unit/cast/cast_support

const frame_0x4df = 0x04DF

const frame_0x4e1 = 0x04E1

const frame_0x4de = 0x04DE

const realm = 3

const residence_id = 9

fn held(count count: Int) -> List(HeldDecor) {
  int.range(from: 1, to: count + 1, with: [], run: fn(list, number) {
    [
      HeldDecor(
        decor_id: 1_099_511_627_775 + number,
        housing_decor_info_id: HousingDecorInfoId(27),
        color_shift_id: number % 3,
      ),
      ..list
    ]
  })
  |> list.reverse
}

/// The entry of a decor in the crate, as 0x04DE carries it.
fn crate_entry(decor decor: HeldDecor) -> DecorEntry {
  DecorEntry(
    residence_realm: realm,
    residence_id:,
    decor_id: decor.decor_id,
    decor_type: 0,
    mannequin_word: 0,
    hook_index: 0,
    second_hook_choice: 0,
    plot_index: 0x7fffffff,
    scale: 0,
    position_x: 0,
    position_y: 0,
    position_z: 0,
    rotation_x: 0,
    rotation_y: 0,
    rotation_z: 0,
    rotation_w: 0x3F800000,
    housing_decor_info_id: decor.housing_decor_info_id.value,
    active_prop_unit_id: 0,
    parent_decor_id: 0,
    color_shift_id: decor.color_shift_id,
  )
}

fn entry_frames(
  place place: Place,
  decor decor: List(HeldDecor),
) -> List(Frame) {
  let #(effects, _, _) =
    support.entry_holding_decor(
      tables: character_tables.shared(),
      character: support.character(class: 4, faction: 166, level: 3),
      place:,
      residence: Some(store.HeldResidence(
        residence_id:,
        housing_property_info_id: 35,
      )),
      decor:,
      realm_id: realm,
    )
  support.frames_of(effects:)
}

/// The 0x04DE messages among the frames, read.
fn decor_messages(frames frames: List(Frame)) -> List(HousingDecor) {
  list.filter_map(frames, fn(frame) {
    case frame {
      Frame(message_id:, body:) if message_id == frame_0x4de -> {
        let assert Ok(message) = housing_decor.decode(body)
          as "a 0x04DE reads back"
        Ok(message)
      }
      _ -> Error(Nil)
    }
  })
}

fn position(ids ids: List(Int), of id: Int) -> Int {
  let #(before, _) = list.split_while(ids, fn(one) { one != id })
  list.length(before)
}

pub fn an_entry_on_the_plot_sends_the_crate_after_the_plots_test() {
  use <- owned_test.run(60_000)
  let plot = support.skyplot_place()
  assert decor_messages(entry_frames(place: plot, decor: [])) == []
    as "a crate with no decor sends none: a count of 0 is not sent"

  let one = held(1)
  let frames = entry_frames(place: plot, decor: one)
  assert decor_messages(frames)
    == [HousingDecor(messages_remaining: 0, decor: list.map(one, crate_entry))]
    as "one decor"
  let ids = cast_support.ids(frames:)
  assert position(ids:, of: frame_0x4df) < position(ids:, of: frame_0x4e1)
  assert position(ids:, of: frame_0x4e1) < position(ids:, of: frame_0x4de)
    as "the decor comes after the plots of its residence"

  let hundred = held(100)
  assert decor_messages(entry_frames(place: plot, decor: hundred))
    == [
      HousingDecor(messages_remaining: 0, decor: list.map(hundred, crate_entry)),
    ]
    as "100 decor fill one message"

  let more = held(101)
  assert decor_messages(entry_frames(place: plot, decor: more))
    == [
      HousingDecor(
        messages_remaining: 1,
        decor: list.map(list.take(more, 100), crate_entry),
      ),
      HousingDecor(
        messages_remaining: 0,
        decor: list.map(list.drop(more, 100), crate_entry),
      ),
    ]
    as "101 decor are two messages, the count of those that follow going down to 0"

  assert decor_messages(entry_frames(place: support.join_place(), decor: one))
    == []
    as "an entry elsewhere sends none"
}
