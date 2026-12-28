//// What the store's worker runs for a `store.AuctionRequest`: the item auction's posts, bids,
//// cancels, settlements and searches. The database is the only copy of the auctions. What
//// stands and what each letter holds is the auction's rule (genesis_prime/platform/market/auction).
////
//// ```
//// every write: one transaction, on the asking character's row lock, its login checked
//// PostAuction    ─▶ count own listings ─▶ take the stack and the fee, make the auction
//// BidOnAuction   ─▶ auction lock ─▶ read ─▶ lock the named characters ─▶ read again ─▶ bid:
////                   credits, the row, the outbid letter │ buyout: credits, the letters,
////                   the row goes
//// CancelAuction  ─▶ auction lock ─▶ read ─▶ the item back by letter, the row goes
//// SettleAuctions ─▶ read ─▶ with none ended, the list, no lock │ auction locks ascending ─▶
////                   read ─▶ lock the named characters ─▶ read again ─▶ letters, rows go
//// SearchAuctions ─▶ the page's ids and the total ─▶ their rows, no lock
//// ```
////
//// - **Lock order:** the asker's row, then each auction's advisory lock (ascending id), then a
////   key share lock on the other characters the auctions name (ascending id), then auction
////   rows, then mail rows. No auction row is locked before those characters are, and a
////   deletion takes its own row first and then its auction rows, so the two cannot close a
////   cycle. An auction's write takes no other character's row or purse: it only mails them.

import genesis_prime/data/kind/currency_kind
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/market/auction
import genesis_prime/platform/store/item_rows
import genesis_prime/platform/store/market_requests
import genesis_prime/platform/store/sql
import genesis_prime/platform/store/store.{AccountId}
import genesis_prime/platform/store/unit_of_work.{
  type Pool, type RolledBack, Failed,
}
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import pog

/// The auctions of one search page (the client's kAuctionSearchPageSize, `0x140761170`).
const page_size = 30

/// Runs one of the auction house's requests; `Error(Nil)` when the database is away.
pub fn run(
  pool: Pool,
  request: store.AuctionRequest,
) -> Result(store.AuctionAnswer, Nil) {
  case request {
    store.SearchAuctions(search:) -> searched(pool:, search:)
    store.PostAuction(account_id:, character_id:, session_epoch:, listing:) ->
      write(pool:, account_id:, character_id:, session_epoch:, work: post(
        connection: _,
        account_id:,
        owner: store.character_id_number(character_id),
        session_epoch:,
        listing:,
      ))
    store.BidOnAuction(
      account_id:,
      character_id:,
      session_epoch:,
      auction_id:,
      bid:,
      credits_held:,
      bid_limit:,
      rake_percent:,
    ) ->
      write(pool:, account_id:, character_id:, session_epoch:, work: bid_on(
        connection: _,
        account_id:,
        owner: store.character_id_number(character_id),
        session_epoch:,
        auction_id:,
        amount: bid,
        credits_held:,
        bid_limit:,
        rake_percent:,
      ))
    store.CancelAuction(account_id:, character_id:, session_epoch:, auction_id:) ->
      write(pool:, account_id:, character_id:, session_epoch:, work: cancel(
        connection: _,
        owner: store.character_id_number(character_id),
        auction_id:,
      ))
    store.SettleAuctions(
      account_id:,
      character_id:,
      session_epoch:,
      rake_percent:,
    ) ->
      write(pool:, account_id:, character_id:, session_epoch:, work: settle(
        connection: _,
        owner: store.character_id_number(character_id),
        rake_percent:,
      ))
  }
}

fn write(
  pool pool: Pool,
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  work work: fn(pog.Connection) -> Result(store.AuctionAnswer, RolledBack),
) -> Result(store.AuctionAnswer, Nil) {
  market_requests.write(
    pool:,
    account_id:,
    character_id:,
    session_epoch:,
    not_held: store.AuctionNotHeld,
    refused: fn(constraint) { store.AuctionConstraintRefused(constraint:) },
    work:,
  )
}

/// The auctions of `ids` in their order, then those `owner` sells or leads (an `owner` of 0
/// names none).
fn load(
  connection connection: pog.Connection,
  ids ids: List(Int),
  owner owner: Int,
) -> Result(List(store.ItemAuction), pog.QueryError) {
  use found <- result.map(sql.load_market_auctions(connection, ids, owner))
  list.map(found.rows, item_auction)
}

fn item_auction(row: sql.LoadMarketAuctionsRow) -> store.ItemAuction {
  store.ItemAuction(
    auction_id: row.auction_id,
    seller: party(id: row.seller_id, name: row.seller_name),
    bidder: party(id: row.top_bidder_id, name: row.bidder_name),
    min_bid: row.min_bid,
    buyout: row.buyout,
    current_bid: row.current_bid,
    ends_in_ms: row.ends_in_ms,
    item: store.MailedItem(
      item_guid: row.item_guid,
      item2_id: Item2Id(row.item2_id),
      stack_count: row.stack_count,
      words: store.ItemWords(
        random_stats: row.random_stats,
        charges: row.charges,
        item_flags: row.item_flags,
        expires_at_unix_ms: None,
        refund: None,
        durability_lost: row.durability_lost,
        crafted: item_rows.crafted(
          core_item2_id: row.core_item2_id,
          property_ids: row.property_ids,
          charges: row.socket_charges,
          charge_step: row.charge_step,
          split: row.split,
          crafter_character_id: row.crafter_character_id,
        ),
        // The slots of a shaped item. Its slots are empty: a filled item is bound.
        runes: item_rows.runes(
          slot_word: row.rune_slot_word,
          rune_item_ids: row.rune_item_ids,
        ),
      ),
    ),
  )
}

fn party(id id: Option(Int), name name: Option(String)) -> Option(store.Party) {
  case id, name {
    Some(id), Some(name) ->
      Some(store.Party(character_id: store.character_id(number: id), name:))
    _, _ -> None
  }
}

fn standing(auction: store.ItemAuction) -> auction.Standing {
  auction.Standing(
    seller: store.party_number(auction.seller),
    bidder: store.party_number(auction.bidder),
    min_bid: auction.min_bid,
    buyout: auction.buyout,
    current_bid: auction.current_bid,
    ends_in_ms: auction.ends_in_ms,
  )
}

fn sale(auction: store.ItemAuction) -> auction.Sale {
  auction.Sale(
    auction_id: auction.auction_id,
    item2_id: auction.item.item2_id.value,
    standing: standing(auction),
  )
}

/// The auctions `owner` sells or leads.
fn own(
  connection connection: pog.Connection,
  owner owner: Int,
) -> Result(List(store.ItemAuction), RolledBack) {
  load(connection:, ids: [], owner:) |> result.map_error(Failed)
}

/// How long until the first of these auctions runs out, 0 for one that has.
fn next_end(auctions: List(store.ItemAuction)) -> Option(Int) {
  list.map(auctions, fn(auction) { int.max(0, auction.ends_in_ms) })
  |> list.reduce(int.min)
  |> option.from_result
}

fn post(
  connection connection: pog.Connection,
  account_id account_id: store.AccountId,
  owner owner: Int,
  session_epoch session_epoch: store.SessionEpoch,
  listing listing: store.NewAuction,
) -> Result(store.AuctionAnswer, RolledBack) {
  let AccountId(account_id) = account_id
  let store.NewAuction(
    item:,
    min_bid:,
    buyout:,
    fee:,
    credits_held:,
    listing_limit:,
    lifetime_seconds:,
    facts:,
  ) = listing
  use before <- result.try(own(connection:, owner:))
  let listed =
    list.count(before, fn(held) {
      store.party_number(held.seller) == owner && held.ends_in_ms > 0
    })
  case auction.post(listed:, limit: listing_limit) {
    Error(refusal) -> Ok(store.AuctionRefused(refusal:, auction: None))
    Ok(Nil) -> {
      let #(property_ids, property_values) = list.unzip(facts.properties)
      use made <- result.try(
        unit_of_work.changed(sql.post_market_auction(
          connection,
          owner,
          account_id,
          store.session_epoch_number(session_epoch),
          currency_kind.credits_type,
          credits_held,
          credits_held - fee,
          item.item_guid,
          item.bag_index,
          item.item2_id.value,
          item.stack_count,
          item.words.random_stats,
          item.words.item_flags,
          min_bid,
          buyout,
          lifetime_seconds,
          facts.family,
          facts.category,
          facts.item_type,
          facts.quality,
          facts.item_level,
          facts.race_mask,
          facts.class_mask,
          facts.faction_id,
          facts.required_level,
          facts.proficiency_mask,
          facts.rune_types,
          property_ids,
          property_values,
          item.words.durability_lost,
        )),
      )
      use after <- result.map(own(connection:, owner:))
      case list.find(after, fn(held) { held.auction_id == made.auction_id }) {
        Ok(auction) ->
          store.AuctionPosted(
            auction:,
            credits: credits_held - fee,
            next_end_in_ms: next_end(after),
          )
        Error(Nil) -> panic as "the auction just made is among the seller's"
      }
    }
  }
}

/// Takes the locks of the auctions, in ascending id.
fn lock_auctions(
  connection connection: pog.Connection,
  ids ids: List(Int),
) -> Result(Nil, RolledBack) {
  ids
  |> list.sort(int.compare)
  |> list.try_each(sql.lock_market_auction(connection, _))
  |> result.map_error(Failed)
}

/// The auctions of `ids` with their locks held and every other character they name locked: read
/// once to know whom, and again once those cannot be deleted.
fn locked(
  connection connection: pog.Connection,
  owner owner: Int,
  ids ids: List(Int),
) -> Result(List(store.ItemAuction), RolledBack) {
  use _ <- result.try(lock_auctions(connection:, ids:))
  let read = fn() {
    load(connection:, ids:, owner: 0) |> result.map_error(Failed)
  }
  use seen <- result.try(read())
  let others =
    seen
    |> list.flat_map(fn(auction) {
      [store.party_number(auction.seller), store.party_number(auction.bidder)]
    })
    |> list.filter(fn(other) { other != 0 && other != owner })
    |> list.unique
  use <- bool.guard(list.is_empty(others), Ok(seen))
  use _ <- result.try(
    sql.lock_market_owners(connection, others) |> result.map_error(Failed),
  )
  read()
}

/// Makes each letter of the auction, the item going with the one that carries it.
fn send(
  connection connection: pog.Connection,
  auction_id auction_id: Int,
  letters letters: List(auction.Letter),
) -> Result(Nil, RolledBack) {
  use letter <- list.try_each(letters)
  use made <- result.try(
    unit_of_work.changed(sql.send_exchange_letter(
      connection,
      letter.recipient,
      letter.body,
      letter.credits,
      store.auction_letter_number(letter.kind),
    )),
  )
  use <- bool.guard(!letter.item, Ok(Nil))
  unit_of_work.changed(sql.move_auction_item_to_mail(
    connection,
    auction_id,
    made.mail_id,
  ))
  |> result.replace(Nil)
}

/// Pays and delivers an auction that is over: its letters, and its row goes, with the item
/// when no letter carries it.
fn close(
  connection connection: pog.Connection,
  auction_id auction_id: Int,
  letters letters: List(auction.Letter),
) -> Result(Nil, RolledBack) {
  use _ <- result.try(send(connection:, auction_id:, letters:))
  use <- bool.guard(list.any(letters, fn(letter) { letter.item }), Ok(Nil))
  unit_of_work.changed(sql.delete_market_auction(connection, auction_id))
  |> result.replace(Nil)
}

fn bid_on(
  connection connection: pog.Connection,
  account_id account_id: store.AccountId,
  owner owner: Int,
  session_epoch session_epoch: store.SessionEpoch,
  auction_id auction_id: Int,
  amount amount: Int,
  credits_held credits_held: Int,
  bid_limit bid_limit: Int,
  rake_percent rake_percent: Int,
) -> Result(store.AuctionAnswer, RolledBack) {
  let AccountId(account_id) = account_id
  use found <- result.try(locked(connection:, owner:, ids: [auction_id]))
  case found {
    [] -> Ok(store.AuctionRefused(refusal: auction.NotFound, auction: None))
    [held, ..] -> {
      use mine <- result.try(own(connection:, owner:))
      let led =
        list.count(mine, fn(other) {
          other.auction_id != auction_id
          && store.party_number(other.bidder) == owner
          && other.ends_in_ms > 0
        })
      case
        auction.bid(
          standing: standing(held),
          bidder: owner,
          amount:,
          credits: credits_held,
          led:,
          led_limit: bid_limit,
        )
      {
        Error(refusal) ->
          Ok(store.AuctionRefused(refusal:, auction: Some(held)))
        Ok(auction.Accepted(buys:, cost:, returned:)) -> {
          use _ <- result.try(
            unit_of_work.changed(sql.set_currency(
              connection,
              owner,
              account_id,
              store.session_epoch_number(session_epoch),
              currency_kind.credits_type,
              credits_held,
              credits_held - cost,
            )),
          )
          let outbid = case returned {
            0 -> []
            _ -> auction.outbid(sale: sale(held), new: amount)
          }
          let bidder = case held.bidder {
            Some(party) if returned > 0 -> Some(party)
            _ -> None
          }
          use _ <- result.try(send(connection:, auction_id:, letters: outbid))
          use taken <- result.try(case buys {
            True -> {
              let bought = sale(held)
              let standing =
                auction.Standing(
                  ..bought.standing,
                  bidder: owner,
                  current_bid: amount,
                )
              use _ <- result.map(close(
                connection:,
                auction_id:,
                letters: auction.sold(
                  sale: auction.Sale(..bought, standing:),
                  percent: rake_percent,
                ),
              ))
              store.ItemAuction(..held, current_bid: amount, bidder: None)
            }
            False -> {
              use _ <- result.try(
                unit_of_work.changed(sql.bid_market_auction(
                  connection,
                  auction_id,
                  amount,
                  owner,
                )),
              )
              use rows <- result.map(
                load(connection:, ids: [auction_id], owner: 0)
                |> result.map_error(Failed),
              )
              case rows {
                [row, ..] -> row
                [] -> panic as "a locked auction is there after its bid"
              }
            }
          })
          use left <- result.map(own(connection:, owner:))
          store.AuctionBidTaken(
            auction: taken,
            credits: credits_held - cost,
            bought: buys,
            outbid: bidder,
            next_end_in_ms: next_end(left),
          )
        }
      }
    }
  }
}

fn cancel(
  connection connection: pog.Connection,
  owner owner: Int,
  auction_id auction_id: Int,
) -> Result(store.AuctionAnswer, RolledBack) {
  use _ <- result.try(lock_auctions(connection:, ids: [auction_id]))
  use found <- result.try(
    load(connection:, ids: [auction_id], owner: 0) |> result.map_error(Failed),
  )
  case found {
    [] -> Ok(store.AuctionRefused(refusal: auction.NotFound, auction: None))
    [held, ..] ->
      case auction.cancel(standing: standing(held), owner:) {
        Error(refusal) ->
          Ok(
            store.AuctionRefused(refusal:, auction: case refusal {
              // Another character's auction is not the asker's to see.
              auction.NotFound -> None
              auction.OwnAuction
              | auction.AlreadyHasBid
              | auction.BidTooHigh
              | auction.BidTooLow
              | auction.TooManyBids
              | auction.TooManyListings
              | auction.NotEnoughCash -> Some(held)
            }),
          )
        Ok(Nil) -> {
          use _ <- result.try(close(
            connection:,
            auction_id:,
            letters: auction.returned(sale: sale(held), kind: auction.Cancelled),
          ))
          use left <- result.map(own(connection:, owner:))
          store.AuctionCancelled(auction: held, next_end_in_ms: next_end(left))
        }
      }
  }
}

fn settle(
  connection connection: pog.Connection,
  owner owner: Int,
  rake_percent rake_percent: Int,
) -> Result(store.AuctionAnswer, RolledBack) {
  let settled = fn(ended, auctions) {
    store.AuctionsSettled(ended:, auctions:, next_end_in_ms: next_end(auctions))
  }
  use before <- result.try(own(connection:, owner:))
  let over =
    before
    |> list.filter(fn(held) { held.ends_in_ms <= 0 })
    |> list.map(fn(held) { held.auction_id })
  use <- bool.guard(list.is_empty(over), Ok(settled([], before)))
  use found <- result.try(locked(connection:, owner:, ids: over))
  // One another settled first is gone, and one whose leader was outbid since is no business
  // of this character's.
  let ended =
    list.filter(found, fn(held) {
      held.ends_in_ms <= 0
      && {
        store.party_number(held.seller) == owner
        || store.party_number(held.bidder) == owner
      }
    })
  use _ <- result.try(
    list.try_each(ended, fn(held) {
      close(
        connection:,
        auction_id: held.auction_id,
        letters: auction.ended(sale: sale(held), percent: rake_percent),
      )
    }),
  )
  use left <- result.map(own(connection:, owner:))
  settled(ended, left)
}

/// The page's ids and how many match in all. A page past the end has no row to hold the
/// total, so the first row is then asked.
fn searched(
  pool pool: Pool,
  search search: store.AuctionSearch,
) -> Result(store.AuctionAnswer, Nil) {
  use rows <- result.map(
    unit_of_work.query(fn() {
      unit_of_work.in_transaction(pool, fn(connection) {
        let page = fn(limit, offset) {
          matching(connection:, search:, limit:, offset:)
        }
        let offset = search.page * page_size
        use found <- result.try(page(page_size, offset))
        use total <- result.try(case found, offset {
          [], 0 -> Ok(0)
          [], _ -> page(1, 0) |> result.map(total_of)
          _, _ -> Ok(total_of(found))
        })
        use auctions <- result.map(load(
          connection:,
          ids: list.map(found, fn(row) { row.auction_id }),
          owner: 0,
        ))
        unit_of_work.one(store.AuctionsFound(total:, auctions:))
      })
    }),
  )
  case rows {
    [answer] -> answer
    _ -> panic as "a search gives one answer"
  }
}

fn total_of(rows: List(sql.SearchMarketAuctionsRow)) -> Int {
  case rows {
    [row, ..] -> row.total
    [] -> 0
  }
}

fn matching(
  connection connection: pog.Connection,
  search search: store.AuctionSearch,
  limit limit: Int,
  offset offset: Int,
) -> Result(List(sql.SearchMarketAuctionsRow), pog.QueryError) {
  let #(family, category, item_type, item2_ids) = case search.select {
    store.ByFamily(family:) -> #(family, 0, 0, [])
    store.ByCategory(category:) -> #(0, category, 0, [])
    store.ByType(item_type:) -> #(0, 0, item_type, [])
    store.ByItems(item2_ids:) -> #(0, 0, 0, item2_ids)
  }
  let #(order, sort_property) = case search.order {
    store.ByMinBid -> #(0, 0)
    store.ByBuyout -> #(1, 0)
    store.ByTimeLeft -> #(2, 0)
    store.ByProperty(property_id:) -> #(3, property_id)
  }
  let #(least_ids, least) = list.unzip(search.property_least)
  let #(most_ids, most) = list.unzip(search.property_most)
  let #(rune_types, rune_counts) = list.unzip(search.rune_slots)
  let store.Wearable(race_id:, class_id:, faction_id:, level:, proficiencies:) =
    search.wearable
  use found <- result.map(sql.search_market_auctions(
    connection,
    family,
    category,
    item_type,
    item2_ids,
    least_ids,
    least,
    most_ids,
    most,
    search.level_min,
    search.level_max,
    search.quality_min,
    search.quality_max,
    rune_types,
    rune_counts,
    search.buyout_max,
    race_id,
    class_id,
    faction_id,
    level,
    proficiencies,
    order,
    search.reverse,
    sort_property,
    limit,
    offset,
  ))
  found.rows
}
