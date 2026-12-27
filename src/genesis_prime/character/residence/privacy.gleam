//// Who may enter a home, and what the client is sent of that: the level an owner sets
//// (0x00C9), its bits in 0x010E and the list of random homes (0x0527). A rule of the
//// character, with no process: the store holds the level and gives the facts a home is judged
//// by.

import genesis_prime/data/gap
import genesis_prime/data/message/neighbour_level.{
  type NeighbourLevel, Account, Normal, Roommate,
}
import genesis_prime/data/message/random_home.{RandomHome}
import genesis_prime/data/message/random_homes.{RandomHomes}
import genesis_prime/data/message/residence_privacy_level.{
  type ResidencePrivacyLevel, NeighborsOnly, Other, Private, Public,
  RoommatesOnly,
}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store
import gleam/list
import gleam/option.{type Option, None, Some}

/// HousingResult codes (`HousingLib.HousingResult.visit`): "Visit Failed: <name> residence is
/// private." and "... is ignoring you."
const closed = 26

const ignoring = 27

/// The most homes the list holds (another server's value).
pub const most_listed = 50

/// The random residence ids the store picks homes from when more are open than are listed.
pub const sample_points = 75

/// Whether a player enters a home, else the HousingResult code that refuses it. The owner always
/// does; a player the owner ignores never does. `link` is the level the player has as a
/// neighbour of the home. Which level lets whom in follows the levels' names, a marked guess.
pub fn may_enter(
  owner owner: Bool,
  ignored ignored: Bool,
  level level: ResidencePrivacyLevel,
  link link: Option(NeighbourLevel),
) -> Result(Nil, Int) {
  case owner, ignored {
    True, _ -> Ok(Nil)
    False, True -> Error(ignoring)
    False, False ->
      case lets_in(level, link) {
        True -> Ok(Nil)
        False -> Error(closed)
      }
  }
}

/// `may_enter` for the character `reader` at `home`, which it owns when the home is its own.
pub fn may_enter_home(
  home home: store.Home,
  reader reader: store.CharacterId,
  ignored ignored: Bool,
  level level: ResidencePrivacyLevel,
  link link: Option(NeighbourLevel),
) -> Result(Nil, Int) {
  may_enter(owner: home.owner == reader, ignored:, level:, link:)
}

fn lets_in(level: ResidencePrivacyLevel, link: Option(NeighbourLevel)) -> Bool {
  case level, link {
    Public, _ -> True
    NeighborsOnly, Some(_) -> True
    RoommatesOnly, Some(Roommate) | RoommatesOnly, Some(Account) -> True
    NeighborsOnly, None
    | RoommatesOnly, None
    | RoommatesOnly, Some(Normal)
    | RoommatesOnly, Some(neighbour_level.Other(..))
    | Private, _
    | Other(..), _
    -> False
  }
}

/// The level as 0x010E shows it: a bit for each level but Public, in the client's own order
/// (`opcode.0x10e`).
pub fn bits(level level: ResidencePrivacyLevel) -> Int {
  case level {
    Public -> 0
    NeighborsOnly -> 2
    RoommatesOnly -> 4
    Private | Other(..) -> 1
  }
}

/// The 0x0527 of these homes, on the server's realm (`opcode.0x527`). No home has a name.
pub fn list_frame(
  homes homes: List(store.OpenHome),
  realm_id realm_id: Int,
) -> Frame {
  frame.of(
    message_id: random_homes.message_id,
    message: RandomHomes(
      homes: list.map(homes, fn(home) {
        RandomHome(
          realm_id:,
          character_id: store.character_id_number(home.owner),
          owner_name: home.owner_name,
          home_name: "",
        )
      }),
    ),
    encode: random_homes.encode,
  )
}

/// What the server does not do for a home's privacy, and what it guesses.
pub fn gaps() -> List(gap.Entry) {
  list.map(
    [
      "a visitor already inside when the owner closes the home stays until they leave",
      "a community's privacy is not kept, and the list's communities tab stays empty",
      "a listed home has no name: renaming is not built",
      "above 50 open homes, a home's chance to be listed depends on the closed homes before it",
      "a home is open, and listed, to either faction, a marked guess",
      "which level lets whom in (the owner always; a roommate or account link every level but Private; a neighbour Public and Neighbours only), a marked guess from the levels' names",
      "a level above 3 is answered with 0x010E of the stored level alone, a marked guess",
      "the list holds 50 homes from 75 random points, another server's value and this server's choice, marked guesses",
      "the server sets no limit on how often a client asks for the list, a marked guess",
    ],
    fn(missing) { gap.Entry(area: "Housing privacy", missing:) },
  )
}
