//// The unit type a creature's process stands as: the unit type its 0x262 carries
//// (`0x140649e20`, `world_data.entity_type`) among those the server runs as a
//// creature. A NonPlayer creature (type 0) moves and fights; a Turret (type 13)
//// fights from where it stands and never moves; a harvest node (type 5,
//// `opcode.0x262.harvest`) never moves and never fights, and gives its items to the
//// player who breaks it; a plant is a harvest node to the client that no tradeskill
//// gathers (genesis_prime/shared/creature/harvest_node); a destructible (type 2)
//// never moves and never fights, and is struck and dies as a creature does
//// (`unit.destructible.death`), and so is a plant. The client
//// reads the type data of the first two alike (`opcode.0x262.simple`) and that of
//// the other two as the Creature2 id alone (`0x140080d30`).

import genesis_prime/data/kind/creation_type

/// The unit types a creature stands as.
pub type CreatureUnitType {
  /// Type 0: a creature that fights, and moves unless it is placed as part of a map
  /// object (`can_move`).
  NonPlayer
  /// Type 2: a destructible, which never moves, picks no fight and strikes nobody.
  Destructible
  /// Type 13: a creature that fights from its place and never moves.
  Turret
  /// Type 5: a harvest node, which never moves and picks no fight
  /// (genesis_prime/shared/creature/harvest_node).
  Harvest
  /// Type 5: a plant, which never moves and picks no fight, and is struck as a
  /// destructible is. Only a creature's row tells it from a harvest node.
  Plant
}

/// The creature unit type of a unit type's number: types 0, 2, 5 and 13 are the
/// ones a creature stands as, and no other number is.
pub fn of_entity_type(
  entity_type entity_type: Int,
) -> Result(CreatureUnitType, Nil) {
  case entity_type {
    0 -> Ok(NonPlayer)
    2 -> Ok(Destructible)
    5 -> Ok(Harvest)
    13 -> Ok(Turret)
    _ -> Error(Nil)
  }
}

/// Whether a unit type's number is one of a creature that fights: a NonPlayer and a
/// Turret do, a destructible and a harvest node never do.
pub fn is_fighting(entity_type entity_type: Int) -> Bool {
  case of_entity_type(entity_type:) {
    Ok(NonPlayer) | Ok(Turret) -> True
    Ok(Destructible) | Ok(Harvest) | Ok(Plant) | Error(Nil) -> False
  }
}

/// The creature unit type of a Creature2 row's `CreationTypeEnum` for a creature
/// placed with no spawn row of its own: 13 is a Turret, as the world database
/// spawns such a creature (`Creature2.CreationTypeEnum`, `world_data.entity_type`),
/// 2 a destructible, 5 a harvest node, and any other value a NonPlayer.
pub fn of_creation_type(creation_type number: Int) -> CreatureUnitType {
  case creation_type.kind_of(number) {
    creation_type.Turret -> Turret
    creation_type.Harvest -> Harvest
    creation_type.Destructible -> Destructible
    creation_type.NonPlayer
    | creation_type.Mailbox
    | creation_type.BindPoint
    | creation_type.SimpleCollidable
    | creation_type.Other(..)
    | creation_type.Refused(..) -> NonPlayer
  }
}

/// The number message 0x262 carries as the unit type.
pub fn entity_type(unit_type unit_type: CreatureUnitType) -> Int {
  case unit_type {
    NonPlayer -> 0
    Destructible -> 2
    Harvest | Plant -> 5
    Turret -> 13
  }
}

/// Whether a creature moves: a Turret, a destructible, a harvest node and a plant never do,
/// whatever its display's run speed, and a NonPlayer placed as part of a map object (`world_object_id` not 0,
/// the spawn row's `active_prop_id`) never does either, as a bush, a burrow or a
/// nest does not (a server choice with no client
/// source: the client has no rooted flag and its display of such a creature carries
/// a run speed; the world database places each as a fixed object with no spline).
pub fn can_move(
  unit_type unit_type: CreatureUnitType,
  world_object_id world_object_id: Int,
) -> Bool {
  case unit_type {
    NonPlayer -> world_object_id == 0
    Destructible | Harvest | Plant | Turret -> False
  }
}
