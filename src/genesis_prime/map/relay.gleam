//// What a creature tells a player and what a player tells a creature, both through the
//// map, and the checks the map makes before it delivers either
//// (genesis_prime/map/map). A creature sends the map a `Relay` naming the player's
//// unit address with a `Payload`; the map admits it by the creature's running state and
//// life and by the table below, then sends the payload, in the form it takes, to the unit's
//// address (`Unit(to)`). A player's connection sends
//// the map a `TellCreature` naming its unit address, the creature's unit and life and an
//// `Inbound`; the map admits it by the creature's running state and life and by the
//// table below, then sends the creature `ToldCreature` with the sender the relay named,
//// never the payload's. The creature's news of its own unit is no payload: it
//// goes as a `Broadcast` or a `Snapshot`, which the map relays through the relation it
//// holds for each viewer, so no news reaches a viewer that the relation does not name. A
//// unit a Soldier event defends answers an attacker's strike with `AnswerCreature`, which the
//// map passes to the attacker as `StrikeAnswered` under the same check.
////
//// ```
//// creature                 map                                        player's connection
//// Relay(unit, life, to, payload) ─▶ spawn of (unit, life) runs?  no: dropped
////                                         `to` is a unit of this run?  no: dropped
////                                         Relayed(Tell(payload)) to Unit(to) ─▶ the unit of `to`
////
//// player's connection P    map                                        creature
//// TellCreature(a, unit, life, inbound) ─▶ spawn of (unit, life) runs?  no: dropped
////                                         source check of the kind (`TargetMoved`: `a` is a
////                                         unit of this run?)  no: dropped
////                                         ToldCreature(a, inbound) ─▶ the creature's message
//// ```
////
//// The table of kinds, one row for each `Payload`, each `Inbound` and each `Landing`: which
//// way it goes, the check on its destination and the check on its source. A destination check
//// is never sight: an answer or a tell reaches a unit of the run whether or not it sees the
//// creature, and a tell reaches a running creature whatever the sender sees. A
//// landing is what one player's connection tells another through the map: it reaches the told
//// unit whatever the two see of each other, while it is a unit of this run. A local chat line
//// and a unit's news are no landing: the map relays them through a player's relation.
////
//// | Payload | Kind | Destination check | Source check |
//// |---|---|---|---|
//// | `Struck` | the answer to a player's strike | a unit of this run | none |
//// | `KillCredit` | the credit for the kill | a unit of this run | none |
//// | `Gathered` | the player broke a harvest node | a unit of this run | none |
//// | `Fight` | the creature's threat, release or strike of the player | a unit of this run | none |
//// | `Fight` to a brought unit | an attacker's strike on a unit its event defends, which goes to that unit's creature as a `Strike`; every other fight tell ends at the map | a running creature, defended in the sender's run of the event | the sender is a running attacker of that run |
//// | `PushedOff` | the creature's ledger replaced casts of the player | a unit of this run | none |
//// | `Strike` | a player's strike on the creature | the running creature | none here: the strike names its own sender, which the map checks against the relay |
//// | `TargetMoved` | where a player that may be on the creature's threat list stands | the running creature | the sender is a unit of this run |
//// | `StrikeAnswered` | the player's answer to the creature's strike | the running creature | none |
//// | `ModifierStarts` | a property modifier of a player's spell starts on the creature | the running creature | the sender is a unit of this run |
//// | `ModifierEnds` | the modifier of a source ends | the running creature | none |
//// | `Thrown` | a ForcedMove effect of a player's cast throws the creature | the running creature | none |
//// | `Despawn` | an effect of a player's cast ends the creature: it is removed, or it dies | the running creature | none |
//// | `UnitStates` | the UnitStateSet rows of a player's cast hold on the creature | the running creature | none |
//// | `CastViewSet` | what a player's cast holds on the creature | the running creature | the sender is a unit of this run |
//// | `CastViewEnds` | a cast holds nothing on the creature any more | the running creature | none |
//// | `ControlsEnd` | the states a cast landed on the creature end | the running creature | none |
//// | `HealStrike` | the heal rows of a caster's cast, for the told player's life | a unit of this run | none |
//// | `HealAnswer` | the told player's answer to a heal strike, for the caster's round | a unit of this run | none |
//// | `ChangeStart` | a change the caster's cast puts on the told player | a unit of this run | the sender is a unit of this run |
//// | `ChangeEnd` | the end of a change the caster's cast put on the told player | a unit of this run | none |
//// | `CastWent` | the caster's go has told the told player each of its changes | a unit of this run | none |
//// | `AllyEvent` | the events of a blow on the told player that the caster's Proc rows on it wait for | a unit of this run | none |
//// | `FoeStrike` | a player's blows on its duel opponent | a unit of this run | the sender and the told unit are the two of a duel that has started (`duel.fighting`), else the sender is answered `NotDueling` |
//// | `FoeAnswer` | the struck opponent's answer to them, for the striker's round, after the duel's end too | a unit of this run | none |

import genesis_prime/map/message.{
  type Inbound, type Landing, type Payload, AllyEvent, CastViewEnds, CastViewSet,
  CastWent, ChangeEnd, ChangeStart, ControlsEnd, Despawn, Fight, FoeAnswer,
  FoeStrike, Gathered, HealAnswer, HealStrike, KillCredit, ModifierEnds,
  ModifierStarts, PushedOff, Strike, StrikeAnswered, Struck, TargetMoved, Thrown,
  UnitStates,
}

/// The check on where a relayed payload goes.
pub type Destination {
  /// The unit the relay or landing names is a unit of this run, whether or not it sees the
  /// sender: one that left or ended is not.
  UnitOfRun
}

/// The check on where a relayed payload, an inbound payload or a landing comes from.
pub type Source {
  /// No check: the payload's own rules decide.
  NoSourceCheck
  /// The sender is a unit of this run.
  SenderUnitOfRun
  /// The sender and the told unit are the two of a duel that has started.
  SenderOpponent
}

/// The destination and source checks of a payload's kind.
pub type Kind {
  Kind(destination: Destination, source: Source)
}

/// The kind of a payload, from the table above.
pub fn kind_of(payload payload: Payload) -> Kind {
  case payload {
    Struck(..) -> Kind(destination: UnitOfRun, source: NoSourceCheck)
    KillCredit(..) -> Kind(destination: UnitOfRun, source: NoSourceCheck)
    Gathered(..) -> Kind(destination: UnitOfRun, source: NoSourceCheck)
    Fight(..) -> Kind(destination: UnitOfRun, source: NoSourceCheck)
    PushedOff(..) -> Kind(destination: UnitOfRun, source: NoSourceCheck)
  }
}

/// The check on where an inbound payload goes.
pub type InboundDestination {
  /// The spawn of the creature's unit runs under the life the tell names (`Live`,
  /// `Retiring`, `Respawning` or `Releasing`).
  RunningCreature
}

/// The destination and source checks of an inbound payload's kind.
pub type InboundKind {
  InboundKind(destination: InboundDestination, source: Source)
}

/// The kind of an inbound payload, from the table above.
pub fn inbound_kind_of(inbound inbound: Inbound) -> InboundKind {
  case inbound {
    Strike(..) ->
      InboundKind(destination: RunningCreature, source: NoSourceCheck)
    TargetMoved(..) ->
      InboundKind(destination: RunningCreature, source: SenderUnitOfRun)
    StrikeAnswered(..) ->
      InboundKind(destination: RunningCreature, source: NoSourceCheck)
    ModifierStarts(..) ->
      InboundKind(destination: RunningCreature, source: SenderUnitOfRun)
    ModifierEnds(..) ->
      InboundKind(destination: RunningCreature, source: NoSourceCheck)
    Thrown(..) ->
      InboundKind(destination: RunningCreature, source: NoSourceCheck)
    Despawn(..) ->
      InboundKind(destination: RunningCreature, source: NoSourceCheck)
    UnitStates(..) ->
      InboundKind(destination: RunningCreature, source: NoSourceCheck)
    CastViewSet(..) ->
      InboundKind(destination: RunningCreature, source: SenderUnitOfRun)
    CastViewEnds(..) ->
      InboundKind(destination: RunningCreature, source: NoSourceCheck)
    ControlsEnd(..) ->
      InboundKind(destination: RunningCreature, source: NoSourceCheck)
  }
}

/// The kind of a landing, from the table above.
pub fn landing_kind_of(landing landing: Landing) -> Kind {
  case landing {
    HealStrike(..) -> Kind(destination: UnitOfRun, source: NoSourceCheck)
    HealAnswer(..) -> Kind(destination: UnitOfRun, source: NoSourceCheck)
    ChangeStart(..) -> Kind(destination: UnitOfRun, source: SenderUnitOfRun)
    ChangeEnd(..) -> Kind(destination: UnitOfRun, source: NoSourceCheck)
    CastWent(..) -> Kind(destination: UnitOfRun, source: NoSourceCheck)
    AllyEvent(..) -> Kind(destination: UnitOfRun, source: NoSourceCheck)
    FoeStrike(..) -> Kind(destination: UnitOfRun, source: SenderOpponent)
    FoeAnswer(..) -> Kind(destination: UnitOfRun, source: NoSourceCheck)
  }
}
