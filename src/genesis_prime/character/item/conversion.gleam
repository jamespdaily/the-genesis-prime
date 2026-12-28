//// A resource conversion (0x00D7): what a ResourceConversion row takes and gives, and the one
//// save it asks for. The window it comes from is `interaction`'s; the character's rule asks the
//// store and tells the client.
////
//// ```
//// 0x00D7 ─▶ decide(request, the window's group, holdings) ─▶ Refusal
////                                                        └─▶ Converting ─▶ store.ConvertResource
////                                       StacksMade ─▶ applied(holdings) and frames
//// ```
////
//// Evidence:
//// - `0x1404ab150`, the client's own checks before it sends: the amount is rounded down to
////   whole turns of the row's sourceCount and, read as a signed 32-bit number, must be at
////   least 1; types 0 and 1 count the item in the bags alone, type 3 the account currency,
////   type 4 the character currency; every type needs the surcharge times the turns.
//// - `opcode.0xd7`: the item guid is that of the item sold to a turn-in vendor, else 0.
//// - `ResourceConversion.flags` bit 0: the row needs no creature (the Primal Matrix window).

import genesis_prime/character/account_currency.{type AccountCurrencies}
import genesis_prime/character/character_frame
import genesis_prime/character/guild/guild_perk_bonus
import genesis_prime/character/item/conversion_window
import genesis_prime/character/item/currency.{type Currencies}
import genesis_prime/character/item/inventory
import genesis_prime/character/item/supply_satchel
import genesis_prime/character/quest/quest_reward_sum
import genesis_prime/character/reputation_standing.{type Gain, type Standings}
import genesis_prime/character/tradeskill/craft
import genesis_prime/character/vendor/vendor_purchase
import genesis_prime/data/gap
import genesis_prime/data/kind/conversion_kind
import genesis_prime/data/message/resource_convert.{type ResourceConvert}
import genesis_prime/data/table/id.{type Item2Id, Item2Id, ResourceConversionId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/resource_conversion.{type ResourceConversion}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{type HeldItem}
import genesis_prime/shared/item/item_frame
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}

/// What a conversion takes.
pub type Source {
  BagItem(item2_id: Item2Id)
  AccountCurrency(account_currency_type_id: Int)
  CharacterCurrency(currency_type_id: Int)
}

/// What a conversion gives.
pub type Target {
  Item(item2_id: Item2Id)
  Reputation(faction2_id: Int)
  Currency(currency_type_id: Int)
}

/// The account currency a row takes besides its source, each turn.
pub type Surcharge {
  Surcharge(account_currency_type_id: Int, count: Int)
}

/// One turn of a conversion.
pub type Exchange {
  Exchange(
    source: Source,
    source_count: Int,
    target: Target,
    target_count: Int,
    surcharge: Option(Surcharge),
    needs_no_window: Bool,
  )
}

/// Why the server does not serve a row.
pub type Unserved {
  /// Type 2: the source is an item sold to a turn-in vendor.
  TurnInVendorOnly
  /// Type 0 whose target is its own source.
  IntoItself
  /// A sourceCount or targetCount under 1.
  CountUnread
  UnknownType(type_enum: Int)
}

/// What the character holds that a conversion reads and changes, the base faction its
/// reputation is measured from and the log keys met so far.
pub type Holdings {
  Holdings(
    items: List(HeldItem),
    materials: List(store.HeldMaterial),
    currencies: Currencies,
    account_currencies: AccountCurrencies,
    standings: Standings,
    base_faction: Int,
    logged: Set(String),
    /// What the character's guild raises of what a conversion gives.
    bonus: guild_perk_bonus.Bonus,
  )
}

/// A conversion that passes every check: what the store is asked to save and the reputation
/// gains the client is told of.
pub type Converting {
  Converting(
    taken: List(store.SoldStack),
    satchel: List(store.MaterialChange),
    placed: List(store.Placed),
    currencies: List(store.CurrencyChange),
    account_currencies: List(store.AccountCurrencySpend),
    reputations: List(store.ReputationChange),
    gains: List(Gain),
    logged: Set(String),
  )
}

/// Why nothing is converted.
pub type Refusal {
  ItemGuidSent(item_guid: Int)
  NoRow(conversion_id: Int)
  NotServed(conversion_id: Int, unserved: Unserved)
  NoWindow(conversion_id: Int)
  NotOffered(conversion_id: Int, group_id: Int)
  UnderOneTurn(conversion_id: Int, amount: Int)
  /// The whole turns take more than the client's signed number holds.
  OverTheMost(conversion_id: Int, amount: Int)
  ShortOfItems(conversion_id: Int, item2_id: Int, wanted: Int)
  ShortOfAccountCurrency(
    conversion_id: Int,
    account_currency_type_id: Int,
    wanted: Int,
    held: Int,
  )
  ShortOfCurrency(
    conversion_id: Int,
    currency_type_id: Int,
    wanted: Int,
    held: Int,
  )
  /// The target currency would pass its cap (a marked guess: refused whole).
  PastCap(conversion_id: Int, currency_type_id: Int)
  /// The bags cannot hold what is made; `item_guid` is the source's first stack, when the
  /// source is an item.
  NoRoom(conversion_id: Int, item_guid: Option(Int))
  /// The row names an item or a faction that has no row, or the player's own base faction.
  NothingToGive(conversion_id: Int)
}

/// The log line of a refusal.
pub fn describe(refusal refusal: Refusal) -> String {
  let conversion = fn(id) { "conversion " <> int.to_string(id) <> " refused: " }
  let short = fn(what, id, wanted, held) {
    what
    <> " "
    <> int.to_string(id)
    <> ": "
    <> int.to_string(wanted)
    <> " wanted, "
    <> int.to_string(held)
    <> " held"
  }
  case refusal {
    ItemGuidSent(item_guid:) ->
      "a conversion refused: it names the item "
      <> int.to_string(item_guid)
      <> ", which only a turn-in vendor's sale sends"
    NoRow(conversion_id:) -> conversion(conversion_id) <> "it has no row"
    NotServed(conversion_id:, unserved:) ->
      conversion(conversion_id)
      <> case unserved {
        TurnInVendorOnly -> "a turn-in vendor's sale"
        IntoItself -> "it makes its own source"
        CountUnread -> "a count under 1"
        UnknownType(type_enum:) -> "unknown type " <> int.to_string(type_enum)
      }
    NoWindow(conversion_id:) ->
      conversion(conversion_id) <> "no converter's window is held"
    NotOffered(conversion_id:, group_id:) ->
      conversion(conversion_id)
      <> "the window of group "
      <> int.to_string(group_id)
      <> " does not offer it"
    UnderOneTurn(conversion_id:, amount:) ->
      conversion(conversion_id) <> int.to_string(amount) <> " is under one turn"
    OverTheMost(conversion_id:, amount:) ->
      conversion(conversion_id)
      <> int.to_string(amount)
      <> " is more than the client sends"
    ShortOfItems(conversion_id:, item2_id:, wanted:) ->
      conversion(conversion_id)
      <> "the bags hold fewer than "
      <> int.to_string(wanted)
      <> " of Item2 "
      <> int.to_string(item2_id)
    ShortOfAccountCurrency(
      conversion_id:,
      account_currency_type_id:,
      wanted:,
      held:,
    ) ->
      conversion(conversion_id)
      <> short("account currency", account_currency_type_id, wanted, held)
    ShortOfCurrency(conversion_id:, currency_type_id:, wanted:, held:) ->
      conversion(conversion_id)
      <> short("currency", currency_type_id, wanted, held)
    PastCap(conversion_id:, currency_type_id:) ->
      conversion(conversion_id)
      <> "currency "
      <> int.to_string(currency_type_id)
      <> " would pass its cap"
    NoRoom(conversion_id:, ..) ->
      conversion(conversion_id) <> "no room in the bags"
    NothingToGive(conversion_id:) ->
      conversion(conversion_id) <> "its target has no row"
  }
}

/// What a turn of the row takes and gives.
pub fn exchange(row row: ResourceConversion) -> Result(Exchange, Unserved) {
  use #(source, target) <- result.try(case conversion_kind.of_row(row) {
    conversion_kind.ItemForItem if row.source_id == row.target_id ->
      Error(IntoItself)
    conversion_kind.ItemForItem ->
      Ok(#(BagItem(Item2Id(row.source_id)), Item(Item2Id(row.target_id))))
    conversion_kind.ItemForReputation ->
      Ok(#(BagItem(Item2Id(row.source_id)), Reputation(row.target_id)))
    conversion_kind.TurnInSale -> Error(TurnInVendorOnly)
    conversion_kind.AccountCurrencyForReputation ->
      Ok(#(AccountCurrency(row.source_id), Reputation(row.target_id)))
    conversion_kind.CurrencyForCurrency ->
      Ok(#(CharacterCurrency(row.source_id), Currency(row.target_id)))
    conversion_kind.Other(number:) -> Error(UnknownType(type_enum: number))
  })
  use <- bool.guard(
    row.source_count < 1 || row.target_count < 1,
    Error(CountUnread),
  )
  Ok(Exchange(
    source:,
    source_count: row.source_count,
    target:,
    target_count: row.target_count,
    surcharge: case row.surcharge_id > 0 && row.surcharge_count > 0 {
      True ->
        Some(Surcharge(
          account_currency_type_id: row.surcharge_id,
          count: row.surcharge_count,
        ))
      False -> None
    },
    needs_no_window: int.bitwise_and(row.flags, 1) != 0,
  ))
}

/// The most the whole turns of one request take: the client refuses an amount its signed 32-bit
/// number reads as under 1 (`0x1404ab150`).
const most_sent = 0x7FFFFFFF

/// What the request converts, `window` being the group of the converter's window the character
/// holds, within its reach, when it holds one.
pub fn decide(
  request request: ResourceConvert,
  window window: Option(Int),
  holdings holdings: Holdings,
  tables tables: table_store.Tables,
  now_unix_ms now_unix_ms: Int,
) -> Result(Converting, Refusal) {
  let conversion_id = request.conversion_id
  use <- craft.require(request.item_guid == 0, ItemGuidSent(request.item_guid))
  use row <- result.try(
    resource_conversion.get(tables:, id: ResourceConversionId(conversion_id))
    |> result.replace_error(NoRow(conversion_id:)),
  )
  use exchange <- result.try(
    exchange(row:)
    |> result.map_error(NotServed(conversion_id:, unserved: _)),
  )
  use Nil <- result.try(shown(tables:, row:, exchange:, window:))
  let turns = request.amount / exchange.source_count
  use <- craft.require(
    turns > 0,
    UnderOneTurn(conversion_id:, amount: request.amount),
  )
  use <- craft.require(
    turns * exchange.source_count <= most_sent,
    OverTheMost(conversion_id:, amount: request.amount),
  )
  use taken <- result.try(items_taken(
    conversion_id:,
    exchange:,
    turns:,
    holdings:,
  ))
  use account_currencies <- result.try(account_spends(
    conversion_id:,
    exchange:,
    turns:,
    holdings:,
  ))
  use currencies <- result.try(currency_spends(
    conversion_id:,
    exchange:,
    turns:,
    holdings:,
  ))
  let converting =
    Converting(
      taken:,
      satchel: [],
      placed: [],
      currencies:,
      account_currencies:,
      reputations: [],
      gains: [],
      logged: holdings.logged,
    )
  let amount = exchange.target_count * turns
  case exchange.target {
    Item(item2_id:) ->
      made(
        converting:,
        conversion_id:,
        item2_id:,
        count: amount,
        holdings:,
        tables:,
        now_unix_ms:,
      )
    Reputation(faction2_id:) ->
      standing(
        converting:,
        conversion_id:,
        faction2_id:,
        amount:,
        holdings:,
        tables:,
      )
    Currency(currency_type_id:) -> {
      let held =
        currency.held(currencies: holdings.currencies, currency_type_id:)
      let cap = currency.cap(tables:, currency_type_id:)
      use <- craft.require(
        held + amount <= cap,
        PastCap(conversion_id:, currency_type_id:),
      )
      // A guild's bonus stops at the cap, so it refuses no conversion.
      let after =
        currency.added(
          held:,
          paid: guild_perk_bonus.raised_unlooted(
            bonus: holdings.bonus,
            currency_type_id:,
            amount:,
          ),
          cap:,
        )
      Ok(
        Converting(
          ..converting,
          currencies: list.append(converting.currencies, [
            store.CurrencyChange(currency_type_id:, held:, after:),
          ]),
        ),
      )
    }
  }
}

/// The guid of the first stack taken, which an item error names; none when the source is no
/// item.
pub fn source_guid(converting converting: Converting) -> Option(Int) {
  list.first(converting.taken)
  |> option.from_result
  |> option.map(fn(stack) { stack.item_guid })
}

/// A row is sent from the window of a group that shows it, or from no window when its flags
/// say it needs none.
fn shown(
  tables tables: table_store.Tables,
  row row: ResourceConversion,
  exchange exchange: Exchange,
  window window: Option(Int),
) -> Result(Nil, Refusal) {
  use <- bool.guard(exchange.needs_no_window, Ok(Nil))
  case window {
    None -> Error(NoWindow(conversion_id: row.id))
    Some(group_id) ->
      craft.require(
        list.contains(conversion_window.offered(tables:, group_id:), row),
        NotOffered(conversion_id: row.id, group_id:),
        fn() { Ok(Nil) },
      )
  }
}

/// The stacks the turns take from the bags, when the source is an item.
fn items_taken(
  conversion_id conversion_id: Int,
  exchange exchange: Exchange,
  turns turns: Int,
  holdings holdings: Holdings,
) -> Result(List(store.SoldStack), Refusal) {
  case exchange.source {
    AccountCurrency(..) | CharacterCurrency(..) -> Ok([])
    BagItem(item2_id:) -> {
      let wanted = exchange.source_count * turns
      let #(taken, short) =
        inventory.drawn_from_bags(items: holdings.items, item2_id:, wanted:)
      craft.require(
        short == 0,
        ShortOfItems(conversion_id:, item2_id: item2_id.value, wanted:),
        fn() { Ok(taken) },
      )
    }
  }
}

/// The account currencies the turns take, the source's and the surcharge's added by currency.
fn account_spends(
  conversion_id conversion_id: Int,
  exchange exchange: Exchange,
  turns turns: Int,
  holdings holdings: Holdings,
) -> Result(List(store.AccountCurrencySpend), Refusal) {
  let source = case exchange.source {
    AccountCurrency(account_currency_type_id:) -> [
      #(account_currency_type_id, exchange.source_count * turns),
    ]
    BagItem(..) | CharacterCurrency(..) -> []
  }
  let surcharge = case exchange.surcharge {
    Some(Surcharge(account_currency_type_id:, count:)) -> [
      #(account_currency_type_id, count * turns),
    ]
    None -> []
  }
  quest_reward_sum.by_object(list.append(source, surcharge))
  |> list.try_map(fn(wanted) {
    let #(account_currency_type_id, wanted) = wanted
    let held =
      account_currency.held(
        account_currencies: holdings.account_currencies,
        account_currency_type_id:,
      )
    craft.require(
      held >= wanted,
      ShortOfAccountCurrency(
        conversion_id:,
        account_currency_type_id:,
        wanted:,
        held:,
      ),
      fn() {
        Ok(store.AccountCurrencySpend(
          account_currency_type_id:,
          held:,
          after: held - wanted,
        ))
      },
    )
  })
}

/// The character currency the turns take, when the source is one.
fn currency_spends(
  conversion_id conversion_id: Int,
  exchange exchange: Exchange,
  turns turns: Int,
  holdings holdings: Holdings,
) -> Result(List(store.CurrencyChange), Refusal) {
  case exchange.source {
    BagItem(..) | AccountCurrency(..) -> Ok([])
    CharacterCurrency(currency_type_id:) -> {
      let wanted = exchange.source_count * turns
      let held =
        currency.held(currencies: holdings.currencies, currency_type_id:)
      craft.require(
        held >= wanted,
        ShortOfCurrency(conversion_id:, currency_type_id:, wanted:, held:),
        fn() {
          Ok([
            store.CurrencyChange(currency_type_id:, held:, after: held - wanted),
          ])
        },
      )
    }
  }
}

/// `count` of the item made, placed over what the take left: the satchel first for a material.
fn made(
  converting converting: Converting,
  conversion_id conversion_id: Int,
  item2_id item2_id: Item2Id,
  count count: Int,
  holdings holdings: Holdings,
  tables tables: table_store.Tables,
  now_unix_ms now_unix_ms: Int,
) -> Result(Converting, Refusal) {
  case
    vendor_purchase.given(
      item2_id:,
      count:,
      materials: holdings.materials,
      items: inventory.lowered(items: holdings.items, taken: converting.taken),
      currencies: holdings.currencies,
      tables:,
      now_unix_ms:,
      logged: holdings.logged,
    )
  {
    Error(_) -> Error(NothingToGive(conversion_id:))
    Ok(vendor_purchase.Refused(..)) ->
      Error(NoRoom(conversion_id:, item_guid: source_guid(converting:)))
    Ok(vendor_purchase.Asks(purchase:, logged:)) ->
      Ok(
        Converting(
          ..converting,
          satchel: purchase.satchel,
          placed: [
            store.Placed(item2_id:, grow: purchase.grow, make: purchase.make),
          ],
          logged:,
        ),
      )
  }
}

/// The reputation gained, added to the standing held or to the faction's start standing.
fn standing(
  converting converting: Converting,
  conversion_id conversion_id: Int,
  faction2_id faction2_id: Int,
  amount amount: Int,
  holdings holdings: Holdings,
  tables tables: table_store.Tables,
) -> Result(Converting, Refusal) {
  let gained =
    reputation_standing.gains(
      tables:,
      amounts: [
        #(
          faction2_id,
          guild_perk_bonus.raised(
            holdings.bonus,
            guild_perk_bonus.Reputation,
            amount,
          ),
        ),
      ],
      standings: holdings.standings,
      base_faction: holdings.base_faction,
    )
  case gained.gains {
    [] -> Error(NothingToGive(conversion_id:))
    gains ->
      Ok(
        Converting(
          ..converting,
          reputations: list.map(gains, fn(gain) {
            store.ReputationChange(
              faction2_id: gain.faction2_id,
              held: option.from_result(reputation_standing.held(
                standings: holdings.standings,
                faction2_id: gain.faction2_id,
              )),
              after: gain.after,
            )
          }),
          gains:,
        ),
      )
  }
}

/// What the character holds once the save made `made`.
pub fn applied(
  holdings holdings: Holdings,
  converting converting: Converting,
  made made: List(HeldItem),
) -> Holdings {
  let grow = list.flat_map(converting.placed, fn(placed) { placed.grow })
  Holdings(
    ..holdings,
    items: inventory.lowered(items: holdings.items, taken: converting.taken)
      |> inventory.grown(grow:)
      |> list.append(made),
    materials: supply_satchel.after(
      held: holdings.materials,
      changes: converting.satchel,
    ),
    currencies: list.fold(
      converting.currencies,
      holdings.currencies,
      fn(currencies, change) {
        currency.with_amount(
          currencies:,
          currency_type_id: change.currency_type_id,
          total: change.after,
        )
      },
    ),
    account_currencies: account_currency.saved(
      account_currencies: holdings.account_currencies,
      totals: list.map(converting.account_currencies, fn(spend) {
        store.HeldAccountCurrency(
          account_currency_type_id: spend.account_currency_type_id,
          amount: spend.after,
        )
      }),
    ),
    standings: reputation_standing.gained(
      standings: holdings.standings,
      gains: converting.gains,
    ),
  )
}

/// What the client is told of a saved conversion: the item frames with reason
/// ResourceConversion, the satchel's counts, the currencies' and account currencies' new
/// totals and the reputation gained.
pub fn frames(
  converting converting: Converting,
  made made: List(HeldItem),
  tables tables: table_store.Tables,
  now_unix_ms now_unix_ms: Int,
) -> List(Frame) {
  let reason = item_frame.resource_conversion
  list.flatten([
    list.map(converting.taken, inventory.lowered_frame(stack: _, reason:)),
    item_frame.grown_then_made_frames(
      tables:,
      grow: list.flat_map(converting.placed, fn(placed) { placed.grow }),
      made:,
      now_unix_ms:,
      reason:,
    ),
    character_frame.supply_satchel_frames(changes: converting.satchel),
    list.flat_map(converting.currencies, fn(change) {
      currency.total_frames(
        currency_type_id: change.currency_type_id,
        before: change.held,
        total: change.after,
      )
    }),
    list.map(converting.account_currencies, fn(spend) {
      account_currency.total_frame(
        account_currency_type_id: spend.account_currency_type_id,
        total: spend.after,
      )
    }),
    reputation_standing.frames(gains: converting.gains),
  ])
}

/// What no conversion does, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Resource conversion",
      missing: "the sale of an item to a turn-in vendor (conversion type 2), a marked gap: the row of group 14, which no Creature2 row names, is not served",
    ),
    gap.Entry(
      area: "Resource conversion",
      missing: "the Settler's gating of a conversion group: bit 0 of its flags, which groups 1 and 4 hold, is not read; no Creature2 row names either, so no click opens their windows",
    ),
    gap.Entry(
      area: "Resource conversion",
      missing: "the conversions of a group that no spawned creature names: 49 of the 90 rows, those of the turn-in vendor and the Settler among them, are out of every player's reach until a creature of their group stands, and rows 23 to 26 and 45 are in no group at all",
    ),
    gap.Entry(
      area: "Resource conversion",
      missing: "conversion 60, which makes its own source: it is refused, as no client rule says what it gives",
    ),
    gap.Entry(
      area: "Resource conversion",
      missing: "where a player gets Protostar Promissory Notes, the source of the account currency conversions",
    ),
  ]
}
