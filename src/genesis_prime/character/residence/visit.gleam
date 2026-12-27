//// Which home a player of the Skyplot stands on, and what a visitor is sent of it: a visit of
//// another player's home (0x0531) and the way back to one's own (0x052E). A press that sets
//// who may enter (0x00C9) or asks for the random homes (0x052D) is judged here too.
////
//// ```text
////   NotVisiting ──(the store finds the home)──▶ Entering ──(first read)──▶ Shown
////        ▲                                                                   │
////        └─────(the way home, any way off the plot, or a read that refuses)──┘
//// ```
////
//// The store holds the home; the map says which decor changed, and its owner that who may enter
//// may have (`changed`), and one read of the store (`due`) answers all the changes of 500 ms.

import genesis_prime/character/character_name
import genesis_prime/character/residence/decor
import genesis_prime/character/residence/house
import genesis_prime/character/residence/privacy
import genesis_prime/data/gap
import genesis_prime/data/message/housing_visit_asked.{
  type HousingVisitAsked, RandomHomesRequest, ResidencePrivacyRequest,
  TakeMeHomeRequest, VisitHomeRequest,
}
import genesis_prime/data/message/residence_privacy_level.{
  type ResidencePrivacyLevel,
}
import genesis_prime/data/message/visit_home_request
import genesis_prime/data/table/id.{HousingDecorInfoId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{
  type CharacterId, type HeldDecor, type HeldResidence, HeldDecor,
}
import genesis_prime/shared/creature/static_object
import genesis_prime/shared/player/map_answer
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set.{type Set}

/// HousingResult codes (`HousingLib.HousingResult.visit`, `HousingLib.HousingResult`). Which of
/// them retail sends for which refusal is a guess, but for the texts that name the cause.
pub const no_such_player = 6

const not_on_a_plot = 15

const unvisitable = 23

/// How long the changes of a shown home are gathered before the store is asked.
const gather_ms = 500

/// The home of another player the player is visiting, if any.
pub type Visit {
  NotVisiting
  /// On the way to the home, or on it before the first read of it answers.
  Entering(home: store.Home)
  /// The home as the player was last sent it.
  Shown(home: store.Home, decor: List(HeldDecor), unread: Unread)
}

/// What the owner of a shown home changed that the visitor has not read, and whether it is to
/// be read: the timer then runs, or starts when a paused player plays again.
pub type Unread {
  Unread(decor_ids: Set(Int), house: Bool, timing: Bool)
}

/// The player as a visit is judged for it.
pub type Visitor {
  Visitor(
    visit: Visit,
    residence: Option(HeldResidence),
    character_id: CharacterId,
    name: String,
    realm_id: Int,
    on_a_plot: Bool,
    dead: Bool,
  )
}

/// What a press for a home, or the store's answer about it, comes to.
pub type Judged {
  /// Refused with a HousingResult code, about the player this name names.
  Refused(code: Int, name: String)
  /// The player goes to its own plot.
  GoesHome
  /// The store is asked whose home it is.
  Searches(by: store.HomeBy, name: String)
  /// Nobody moves.
  Stays(why: String)
  /// The player goes to this home.
  Joins(home: store.Home)
  /// The store saves who may enter the player's home.
  Saves(level: ResidencePrivacyLevel)
  /// Nothing is saved, and the client is told the level its home has.
  Unsaved(why: String)
  /// The store is asked for the random homes.
  Lists
}

/// What a read of the home comes to.
pub type Read {
  /// The player is sent these frames; `plug` is the building the map is told when it differs
  /// from the one it has, and `replaced` whether a house the player was shown is gone.
  Showing(
    visit: Visit,
    frames: List(Frame),
    plug: Option(static_object.Plug),
    replaced: Bool,
  )
  /// The player may not see the home, shown or not: it leaves it, told this code.
  Unshown(code: Int, name: String)
  /// The player is shown what it was shown.
  Kept(visit: Visit)
}

/// What the host carries out for the group of a home's visitors (`step.HomeVisitors`).
pub type VisitorsEffect {
  /// The connection joins the group of those who visit the home.
  JoinsVisitors(residence_id: Int)
  /// The connection leaves that group.
  LeavesVisitors(residence_id: Int)
  /// The group is told that who may enter the home may have changed
  /// (`friend_tell.HomeChanged`).
  TellsVisitors(residence_id: Int)
}

/// What the server does not do for a visit of another player's home.
pub fn gaps() -> List(gap.Entry) {
  list.map(
    [
      "a visit of a community's home: it is refused with HousingResult 23, a marked guess",
      "a visitor whom the owner's change shuts out is sent to its own plot, from inside the house too, a marked guess",
      "a change of who may enter that is lost with its owner's process, or a read of it the store does not answer, leaves a visitor on a closed home until the next change",
      "a camp that is counting down is not known to the character: a visitor shut out during one is sent home, and the camp ends there",
      "the HousingResult a refused visit answers where the client's texts name no cause (15 for a visit asked off a plot; 23 for a dead player, a target no record names, one of another realm, none or several targets and a store that gave no answer): marked guesses",
      "a house the owner changes around a visitor who is inside it: the visitor is put at the plot's arrival place, a marked guess",
      "a login on a visited plot saved inside a house: the visitor enters at the inside door of the standing house, since nothing stored says which house the place was saved in, a marked guess",
      "the achievements for having many visitors at once (Achievement 4803, 4968, 4969, 4970): no visitor is counted",
    ],
    fn(missing) { gap.Entry(area: "Housing visit", missing:) },
  )
}

/// The home the player stands on when it stands on a plot: the visited one, or else its own.
pub fn stood_on(
  visit visit: Visit,
  own own: Option(HeldResidence),
) -> Option(HeldResidence) {
  case visit {
    NotVisiting -> own
    Entering(home:) | Shown(home:, ..) -> Some(home.residence)
  }
}

/// The decor of the home the player stands on, as far as the player has been sent it.
pub fn shown_decor(
  visit visit: Visit,
  own own: List(HeldDecor),
) -> List(HeldDecor) {
  case visit {
    NotVisiting -> own
    Entering(..) -> []
    Shown(decor: held, ..) -> held
  }
}

/// What the player asks of homes: a visit or the way home, which start only on a plot and from
/// a living player, and who may enter its own home or the random homes, which start anywhere.
/// A home is open to either faction, a marked guess.
pub fn judge(
  asked asked: HousingVisitAsked,
  visitor visitor: Visitor,
) -> Judged {
  case asked {
    ResidencePrivacyRequest(message:) -> level_asked(message.level, visitor)
    RandomHomesRequest(..) -> Lists
    TakeMeHomeRequest(..) -> moving(visitor, own_home)
    VisitHomeRequest(message:) -> moving(visitor, target(message, _))
  }
}

/// The player sets who may enter its home (`opcode.0xc9`).
fn level_asked(level: ResidencePrivacyLevel, visitor: Visitor) -> Judged {
  case visitor.residence, level {
    None, _ -> refused_own(visitor, decor.no_home)
    Some(_), residence_privacy_level.Other(number) ->
      Unsaved(
        why: "privacy level "
        <> int.to_string(number)
        <> " is none the client names",
      )
    Some(_), residence_privacy_level.Public
    | Some(_), residence_privacy_level.NeighborsOnly
    | Some(_), residence_privacy_level.RoommatesOnly
    | Some(_), residence_privacy_level.Private
    -> Saves(level:)
  }
}

/// A press that moves the player, refused to a dead one and off a plot.
fn moving(visitor: Visitor, pressed: fn(Visitor) -> Judged) -> Judged {
  use <- bool.guard(visitor.dead, refused_own(visitor, unvisitable))
  use <- bool.guard(!visitor.on_a_plot, refused_own(visitor, not_on_a_plot))
  pressed(visitor)
}

fn refused_own(visitor: Visitor, code: Int) -> Judged {
  Refused(code:, name: visitor.name)
}

fn own_home(visitor: Visitor) -> Judged {
  case visitor.residence, visitor.visit {
    None, _ -> refused_own(visitor, decor.no_home)
    Some(_), NotVisiting -> Stays(why: "the player is at its own home")
    Some(_), Entering(..) | Some(_), Shown(..) -> GoesHome
  }
}

/// Whom a message names, by a typed name or by a character's number on the wire.
pub type Whom {
  Oneself
  /// A name no character can have (rule set 0).
  Unnameable
  Another(by: store.HomeBy)
}

/// Whom the character `own_name` names by typing `name`.
pub fn named(name name: String, own_name own_name: String) -> Whom {
  let folded = character_name.fold(name:)
  case
    folded == character_name.fold(name: own_name),
    character_name.follows_rule_0(name:)
  {
    True, _ -> Oneself
    False, True -> Another(by: store.ByName(folded:))
    False, False -> Unnameable
  }
}

/// Whom the character numbered `own_id` names by the number `id`.
pub fn numbered(id id: Int, own_id own_id: Int) -> Whom {
  case id == own_id {
    True -> Oneself
    False ->
      Another(by: store.ByCharacter(character_id: store.character_id(id)))
  }
}

/// The one target of a 0x0531 (`opcode.0x531`). A community has no home here yet.
fn target(
  message: visit_home_request.VisitHomeRequest,
  visitor: Visitor,
) -> Judged {
  let own_id = store.character_id_number(visitor.character_id)
  case
    message.character_id,
    message.character_name,
    message.community_id,
    message.community_name
  {
    0, "", _, _ -> refused_own(visitor, unvisitable)
    0, name, 0, "" ->
      sought(named(name:, own_name: visitor.name), name, visitor)
    id, "", 0, "" ->
      case message.character_realm == visitor.realm_id {
        False -> refused_own(visitor, unvisitable)
        True -> sought(numbered(id:, own_id:), "", visitor)
      }
    _, _, _, _ -> refused_own(visitor, unvisitable)
  }
}

fn sought(whom: Whom, name: String, visitor: Visitor) -> Judged {
  case whom {
    Oneself -> own_home(visitor)
    Unnameable -> Refused(code: no_such_player, name:)
    Another(by:) -> Searches(by:, name:)
  }
}

/// The store's answer to whose home was asked for; `name` is what the player typed, empty for
/// a target it named by identity.
pub fn found(
  answer answer: store.HomeAnswer,
  by by: store.HomeBy,
  name name: String,
  visitor visitor: Visitor,
) -> Judged {
  case answer {
    store.NoOwner ->
      case by {
        store.ByName(..) -> Refused(code: no_such_player, name:)
        store.ByCharacter(..) | store.ByResidence(..) ->
          refused_own(visitor, unvisitable)
      }
    store.NoHome(owner_name:) -> Refused(code: decor.no_home, name: owner_name)
    store.HomeFound(home:, ignored:, level:, link:) ->
      case
        privacy.may_enter(
          home:,
          reader: visitor.character_id,
          ignored:,
          level:,
          link:,
        )
      {
        Error(code) -> Refused(code:, name: home.owner_name)
        Ok(Nil) -> {
          use <- bool.lazy_guard(home.owner == visitor.character_id, fn() {
            own_home(visitor)
          })
          let stood = stood_on(visit: visitor.visit, own: visitor.residence)
          case
            option.map(stood, fn(stood) { stood.residence_id })
            == Some(home.residence.residence_id)
          {
            True -> Stays(why: "the player is on that home's plot already")
            False -> Joins(home:)
          }
        }
      }
    store.HomeRead(..) | store.OpenHomes(..) ->
      panic as "the store answered whose home with another answer"
  }
}

/// No answer to whose home was asked for.
pub fn unanswered(visitor visitor: Visitor) -> Judged {
  refused_own(visitor, unvisitable)
}

/// The visit as a new stay on the same plot holds it: the home is read again.
pub fn stayed(visit visit: Visit) -> Visit {
  case visit {
    NotVisiting -> NotVisiting
    Entering(home:) | Shown(home:, ..) -> Entering(home:)
  }
}

fn settled() -> Unread {
  Unread(decor_ids: set.new(), house: False, timing: False)
}

/// The owner changed the shown home: what changed is kept, and the delay to start the timer
/// after, if none is running. Before the first read there is nothing to keep, since that read
/// covers it.
pub fn changed(
  visit visit: Visit,
  change change: map_answer.PlotChange,
) -> #(Visit, Option(Int)) {
  case visit {
    Shown(home:, decor: held, unread:) -> {
      let decor_ids =
        list.append(change.placed, change.gone)
        |> list.fold(unread.decor_ids, set.insert)
      let house = case change.house {
        map_answer.SameHouse -> unread.house
        map_answer.HouseNow(..) -> True
      }
      let start = case unread.timing {
        True -> None
        False -> Some(gather_ms)
      }
      let unread = Unread(decor_ids:, house:, timing: True)
      #(Shown(home:, decor: held, unread:), start)
    }
    NotVisiting | Entering(..) -> #(visit, None)
  }
}

/// The timer fired: the residence whose home the store is asked for, and the rows of it, if
/// anything.
pub fn due(visit visit: Visit) -> #(Visit, Option(#(Int, store.HomeRows))) {
  let read = fn(home: store.Home, rows) {
    Some(#(home.residence.residence_id, rows))
  }
  case visit {
    Entering(home:) -> #(visit, read(home, store.EveryRow))
    Shown(home:, decor: held, unread:) if unread.timing -> {
      let rows = case unread.house {
        True -> store.EveryRow
        False ->
          store.OnlyRows(decor_ids: list.sort(
            set.to_list(unread.decor_ids),
            int.compare,
          ))
      }
      #(Shown(home:, decor: held, unread: settled()), read(home, rows))
    }
    Shown(..) | NotVisiting -> #(visit, None)
  }
}

/// The delays of the timers a stay starts for the visit: the first read at once, and a
/// gathering the pause of a claim cancelled.
pub fn timer_started(visit visit: Visit) -> List(Int) {
  case visit {
    Entering(..) -> [0]
    Shown(unread:, ..) if unread.timing -> [gather_ms]
    Shown(..) | NotVisiting -> []
  }
}

/// The store's answer to a read of the home that asked for `rows`, `None` when it gave none.
pub fn read(
  tables tables: table_store.Tables,
  visit visit: Visit,
  visitor visitor: Visitor,
  rows rows: store.HomeRows,
  answer answer: Option(store.HomeAnswer),
) -> Read {
  case visit {
    NotVisiting -> Kept(visit:)
    Entering(home:) -> first_read(tables, visitor, home, answer)
    Shown(home:, decor: held, unread:) -> {
      // A home that is gone, or gave no answer, changes nothing shown, and what was asked for is
      // read again with the next change.
      let kept = fn() {
        let unread = case rows {
          store.EveryRow -> Unread(..unread, house: True)
          store.OnlyRows(decor_ids:) ->
            Unread(
              ..unread,
              decor_ids: list.fold(decor_ids, unread.decor_ids, set.insert),
            )
        }
        Kept(visit: Shown(home:, decor: held, unread:))
      }
      case answer {
        Some(store.HomeRead(home: now, ignored:, level:, link:, decor: stored)) ->
          case
            privacy.may_enter(
              home: now,
              reader: visitor.character_id,
              ignored:,
              level:,
              link:,
            )
          {
            Error(code) -> Unshown(code:, name: now.owner_name)
            Ok(Nil) ->
              later_read(
                tables:,
                realm_id: visitor.realm_id,
                shown: home,
                held:,
                unread:,
                rows:,
                now:,
                stored:,
              )
          }
        Some(store.HomeFound(..))
        | Some(store.NoHome(..))
        | Some(store.NoOwner)
        | Some(store.OpenHomes(..))
        | None -> kept()
      }
    }
  }
}

/// The first read shows the whole home, as an entry onto one's own plot shows it.
fn first_read(
  tables: table_store.Tables,
  visitor: Visitor,
  entering: store.Home,
  answer: Option(store.HomeAnswer),
) -> Read {
  case answer {
    Some(store.HomeRead(home:, ignored:, level:, link:, decor: stored)) ->
      case
        privacy.may_enter(
          home:,
          reader: visitor.character_id,
          ignored:,
          level:,
          link:,
        )
      {
        Error(code) -> Unshown(code:, name: home.owner_name)
        Ok(Nil) -> {
          let frames =
            list.append(
              house_frames(tables, visitor.realm_id, home),
              decor.entry_frames(
                realm_id: visitor.realm_id,
                residence: home.residence,
                decor: stored,
              ),
            )
          Showing(
            visit: Shown(home:, decor: stored, unread: settled()),
            frames:,
            plug: other_building(tables, entering.residence, home.residence),
            replaced: False,
          )
        }
      }
    Some(store.HomeFound(..))
    | Some(store.NoHome(..))
    | Some(store.NoOwner)
    | Some(store.OpenHomes(..))
    | None -> Unshown(code: unvisitable, name: visitor.name)
  }
}

/// A later read sends what differs from what was shown. Only a change of the house asks for
/// every row; the house is sent again, and counts as replaced, only when the residence read is
/// another than the one shown. A read of some rows keeps the house shown.
fn later_read(
  tables tables: table_store.Tables,
  realm_id realm_id: Int,
  shown shown: store.Home,
  held held: List(HeldDecor),
  unread unread: Unread,
  rows rows: store.HomeRows,
  now now: store.Home,
  stored stored: List(HeldDecor),
) -> Read {
  let asked = case rows {
    store.EveryRow -> list.map(held, fn(held) { held.decor_id })
    store.OnlyRows(decor_ids:) -> decor_ids
  }
  let stored_ids = set.from_list(list.map(stored, fn(row) { row.decor_id }))
  let sent = set.from_list(held)
  let updated = list.filter(stored, fn(row) { !set.contains(sent, row) })
  let removed =
    list.filter(asked, fn(id) { !set.contains(stored_ids, id) })
    |> list.map(fn(decor_id) {
      HeldDecor(
        decor_id:,
        housing_decor_info_id: HousingDecorInfoId(0),
        color_shift_id: 0,
        placed: None,
      )
    })
  let asked = set.from_list(asked)
  let untouched =
    list.filter(held, fn(held) { !set.contains(asked, held.decor_id) })
  let home = case rows {
    store.EveryRow -> now
    store.OnlyRows(..) -> shown
  }
  let replaced = home.residence != shown.residence
  let house_told = case replaced {
    True -> house_frames(tables, realm_id, home)
    False -> []
  }
  let plug = other_building(tables, shown.residence, home.residence)
  let decor_frames =
    decor.changed_frames(
      realm_id:,
      residence: home.residence,
      held: updated,
      removed:,
    )
  Showing(
    visit: Shown(home:, decor: list.append(untouched, stored), unread:),
    frames: list.append(house_told, decor_frames),
    plug:,
    replaced:,
  )
}

fn house_frames(
  tables: table_store.Tables,
  realm_id: Int,
  home: store.Home,
) -> List(Frame) {
  house.frames(
    tables:,
    realm_id:,
    owner: store.character_id_number(home.owner),
    residence: home.residence,
  )
}

/// The building of the home now, when it is another than the one the map was last told.
fn other_building(
  tables: table_store.Tables,
  told: HeldResidence,
  now: HeldResidence,
) -> Option(static_object.Plug) {
  let building = house.building(tables:, residence: now)
  case house.building(tables:, residence: told) == building {
    True -> None
    False -> Some(building)
  }
}
