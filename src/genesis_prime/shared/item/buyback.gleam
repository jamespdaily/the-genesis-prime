//// What a character has sold to vendors in a stay: the list a vendor window offers to buy
//// back (genesis_prime/character/vendor/vendor_sale adds an entry, genesis_prime/character/vendor/vendor_purchase
//// takes one). Types only.

import genesis_prime/data/table/id.{type Item2Id}
import genesis_prime/platform/store/store

/// What a character has sold to vendors since it entered, newest last: the id the
/// next sale gets, which the client names an entry by, and each entry.
pub type Buyback {
  Buyback(next_id: Int, entries: List(BuybackEntry))
}

/// One sale on the buyback list: the id the client names it by, the Item2 sold, the id the
/// sold stack had (a buy back of an item that does not stack makes it under that id again, and
/// what the client is sent for the entry comes from it), how many were sold, the words the sold stack held (the entry carries the random-stat word
/// to the client, and a buy back gives the item all of them again: the countdown of a timed
/// item does not stop while it is on the list) and what the vendor paid for them all:
/// `amount` of the currency `currency_type_id` (a CurrencyType row's id), before the
/// currency's cap.
pub type BuybackEntry {
  BuybackEntry(
    buyback_id: Int,
    item2_id: Item2Id,
    item_guid: Int,
    quantity: Int,
    words: store.ItemWords,
    currency_type_id: Int,
    amount: Int,
  )
}
