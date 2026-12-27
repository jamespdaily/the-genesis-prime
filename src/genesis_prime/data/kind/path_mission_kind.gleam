//// The kind of a PathMission row the server reads apart from its kills and uses, decoded once
//// from the row's pathMissionTypeEnum: a rule matches on `Kind`.
////
//// - 3, 15 and 27 are a vista, a staking claim's scout and a cache: the client's path key
////   claims them with message 0xF3 and their object is a PathExplorerArea (`0x14056fbe0`,
////   `0x1405700f0`).
//// - 26 is a Settler's bounty, whose object is a PathSettlerSheriff row.

import genesis_prime/data/table/path_mission.{type PathMission}

/// What a mission's type number is to the server.
pub type Kind {
  Place
  Bounty
  Other(number: Int)
}

/// The kind of a PathMission row.
pub fn of_mission(row: PathMission) -> Kind {
  case row.path_mission_type_enum {
    3 | 15 | 27 -> Place
    26 -> Bounty
    other -> Other(number: other)
  }
}
