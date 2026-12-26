//// The decor an entry onto the owner's plot sends
//// (`genesis_prime/character/world_entry`). Expected values come from these places.
//// - `opcode.0x4de`: a 32-bit count, a 32-bit count of the messages that follow, then the decor;
////   a remaining above 0 holds the loading screen, and a count of 0 must not be sent
////   (`opcode.0x4de.count_zero`).
//// - `opcode.0x4de.decor_entry`: a decor in the crate has type 0, the info id and the colour; the
////   plot index 0x7fffffff names no plot. A placed decor has its type, plot, scale, place,
////   rotation, parent and colour, and `0x1405ab8c0` draws it with a prop unit id of 0.
//// - `housing.entry_order`: 0x04DF, 0x04E1 and then the decor of the residence.
//// - 100 decor to a message is bezgelor's size, a marked guess.
//// - `opcode.0x262.plug`, `0x1403dc9f0`: the client loads a plot's building, and then its decor,
////   only from the unit of its plug, type 15 with the plot's WorldSocket (1159 for the house
////   plot) and the plug's World (3281 for plug 531). `opcode.0x61` ends the loading screen.

import character/world_entry_support as support
import genesis_prime/character/world_entry
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/decor_entry.{type DecorEntry, DecorEntry}
import genesis_prime/data/message/housing_decor.{type HousingDecor, HousingDecor}
import genesis_prime/data/message/unit_create_plug.{type UnitCreatePlug}
import genesis_prime/data/table/id.{HousingDecorInfoId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message as map_message
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{ConnectionId}
import genesis_prime/platform/store/store.{
  type HeldDecor, DecorPosition, DecorRotation, HeldDecor, LandscapeDecor,
  Placement,
}
import genesis_prime/shared/creature/static_object
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import support/character_tables
import support/decor_entry_support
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
        placed: None,
      ),
      ..list
    ]
  })
  |> list.reverse
}

/// The entry of a decor in the crate, as 0x04DE carries it.
fn crate_entry(decor decor: HeldDecor) -> DecorEntry {
  decor_entry_support.crate_entry(
    realm:,
    residence_id:,
    decor_id: decor.decor_id,
    info: decor.housing_decor_info_id.value,
    colour: decor.color_shift_id,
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

pub fn an_entry_on_the_plot_sends_placed_decor_as_stored_test() {
  use <- owned_test.run(60_000)
  let crated =
    HeldDecor(
      decor_id: 1_099_511_627_776,
      housing_decor_info_id: HousingDecorInfoId(109),
      color_shift_id: 2,
      placed: None,
    )
  let standing =
    HeldDecor(
      ..crated,
      decor_id: 1_099_511_627_777,
      placed: Some(Placement(
        placed_type: LandscapeDecor,
        mannequin_word: 0x00010002,
        plot_index: 3,
        scale: 2.0,
        position: DecorPosition(x: 1.0, y: -61.0, z: -2.0),
        rotation: DecorRotation(x: 0.0, y: 1.0, z: 0.0, w: 0.0),
        parent_decor_id: Some(crated.decor_id),
      )),
    )
  let frames = entry_frames(place: support.skyplot_place(), decor: [standing])
  assert decor_messages(frames)
    == [
      HousingDecor(messages_remaining: 0, decor: [
        DecorEntry(
          ..crate_entry(standing),
          decor_type: 6,
          mannequin_word: 0x00010002,
          plot_index: 3,
          scale: 0x40000000,
          position_x: 0x3F800000,
          position_y: 0xC2740000,
          position_z: 0xC0000000,
          rotation_x: 0,
          rotation_y: 0x3F800000,
          rotation_z: 0,
          rotation_w: 0,
          active_prop_unit_id: 0,
          parent_decor_id: crated.decor_id,
        ),
      ]),
    ]
}

const frame_0x262 = 0x0262

const frame_0x61 = 0x0061

/// The house plot's plug: WorldSocket 1159 and plug 531's World.
const house_plug = static_object.Plug(world_socket_id: 1159, world_id: 3281)

/// The plugs of the join the effects ask the map for.
fn joined_plugs(effects: List(world_entry.Effect)) -> List(static_object.Plug) {
  let assert [plugs] =
    list.filter_map(effects, fn(effect) {
      case effect {
        world_entry.AskMap(message: map_message.Join(plugs:, ..), ..) ->
          Ok(plugs)
        _ -> Error(Nil)
      }
    })
    as "one join is asked"
  plugs
}

/// The unit creates the map makes for the plugs.
fn made(plugs: List(static_object.Plug)) -> List(UnitCreatePlug) {
  list.index_map(plugs, fn(plug, index) {
    static_object.plug_create(
      plug:,
      unit_id: 900 + index,
      server_time_estimate_start: 0,
    )
  })
}

/// What a play at `place` asks: the load's state and effects.
fn play_at(
  place place: Place,
  residence residence: Option(store.HeldResidence),
) -> #(world_entry.State, List(world_entry.Effect)) {
  let tables = character_tables.shared()
  let #(state, loaded) =
    support.loaded_residing(tables:, character: player(), place:, residence:)
  case loaded {
    world_entry.Join(state:, effects:) -> #(state, effects)
    world_entry.Fill(..) -> {
      let assert Ok(world_entry.Join(state:, effects:)) =
        support.answered(
          state:,
          answer: store.ChargesFilled(answer: store.ItemsSaved),
          tables:,
        )
        as "the fill's answer goes on to the join"
      #(state, effects)
    }
    world_entry.Refused(..) | world_entry.Fault(..) ->
      panic as "the store holds the character"
  }
}

fn player() {
  support.character(class: 4, faction: 166, level: 3)
}

fn home() -> Option(store.HeldResidence) {
  Some(store.HeldResidence(residence_id:, housing_property_info_id: 35))
}

/// Where the frame the entry sends first satisfies `found` stands among them.
fn frame_position(
  frames frames: List(Frame),
  found found: fn(Frame) -> Bool,
  what what: String,
) -> Int {
  let assert Ok(#(_, index)) =
    frames
    |> list.index_map(fn(frame, index) { #(frame, index) })
    |> list.find(fn(entry) { found(entry.0) })
    as what
  index
}

pub fn a_join_of_the_plot_creates_its_buildings_unit_before_the_loading_ends_test() {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let plot = support.skyplot_place()
  let #(_, played, unit) =
    support.entry_holding_decor(
      tables:,
      character: player(),
      place: plot,
      residence: home(),
      decor: [],
      realm_id: 1,
    )
  let rejoin = fn(health, told) {
    let assert Ok(asked) =
      world_entry.rejoining(
        character: played,
        moving: False,
        place: plot,
        health:,
        told:,
        connection: ConnectionId(1),
        tables:,
        visibility: dict.new(),
        origin: support.origin(),
      )
    asked
  }
  let _ = unit
  [
    #(play_at(place: plot, residence: home()), 1, "a play"),
    #(rejoin(None, None), 2, "the Holocrypt"),
    #(rejoin(Some(40), Some("moved")), 2, "a lost map"),
  ]
  |> list.each(fn(row) {
    let #(#(state, asked), address, reason) = row
    let plugs = joined_plugs(asked)
    assert plugs == [house_plug] as { reason <> ": the join names the plug" }
    let buildings = made(plugs)
    let entered =
      support.played_in(support.joined_state_building(
        state:,
        tables:,
        character: player(),
        place: plot,
        now: support.now(),
        address:,
        realm_id: 1,
        buildings:,
      ))
    let frames = support.frames_of(effects: entered.effects)
    let assert [building] = buildings
    let built =
      Frame(
        message_id: frame_0x262,
        body: bit_stream.must(building, unit_create_plug.encode),
      )
    let at = fn(id) {
      frame_position(
        frames:,
        found: fn(frame) { frame.message_id == id },
        what: reason <> ": the message is sent",
      )
    }
    let unit_at =
      frame_position(
        frames:,
        found: fn(frame) { frame == built },
        what: reason <> ": the building's unit is sent",
      )
    assert unit_at < at(frame_0x4df)
      && at(frame_0x4df) < at(frame_0x4e1)
      && at(frame_0x4e1) < at(frame_0x61)
      as { reason <> ": the building, the residence, the plots, the end" }
  })
  // Away from the plot, and on it with no home, there is no building.
  [
    #(play_at(place: support.join_place(), residence: home()), "away"),
    #(play_at(place: plot, residence: None), "no home"),
  ]
  |> list.each(fn(row) {
    let #(#(_, asked), reason) = row
    assert joined_plugs(asked) == [] as reason
  })
}
