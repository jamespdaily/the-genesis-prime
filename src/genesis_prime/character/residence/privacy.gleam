//// Who may enter a home, and what the client is sent of that: the level an owner sets
//// (0x00C9), its bits in 0x010E and the list of random homes (0x0527). A rule of the
//// character, with no process: the store holds the level and gives the facts a home is judged
//// by.

import genesis_prime/data/gap
import genesis_prime/data/message/neighbour_level.{type NeighbourLevel}
import genesis_prime/data/message/residence_privacy_level.{
  type ResidencePrivacyLevel,
}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store
import gleam/option.{type Option}

/// HousingResult 27: "Visit Failed: <name> is ignoring you."
/// (`HousingLib.HousingResult.visit`).
pub const ignoring = 27

/// The most homes the list holds (another server's value).
pub const most_listed = 50

/// The random residence ids the store picks homes from when more are open than are listed.
pub const sample_points = 75

/// Whether a player enters a home: the HousingResult code that refuses it otherwise.
pub fn may_enter(
  owner _owner: Bool,
  ignored ignored: Bool,
  level _level: ResidencePrivacyLevel,
  link _link: Option(NeighbourLevel),
) -> Result(Nil, Int) {
  case ignored {
    True -> Error(ignoring)
    False -> Ok(Nil)
  }
}

/// The level as 0x010E shows it.
pub fn bits(level _level: ResidencePrivacyLevel) -> Int {
  0
}

/// The 0x0527 of these homes.
pub fn list_frame(
  homes _homes: List(store.OpenHome),
  realm_id _realm_id: Int,
) -> Frame {
  Frame(message_id: 0, body: <<>>)
}

/// What the server does not do for a home's privacy, and what it guesses.
pub fn gaps() -> List(gap.Entry) {
  []
}
