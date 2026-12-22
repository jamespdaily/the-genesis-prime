//// The map a character with a residence enters and the housing messages its entry sends
//// (`genesis_prime/character/world_entry`, `residence_map`). Expected values come from these
//// places.
//// - `opcode.0x10e`: the client's housing basics are the residence id (64 bits), a second id
////   and the privacy bits; for an owner on their own plot they are the 0x04DF residence id, any
////   second id (0 is safe) and privacy 0. Game 0x7508 not 0 is `HousingLib.IsResidenceOwner`,
////   which gates the recall frame's House entry, so a character that holds a residence is sent
////   it at every entry (a marked guess: `!settle` gives the residence after the play).
//// - `opcode.0x4df`, `0x1405b0f50` (ApplyResidenceRecord): a record is the player's own when
////   its owner character id and realm are the player's, and a remove flag of 0 creates the
////   entry. A record whose HousingPropertyInfo row is missing is ignored.
//// - `Residence.type`: the client does not tell 0, 1 and 4 apart for the player's own residence
////   and treats 2, 3 and 5 as other kinds. Type 1 is this project's marked guess (bezgelor's).
//// - `housing.entry_order`: the housing messages come after 0xAD, 0x4DF before 0x4E1, and the
////   loading screen of a World of type 2, 5, 7 or 8 (1229 is type 5) waits for them.
//// - `0x1405b19b0` (HousingResidencesReady), `0x1405a9a00` (SetPlotBuildState): the readiness
////   conditions `ready` below applies to the frames.
//// - The recall bar's House button presses an item of the owner's bag (Spell4Base 22919), which
////   the bag holds only for a character that holds a residence at a join, a play or a move (a
////   marked guess: a residence `!settle` gives after the play adds the item at the next join,
////   which reads the residence the character holds then, as it does for 0x10E; `!settle` itself
////   sends no 0x111).
//// - The residence id is the map's instance, from 1; a place outside the Skyplot, or a
////   character with no residence, joins instance 0 (marked guesses).
//// - The open fields of 0x04DF are 0 and each is a marked guess in the code.

import character/world_entry_support as support
import genesis_prime/character/character
import genesis_prime/character/character_ask
import genesis_prime/character/character_rule.{ToUnit}
import genesis_prime/character/message as character_message
import genesis_prime/character/world_entry.{AskMap, AskStore, Warn}
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/housing_basics.{HousingBasics}
import genesis_prime/data/message/housing_plot.{type HousingPlot, HousingPlot}
import genesis_prime/data/message/housing_plots.{type HousingPlots, HousingPlots}
import genesis_prime/data/message/housing_residence.{type HousingResidence}
import genesis_prime/data/table/housing_build
import genesis_prime/data/table/housing_plug_item
import genesis_prime/data/table/housing_property_info
import genesis_prime/data/table/id.{
  HousingBuildId, HousingPlugItemId, HousingPropertyInfoId, Spell4BaseId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/address/map_id.{type MapId, MapId}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store.{
  ForResidence, HeldResidence, ResidenceSettled,
}
import genesis_prime/shared/spell/recall_spells
import genesis_prime/shared/unit/copy.{LevelChanged}
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/spell/casting
import genesis_prime/unit/state as unit_state
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import shared/spell/ability_book_support
import support/character_rule_driver_support as driver
import support/character_tables
import tools/owned_test
import unit/cast/cast_support

/// HousingPropertyInfo 35, the client's one Skyplot property.
const the_property = 35

/// 2^40 + 3: a residence id past 32 bits, which the client reads as 64.
const wide_id = 1_099_511_627_779

const frame_0x10e = 0x010E

/// The message id of an item added to the bag: a residence adds the House item's.
const frame_0x111 = 0x0111

const frame_0x4df = 0x04DF

const frame_0x4e1 = 0x04E1

const frame_0xad = 0x00AD

const frame_0x636 = 0x0636

/// The residence the store holds, on the Skyplot property.
fn held(residence_id residence_id: Int) -> Option(store.HeldResidence) {
  Some(HeldResidence(residence_id:, housing_property_info_id: the_property))
}

fn player() -> store.Character {
  support.character(class: 4, faction: 166, level: 3)
}

/// The entry of the player at `place` holding this residence, on a server of this realm.
fn playing(
  place place: Place,
  residence residence: Option(store.HeldResidence),
  realm_id realm_id: Int,
) -> #(List(world_entry.Effect), character.State, unit_state.State) {
  support.entry_residing(
    tables: character_tables.shared(),
    character: player(),
    place:,
    residence:,
    realm_id:,
  )
}

/// The frames of the play of the player at `place` holding this residence, on realm 1.
fn play_frames(
  place place: Place,
  residence residence: Option(store.HeldResidence),
) -> List(Frame) {
  let #(effects, _, _) = playing(place:, residence:, realm_id: 1)
  support.frames_of(effects:)
}

/// The frames of a move to `place` of the player who played in World 3460 holding this
/// residence.
fn move_frames(
  place place: Place,
  residence residence: Option(store.HeldResidence),
) -> List(Frame) {
  let #(_, played, unit) =
    playing(place: support.join_place(), residence:, realm_id: 1)
  let #(_, _, effects) =
    support.rejoined_at(character: played, entered: unit, landing: place)
  support.frames_of(effects:)
}

/// The map an entry asks for: the one ask of a map among its effects.
fn map_asked(effects effects: List(world_entry.Effect)) -> MapId {
  let assert [map] =
    list.filter_map(effects, fn(effect) {
      case effect {
        AskMap(map:, ..) -> Ok(map)
        AskStore(..) | world_entry.Send(..) | Warn(..) -> Error(Nil)
      }
    })
    as "an entry asks one map to take the player"
  map
}

/// The maps a play and a move to `place` ask for, for a player holding this residence.
fn maps_asked(
  place place: Place,
  residence residence: Option(store.HeldResidence),
) -> #(MapId, MapId) {
  let tables = character_tables.shared()
  let #(_, loaded) =
    support.loaded_residing(tables:, character: player(), place:, residence:)
  let assert world_entry.Join(effects: play, ..) = loaded
    as "the load joins at once"
  let #(_, played, unit) =
    playing(place: support.join_place(), residence:, realm_id: 1)
  let #(_, move) =
    support.rejoin_asked(character: played, entered: unit, landing: place)
  #(map_asked(effects: play), map_asked(effects: move))
}

pub fn a_play_or_a_move_to_the_skyplot_joins_the_map_of_the_residence_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each([1, 2, wide_id], fn(residence_id) {
    let #(play, move) =
      maps_asked(place: support.skyplot_place(), residence: held(residence_id:))
    assert play == MapId(world_id: 1229, instance: residence_id)
      as "a marked guess: the residence id is the instance of a play into World 1229"
    assert move == MapId(world_id: 1229, instance: residence_id)
      as "and of a move into it"
  })
}

pub fn a_place_outside_the_skyplot_or_no_residence_joins_instance_zero_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #(
        support.join_place(),
        held(residence_id: 5),
        MapId(world_id: 3460, instance: 0),
        "a holder's place in World 3460 is the open world's map",
      ),
      #(
        support.landing_place(),
        held(residence_id: 5),
        MapId(world_id: 426, instance: 0),
        "a holder's move to World 426 is the open world's map",
      ),
      #(
        support.skyplot_place(),
        None,
        MapId(world_id: 1229, instance: 0),
        "the Skyplot with no residence is instance 0, the marked guess",
      ),
      #(
        support.join_place(),
        None,
        MapId(world_id: 3460, instance: 0),
        "no residence, no Skyplot: the open world's map",
      ),
    ],
    fn(row) {
      let #(place, residence, expected, why) = row
      let #(play, move) = maps_asked(place:, residence:)
      assert play == expected as { why <> " (a play)" }
      assert move == expected as { why <> " (a move)" }
    },
  )
}

pub fn a_play_sends_0x10e_with_the_residence_id_and_zero_for_the_rest_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each([1, wide_id], fn(residence_id) {
    list.each([support.skyplot_place(), support.join_place()], fn(place) {
      assert support.housing_basics_of(frames: play_frames(
          place:,
          residence: held(residence_id:),
        ))
        == [HousingBasics(residence_id:, field_2: 0, privacy: 0)]
        as "opcode.0x10e: the 0x04DF residence id, 0 for the second id (any value is safe) and privacy 0 (level 0), once"
    })
  })
}

/// The ids of the housing messages.
fn housing_ids() -> List(Int) {
  [frame_0x10e, frame_0x4df, frame_0x4e1]
}

/// The message ids of the frames, with the housing messages and the House item's 0x111 (the last
/// one, as the item comes last of the bag's items) left out: all a residence adds to an entry.
fn without_housing(ids ids: List(Int)) -> List(Int) {
  list.filter(ids, fn(id) { !list.contains(housing_ids(), id) })
  |> support.without_the_last(of: frame_0x111)
}

pub fn a_character_with_no_residence_is_sent_no_housing_message_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #(
        cast_support.ids(frames: play_frames(
          place: support.skyplot_place(),
          residence: held(residence_id: 5),
        )),
        cast_support.ids(frames: play_frames(
          place: support.skyplot_place(),
          residence: None,
        )),
        "a play into the Skyplot",
      ),
      #(
        cast_support.ids(frames: move_frames(
          place: support.skyplot_place(),
          residence: held(residence_id: 5),
        )),
        cast_support.ids(frames: move_frames(
          place: support.skyplot_place(),
          residence: None,
        )),
        "a move into the Skyplot",
      ),
    ],
    fn(row) {
      let #(holder, none, why) = row
      assert list.all(housing_ids(), fn(id) { list.contains(holder, id) })
        as { why <> ": a character that holds a residence is sent all three" }
      assert list.all(housing_ids(), fn(id) { !list.contains(none, id) })
        as { why <> ": a character with none is sent no 0x10E, 0x4DF or 0x4E1" }
      assert none == without_housing(ids: holder)
        as {
          why
          <> ": and the rest of its entry is the holder's, unchanged but for the House item's 0x111"
        }
    },
  )
}

pub fn every_entry_of_a_character_with_a_residence_sends_0x10e_test() -> Nil {
  use <- owned_test.run(60_000)
  let basics = fn(id) {
    [HousingBasics(residence_id: id, field_2: 0, privacy: 0)]
  }
  assert support.housing_basics_of(frames: play_frames(
      place: support.join_place(),
      residence: held(residence_id: 5),
    ))
    == basics(5)
    as "a play sends 0x10E, in a world that is not the Skyplot too"
  assert support.housing_basics_of(frames: move_frames(
      place: support.skyplot_place(),
      residence: held(residence_id: 5),
    ))
    == basics(5)
    as "a move into the Skyplot sends 0x10E again: the client's game keeps it, but the entry does not know that"
  assert support.housing_basics_of(frames: move_frames(
      place: support.landing_place(),
      residence: held(residence_id: 5),
    ))
    == basics(5)
    as "a move to another world sends 0x10E"
  assert support.housing_basics_of(frames: move_frames(
      place: support.skyplot_place(),
      residence: None,
    ))
    == []
    as "a move into the Skyplot with no residence sends no 0x10E"
  assert support.housing_basics_of(frames: move_frames(
      place: support.landing_place(),
      residence: None,
    ))
    == []
    as "a move to another world with no residence sends no 0x10E"
  assert list.all(housing_ids(), fn(id) {
    !list.contains(
      cast_support.ids(frames: play_frames(
        place: support.join_place(),
        residence: None,
      )),
      id,
    )
    && !list.contains(
      cast_support.ids(frames: move_frames(
        place: support.landing_place(),
        residence: None,
      )),
      id,
    )
  })
    as "outside the Skyplot, a character with no residence is sent no 0x10E, 0x04DF or 0x04E1"
  // A play with no residence, then `!settle`, then a move into the Skyplot.
  let #(effects, played, unit) =
    playing(place: support.join_place(), residence: None, realm_id: 1)
  assert support.housing_basics_of(frames: support.frames_of(effects:)) == []
    as "a play with no residence sends no 0x10E"
  let #(_, rules) = driver.a_medic_at(level: 3)
  let #(settled, _) =
    driver.steps(state: played, rules:, messages: [
      character_message.Settle,
      character_message.Answered(
        character_ask.Answered(
          ForResidence(
            ResidenceSettled(residence: HeldResidence(
              residence_id: 7,
              housing_property_info_id: the_property,
            )),
          ),
        ),
      ),
    ])
  let #(_, _, moved) =
    support.rejoined_at(
      character: settled,
      entered: unit,
      landing: support.skyplot_place(),
    )
  assert support.housing_basics_of(frames: support.frames_of(effects: moved))
    == basics(7)
    as "the residence `!settle` gave after the play is sent by the next move, which reads the one the character holds then"
}

/// The position of the first frame with this message id among the ids.
fn position(ids ids: List(Int), of id: Int) -> Int {
  let assert Ok(#(_, at)) =
    list.index_map(ids, fn(held, at) { #(held, at) })
    |> list.find(fn(pair) { pair.0 == id })
    as { "the entry sends message " <> int.to_base16(id) }
  at
}

pub fn an_entry_into_the_skyplot_sends_0x4df_then_0x4e1_after_0xad_and_before_0x636_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #(
        play_frames(
          place: support.skyplot_place(),
          residence: held(residence_id: 5),
        ),
        "a play",
      ),
      #(
        move_frames(
          place: support.skyplot_place(),
          residence: held(residence_id: 5),
        ),
        "a move",
      ),
    ],
    fn(row) {
      let #(frames, why) = row
      let ids = cast_support.ids(frames:)
      assert list.count(ids, fn(id) { id == frame_0x4df }) == 1
        && list.count(ids, fn(id) { id == frame_0x4e1 }) == 1
        as { why <> ": 0x04DF and 0x04E1 are sent once each" }
      assert position(ids:, of: frame_0xad) < position(ids:, of: frame_0x4df)
        as {
          why
          <> ": housing.entry_order: 0x04DF comes after 0xAD, which wipes the residences"
        }
      assert position(ids:, of: frame_0x4df) < position(ids:, of: frame_0x4e1)
        as {
          why
          <> ": housing.entry_order: 0x04E1 finds its residence in the list 0x04DF fills"
        }
      assert position(ids:, of: frame_0x4e1) < position(ids:, of: frame_0x636)
        as {
          why
          <> ": the entry block ends before 0x636, which gives the client control"
        }
    },
  )
}

/// The one 0x04DF record of the frames.
fn the_record(frames frames: List(Frame)) -> HousingResidence {
  let assert [message] = support.housing_residences_of(frames:) as "one 0x04DF"
  let assert [record] = message.residences as "with one record"
  record
}

pub fn the_0x4df_record_names_the_player_as_the_owner_of_the_held_property_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(effects, _, _) =
    playing(
      place: support.skyplot_place(),
      residence: held(residence_id: wide_id),
      realm_id: 7,
    )
  let play = the_record(frames: support.frames_of(effects:))
  let move =
    the_record(frames: move_frames(
      place: support.skyplot_place(),
      residence: held(residence_id: wide_id),
    ))
  list.each(
    [#(play, 7, "a play on realm 7"), #(move, 1, "a move on realm 1")],
    fn(row) {
      let #(record, realm, why) = row
      assert record.realm == realm
        as {
          why
          <> ": the realm the entry is configured with, which the client pairs with the character id (0x1405b0f50)"
        }
      assert record.residence_id == wide_id
        as { why <> ": the residence the store holds" }
      assert record.owner_character_id == 42
        as {
          why
          <> ": 0x1405b0f50: the player's own when the owner is the player's character id, 42"
        }
      assert record.property_info_id == the_property
        as { why <> ": the held residence's HousingPropertyInfo" }
      assert record.remove == 0
        as { why <> ": 0x1405b0f50: a remove flag of 0 creates the entry" }
      assert housing_property_info.get(
          tables: character_tables.shared(),
          id: HousingPropertyInfoId(record.property_info_id),
        )
        != Error(Nil)
        as {
          why
          <> ": 0x1405b0f50 ignores a record whose HousingPropertyInfo row is missing"
        }
      assert record
        == housing_residence.HousingResidence(
          realm:,
          residence_id: wide_id,
          field_3: 0,
          owner_character_id: 42,
          community_owner_id: 0,
          residence_type: record.residence_type,
          tile: 0,
          name: "",
          property_info_id: the_property,
          field_10: 0,
          field_11: 0,
          field_12: 0,
          field_13: 0,
          field_14: 0,
          field_15: 0,
          field_16: 0,
          field_17: 0,
          field_18: 0,
          field_19: 0,
          field_20: 0,
          field_21: <<0:size(512)>>,
          remove: 0,
        )
        as {
          why
          <> ": every other field is the marked guess 0, the name empty and the 64 raw bytes zero"
        }
    },
  )
}

pub fn the_own_residence_type_is_not_one_the_client_treats_as_another_kind_test() -> Nil {
  use <- owned_test.run(60_000)
  let record =
    the_record(frames: play_frames(
      place: support.skyplot_place(),
      residence: held(residence_id: 5),
    ))
  assert record.residence_type == 1
    as "Residence.type: the client does not tell 0, 1 and 4 apart for the player's own residence; 1 is bezgelor's value, this project's marked guess"
  list.each([2, 3, 5], fn(other) {
    assert record.residence_type != other
      as {
        "Residence.type: "
        <> int.to_string(other)
        <> " is a contributions, a skip-distance or a community residence"
      }
  })
}

/// What the client does with a plug of a plot: the state `SetPlotBuildState` leaves the part
/// in (`0x1405a9a00`). A plug with no HousingPlugItem row, or one whose HousingBuild row is
/// missing, leaves 0; with both rows a message state of 4 gives 4 (the house plot, which the
/// refresh turns to 5) or 5, and any other state gives 3 (building).
fn part_state(
  tables tables: table_store.Tables,
  plot plot: HousingPlot,
) -> Int {
  let built = {
    use row <- result.try(housing_plug_item.get(
      tables:,
      id: HousingPlugItemId(plot.plug_item_id),
    ))
    housing_build.get(tables:, id: HousingBuildId(row.housing_build_id))
  }
  case built {
    Error(Nil) -> 0
    Ok(_) ->
      case plot.build_state {
        4 -> 5
        _ -> 3
      }
  }
}

/// The client's stage 3 for a World of type 5 (`0x1405b19b0`, and `CheckWorldLoaded`, which
/// treats an empty list as not loaded), applied to the frames of an entry: the list of
/// residences is not empty, and each residence the client keeps has no decor messages left
/// (none is sent), its 0x04E1 plots present with a count of at least 1, its first plot's state
/// 4 or 5 and every plot's state 0, 4 or 5.
fn ready(
  frames frames: List(Frame),
  tables tables: table_store.Tables,
) -> Bool {
  let kept =
    list.flat_map(support.housing_residences_of(frames:), fn(message) {
      message.residences
    })
    |> list.filter(fn(record) {
      housing_property_info.get(
        tables:,
        id: HousingPropertyInfoId(record.property_info_id),
      )
      != Error(Nil)
    })
  let lists = support.housing_plots_of(frames:)
  case kept {
    [] -> False
    _ -> list.all(kept, fn(record) { plots_ready(tables:, lists:, record:) })
  }
}

/// Whether the 0x04E1 list of the record's residence leaves it ready: the list is there with at
/// least one plot, the first at state 4 or 5 and every plot at 0, 4 or 5.
fn plots_ready(
  tables tables: table_store.Tables,
  lists lists: List(HousingPlots),
  record record: HousingResidence,
) -> Bool {
  let found =
    list.find(lists, fn(plots) {
      plots.realm == record.realm && plots.residence_id == record.residence_id
    })
  case found {
    Error(Nil) -> False
    Ok(HousingPlots(plots: [], ..)) -> False
    Ok(HousingPlots(plots: [first, ..] as plots, ..)) -> {
      let first_state = part_state(tables:, plot: first)
      { first_state == 4 || first_state == 5 }
      && list.all(plots, fn(plot) {
        list.contains([0, 4, 5], part_state(tables:, plot:))
      })
    }
  }
}

/// The frames with every plot of the 0x04E1 given this plug.
fn plugged(frames frames: List(Frame), plug plug: Int) -> List(Frame) {
  list.map(frames, fn(frame) {
    case frame.message_id == frame_0x4e1 {
      False -> frame
      True -> {
        let assert Ok(message) = housing_plots.decode(frame.body)
          as "the 0x04E1 decodes"
        let changed =
          HousingPlots(
            ..message,
            plots: list.map(message.plots, fn(plot) {
              HousingPlot(..plot, plug_item_id: plug)
            }),
          )
        Frame(
          message_id: frame_0x4e1,
          body: bit_stream.must(changed, housing_plots.encode),
        )
      }
    }
  })
}

pub fn the_entry_frames_pass_the_clients_residence_ready_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let play =
    play_frames(
      place: support.skyplot_place(),
      residence: held(residence_id: 5),
    )
  let move =
    move_frames(
      place: support.skyplot_place(),
      residence: held(residence_id: 5),
    )
  assert ready(frames: play, tables:)
    as "0x1405b19b0: a play's 0x04DF and 0x04E1 leave the residence ready"
  assert ready(frames: move, tables:)
    as "0x1405b19b0: a move's 0x04DF and 0x04E1 leave the residence ready"
  assert !ready(frames: plugged(frames: play, plug: 0), tables:)
    as "0x1405a9a00: with all seven plugs 0 every plot stays at state 0, the first plot is not 4 or 5, and the loading screen never ends"
  assert !ready(frames: [], tables:)
    as "CheckWorldLoaded: an empty list of residences is not loaded"
}

pub fn an_entry_outside_the_skyplot_sends_no_0x4df_and_no_0x4e1_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #(
        play_frames(
          place: support.join_place(),
          residence: held(residence_id: 5),
        ),
        "a play in World 3460",
      ),
      #(
        move_frames(
          place: support.landing_place(),
          residence: held(residence_id: 5),
        ),
        "a move to World 426",
      ),
    ],
    fn(row) {
      let #(frames, why) = row
      let ids = cast_support.ids(frames:)
      assert list.contains(ids, frame_0x10e)
        as { why <> ": the holder is sent 0x10E at every entry" }
      assert !list.contains(ids, frame_0x4df)
        as { why <> ": the World is no housing map, so no 0x04DF" }
      assert !list.contains(ids, frame_0x4e1) as { why <> ": and no 0x04E1" }
    },
  )
}

/// The abilities of the bag the frames send, at location 4: their Spell4Base ids.
fn bag_bases(frames frames: List(Frame)) -> List(Int) {
  support.items_added(frames:)
  |> list.filter(fn(added) { added.held_item.item.location == 4 })
  |> list.map(fn(added) { added.held_item.item.item_id })
}

pub fn a_residence_settled_in_play_gives_the_item_at_the_next_join_not_before_test() -> Nil {
  use <- owned_test.run(60_000)
  let house = recall_spells.house_item_base
  // A play with no residence: no item, and the character does not hold the flag.
  let #(effects, played, unit) =
    playing(place: support.join_place(), residence: None, realm_id: 1)
  assert !list.contains(bag_bases(frames: support.frames_of(effects:)), house)
    as "a play with no residence sends no House item"
  assert !played.house_item
    as "and the character it builds does not hold the flag"
  // `!settle` gives the residence after the play: the flag stays off, and nothing is sent
  // for the item.
  let #(_, rules) = driver.a_medic_at(level: 3)
  let #(settled, outs) =
    driver.steps(state: played, rules:, messages: [
      character_message.Settle,
      character_message.Answered(
        character_ask.Answered(
          ForResidence(
            ResidenceSettled(residence: HeldResidence(
              residence_id: 7,
              housing_property_info_id: the_property,
            )),
          ),
        ),
      ),
    ])
  assert !settled.house_item
    as "a residence settled in play does not give the item before the next join"
  assert !list.contains(driver.written_ids(outs:), 0x0111)
    as "and `!settle` sends no item"
  // A move before the settle is a join too, and it holds no residence, so it sends the bag
  // without the item.
  let #(before_character, _, before) =
    support.rejoined_at(
      character: played,
      entered: unit,
      landing: support.skyplot_place(),
    )
  assert bag_bases(frames: support.frames_of(effects: before))
    == bag_bases(frames: support.frames_of(effects:))
    as "a move before the settle sends the bag of the play, with no House item"
  assert !before_character.house_item
  // The next join after the settle, here a move into the Skyplot, reads the residence the
  // character holds then, as it does for 0x10E, and sends the item after the Recall Ability
  // item.
  let #(moved_character, _, moved) =
    support.rejoined_at(
      character: settled,
      entered: unit,
      landing: support.skyplot_place(),
    )
  let bag = bag_bases(frames: support.frames_of(effects: moved))
  assert list.last(bag) == Ok(house)
    as "the next join after the settle sends the House item as the last of the bag"
  assert list.take(bag, list.length(bag) - 1)
    == bag_bases(frames: support.frames_of(effects:))
    as "after the bag the play sent"
  assert moved_character.house_item
    as "and the character it builds holds the flag"
  // The next play, the store now holding the residence: the same.
  let #(next, next_played, _) =
    playing(
      place: support.join_place(),
      residence: held(residence_id: 7),
      realm_id: 1,
    )
  assert next_played.house_item
    as "a play with the residence held sets the flag"
  assert bag_bases(frames: support.frames_of(effects: next)) == bag
    as "and sends the bag a move after the settle sends"
}

/// What a rise from level 3 to 4 adds to the bag of this medic's play: a kill one point of
/// experience short of the level (XpPerLevel 2860), as (bag index, Spell4Base).
fn added_by_a_rise(
  character character: character.State,
  unit unit: unit_state.State,
) -> List(#(Int, Int)) {
  let #(_, rules) = driver.a_medic_at(level: 3)
  let #(_, outs) =
    driver.steps(
      state: character.State(..character, experience: 2859),
      rules:,
      messages: [
        driver.a_kill_of(
          creature: ability_book_support.killed_creature,
          from: unit.address,
        ),
      ],
    )
  let assert Ok(after_stat) =
    list.find_map(outs, fn(out) {
      case out {
        ToUnit(unit_message.Copy(
          change: LevelChanged(level: 4, after_stat:, ..),
          ..,
        )) -> Ok(after_stat)
        _ -> Error(Nil)
      }
    })
    as "the kill rises the medic to level 4"
  list.map(ability_book_support.added_in(frames: after_stat), fn(added) {
    #(added.bag_index, added.base)
  })
}

pub fn every_character_holds_the_house_item_whether_or_not_it_owns_a_home_test() -> Nil {
  use <- owned_test.run(60_000)
  let house = recall_spells.house_item_base
  let tables = character_tables.shared()
  let entry = fn(residence) {
    let #(effects, played, unit) =
      playing(place: support.join_place(), residence:, realm_id: 1)
    let bag = bag_bases(frames: support.frames_of(effects:))
    let cast_from = casting.caster_of(tables:, entered: unit).abilities
    #(bag, cast_from, added_by_a_rise(character: played, unit:))
  }
  let #(owner_bag, owner_cast_from, owner_rise) = entry(held(residence_id: 7))
  let #(bag, cast_from, rise) = entry(None)
  assert list.last(bag) == Ok(house)
    as "Spell4Base 22919: a character with no home is sent the House item too, as the last of its bag's items"
  assert bag == owner_bag as "and in the same slot as an owner"
  assert list.contains(cast_from, Spell4BaseId(house))
    as "the unit's copy of the book holds it: a press of its slot is known"
  assert cast_from == owner_cast_from
    as "and the unit's copy is the same for both"
  assert rise == [#(6, 26_038)]
    as "a level rise appends after the House item: SpellLevel 614, slot 6 after the bag of 6 items"
  assert rise == owner_rise as "for an owner too"
}
