//// Where the units are found: a scope of `genesis_prime/platform/group_registry` with one group for each
//// unit, named by its `Unit(address)` (genesis_prime/platform/step/step), the address the map issued at the
//// player's join. It is a child of the world supervisor before Maps, so every process that
//// finds a unit (the map's watch and sends, a viewer's unit, the host's tells) asks it, as the
//// creature registry is asked for a creature (genesis_prime/unit/creature/creature_registry).
////
//// ```
//// world supervisor (rest_for_one, 3 restarts in 10 s)
////  ├─ creature registry ...
////  ├─ unit registry: the `pg` scope, a gen_server           permanent, 1 s to stop   this module
////  ├─ Maps ...
////  ├─ creature supervisor ...
////  ├─ unit supervisor ...
////  └─ map supervisor ...
////
//// a unit's shell           scope                          a finder
////   as it starts, before
////   its rule's first step ─▶ joins Unit(address)
////                          find(address)               ◀───── the group's one member
////                          tell(address, mail)         ─────▶ {woken, TellCall(mail)} to it
////                          tell_stamped(address, mail, stamp) ─▶ {woken, TellStamped(mail, stamp)}
//// ```
////
//// - **Join before the first step** (genesis_prime/platform/service/shell `FoundAt`): a unit is found
////   before anything it sends reaches another process, so the map's sends that follow its
////   `StartUnit` find it (register-before-publish).
//// - **An address is one unit in one stay**: the map issues a new address for each join, so a
////   message for a unit that ended names no process, and the registry never holds two members
////   of one group.
//// - **A unit ending**: the scope drops it from its group by itself, so a unit that crashes
////   leaves its group; a tell just after is dropped like any message to an ended process.
//// - **The scope restarting**: the restarted scope has no members. It is before Maps under
////   `rest_for_one`, so the maps and the units end with it and every host takes the end of
////   its watch on its unit.

import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/group_registry.{type Scope}
import genesis_prime/platform/service/service.{type Call, TellCall, TellStamped}
import genesis_prime/platform/step/step.{type Now, Unit}
import genesis_prime/unit/mail.{type Mail, type Outgoing}
import gleam/erlang/process.{type Pid}
import gleam/otp/supervision.{type ChildSpecification}

/// What a unit's shell takes through the scope: the calls a service takes.
pub type Delivered =
  Call(Mail, Outgoing)

/// The scope units are found in: made once, with `new`, and given to the tree and to the shells
/// that look in it.
pub opaque type UnitRegistry {
  UnitRegistry(scope: Scope(Delivered))
}

/// A new registry, with a scope name no other registry has.
pub fn new() -> UnitRegistry {
  UnitRegistry(scope: group_registry.new("units"))
}

/// The scope as a permanent child of a supervisor.
pub fn supervised(registry registry: UnitRegistry) -> ChildSpecification(Nil) {
  group_registry.supervised(registry.scope)
}

/// The scope, for the shell that takes what is told to a unit.
pub fn scope(registry registry: UnitRegistry) -> Scope(Delivered) {
  registry.scope
}

/// The process of the unit at `address`, or `Error(Nil)` when none is a member.
pub fn find(
  registry registry: UnitRegistry,
  address address: UnitAddress,
) -> Result(Pid, Nil) {
  group_registry.find(registry.scope, Unit(address))
}

/// Tells the unit the mail, which its shell takes as a `Told` input at the time its own clock
/// gives; `Error(Nil)` when no process is a member, and nothing is sent. For a map's notice
/// and a viewer's move.
pub fn tell(
  registry registry: UnitRegistry,
  address address: UnitAddress,
  mail mail: Mail,
) -> Result(Nil, Nil) {
  group_registry.deliver_one(
    registry.scope,
    Unit(address),
    TellCall(message: mail),
  )
}

/// Tells the unit the mail from its player's host, stamped with the time of the host's input
/// (`TellStamped`); `Error(Nil)` when no process is a member.
pub fn tell_stamped(
  registry registry: UnitRegistry,
  address address: UnitAddress,
  mail mail: Mail,
  stamp stamp: Now,
) -> Result(Nil, Nil) {
  group_registry.deliver_one(
    registry.scope,
    Unit(address),
    TellStamped(message: mail, stamp:),
  )
}
