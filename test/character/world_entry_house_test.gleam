//// The house of a home owner as the entry onto the plot tells it, and the plug each join names
//// (genesis_prime/character/world_entry, genesis_prime/character/residence/house). Expected
//// values come from these places.
//// - `opcode.0x4df.house_parts`: after the property id, the HousingResidenceInfo row, the
////   wallpaper, the entryway, the roof and the door decor.
//// - HousingResidenceInfo 19 (plug 295): wallpaper 68, entryway 552, roof 553, door 551; 32
////   (plug 530) holds the door decor 1818 alone. The Construction Yard sends 0 for all.
//// - `HousingPropertyInfo.housingFacingEnum`: HousingPropertyInfo 35 faces 2, and the house
////   plot is sent with it; the other plots hold no plug.
//// - HousingPlugItem's worldIdPlug02: 295 is World 1829, 531 3281; WorldSocket 1159.

import character/world_entry_support as support
import genesis_prime/character/character.{type State}
import genesis_prime/character/world_entry
import genesis_prime/data/message/housing_residence.{type HousingResidence}
import genesis_prime/data/message/residence_privacy_level
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/map_id.{type MapId, MapId}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{ConnectionId}
import genesis_prime/platform/store/store.{type HeldResidence}
import genesis_prime/shared/creature/static_object
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import support/character_tables
import support/decor_rule_support
import support/house_door_support
import support/place_support
import support/visit_support
import tools/owned_test

fn player() {
  support.character(class: 4, faction: 166, level: 3)
}

/// The frames of the play of a home owner on its plot.
fn entry(residence residence: HeldResidence) -> List(Frame) {
  let #(effects, _, _) =
    support.entry_residing(
      tables: character_tables.shared(),
      character: player(),
      place: support.skyplot_place(),
      residence: Some(residence),
      realm_id: 1,
    )
  support.frames_of(effects:)
}

fn record(residence residence: HeldResidence) -> HousingResidence {
  let assert [message] =
    support.housing_residences_of(frames: entry(residence:))
    as "one 0x04DF"
  let assert [record] = message.residences
  record
}

pub fn a_house_sends_its_default_parts_with_the_door_last_test() {
  use <- owned_test.run(60_000)
  [
    #(decor_rule_support.housed(295), [19, 68, 552, 553, 551], "every part"),
    #(decor_rule_support.housed(530), [32, 0, 0, 0, 1818], "a door alone"),
    #(decor_rule_support.yard(), [0, 0, 0, 0, 0], "the Construction Yard"),
  ]
  |> list.each(fn(row) {
    let #(residence, parts, reason) = row
    let sent = record(residence:)
    assert [
        sent.residence_info_id,
        sent.wallpaper_info_id,
        sent.entryway_decor_info_id,
        sent.roof_decor_info_id,
        sent.door_decor_info_id,
      ]
      == parts
      as reason
  })
}

pub fn the_house_plot_is_sent_with_the_propertys_facing_test() {
  use <- owned_test.run(60_000)
  [#(decor_rule_support.yard(), 531), #(decor_rule_support.housed(295), 295)]
  |> list.each(fn(row) {
    let #(residence, plug) = row
    let assert [message] = support.housing_plots_of(frames: entry(residence:))
      as "one 0x04E1"
    let assert [house, ..others] = message.plots
    assert #(
        house.plug_item_id,
        house.plug_facing,
        house.build_state,
        house.build_stage,
      )
      == #(plug, 2, 4, 0)
    assert list.map(others, fn(plot) { #(plot.plug_item_id, plot.plug_facing) })
      == list.repeat(#(0, 0), 6)
  })
}

/// The join a play on the plot asks and the character the entry builds.
fn play(
  residence residence: HeldResidence,
) -> #(List(static_object.Plug), State) {
  let tables = character_tables.shared()
  let #(_, loaded) =
    support.loaded_residing(
      tables:,
      character: player(),
      place: support.skyplot_place(),
      residence: Some(residence),
    )
  let assert world_entry.Join(effects:, ..) = loaded as "the play asks a join"
  let #(_, played, _) =
    support.entry_residing(
      tables:,
      character: player(),
      place: support.skyplot_place(),
      residence: Some(residence),
      realm_id: 1,
    )
  #(support.joined_plugs(effects), played)
}

pub fn the_join_names_the_stored_plug_of_each_plot_test() {
  use <- owned_test.run(60_000)
  [
    #(decor_rule_support.housed(295), 1829, "a house"),
    #(decor_rule_support.yard(), 3281, "no row"),
  ]
  |> list.each(fn(row) {
    let #(residence, world_id, reason) = row
    let building = [static_object.Plug(world_socket_id: 1159, world_id:)]
    let #(played_plugs, played) = play(residence:)
    assert played_plugs == building as { reason <> ": a play" }
    [
      #(None, None, "the Holocrypt"),
      #(Some(40), Some("moved"), "a lost map"),
    ]
    |> list.each(fn(way) {
      let #(health, told, how) = way
      let assert Ok(#(_, effects)) =
        world_entry.rejoining(
          character: played,
          moving: False,
          place: support.skyplot_place(),
          health:,
          told:,
          connection: ConnectionId(1),
          tables: character_tables.shared(),
          visibility: dict.new(),
          origin: support.origin(),
        )
      assert support.joined_plugs(effects) == building
        as { reason <> ": " <> how }
    })
  })
}

/// The place the join of a play asks for, of a character saved at `saved`.
fn entered_at(
  residence residence: HeldResidence,
  saved saved: start_place.Place,
) -> start_place.Place {
  let #(_, loaded) =
    support.loaded_residing(
      tables: character_tables.shared(),
      character: player(),
      place: saved,
      residence: Some(residence),
    )
  let assert world_entry.Join(effects:, ..) = loaded as "the play asks a join"
  support.joined_place(effects)
}

pub fn a_character_saved_inside_enters_inside_the_house_test() {
  use <- owned_test.run(60_000)
  let arrival = support.skyplot_place()
  let door = house_door_support.house_295().inside
  let inside =
    start_place.moved(place: arrival, x: door.x, y: door.y, z: door.z)
  // Below every house: the lowest inside place is at -985.7.
  let fallen =
    start_place.moved(place: arrival, x: door.x, y: -1100.0, z: door.z)
  let house = decor_rule_support.housed(295)
  [
    #(house, inside, inside, "with a house"),
    #(decor_rule_support.yard(), inside, arrival, "with no house"),
    #(house, fallen, arrival, "below every house"),
  ]
  |> list.each(fn(row) {
    let #(residence, saved, expected, reason) = row
    assert entered_at(residence:, saved:) == expected as reason
  })
}

/// What a login on a saved plot asks next: the store's home, or the map.
fn asked(
  loaded: world_entry.Loaded,
) -> #(world_entry.State, List(store.HomeRequest), List(#(MapId, Place))) {
  let assert world_entry.Join(state:, effects:) = loaded
    as "the play goes on to an ask"
  #(
    state,
    list.filter_map(effects, fn(effect) {
      case effect {
        world_entry.AskHome(request:) -> Ok(request)
        _ -> Error(Nil)
      }
    }),
    list.filter_map(effects, fn(effect) {
      case effect {
        world_entry.AskMap(map:, message: map_message.Join(place:, ..)) ->
          Ok(#(map, place))
        _ -> Error(Nil)
      }
    }),
  )
}

pub fn a_login_on_a_visited_plot_returns_there_or_falls_back_test() {
  use <- owned_test.run(60_000)
  // A place on a plot that is not the arrival place.
  let saved =
    support.skyplot_place()
    |> start_place.moved(x: 1470.0, y: -715.0, z: 1440.0)
  let character = store.Character(..player(), place: Some(saved))
  let own = Some(visit_support.own())
  let arrival = visit_support.arrival()
  let bound =
    place_support.at(
      world_id: 1387,
      world_zone_id: 1532,
      x: 4096.0,
      y: 64.5,
      z: -512.0,
    )
  let capital =
    place_support.at(world_id: 22, world_zone_id: 7, x: 5.0, y: 3.0, z: 4.0)
  let bind_places = dict.from_list([#(6, bound), #(56, capital)])
  let login_saved_at = fn(
    character,
    residence,
    copy,
    return_place,
    bind_point_id,
  ) {
    let loaded =
      support.loaded_saved_at(
        tables: character_tables.shared(),
        character:,
        residence:,
        copy:,
        return_place:,
        bind_point_id:,
      )
    asked(loaded)
  }
  let login = fn(residence, copy, return_place, bind_point_id) {
    login_saved_at(character, residence, copy, return_place, bind_point_id)
  }
  let answered = fn(state, answer) {
    let assert Ok(loaded) =
      world_entry.home_answered(state, answer:, bind_places:)
      as "the answer is the one the login asked for"
    let #(_, _, maps) = asked(loaded)
    maps
  }
  let #(finding, homes, maps) = login(own, Some(12), None, 0)
  assert homes
    == [
      store.FindHome(
        by: store.ByResidence(residence_id: 12),
        reader: store.character_id(42),
      ),
    ]
    as "the store is asked whose home the place lies in"
  assert maps == [] as "before any map"
  let home = visit_support.home(visit_support.yard())
  assert answered(
      finding,
      Some(store.HomeFound(
        home:,
        ignored: False,
        level: residence_privacy_level.Public,
        link: None,
      )),
    )
    == [#(visit_support.map_of(12), saved)]
    as "the visit goes on where it was saved"
  // Saved inside the house of plug 295, which the owner replaced with plug 296 while the
  // visitor was away: 296's inside door is the one of its Outside column, far below.
  let house_295 = house_door_support.house_295()
  let house_296 = house_door_support.house_296()
  let inside =
    start_place.moved(
      saved,
      x: house_295.inside.x,
      y: house_295.inside.y,
      z: house_295.inside.z,
    )
  let #(finding, _, _) =
    login_saved_at(
      store.Character(..character, place: Some(inside)),
      own,
      Some(12),
      None,
      0,
    )
  let rebuilt =
    visit_support.home(store.HousedResidence(
      residence_id: 12,
      housing_property_info_id: 35,
      house_plug_item_id: house_296.plug,
    ))
  let assert [#(map, place)] =
    answered(
      finding,
      Some(store.HomeFound(
        home: rebuilt,
        ignored: False,
        level: residence_privacy_level.Public,
        link: None,
      )),
    )
  assert map == visit_support.map_of(12)
  assert house_door_support.at_door(
    place:,
    plot: saved,
    door: house_296.outside,
  )
    as "saved inside: the inside door of the standing house"
  list.each(
    [
      #("the home is gone", Some(store.NoOwner)),
      #(
        "its owner now ignores the player",
        Some(store.HomeFound(
          home:,
          ignored: True,
          level: residence_privacy_level.Public,
          link: None,
        )),
      ),
      #("the store gave no answer", None),
    ],
    fn(row) {
      let #(name, answer) = row
      assert answered(finding, answer) == [#(visit_support.map_of(7), arrival)]
        as { name <> ": the player's own plot, where one arrives" }
    },
  )
  // A player with no home of its own.
  let landing = support.landing_place()
  let dungeon =
    place_support.at(world_id: 1336, world_zone_id: 6, x: 1.0, y: 2.0, z: 3.0)
  let homeless = fn(return_place, bind_point_id) {
    let #(finding, _, _) = login(None, Some(12), return_place, bind_point_id)
    answered(finding, Some(store.NoOwner))
  }
  assert homeless(Some(landing), 6)
    == [#(MapId(world_id: 426, instance: 0), landing)]
    as "the place left for the plots"
  let assert [#(map, place)] = homeless(Some(dungeon), 6)
  assert map.world_id != 1336 && map.world_id != 1229
    as "a place left in a dungeon leads outside it"
  assert start_place.world_id(place) == map.world_id
  assert homeless(None, 6) == [#(MapId(world_id: 1387, instance: 0), bound)]
    as "with no place kept, the bind point"
  assert homeless(None, 0) == [#(MapId(world_id: 22, instance: 0), capital)]
    as "with neither, the capital of the player's faction"
  // A place in the Skyplot saved with no instance by a player with no home.
  let #(finding, _, _) = login(None, None, Some(landing), 0)
  assert answered(finding, Some(store.NoOwner))
    == [#(MapId(world_id: 426, instance: 0), landing)]
}
