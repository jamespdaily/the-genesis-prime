//// The casts of every caster that hold a lasting effect on one creature, and the stack group's
//// verdict on each new one. A creature holds one ledger and applies it in the step of the
//// strike that carries the cast (`strike_tell.StackTell`); the rule is pure and holds no process.
////
//// ```
//// Strike(.., stack: Some(tell)) ─▶ creature ─▶ lodge(ledger, caster, tell, now_ms)
////                                    Lodging(answer: Lodged, pushed)  ─▶ Answered(Landed{stack: Lodged})
////                                                                        Relay(each pushed caster, Pushed) after it
////                                    Lodging(answer: Declined(148 or 149)) ─▶ Answered(Landed{stack: Declined})
//// CastViewEnds(c, cast_id) ─▶ view_ended      CasterGone(c) ─▶ caster_gone
//// a go that lists the cast's lodged creature with no node of the cast ─▶ the caster tells CastViewEnds(cast_id) ─▶ view_ended
//// ```
////
//// - **The verdict** is `lasting.stack_verdict` over the entries still counted: a type 0 group is
////   one set for all casters, any other stack is counted per caster (the server's rule,
////   `Spell4StackGroup.server_rule`; the client reads a group at load and in tooltips only).
//// - **An entry** is counted until its end time and not after: an end time that has passed
////   drops it when the next verdict is made, with no timer. An `UntilRemoved` entry is counted
////   until its caster's `view_ended` or `caster_gone`.
//// - **A cast is lodged once**: the same cast id of the same caster told again (a later go of
////   one cast) takes the later end time, keeps its start and changes no verdict, and answers
////   `Lodged`: the client re-times the node from the later go (`opcode.0x7f4.instance_count`),
////   so the entry's old end must not lapse while the node lives.
//// - **A caster that leaves** drops every entry of its own except one that outlives it (Spell4
////   propertyFlags 0x100, `cast.target_node_end`) with an end time, which stays to that time.
////   A caster that dies keeps its casts (`cast.target_node_end`): only its leave drops them.
//// - **A replaced cast** is named for its caster in `Lodging.pushed`; its entry is already
////   gone from the ledger when the creature tells the caster, and the creature ends that
////   caster's states of the cast itself, whether or not the caster made the node.
//// - **A cast whose node is never made** (the round timed out and the creature left out, the
////   cast ended before its go, or the node row's gate failed) is dropped by the caster's
////   `CastViewEnds`, which the caster's cast rule tells at the go only for a creature it lodged
////   (or may have lodged, when the round timed out) and holds no node of the cast on, in that
////   life. A cast that holds a node there from an earlier go tells nothing: the entry stands
////   for that node, which ends it by its own `CastViewEnds`. The creature takes the end with or
////   without a view, so an `UntilRemoved` entry never outlives the round that made it.
////
//// What a failure does to the ledger:
////
//// | Step | Killed there | Twice at once | Timed out |
//// |---|---|---|---|
//// | a strike lodges | the creature crashes: the map starts a new unit with an empty ledger; the caster's round drops the creature at its deadline | two casters' strikes are handled in arrival order and the verdicts follow that order | the round's deadline is 1000 ms (`strike_tell.deadline_ms`): the caster leaves the creature out of the go and, holding no node of the cast on it, tells `CastViewEnds`, which drops the entry; with an earlier go's node it tells nothing and the entry stays for that node |
//// | a caster leaves | `CasterGone` drops its entries | n/a | n/a |
////
//// Guesses: a refused or deflected strike lodges nothing; a death keeps the ledger as it keeps the
//// views (a corpse keeps its nodes); a respawn is a new process as a new unit, with an empty ledger;
//// a cast lodged again takes the later end (the client's re-time); an equal priority replaces
//// (bezgelor's `auras.ex` `add_application` is the lead).

import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/shared/combat/strike_tell.{type StackAnswer, type StackTell}

/// The lasting casts of every caster on one creature, oldest first: each is the caster's unit
/// address, which a push-off is told to, with the cast as the caster told it. Made by `new`,
/// changed by `lodge`, `view_ended` and `caster_gone`.
pub opaque type Ledger {
  Ledger(entries: List(#(UnitAddress, StackTell)))
}

/// A caster whose casts a new cast replaced, with the ids of those casts.
pub type PushedCast {
  PushedCast(caster: UnitAddress, cast_ids: List(Int))
}

/// What `lodge` decided: the ledger after it, the answer for the new cast's caster, and the
/// casters whose casts it replaced (none for a cast that `Lands`, for a refused one and for one
/// lodged before).
pub type Lodging {
  Lodging(ledger: Ledger, answer: StackAnswer, pushed: List(PushedCast))
}

/// The ledger of a creature that holds no cast.
pub fn new() -> Ledger {
  Ledger(entries: [])
}

/// The verdict on a new cast of `caster` at `now_ms` and the ledger it leaves: entries past
/// their end time are dropped first; the cast is lodged (`Lands`), lodged with the casts of its
/// group it replaces dropped (`Refreshes`), or not lodged (`Refused`).
/// Calls `lasting.stack_verdict`; the cast of a caster already lodged under its cast id takes the
/// later end time and keeps its start, answers `Lodged` and pushes nothing.
pub fn lodge(
  ledger _ledger: Ledger,
  caster _caster: UnitAddress,
  stack _stack: StackTell,
  now_ms _now_ms: Int,
) -> Lodging {
  // Stub: the step that builds the ledger fills it.
  panic as "the creature's stack ledger is not built"
}

/// The ledger without the entry of `caster`'s cast `cast_id`: the cast holds no node on the creature,
/// because its node ended or its go never made one. It drops the entry whether or not the creature
/// holds a view of the cast. An end for a cast the caster has no entry for changes nothing.
pub fn view_ended(
  ledger _ledger: Ledger,
  caster _caster: UnitAddress,
  cast_id _cast_id: Int,
) -> Ledger {
  // Stub: the step that builds the ledger fills it.
  panic as "the creature's stack ledger is not built"
}

/// The ledger after `caster` left: its entries are dropped, except one that outlives its
/// caster and has an end time, which stays to that time.
pub fn caster_gone(
  ledger _ledger: Ledger,
  caster _caster: UnitAddress,
) -> Ledger {
  // Stub: the step that builds the ledger fills it.
  panic as "the creature's stack ledger is not built"
}
