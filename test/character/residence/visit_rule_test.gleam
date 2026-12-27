//// The visit of another player's home as a rule (`character/residence/visit`): what a press
//// comes to, what a change of a shown home asks the store and what the visitor is then sent.
//// Expected values come from these places.
//// - `opcode.0x531`: a sender fills one of the four targets and leaves the others 0 or empty.
//// - `HousingLib.HousingResult.visit`: the codes 5, 6, 15, 23 and 27, whose texts exist only
////   for a result that carries a name, so every refusal carries one.
//// - `opcode.0x4de.decor_entry` and `0x1403dc9f0.socket`: an entry with the info id 0 removes
////   the decor of its id.

import bots/bot_frames
import genesis_prime/character/residence/house
import genesis_prime/character/residence/visit.{type Visit, type Visitor}
import genesis_prime/data/message/decor_entry.{type DecorEntry}
import genesis_prime/data/message/housing_decor
import genesis_prime/data/message/housing_plots
import genesis_prime/data/message/housing_residences
import genesis_prime/data/message/housing_visit_asked.{type HousingVisitAsked}
import genesis_prime/data/message/residence_privacy_level
import genesis_prime/data/message/visit_home_request.{
  type VisitHomeRequest, VisitHomeRequest,
}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{
  type HeldDecor, type HeldResidence, type Home, ByCharacter, ByName, EveryRow,
  FreeDecor, HeldDecor, HeldResidence, Home, HomeRead, NoHome, NoOwner, OnlyRows,
}
import genesis_prime/shared/player/map_answer.{HouseNow, PlotChange, SameHouse}
import gleam/list
import gleam/option.{None, Some}
import support/character_tables
import support/decor_entry_support
import support/decor_rule_support
import support/visit_support
import tools/owned_test

const realm = 1

const own_residence = 9

/// A decor the client's tables place (HousingDecorInfo 32).
const info = 32

fn own() -> HeldResidence {
  HeldResidence(residence_id: own_residence, housing_property_info_id: 35)
}

fn home_of(residence: HeldResidence) -> Home {
  Home(residence:, owner: store.character_id(42), owner_name: "Bea Owner")
}

/// A living player on a plot, holding its own residence and visiting nobody.
fn visitor() -> Visitor {
  visit.Visitor(
    visit: visit.NotVisiting,
    residence: Some(own()),
    character_id: store.character_id(7),
    name: "Vi Sitor",
    realm_id: realm,
    on_a_plot: True,
    dead: False,
  )
}

fn visiting() -> Visitor {
  visit.Visitor(
    ..visitor(),
    visit: visit.Entering(home: home_of(visit_support.yard())),
  )
}

fn nothing() -> VisitHomeRequest {
  VisitHomeRequest(0, 0, 0, "", 0, 0, "")
}

fn pressed(message: VisitHomeRequest) -> HousingVisitAsked {
  housing_visit_asked.VisitHomeRequest(message:)
}

fn by_identity(realm realm: Int, id id: Int) -> HousingVisitAsked {
  pressed(
    VisitHomeRequest(..nothing(), character_realm: realm, character_id: id),
  )
}

pub fn a_visit_finds_a_home_or_is_refused_with_its_code_test() -> Nil {
  use <- owned_test.run(60_000)
  presses()
  answers()
}

fn presses() -> Nil {
  let player = visitor()
  let own_refused = fn(code) { visit.Refused(code:, name: "Vi Sitor") }
  let homeless = visit.Visitor(..player, residence: None)
  list.each(
    [
      #(
        "a name is searched for without its capitals",
        visit_support.by_name("Bea Owner"),
        player,
        visit.Searches(by: ByName(folded: "bea owner"), name: "Bea Owner"),
      ),
      #(
        "a name no character can have is nobody's, and the store is not asked",
        visit_support.by_name("Bea\u{0000} Owner"),
        player,
        visit.Refused(code: 6, name: "Bea\u{0000} Owner"),
      ),
      #(
        "an identity is searched for",
        by_identity(realm:, id: 42),
        player,
        visit.Searches(
          by: ByCharacter(character_id: store.character_id(42)),
          name: "",
        ),
      ),
      #(
        "a dead player is refused a visit",
        visit_support.by_name("Bea Owner"),
        visit.Visitor(..player, dead: True),
        own_refused(23),
      ),
      #(
        "a dead player is refused the way home",
        visit_support.take_me_home(),
        visit.Visitor(..visiting(), dead: True),
        own_refused(23),
      ),
      #(
        "a visit starts only on a plot: in the open world or a dungeon it does not",
        visit_support.by_name("Bea Owner"),
        visit.Visitor(..player, on_a_plot: False),
        own_refused(15),
      ),
      #(
        "the way home starts only on a plot",
        visit_support.take_me_home(),
        visit.Visitor(..player, on_a_plot: False),
        own_refused(15),
      ),
      #("no target", pressed(nothing()), player, own_refused(23)),
      #(
        "two targets",
        pressed(
          VisitHomeRequest(
            ..nothing(),
            character_realm: realm,
            character_id: 42,
            character_name: "Bea Owner",
          ),
        ),
        player,
        own_refused(23),
      ),
      #(
        "a community by name",
        pressed(VisitHomeRequest(..nothing(), community_name: "The Guild")),
        player,
        own_refused(23),
      ),
      #(
        "a community by identity",
        pressed(
          VisitHomeRequest(..nothing(), community_realm: realm, community_id: 3),
        ),
        player,
        own_refused(23),
      ),
      #(
        "a character of another realm",
        by_identity(realm: realm + 1, id: 42),
        player,
        own_refused(23),
      ),
      #(
        "the way home from a visited plot",
        visit_support.take_me_home(),
        visiting(),
        visit.GoesHome,
      ),
      #(
        "the player's own name, in any capitals, is the way home",
        visit_support.by_name("VI SITOR"),
        visiting(),
        visit.GoesHome,
      ),
      #(
        "the player's own identity is the way home",
        by_identity(realm:, id: 7),
        visiting(),
        visit.GoesHome,
      ),
      #(
        "the way home of a player with no home",
        visit_support.take_me_home(),
        homeless,
        own_refused(5),
      ),
      #(
        "the own name of a player with no home",
        visit_support.by_name("Vi Sitor"),
        homeless,
        own_refused(5),
      ),
    ],
    fn(row) {
      let #(label, asked, player, expected) = row
      assert visit.judge(asked:, visitor: player) == expected as label
    },
  )
  // At home already, nobody moves.
  list.each(
    [visit_support.take_me_home(), visit_support.by_name("vi sitor")],
    fn(asked) {
      let assert visit.Stays(..) = visit.judge(asked:, visitor: player)
        as "a player at home asking for its own home moves nobody"
    },
  )
}

fn answers() -> Nil {
  let player = visitor()
  let found = fn(answer, by, name, player) {
    visit.found(answer:, by:, name:, visitor: player)
  }
  let named = ByName(folded: "bea owner")
  let identified = ByCharacter(character_id: store.character_id(42))
  assert found(NoOwner, named, "Bea Owner", player)
    == visit.Refused(code: 6, name: "Bea Owner")
    as "no character has the name: the name the player typed"
  assert found(NoOwner, identified, "", player)
    == visit.Refused(code: 23, name: "Vi Sitor")
    as "no character has the identity: there is no name but the player's own"
  assert found(NoHome(owner_name: "Bea Owner"), named, "bea owner", player)
    == visit.Refused(code: 5, name: "Bea Owner")
    as "a character with no home: its name"
  assert found(
      store.HomeFound(
        home: home_of(visit_support.yard()),
        ignored: True,
        level: residence_privacy_level.Public,
        link: None,
      ),
      identified,
      "",
      player,
    )
    == visit.Refused(code: 27, name: "Bea Owner")
    as "an owner who ignores the player: the owner's name"
  assert found(
      store.HomeFound(
        home: home_of(visit_support.yard()),
        ignored: False,
        level: residence_privacy_level.Public,
        link: None,
      ),
      named,
      "Bea Owner",
      player,
    )
    == visit.Joins(home: home_of(visit_support.yard()))
    as "the home is joined"
  let assert visit.Stays(..) =
    found(
      store.HomeFound(
        home: home_of(visit_support.yard()),
        ignored: False,
        level: residence_privacy_level.Public,
        link: None,
      ),
      named,
      "Bea Owner",
      visiting(),
    )
    as "a visit of the plot the player stands on moves nobody"
  Nil
}

/// A decor standing at this x on the visited plot.
fn placed(decor_id decor_id: Int, x x: Float) -> HeldDecor {
  HeldDecor(
    ..decor_rule_support.held(decor_id:, info:),
    placed: Some(decor_rule_support.placement(
      placed_type: FreeDecor,
      x:,
      y: -715.0,
    )),
  )
}

fn shown(residence: HeldResidence, decor: List(HeldDecor)) -> Visit {
  let read =
    visit.read(
      tables: character_tables.shared(),
      visit: visit.Entering(home: home_of(residence)),
      visitor: visitor(),
      rows: EveryRow,
      answer: Some(HomeRead(
        home: home_of(residence),
        ignored: False,
        level: residence_privacy_level.Public,
        link: None,
        decor:,
      )),
    )
  let assert visit.Showing(visit:, ..) = read as "the first read shows the home"
  visit
}

fn changed(
  visit visit: Visit,
  placed placed: List(Int),
  gone gone: List(Int),
) -> #(Visit, option.Option(Int)) {
  visit.changed(visit:, change: PlotChange(placed:, gone:, house: SameHouse))
}

fn read_of(rows: store.HomeRows) -> option.Option(#(Int, store.HomeRows)) {
  Some(#(visit_support.visited_id, rows))
}

pub fn a_visitor_reads_a_changed_home_once_for_many_changes_test() -> Nil {
  use <- owned_test.run(60_000)
  let entering = visit.Entering(home: home_of(visit_support.yard()))
  assert visit.timer_started(entering) == [0]
    as "the stay's first read of the home starts at once"
  assert visit.due(entering).1 == read_of(EveryRow)
    as "and reads the whole home"
  assert changed(visit: entering, placed: [1], gone: []).1 == None
    as "a change before the first read is covered by it"
  let settled = shown(visit_support.yard(), [])
  assert visit.timer_started(settled) == [] as "a shown home is not read again"
  let #(first, started) = changed(visit: settled, placed: [1], gone: [])
  assert started == Some(500) as "the first change starts the timer"
  let #(second, again) = changed(visit: first, placed: [2], gone: [])
  let #(third, once_more) = changed(visit: second, placed: [], gone: [3])
  assert #(again, once_more) == #(None, None) as "one timer at a time"
  assert visit.timer_started(third) == [500]
    as "a claim made again starts the timer the pause cancelled"
  let #(reading, asked) = visit.due(third)
  assert asked == read_of(OnlyRows([1, 2, 3])) as "one read for the three"
  // A change while the read is out is kept for the next one.
  let #(during, started) = changed(visit: reading, placed: [4], gone: [])
  assert started == Some(500)
  let read =
    visit.read(
      tables: character_tables.shared(),
      visit: during,
      visitor: visitor(),
      rows: OnlyRows([1, 2, 3]),
      answer: Some(
        HomeRead(
          home: home_of(visit_support.yard()),
          ignored: False,
          level: residence_privacy_level.Public,
          link: None,
          decor: [],
        ),
      ),
    )
  let assert visit.Showing(visit: after, ..) = read
  assert visit.due(after).1 == read_of(OnlyRows([4]))
  // A read that got no answer is not asked again until the home changes again, and then asks
  // for what it asked before too.
  let #(reading, _) = visit.due(first)
  let assert visit.Kept(visit: kept) =
    visit.read(
      tables: character_tables.shared(),
      visit: reading,
      visitor: visitor(),
      rows: OnlyRows([1]),
      answer: None,
    )
    as "the home shown stays"
  assert visit.timer_started(kept) == [] as "no timer is left running"
  let #(next, started) = changed(visit: kept, placed: [5], gone: [])
  assert started == Some(500)
  assert visit.due(next).1 == read_of(OnlyRows([1, 5]))
  // A change of the house reads the whole home.
  let #(rebuilt, _) =
    visit.changed(
      visit: first,
      change: PlotChange(
        placed: [],
        gone: [],
        house: HouseNow(plug_item_id: Some(295)),
      ),
    )
  assert visit.due(rebuilt).1 == read_of(EveryRow)
  // A timer that fires after the visit ended does nothing.
  assert visit.due(visit.NotVisiting) == #(visit.NotVisiting, None)
  assert visit.timer_started(visit.NotVisiting) == []
  assert changed(visit: visit.NotVisiting, placed: [1], gone: [])
    == #(visit.NotVisiting, None)
}

/// The decor entries of the 0x04DE frames, in order.
fn entries(frames: List(Frame)) -> List(DecorEntry) {
  bot_frames.decoded(frames, housing_decor.message_id, housing_decor.decode)
  |> list.flat_map(fn(message) { message.decor })
}

fn entry(held: HeldDecor) -> DecorEntry {
  decor_entry_support.held_entry(
    realm:,
    residence_id: visit_support.visited_id,
    held:,
  )
}

/// The entry that removes the decor of this id.
fn removal(decor_id: Int) -> DecorEntry {
  decor_entry_support.crate_entry(
    realm:,
    residence_id: visit_support.visited_id,
    decor_id:,
    info: 0,
    colour: 0,
  )
}

pub fn a_visitor_is_sent_only_what_changed_test() -> Nil {
  use <- owned_test.run(60_000)
  let a = placed(decor_id: 1, x: 1.0)
  let b = placed(decor_id: 2, x: 2.0)
  let settled = shown(visit_support.yard(), [a, b])
  let read = fn(visit, rows, home, ignored, decor) {
    visit.read(
      tables: character_tables.shared(),
      visit:,
      visitor: visitor(),
      rows:,
      answer: Some(HomeRead(
        home:,
        ignored:,
        level: residence_privacy_level.Public,
        link: None,
        decor:,
      )),
    )
  }
  let partial = fn(visit, ids, decor) {
    let assert visit.Showing(visit:, frames:, plug:, replaced:) =
      read(visit, OnlyRows(ids), home_of(visit_support.yard()), False, decor)
    assert #(plug, replaced) == #(None, False)
    #(visit, frames)
  }
  // Added.
  let c = placed(decor_id: 3, x: 3.0)
  let #(added, frames) = partial(settled, [3], [c])
  assert entries(frames) == [entry(c)]
  // Moved, once: the same rows again send nothing.
  let moved = placed(decor_id: 1, x: 9.0)
  let #(after, frames) = partial(added, [1], [moved])
  assert entries(frames) == [entry(moved)]
  assert partial(after, [1, 2, 3], [moved, b, c]).1 == []
    as "what did not change is not sent"
  // No longer placed: in the crate or destroyed, shown or not.
  let #(removed, frames) = partial(after, [1, 8], [])
  assert entries(frames) == [removal(1), removal(8)]
  assert partial(removed, [2, 3], [b, c]).1 == []
  // Another house: the residence and its plots, what else changed, and the building for the map.
  let assert visit.Showing(visit: rebuilt, frames:, plug:, replaced:) =
    read(settled, EveryRow, home_of(visit_support.housed()), False, [
      a,
      moved_to(b),
    ])
  let tables = character_tables.shared()
  let house_frames =
    house.frames(
      tables:,
      realm_id: realm,
      owner: 42,
      residence: visit_support.housed(),
    )
  assert list.take(frames, 2) == house_frames
  assert list.length(bot_frames.decoded(
      frames,
      housing_residences.message_id,
      housing_residences.decode,
    ))
    == 1
  assert list.length(bot_frames.decoded(
      frames,
      housing_plots.message_id,
      housing_plots.decode,
    ))
    == 1
  assert entries(frames) == [entry(moved_to(b))]
  assert plug
    == Some(house.building(tables:, residence: visit_support.housed()))
  assert replaced
  // A decor the new read does not hold is removed.
  let assert visit.Showing(frames:, ..) =
    read(rebuilt, EveryRow, home_of(visit_support.housed()), False, [a])
  assert entries(frames) == [removal(2)]
  // The same house read whole again, its change having reached the visitor after a read that
  // already held it: no house is sent, and none counts as replaced.
  let assert visit.Showing(frames:, plug:, replaced:, ..) =
    read(rebuilt, EveryRow, home_of(visit_support.housed()), False, [
      a,
      moved_to(b),
    ])
  assert #(frames, plug, replaced) == #([], None, False)
  // The home is gone or the read got no answer: what was shown stays. An owner who now ignores
  // the visitor, or a home closed to it, sends it out.
  let assert visit.Kept(..) =
    visit.read(
      tables:,
      visit: settled,
      visitor: visitor(),
      rows: EveryRow,
      answer: Some(NoOwner),
    )
  assert read(settled, EveryRow, home_of(visit_support.yard()), True, [])
    == visit.Unshown(code: 27, name: "Bea Owner")
    as "an owner who now ignores the visitor"
  Nil
}

fn moved_to(held: HeldDecor) -> HeldDecor {
  HeldDecor(..placed(decor_id: held.decor_id, x: 30.0), color_shift_id: 0)
}
