//// A home's privacy and the random homes, as the character's rule and world entry hold them.
//// Expected values come from these places.
//// - `opcode.0xc9`: 0x00C9 carries the level, 0 to 3, and names no residence; it is sent from
////   any map, and the client changes nothing until 0x010E arrives.
//// - `opcode.0x10e`: 0x010E shows the level as bits, 0, 2, 4 and 1 for the levels in order.
//// - `opcode.0x52d`, `opcode.0x527`: the ask of the random homes and the list, which replaces
////   the client's, with a count of 0 too; the home's name is empty, since no home has one.
//// - `HousingLib.HousingResult.visit`: 26 "residence is private" and 27 "is ignoring you", each
////   with the owner's name; 5 "is not a homeowner".

import bots/bot_frames
import character/world_entry_support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_rule.{type Out, type Rules}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/character/residence/visit
import genesis_prime/character/world_entry
import genesis_prime/data/message/housing_visit_asked.{type HousingVisitAsked}
import genesis_prime/data/message/neighbour_level.{
  type NeighbourLevel, Normal, Roommate,
}
import genesis_prime/data/message/random_home.{RandomHome}
import genesis_prime/data/message/random_homes.{RandomHomes}
import genesis_prime/data/message/random_homes_request.{RandomHomesRequest}
import genesis_prime/data/message/residence_privacy_level.{
  type ResidencePrivacyLevel, NeighborsOnly, Other, Private, Public,
  RoommatesOnly,
}
import genesis_prime/data/message/residence_privacy_request.{
  ResidencePrivacyRequest,
}
import genesis_prime/data/message/visit_home_request.{VisitHomeRequest}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/map_id
import genesis_prime/platform/store/store.{
  HomeFound, HomeRead, OpenHome, OpenHomes,
}
import genesis_prime/shared/unit/unit_facts
import gleam/dict
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set
import support/character_rule_driver_support as driver
import support/character_tables
import support/decor_rule_support
import support/facts_support
import support/neighbour_support
import support/own_status_support
import support/path_unlock_support
import support/visit_support
import tools/owned_test

/// The levels with the bits 0x010E shows each as.
const levels = [
  #(Public, 0),
  #(NeighborsOnly, 2),
  #(RoommatesOnly, 4),
  #(Private, 1),
]

/// The player's intent about its home, read by the unit at `place`, alive or dead.
fn sent(
  state state: State,
  rules rules: Rules,
  asked asked: HousingVisitAsked,
  place place: Place,
  dead dead: Bool,
) -> #(State, List(Out)) {
  let facts = facts_support.none()
  driver.steps(state:, rules:, messages: [
    character_message.Forwarded(
      seq: 1,
      intent: intent_character.HousingVisit(asked:),
      facts: unit_facts.Facts(
        ..facts,
        place:,
        life: unit_facts.OwnLife(..facts.life, dead:),
      ),
    ),
  ])
}

/// The intent of a living player on its plot.
fn on_the_plot(
  state state: State,
  rules rules: Rules,
  asked asked: HousingVisitAsked,
) -> #(State, List(Out)) {
  sent(
    state:,
    rules:,
    asked:,
    place: world_entry_support.skyplot_place(),
    dead: False,
  )
}

fn set_level(level: ResidencePrivacyLevel) -> HousingVisitAsked {
  housing_visit_asked.ResidencePrivacyRequest(message: ResidencePrivacyRequest(
    level:,
  ))
}

fn homes_asked() -> HousingVisitAsked {
  housing_visit_asked.RandomHomesRequest(message: RandomHomesRequest)
}

fn residence_answered(
  state state: State,
  rules rules: Rules,
  answer answer: store.ResidenceAnswer,
) -> #(State, List(Out)) {
  decor_rule_support.answered(
    state:,
    rules:,
    outcome: character_ask.Answered(store.ForResidence(answer)),
  )
}

/// The privacy bits of each 0x010E among the frames.
fn bits_of(frames frames) -> List(Int) {
  list.map(world_entry_support.housing_basics_of(frames:), fn(basics) {
    basics.privacy
  })
}

fn bits_told(outs outs: List(Out)) -> List(Int) {
  bits_of(frames: driver.all_frames(outs))
}

pub fn the_basics_carry_the_level_as_bits_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, unit, rules) = visit_support.a_resident()
  list.each(levels, fn(row) {
    let #(level, bits) = row
    let #(effects, _, _) =
      world_entry_support.entry_holding_privacy(
        tables: character_tables.shared(),
        character: world_entry_support.character(
          class: 4,
          faction: 166,
          level: 3,
        ),
        place: world_entry_support.skyplot_place(),
        residence: Some(visit_support.own()),
        privacy: level,
        realm_id: rules.realm_id,
      )
    assert bits_of(frames: world_entry_support.frames_of(effects:)) == [bits]
      as "at a play"
    let held = State(..state, privacy: level)
    list.each(
      [
        #("out of the plots", held, world_entry_support.join_place()),
        #("onto the own plot", held, visit_support.arrival()),
        #(
          "onto a visited plot",
          visit_support.entering(held, visit_support.yard()),
          visit_support.arrival(),
        ),
      ],
      fn(entry) {
        let #(name, start, landing) = entry
        let #(_, _, effects) =
          world_entry_support.rejoined_at(
            character: start,
            entered: unit,
            landing:,
          )
        assert bits_of(frames: world_entry_support.frames_of(effects:))
          == [bits]
          as { "at an entry " <> name }
      },
    )
    let #(asking, _) = on_the_plot(state:, rules:, asked: set_level(level))
    let #(_, outs) =
      residence_answered(state: asking, rules:, answer: store.PrivacySaved)
    assert bits_told(outs:) == [bits] as "after a save"
    let #(_, outs) =
      residence_answered(
        state: State(
          ..held,
          asking: Some(character_ask.Settling(asker: character_ask.HousingQuest)),
        ),
        rules:,
        answer: store.ResidenceSettled(visit_support.own()),
      )
    assert bits_told(outs:) == [bits] as "after a settle"
  })
}

pub fn a_privacy_level_is_saved_and_shown_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, _, rules) = visit_support.a_resident()
  let plot = world_entry_support.skyplot_place()
  let save = fn(level) {
    store.Residence(store.SetPrivacy(
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
      level:,
    ))
  }
  list.each(levels, fn(row) {
    let #(level, bits) = row
    list.each(
      [
        #("on its plot", plot, False),
        #("off a plot", world_entry_support.join_place(), False),
        #("dead", plot, True),
      ],
      fn(where) {
        let #(name, place, dead) = where
        let #(asking, outs) =
          sent(state:, rules:, asked: set_level(level), place:, dead:)
        assert path_unlock_support.asked(outs) == [save(level)] as name
        assert bits_told(outs:) == [] as "nothing is shown before the save"
        assert !neighbour_support.settled(outs) as name
        let #(after, outs) =
          residence_answered(state: asking, rules:, answer: store.PrivacySaved)
        assert bits_told(outs:) == [bits] as name
        assert after.privacy == level as name
        assert neighbour_support.settled(outs) as name
      },
    )
  })
  let held = State(..state, privacy: RoommatesOnly)
  let #(after, outs) =
    on_the_plot(state: held, rules:, asked: set_level(Other(4)))
  assert path_unlock_support.asked(outs) == [] as "a level above 3 is not saved"
  assert bits_told(outs:) == [4] as "the client is told the stored level"
  assert after.privacy == RoommatesOnly
  assert neighbour_support.settled(outs)
  assert driver.logs(outs:) != [] as "and the refusal is logged"
  list.each([Private, Other(4)], fn(level) {
    let #(_, outs) =
      on_the_plot(
        state: State(..state, residence: None),
        rules:,
        asked: set_level(level),
      )
    assert path_unlock_support.asked(outs) == [] as "no home"
    assert visit_support.results(outs) == [#(5, "Ab Cd")]
    assert bits_told(outs:) == []
    assert neighbour_support.settled(outs)
  })
  let #(asking, _) = on_the_plot(state:, rules:, asked: set_level(Private))
  let #(after, outs) =
    residence_answered(state: asking, rules:, answer: store.ResidenceNotHeld)
  assert after.privacy == Public as "an old login changes nothing"
  assert bits_told(outs:) == []
  assert driver.warnings(outs:) != []
  assert neighbour_support.settled(outs)
  list.each(driver.no_answers(), fn(row) {
    let #(name, outcome) = row
    let #(_, outs) =
      decor_rule_support.answered(state: asking, rules:, outcome:)
    assert driver.ends(outs:) as name
  })
}

/// A home of Bea Owner's found with this level and the player's link in it.
fn found(
  level level: ResidencePrivacyLevel,
  ignored ignored: Bool,
  link link: Option(NeighbourLevel),
) -> store.HomeAnswer {
  HomeFound(
    home: visit_support.home(visit_support.yard()),
    ignored:,
    level:,
    link:,
  )
}

fn read_of(
  level level: ResidencePrivacyLevel,
  ignored ignored: Bool,
) -> store.HomeAnswer {
  HomeRead(
    home: visit_support.home(visit_support.yard()),
    ignored:,
    level:,
    link: None,
    decor: [],
  )
}

pub fn a_closed_home_refuses_a_visit_with_its_code_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, unit, rules) = visit_support.a_resident()
  let by_identity =
    housing_visit_asked.VisitHomeRequest(
      message: VisitHomeRequest(
        ..visit_support.naming(""),
        character_realm: rules.realm_id,
        character_id: 43,
      ),
    )
  list.each(
    [
      #("by name", visit_support.by_name("bea owner")),
      #("by identity", by_identity),
    ],
    fn(press) {
      let #(name, asked) = press
      let #(asking, _) = visit_support.pressed(state:, rules:, asked:)
      list.each(
        [
          #(found(Private, False, Some(Roommate)), 26),
          #(found(NeighborsOnly, False, None), 26),
          #(found(RoommatesOnly, False, Some(Normal)), 26),
          #(found(Private, True, None), 27),
        ],
        fn(row) {
          let #(answer, code) = row
          let #(_, outs) =
            visit_support.answered(state: asking, rules:, answer:)
          assert visit_support.results(outs) == [#(code, "Bea Owner")] as name
          assert driver.moves(outs:) == [] as name
        },
      )
      let #(_, outs) =
        visit_support.answered(
          state: asking,
          rules:,
          answer: found(NeighborsOnly, False, Some(Normal)),
        )
      assert visit_support.results(outs) == [] as name
      assert driver.moves(outs:)
        == visit_support.gone_to(asking, visit_support.arrival())
        as { name <> ": a neighbour enters" }
      // The answer names the player itself as the owner of the closed home.
      let own_home =
        HomeFound(
          home: store.Home(
            residence: visit_support.own(),
            owner: state.character_id,
            owner_name: "Ab Cd",
          ),
          ignored: False,
          level: Private,
          link: None,
        )
      let #(_, outs) =
        visit_support.answered(state: asking, rules:, answer: own_home)
      assert visit_support.results(outs) == [] as "the owner is not refused"
    },
  )
  let yard = visit_support.yard()
  let shown =
    State(..state, visiting: visit_support.shown(residence: yard, decor: []))
  list.each(
    [
      #("an arrival", visit_support.entering(state, yard)),
      #("a rejoin", State(..shown, visiting: visit.stayed(shown.visiting))),
    ],
    fn(arrival) {
      let #(name, start) = arrival
      let #(asking, _) = visit_support.fired(start, rules:)
      list.each(
        [#(read_of(Private, False), 26), #(read_of(Private, True), 27)],
        fn(row) {
          let #(answer, code) = row
          let #(after, outs) =
            visit_support.answered(state: asking, rules:, answer:)
          assert visit_support.results(outs) == [#(code, "Bea Owner")] as name
          assert driver.moves(outs:)
            == visit_support.gone_to(asking, visit_support.arrival())
            as { name <> ": and goes home" }
          assert visit_support.joined_maps(after, unit, visit_support.arrival())
            == [visit_support.map_of(visit_support.own_id)]
            as name
        },
      )
    },
  )
  // A later read of a home that closed meanwhile.
  let changed =
    State(
      ..state,
      visiting: visit.Shown(
        home: visit_support.home(yard),
        decor: [],
        unread: visit.Unread(
          decor_ids: set.from_list([1]),
          house: True,
          timing: True,
        ),
      ),
    )
  let #(asking, _) = visit_support.fired(changed, rules:)
  let #(after, outs) =
    visit_support.answered(
      state: asking,
      rules:,
      answer: read_of(Private, False),
    )
  assert driver.all_frames(outs) == [] as "nothing shown changes"
  assert driver.moves(outs:) == [] as "and the visitor stays"
  let assert visit.Shown(..) = after.visiting
  // A neighbour invite reads the ignore alone.
  let #(resident, invite_rules) = neighbour_support.a_resident()
  let #(asking, _) =
    neighbour_support.step(
      state: resident,
      rules: invite_rules,
      message: own_status_support.forwarded(neighbour_support.invite_named(
        neighbour_support.friend_name,
      )),
    )
  let #(_, outs) =
    neighbour_support.home_answered(
      state: asking,
      rules: invite_rules,
      answer: found(Private, False, None),
    )
  assert list.contains(
    outs,
    character_rule.LooksUpInvited(
      name: neighbour_support.friend_name,
      target: neighbour_support.friend_id,
    ),
  )
    as "the owner of a private home can still be invited"
}

/// The maps the login asks for, and the frames it writes before them.
fn login_ends(loaded: world_entry.Loaded) -> List(map_id.MapId) {
  let assert world_entry.Join(effects:, ..) = loaded as "the login joins"
  assert world_entry_support.frames_of(effects:) == [] as "with no message"
  list.filter_map(effects, fn(effect) {
    case effect {
      world_entry.AskMap(map:, message: map_message.Join(..)) -> Ok(map)
      _ -> Error(Nil)
    }
  })
}

pub fn a_login_on_a_closed_home_arrives_on_the_own_plot_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let character =
    store.Character(
      ..world_entry_support.character(class: 4, faction: 166, level: 3),
      place: Some(world_entry_support.skyplot_place()),
    )
  let assert world_entry.Join(state: finding, ..) =
    world_entry_support.loaded_saved_at(
      tables:,
      character:,
      residence: Some(visit_support.own()),
      copy: Some(visit_support.visited_id),
      return_place: None,
      bind_point_id: 0,
    )
  let own = [visit_support.map_of(visit_support.own_id)]
  let visited = [visit_support.map_of(visit_support.visited_id)]
  list.each(
    [
      #("public", found(Public, False, None), visited),
      #("private", found(Private, False, Some(Roommate)), own),
      #("neighbours only", found(NeighborsOnly, False, None), own),
      #("a neighbour", found(NeighborsOnly, False, Some(Normal)), visited),
      #("roommates only", found(RoommatesOnly, False, Some(Normal)), own),
      #("a roommate", found(RoommatesOnly, False, Some(Roommate)), visited),
      #("ignored", found(Public, True, None), own),
    ],
    fn(row) {
      let #(name, answer, maps) = row
      let assert Ok(loaded) =
        world_entry.home_answered(
          finding,
          answer: Some(answer),
          bind_places: dict.new(),
        )
        as "the answer the login asked for"
      assert login_ends(loaded) == maps as name
    },
  )
}

pub fn random_homes_are_sent_as_the_client_lists_them_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, _, rules) = visit_support.a_resident()
  let ask =
    store.Homes(store.ListOpenHomes(
      asker: state.character_id,
      most: 50,
      points: 75,
    ))
  let lists = fn(outs) {
    bot_frames.decoded(
      driver.all_frames(outs),
      random_homes.message_id,
      random_homes.decode,
    )
  }
  let two = [
    OpenHome(owner: store.character_id(43), owner_name: "Bea Owner"),
    OpenHome(owner: store.character_id(9), owner_name: "Ox Lee"),
  ]
  let home = fn(character_id, owner_name) {
    RandomHome(
      realm_id: rules.realm_id,
      character_id:,
      owner_name:,
      home_name: "",
    )
  }
  let plot = world_entry_support.skyplot_place()
  list.each(
    [
      #("on its plot", plot, False),
      #("off a plot", world_entry_support.join_place(), False),
      #("dead", plot, True),
    ],
    fn(where) {
      let #(name, place, dead) = where
      let #(asking, outs) =
        sent(state:, rules:, asked: homes_asked(), place:, dead:)
      assert path_unlock_support.asked(outs) == [ask] as name
      assert !neighbour_support.settled(outs) as name
      let #(_, outs) =
        visit_support.answered(state: asking, rules:, answer: OpenHomes(two))
      assert lists(outs)
        == [RandomHomes(homes: [home(43, "Bea Owner"), home(9, "Ox Lee")])]
        as name
      assert neighbour_support.settled(outs) as name
      let #(_, outs) =
        visit_support.answered(state: asking, rules:, answer: OpenHomes([]))
      assert lists(outs) == [RandomHomes(homes: [])] as "no open home"
    },
  )
  let #(asking, _) = on_the_plot(state:, rules:, asked: homes_asked())
  list.each(driver.no_answers(), fn(row) {
    let #(name, outcome) = row
    let #(after, outs) =
      decor_rule_support.answered(state: asking, rules:, outcome:)
    assert driver.all_frames(outs) == [] as name
    assert driver.warnings(outs:) != [] as name
    assert neighbour_support.settled(outs) as name
    assert !driver.ends(outs:) as name
    assert after.asking == None as name
  })
}
