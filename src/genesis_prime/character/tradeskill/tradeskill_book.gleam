//// The tradeskills a character knows, and what a fixed tradeskill reward needs of them.
////
//// - The book is the list of `store.HeldTradeskill` the character's state carries: one entry
////   for each tradeskill id, with its experience and whether it is active.
//// - The client keeps an entry for every id its list message holds, before any table lookup
////   (`0x1405e4cd0`), and stores the entry's active word as `& 1`. So the book keeps an id no
////   table names, and an entry with no experience still counts.
//// - A fixed Quest2Reward row of type 4 names a TradeskillTier row in `objectId`. At a turn-in the
////   client refuses the row when its list holds no active entry of the tradeskill that tier row
////   names (`0x140557000`), and goes on when the tier row is missing.
//// - A learn follows the client's trainer window (`TradeskillTrainer.lua`): at most two active
////   tradeskills (`knMaxTradeskills = 2`, lines 64 to 87 count the active entries that are not
////   hobbies), Learn offered only below the most, Swap only at the most, an active entry shown as
////   known. The Tradeskill row's flags say which tradeskills a trainer can teach: the bits 1
////   (hobby) and 16 (learned at once) mark the ones no trainer teaches.
//// - The tier of an entry is the number of leading TradeskillTier rows whose requiredXp is at
////   most its experience, with no cap, for an entry whose active word is not 0 (`0x1405e52f0`,
////   `0x1405e4cd0`, `0x14049f0f0`); an inactive entry, or an id with no tier row, measures 0.
//// - **The login list** (0x856) is sent at a play: every book entry, then the learned recipe ids
////   the client does not learn for itself. At each record the client adds every recipe of the
////   record's tradeskill with flags bit 0 and a tier at most the tier it measures from the
////   experience alone, with no test for a duplicate (`0x1405e4cd0`), so the list leaves those
////   out, and the ids no row names.
//// - A server choice, led by the tier table's `relearnCost` (nonzero in 43 of its 56 rows, so the
////   client prices a relearn) but settled by no client code or table: a swap keeps the dropped
////   entry's experience, and a relearn of it gives that experience back.
//// - Marked guesses, none of them read in the client's code or tables: a swap tells the dropped
////   entry first and the learned one second (the client handles each 0x0860 alone, so either order
////   ends in the same list); a swap costs no fee and waits no time; and a book that holds no entry
////   and no id to list sends no 0x856 (no UI script listens for the event it raises).

import genesis_prime/character/quest/quest_reward_kind
import genesis_prime/character/tradeskill/discovery
import genesis_prime/character/tradeskill/schematic_book
import genesis_prime/data/gap
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/discovered_schematic.{
  type DiscoveredSchematic, DiscoveredSchematic,
}
import genesis_prime/data/message/float32
import genesis_prime/data/message/profession_entry.{
  type ProfessionEntry, ProfessionEntry,
}
import genesis_prime/data/message/professions_list.{ProfessionsList}
import genesis_prime/data/message/tradeskill_update.{TradeskillUpdate}
import genesis_prime/data/table/id.{
  type TradeskillId, TradeskillId, TradeskillSchematic2Id, TradeskillTierId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2_reward.{type Quest2Reward}
import genesis_prime/data/table/tradeskill
import genesis_prime/data/table/tradeskill_schematic2
import genesis_prime/data/table/tradeskill_tier
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}
import gleam/string

/// What a character's profession records say of its talents, by tradeskill id: the talent
/// points it has and the TradeskillBonus id picked in each tier index. A tradeskill that is not
/// named has no points and no pick. `talents.of` makes it from the character's state.
pub type Talents {
  Talents(points: Dict(Int, Int), picks: Dict(Int, Dict(Int, Int)))
}

/// What a learn of one tradeskill comes to.
pub type Learn {
  /// The book takes the tradeskill: `book` is the book after the learn, and `changes` the entries
  /// the store is asked to save and the client is told, in the order of the frames (a swap: the
  /// replaced entry off first, then the learned one on).
  Learned(book: List(store.HeldTradeskill), changes: List(store.HeldTradeskill))
  /// The book holds the tradeskill as an active entry: nothing changes and the client is told
  /// nothing, since the client sends no learn for an entry it shows active.
  AlreadyActive
  /// The learn is none the client's window offers, so it is not taken.
  Refused(reason: Refusal)
}

/// Why a learn is not taken.
pub type Refusal {
  /// The Tradeskill table has no row for the id.
  NoTradeskillRow
  /// The row is a hobby or an auto-learn tradeskill, which no trainer teaches.
  NotTrainable
  /// The character holds the most tradeskills at once and named none to drop.
  AtMax
  /// A drop was named below the most: the window sends a swap only at the most.
  SwapBelowMax
  /// The tradeskill named to drop is not an active entry of the book.
  ReplacedNotActive
  /// The tradeskill named to drop is one no trainer teaches, so the window never offers it.
  ReplacedNotTrainable
  /// The tradeskill named to drop is the one to learn.
  CannotReplaceItself
}

/// How a refused learn is logged: the key the first of a reason warns under (the rest of it are
/// debug lines) and the text that goes after "is refused: ".
pub type RefusalWords {
  RefusalWords(key: String, text: String)
}

/// The words a refusal is logged with, one key and one text for each reason.
pub fn refusal_words(reason reason: Refusal) -> RefusalWords {
  case reason {
    NoTradeskillRow ->
      RefusalWords(
        key: "tradeskill learn: no row",
        text: "the Tradeskill table has no row for it",
      )
    NotTrainable ->
      RefusalWords(
        key: "tradeskill learn: not trainable",
        text: "no trainer teaches it: it is a hobby or is learned at once",
      )
    AtMax ->
      RefusalWords(
        key: "tradeskill learn: at most",
        text: "the character holds the most tradeskills and named none to drop",
      )
    SwapBelowMax ->
      RefusalWords(
        key: "tradeskill learn: swap below most",
        text: "the character holds fewer than the most tradeskills, so the window offers no swap",
      )
    ReplacedNotActive ->
      RefusalWords(
        key: "tradeskill learn: replaced not active",
        text: "the tradeskill named to drop is not an active entry of the character",
      )
    ReplacedNotTrainable ->
      RefusalWords(
        key: "tradeskill learn: replaced not trainable",
        text: "the tradeskill named to drop is one no trainer teaches",
      )
    CannotReplaceItself ->
      RefusalWords(
        key: "tradeskill learn: replaces itself",
        text: "the tradeskill named to drop is the one to learn",
      )
  }
}

/// The save of the entries `changes` in a line, by their tradeskill ids in the order of the
/// changes.
pub fn save_named(changes changes: List(store.HeldTradeskill)) -> String {
  "the save of the tradeskills "
  <> string.join(
    list.map(changes, fn(entry) { int.to_string(entry.tradeskill_id) }),
    ", ",
  )
}

/// How many tradeskills a character holds at once: `knMaxTradeskills` of the trainer window,
/// which counts as `trainable_count` does.
const most_tradeskills = 2

/// The Tradeskill row's flags bit of a hobby (Cooking, Fishing, Farmer) and the bit of a
/// tradeskill learned at once (Runecrafting): the tradeskills no trainer teaches.
const never_taught_flags = 17

/// What a learn of `tradeskill_id` comes to for a character whose book is `book`, naming
/// `replaced` to drop (none for no drop). The order follows the window: the row, whether a
/// trainer teaches it, whether the book already holds it, then the drop and the count.
pub fn learn(
  book book: List(store.HeldTradeskill),
  tables tables: table_store.Tables,
  tradeskill_id tradeskill_id: TradeskillId,
  replaced replaced: Option(TradeskillId),
) -> Learn {
  case taught(tables:, tradeskill_id: tradeskill_id.value) {
    Error(refusal) -> Refused(reason: refusal)
    Ok(Nil) ->
      case holds(book:, tradeskill_id: tradeskill_id.value) {
        True -> AlreadyActive
        False -> learn_below_or_swap(book:, tables:, tradeskill_id:, replaced:)
      }
  }
}

/// Whether a trainer teaches the tradeskill: its Tradeskill row has neither of the flags that
/// mark a tradeskill no trainer teaches.
fn taught(
  tables tables: table_store.Tables,
  tradeskill_id tradeskill_id: Int,
) -> Result(Nil, Refusal) {
  case tradeskill.get(tables:, id: TradeskillId(tradeskill_id)) {
    Error(Nil) -> Error(NoTradeskillRow)
    Ok(row) ->
      case trainable(row:) {
        True -> Ok(Nil)
        False -> Error(NotTrainable)
      }
  }
}

/// The Tradeskill row's flags bit of a hobby.
const hobby_flag = 1

/// Whether the tradeskill is a hobby (Cooking, Fishing, Farmer).
pub fn hobby(row row: tradeskill.Tradeskill) -> Bool {
  int.bitwise_and(row.flags, hobby_flag) != 0
}

/// Whether the row has neither of the flags that mark a tradeskill no trainer teaches: the
/// client's list of a trainer's tradeskills skips both (`0x14065efc0`).
pub fn trainable(row row: tradeskill.Tradeskill) -> Bool {
  int.bitwise_and(row.flags, never_taught_flags) == 0
}

/// How many tradeskills of those a trainer teaches the character holds: the book's active
/// entries whose Tradeskill row is `trainable`, so a dropped entry, a hobby, an auto-learn one
/// and an id with no row are not counted.
pub fn trainable_count(
  book book: List(store.HeldTradeskill),
  tables tables: table_store.Tables,
) -> Int {
  list.count(book, fn(entry) {
    entry.active
    && result.is_ok(taught(tables:, tradeskill_id: entry.tradeskill_id))
  })
}

fn learn_below_or_swap(
  book book: List(store.HeldTradeskill),
  tables tables: table_store.Tables,
  tradeskill_id tradeskill_id: TradeskillId,
  replaced replaced: Option(TradeskillId),
) -> Learn {
  let counted = trainable_count(book:, tables:)
  let learned = learned_entry(book:, tradeskill_id: tradeskill_id.value)
  case replaced, counted >= most_tradeskills {
    None, False ->
      Learned(book: applied(book:, changes: [learned]), changes: [learned])
    None, True -> Refused(reason: AtMax)
    Some(_), False -> Refused(reason: SwapBelowMax)
    Some(replaced), True ->
      case dropped_entry(book:, tables:, tradeskill_id:, replaced:) {
        Error(refusal) -> Refused(reason: refusal)
        Ok(dropped) ->
          Learned(book: applied(book:, changes: [dropped, learned]), changes: [
            dropped,
            learned,
          ])
      }
  }
}

/// The entry a learn writes: active, with the experience a dropped entry of it kept, or none.
fn learned_entry(
  book book: List(store.HeldTradeskill),
  tradeskill_id tradeskill_id: Int,
) -> store.HeldTradeskill {
  let kept =
    list.find(book, fn(entry) { entry.tradeskill_id == tradeskill_id })
    |> result.map(fn(entry) { entry.experience })
    |> result.unwrap(0)
  store.HeldTradeskill(tradeskill_id:, experience: kept, active: True)
}

/// The entry a swap drops: the one named, inactive, with the experience it keeps, or why the
/// window never sends the name.
fn dropped_entry(
  book book: List(store.HeldTradeskill),
  tables tables: table_store.Tables,
  tradeskill_id tradeskill_id: TradeskillId,
  replaced replaced: TradeskillId,
) -> Result(store.HeldTradeskill, Refusal) {
  use <- bool.guard(
    when: replaced == tradeskill_id,
    return: Error(CannotReplaceItself),
  )
  case
    list.find(book, fn(entry) {
      entry.tradeskill_id == replaced.value && entry.active
    })
  {
    Error(Nil) -> Error(ReplacedNotActive)
    Ok(entry) ->
      case taught(tables:, tradeskill_id: replaced.value) {
        Error(_) -> Error(ReplacedNotTrainable)
        Ok(Nil) -> Ok(store.HeldTradeskill(..entry, active: False))
      }
  }
}

/// The book after the entries `changes` are written, each in place of the entry of its tradeskill
/// and the whole in the order of the tradeskill ids as a load gives it.
pub fn applied(
  book book: List(store.HeldTradeskill),
  changes changes: List(store.HeldTradeskill),
) -> List(store.HeldTradeskill) {
  list.fold(changes, book, fn(book, entry) {
    [
      entry,
      ..list.filter(book, fn(held) { held.tradeskill_id != entry.tradeskill_id })
    ]
  })
  |> list.sort(fn(a, b) { int.compare(a.tradeskill_id, b.tradeskill_id) })
}

/// The tier the client measures for each active entry of the book, by tradeskill id: the
/// number of leading TradeskillTier rows of the tradeskill whose requiredXp is at most the
/// entry's experience, so 0 for an id with no tier row. An entry that is not active is not in
/// it (the client reads a tradeskill with no active entry as 0).
pub fn tiers(
  book book: List(store.HeldTradeskill),
  tables tables: table_store.Tables,
) -> Dict(Int, Int) {
  measured_by_tradeskill(
    book: list.filter(book, fn(entry) { entry.active }),
    tables:,
  )
}

/// The tier the client measures for an entry from its experience alone, active or not: the
/// number of leading TradeskillTier rows of its tradeskill whose requiredXp is at most the
/// experience (`0x1405e4cd0`).
fn measured(
  entry entry: store.HeldTradeskill,
  rows rows: List(tradeskill_tier.TradeskillTier),
) -> Int {
  list.filter(rows, fn(row) { row.trade_skill_id == entry.tradeskill_id })
  |> list.take_while(fn(row) { row.required_xp <= entry.experience })
  |> list.length
}

/// The tier the client measures for every entry of the book, active or not, by tradeskill id
/// (`0x1405e4cd0` measures each record from its experience alone).
fn measured_by_tradeskill(
  book book: List(store.HeldTradeskill),
  tables tables: table_store.Tables,
) -> Dict(Int, Int) {
  let rows = tradeskill_tier.all(tables)
  list.map(book, fn(entry) { #(entry.tradeskill_id, measured(entry:, rows:)) })
  |> dict.from_list
}

/// The TradeskillSchematic2 ids the client learns for itself for a character whose book is `book`:
/// at the login and at each 0x0860 (`schematic_book.learned_by_the_client`), derived from the
/// book and never stored.
pub fn auto_recipes(
  book book: List(store.HeldTradeskill),
  tables tables: table_store.Tables,
) -> Set(Int) {
  schematic_book.learned_by_the_client(
    tables:,
    measured: measured_by_tradeskill(book:, tables:),
  )
}

/// The active word of an entry's record: 1 for an active entry, 0 for a dropped one.
fn active_word(entry entry: store.HeldTradeskill) -> Int {
  case entry.active {
    True -> 1
    False -> 0
  }
}

/// The record 0x0856 and 0x0860 both carry for an entry (`opcode.0x860`): its experience and
/// whether it is active, its talent points and the bonus picked at each of the ten tier indexes,
/// 0 for none. The client replaces the points and picks at each record. The property proficiency
/// mask stays 0: the server grants no tradeskill proficiency.
fn profession_record(
  entry entry: store.HeldTradeskill,
  talents talents: Talents,
) -> ProfessionEntry {
  let picks =
    result.unwrap(dict.get(talents.picks, entry.tradeskill_id), dict.new())
  ProfessionEntry(
    tradeskill_id: entry.tradeskill_id,
    experience: entry.experience,
    active: active_word(entry:),
    property_proficiency_mask: 0,
    talent_points: result.unwrap(
      dict.get(talents.points, entry.tradeskill_id),
      0,
    ),
    talent_bonus_ids: int.range(
      from: 9,
      to: -1,
      with: <<>>,
      run: fn(rest, index) {
        let bonus_id = result.unwrap(dict.get(picks, index), 0)
        <<bonus_id:little-size(32), rest:bits>>
      },
    ),
  )
}

/// 0x0860 for an entry.
pub fn frame(
  entry entry: store.HeldTradeskill,
  talents talents: Talents,
) -> Frame {
  Frame(
    message_id: tradeskill_update.message_id,
    body: bit_stream.must(
      TradeskillUpdate(entry: profession_record(entry:, talents:)),
      tradeskill_update.encode,
    ),
  )
}

/// The client's login list (0x0856) for a character that holds `book` and has learned the
/// TradeskillSchematic2 ids `learned`, or no frame when the book holds no entry and no id is
/// listed (a marked guess: the client's list is empty by default).
///
/// The client adds for itself, at each record, every recipe of the record's tradeskill with
/// flags bit 0 and a tier at most the tier it measures from the experience, with no test for a
/// duplicate (`0x1405e4cd0.auto_learn`), so the list names only the other learned recipes, lowest
/// id first, and none the table has no row for. The bit array holds a zero word for every 32
/// listed ids. The discovered list holds each listed hidden variant with the centre of its
/// circle, without which the client draws it at its row's vectors (`opcode.0x85f.floats`).
pub fn login_list(
  book book: List(store.HeldTradeskill),
  learned learned: Set(Int),
  tables tables: table_store.Tables,
  places places: discovery.Places,
  talents talents: Talents,
) -> List(Frame) {
  let learned_by_itself = auto_recipes(book:, tables:)
  let listed =
    set.to_list(learned)
    |> list.sort(int.compare)
    |> list.filter(fn(schematic_id) {
      tradeskill_schematic2.get(
        tables:,
        id: TradeskillSchematic2Id(schematic_id),
      )
      |> result.is_ok
      && !set.contains(learned_by_itself, schematic_id)
    })
  use <- bool.guard(when: book == [] && listed == [], return: [])
  [
    Frame(
      message_id: professions_list.message_id,
      body: bit_stream.must(
        ProfessionsList(
          professions: list.map(book, fn(entry) {
            profession_record(entry:, talents:)
          }),
          learned_schematic2_ids: listed,
          discovered: discovered(listed:, tables:, places:),
          flag_words: list.repeat(0, { list.length(listed) + 31 } / 32),
          relearn_seconds: 0,
        ),
        professions_list.encode,
      ),
    ),
  ]
}

/// 0x856's discovered entries: the hidden variants among the listed recipes.
fn discovered(
  listed listed: List(Int),
  tables tables: table_store.Tables,
  places places: discovery.Places,
) -> List(DiscoveredSchematic) {
  list.filter_map(listed, fn(schematic_id) {
    use row <- result.try(tradeskill_schematic2.get(
      tables:,
      id: TradeskillSchematic2Id(schematic_id),
    ))
    use <- bool.guard(!discovery.is_hidden(variant: row), Error(Nil))
    let #(x, y) = discovery.floats(places:, schematic: row)
    Ok(DiscoveredSchematic(
      tradeskill_schematic2_id: schematic_id,
      centre_x: float32.to_bits(x),
      centre_y: float32.to_bits(y),
    ))
  })
}

/// Whether the book holds the tradeskill as an active entry.
pub fn holds(
  book book: List(store.HeldTradeskill),
  tradeskill_id tradeskill_id: Int,
) -> Bool {
  list.any(book, fn(entry) {
    entry.tradeskill_id == tradeskill_id && entry.active
  })
}

/// The tradeskill a Quest2Reward row needs the character to hold, or an error when the row needs none.
pub fn needed_by(
  tables tables: table_store.Tables,
  reward reward: Quest2Reward,
) -> Result(Int, Nil) {
  use <- bool.guard(
    when: quest_reward_kind.of_row(reward)
      != quest_reward_kind.TradeskillExperience,
    return: Error(Nil),
  )
  tradeskill_tier.get(tables:, id: TradeskillTierId(reward.object_id))
  |> result.map(fn(tier) { tier.trade_skill_id })
}

/// What the tradeskill book does not do yet, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Tradeskills",
      missing: "when a character gets Cooking: no client code or table read names it, so every character holds it from level 1 (`store/hobby`), bezgelor's rule and a marked guess; the Farming at level 10 of the same rule is not given",
    ),
    gap.Entry(
      area: "Tradeskills",
      missing: "a code path that raises a tradeskill entry's experience other than a quest turn-in's fixed tradeskill experience reward: a first learn writes 0 experience (tier 1)",
    ),
    gap.Entry(
      area: "Tradeskills",
      missing: "the trainer's reach at a learn: the server judges a learn (0x0857) by the window the character holds, which it opened in reach, and not by the distance to the trainer at the learn, as the client's sender names no unit",
    ),
    gap.Entry(
      area: "Tradeskills",
      missing: "the cost of a swap: the server charges no fee and sets no wait for a swap, a marked guess",
    ),
    gap.Entry(
      area: "Tradeskills",
      missing: "the experience a swapped-out tradeskill keeps: a swap keeps the dropped entry's experience and a relearn gives it back, a server choice led by the tier table's relearnCost (nonzero in 43 of its 56 rows) and settled by no client code or table",
    ),
    gap.Entry(
      area: "Tradeskills",
      missing: "the tier of a tradeskill whose TradeskillTier rows have tier numbers that are not 1, 2, 3 and on (Fishing: 1 and 7): the client fills its tier map by the tier column (0x1405bcf90) and the server counts the leading rows, so the two can differ",
    ),
    gap.Entry(
      area: "Tradeskills",
      missing: "the turn-in refusal's need of a row in the client's Tradeskill table: the refusal reads the active entry alone, so a tier row whose tradeskill has no Tradeskill row is not told apart from one with a row",
    ),
    gap.Entry(
      area: "Tradeskills",
      missing: "a chosen quest reward of type 4 or 5: the client never refuses it, and the server leaves it out with a warning",
    ),
    gap.Entry(
      area: "Tradeskills",
      missing: "what a quest's type 5 reward does in the client beyond showing the tradeskill's name (`0x140665c80`): the server learns it as a trainer's window does, naming none to drop, and leaves it out with a logged line when the character holds the most tradeskills, a marked guess",
    ),
    gap.Entry(
      area: "Tradeskills",
      missing: "a cap on a tradeskill entry's experience: no client code or table states one, so the server adds a quest's experience with none; the store's check stops at 4294967295 and a turn-in past it is refused whole by the store",
    ),
  ]
}
