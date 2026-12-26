-- Among the auctions `$2`, deletes each with no leader whose seller is the character `$1`,
-- which is being deleted, or is gone already: its item is lost.
delete from market_auction
where auction_id = any($2::bigint[])
  and top_bidder_id is null
  and (seller_id = $1 or seller_id is null)
returning auction_id;
