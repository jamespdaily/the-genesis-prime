//// The charges a player holds of each ability that uses them: how many it holds, when
//// one comes back, and what the client is told.
////
//// The client never spends or gives back a charge itself: it writes the number held only
//// from message 0x914 and from the fill to the most when an ability enters its book
//// (`SetAbilityCharges` 0x1405a6c90, `AddAbilityBookEntry` 0x1403ba550). Its press check
//// (`CastAbilityBagSpell` 0x14039a040) refuses with 182 an ability that uses charges and
//// holds none. So the server keeps the count, spends one at a cast, gives charges back
//// at the steps, and tells the client the number held each time it changes, at each world
//// entry for each charged ability of the book and after a change of tier, since the
//// client's own number (the most of the tier-1 row at the book's fill) can differ.
////
//// Guesses (no client code or table settles them): a cast spends one charge at its
//// accept, and a cast interrupted later keeps the charge spent; a map change carries the
//// numbers held, and each ability below its most starts a full recharge step again; a relog
//// starts every ability at its most, since the number held is not saved; a step lasts the
//// row's `abilityRechargeTime` and gives its `abilityRechargeCount`, capped at the most; a
//// spend while a step runs does not restart it; a row whose recharge count or time is 0
//// never recharges.

import genesis_prime/data/table/id.{type Spell4BaseId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/spell4.{type Spell4}
import genesis_prime/shared/spell/spell_tier
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/option.{type Option, None, Some}
import gleam/result

/// The charge data of one Spell4 row: the most the player holds, the time of one
/// recharge step and the charges a step gives back.
pub type Charges {
  Charges(most: Int, recharge_ms: Int, recharge_count: Int)
}

/// What the connection does for the rule, in order.
pub type Effect {
  /// Tell the client the charges held of the base (message 0x914).
  Tell(base: Spell4BaseId, held: Int)
  /// Start a recharge step of the base that ends after this long.
  StartStep(base: Spell4BaseId, after_ms: Int)
  /// Cancel the running recharge step of the base.
  CancelStep(base: Spell4BaseId)
}

/// The charges held of each ability, by Spell4Base id, and whether a step runs.
pub opaque type Book {
  Book(entries: Dict(Int, Entry))
}

type Entry {
  Entry(held: Int, running: Bool)
}

/// The charge data of a Spell4 row, none when the row has none. The client's loader
/// (`RegisterSpellCharges` 0x1405693b0) registers a row whose charge count, recharge
/// time or recharge count is not 0; a row whose count is 0 loads with a most of 0, which
/// uses no charges.
pub fn of_row(row row: Spell4) -> Option(Charges) {
  case
    row.ability_charge_count,
    row.ability_recharge_time,
    row.ability_recharge_count
  {
    0, 0, 0 -> None
    most, recharge_ms, recharge_count ->
      Some(Charges(most:, recharge_ms:, recharge_count:))
  }
}

/// The charge data of the base at the tier the player holds it at: the row that is the
/// tier (`spell_tier.spell4_id`), which is the row the client reads (`GetSpellIdForTier`
/// 0x1403bad30 for the book's tier, then `AbilityUsesCharges` 0x1405a7020). None for a row
/// with none and for a base or tier with no row.
pub fn at_tier(
  tables tables: table_store.Tables,
  base base: Spell4BaseId,
  tier tier: Int,
) -> Option(Charges) {
  spell_tier.spell4_id(tiers: spell_tier.tiers(tables), base:, tier:)
  |> result.try(spell4.get(tables:, id: _))
  |> option.from_result
  |> option.then(of_row)
}

/// A player who has just entered: every ability holds its most.
pub fn new() -> Book {
  Book(entries: dict.new())
}

/// The book a map change leaves for the next stay: the numbers held, with no step running,
/// since the next stay's timers start empty (`resume` starts them again).
pub fn settled(book book: Book) -> Book {
  Book(
    entries: dict.map_values(book.entries, fn(_, entry) {
      Entry(..entry, running: False)
    }),
  )
}

/// The number held of the base is told, and a recharge step starts when none runs and the
/// ability is below its most: what the client needs at an entry and after a tier change,
/// when its own number can differ from the server's. The number kept is the one told, never
/// above the row's most, so a later tier with a higher most does not give back charges the
/// client never held.
pub fn resume(
  book book: Book,
  base base: Spell4BaseId,
  charges charges: Charges,
) -> #(Book, List(Effect)) {
  let now = held(book:, base:, charges:)
  let entry = entry_of(book:, base:, charges:)
  told(book:, base:, charges:, held: now, running: entry.running)
}

/// A recharge step of the base ends for a base whose row at the held tier has no charge
/// data: none runs on.
pub fn step_dropped(book book: Book, base base: Spell4BaseId) -> Book {
  case dict.get(book.entries, base.value) {
    Ok(entry) -> put(book:, base:, entry: Entry(..entry, running: False))
    Error(Nil) -> book
  }
}

/// The charges held of the base under this row's data: the most for a base not met
/// yet, and never more than the most, which a change of tier can lower.
pub fn held(
  book book: Book,
  base base: Spell4BaseId,
  charges charges: Charges,
) -> Int {
  int.min(entry_of(book:, base:, charges:).held, charges.most)
}

/// Whether a press of the ability may go on: it uses no charges, or holds one.
pub fn pressable(
  book book: Book,
  base base: Spell4BaseId,
  charges charges: Option(Charges),
) -> Bool {
  case charges {
    None -> True
    Some(Charges(most: 0, ..)) -> True
    Some(charges) -> held(book:, base:, charges:) > 0
  }
}

/// A cast spends one charge, a guess that its accept is the moment (a cast interrupted later
/// keeps the charge spent): the new number is told, and a recharge step starts when none
/// runs and the ability is below its most. A spend at none held changes nothing.
pub fn spend(
  book book: Book,
  base base: Spell4BaseId,
  charges charges: Charges,
) -> #(Book, List(Effect)) {
  let now = held(book:, base:, charges:)
  case now > 0 {
    False -> #(book, [])
    True -> {
      let entry = entry_of(book:, base:, charges:)
      told(book:, base:, charges:, held: now - 1, running: entry.running)
    }
  }
}

/// A ModifyAbilityCharges give adds `count` charges to the base, up to the most, and the
/// number held is told. A rise cancels the running recharge step and starts a full new one
/// while the ability is below its most, as the client's only writer of the count does
/// (`SetAbilityCharges` 0x1405a6c90). A give that adds nothing (at the most, or a count
/// below 1) changes and tells nothing, a guess: the client has no rule for a give that
/// changes no number.
pub fn give(
  book book: Book,
  base base: Spell4BaseId,
  charges charges: Charges,
  count count: Int,
) -> #(Book, List(Effect)) {
  let now = held(book:, base:, charges:)
  let total = int.min(now + count, charges.most)
  use <- bool.guard(when: total <= now, return: #(book, []))
  let entry = entry_of(book:, base:, charges:)
  let #(book, effects) =
    told(book:, base:, charges:, held: total, running: False)
  case entry.running {
    True -> #(book, [CancelStep(base:), ..effects])
    False -> #(book, effects)
  }
}

/// A recharge step of the base ends: it gives the row's recharge count back, up to the
/// most, the total is told, and the next step starts while the ability is below its most.
/// A base with no step running has none to end.
pub fn step_ended(
  book book: Book,
  base base: Spell4BaseId,
  charges charges: Charges,
) -> #(Book, List(Effect)) {
  case dict.get(book.entries, base.value) {
    Ok(Entry(running: True, ..) as entry) -> {
      let total = int.min(entry.held + charges.recharge_count, charges.most)
      told(book:, base:, charges:, held: total, running: False)
    }
    Ok(Entry(running: False, ..)) | Error(Nil) -> #(book, [])
  }
}

/// The number held of the base is set and told, and a recharge step starts when none
/// runs, the row's steps give a charge back and the ability is below its most.
fn told(
  book book: Book,
  base base: Spell4BaseId,
  charges charges: Charges,
  held held: Int,
  running running: Bool,
) -> #(Book, List(Effect)) {
  let starts = !running && steps(charges:) && held < charges.most
  let effects = case starts {
    True -> [
      Tell(base:, held:),
      StartStep(base:, after_ms: charges.recharge_ms),
    ]
    False -> [Tell(base:, held:)]
  }
  #(put(book:, base:, entry: Entry(held:, running: running || starts)), effects)
}

/// Whether a step of this row can give a charge back at all.
fn steps(charges charges: Charges) -> Bool {
  charges.recharge_ms > 0 && charges.recharge_count > 0
}

fn entry_of(
  book book: Book,
  base base: Spell4BaseId,
  charges charges: Charges,
) -> Entry {
  case dict.get(book.entries, base.value) {
    Ok(entry) -> entry
    Error(Nil) -> Entry(held: charges.most, running: False)
  }
}

fn put(book book: Book, base base: Spell4BaseId, entry entry: Entry) -> Book {
  Book(entries: dict.insert(book.entries, base.value, entry))
}
