-- The item auction. A row is one auction with its item in it: the item left its seller's rows
-- and keeps its guid, so what a crafted item keeps (crafted_item) is read wherever it goes. A
-- sale or an end is paid and delivered by mail, in letters with no sender whose kind says what
-- they are for, and the row is then deleted.
create table "character".market_auction (
  auction_id bigint generated always as identity,
  seller_id bigint,
  top_bidder_id bigint,
  min_bid bigint not null,
  buyout bigint not null,
  current_bid bigint not null default 0,
  listed_at timestamptz not null default now(),
  ends_at timestamptz not null,
  item_guid bigint not null,
  item2_id integer not null,
  stack_count integer not null,
  random_stats bigint not null,
  charges integer not null,
  item_flags smallint not null,
  durability_lost smallint not null,
  family integer not null,
  category integer not null,
  item_type integer not null,
  quality integer not null,
  item_level integer not null,
  race_mask integer not null,
  class_mask integer not null,
  faction_id integer not null,
  required_level integer not null,
  proficiency_mask integer not null,
  rune_types smallint[] not null,
  property_ids integer[] not null,
  property_values real[] not null,
  constraint market_auction_pkey primary key (auction_id),
  constraint market_auction_seller_exists foreign key (seller_id)
    references "character"."character" (character_id) on delete set null,
  constraint market_auction_bidder_exists foreign key (top_bidder_id)
    references "character"."character" (character_id) on delete set null,
  constraint market_auction_item_is_in_one_auction unique (item_guid),
  constraint market_auction_min_bid_is_positive check (min_bid >= 1),
  constraint market_auction_buyout_is_none_or_at_least_the_minimum
    check (buyout = 0 or buyout >= min_bid),
  constraint market_auction_bid_is_none_or_within_the_prices check (
    current_bid = 0
    or (current_bid >= min_bid and (buyout = 0 or current_bid < buyout))
  ),
  constraint market_auction_leader_has_a_bid
    check (top_bidder_id is null or current_bid > 0),
  constraint market_auction_leader_is_not_the_seller
    check (seller_id is null or top_bidder_id is null or seller_id <> top_bidder_id),
  constraint market_auction_ends_later check (ends_at > listed_at),
  constraint market_auction_item2_id_fits_the_message check (item2_id between 1 and 262143),
  constraint market_auction_stack_count_is_positive check (stack_count >= 1),
  -- The word of migration 0025: 0, or version 1 with the unused bytes empty and a roll.
  constraint market_auction_random_stats_version check (
    random_stats = 0
    or (
      random_stats >> 56 = 1
      and random_stats & x'00ffff0000000000'::bigint = 0
      and random_stats & x'000000ffffffffff'::bigint <> 0
    )
  ),
  constraint market_auction_charges_are_not_negative check (charges >= 0),
  constraint market_auction_flags_are_the_known_bits
    check (item_flags >= 0 and (item_flags & ~9) = 0),
  constraint market_auction_durability_lost_is_not_negative check (durability_lost >= 0),
  constraint market_auction_properties_each_hold_a_value
    check (cardinality(property_ids) = cardinality(property_values))
);

-- The client searches by each of these alone.
create index market_auction_family on "character".market_auction (family);
create index market_auction_category on "character".market_auction (category);
create index market_auction_item_type on "character".market_auction (item_type);
create index market_auction_item2_id on "character".market_auction (item2_id);
-- A character's own list, its settlement and its deletion.
create index market_auction_seller on "character".market_auction (seller_id);
create index market_auction_bidder on "character".market_auction (top_bidder_id);
create index market_auction_ends on "character".market_auction (ends_at);

-- A letter of the auction house: kind 8 sold, 9 won, 10 outbid, 11 expired, 12 cancelled. It
-- has no texts of its own and no sender, as a letter of the exchange.
alter table "character".character_mail
  drop constraint character_mail_kind_is_known,
  add constraint character_mail_kind_is_known check (kind between 0 and 12);

comment on table "character".market_auction is 'Each item auction that has not been paid out.';
comment on column "character".market_auction.auction_id is 'The auction''s number; a lower number is an older auction.';
comment on column "character".market_auction.seller_id is 'The character that listed the item; empty when it was deleted.';
comment on column "character".market_auction.top_bidder_id is 'The character that leads; empty with no bid, or when it was deleted after the end.';
comment on column "character".market_auction.min_bid is 'The least first bid, in credits.';
comment on column "character".market_auction.buyout is 'The credits that buy the item at once; 0 for none.';
comment on column "character".market_auction.current_bid is 'The leading bid, held by the auction; 0 with no bid.';
comment on column "character".market_auction.listed_at is 'When the item was listed.';
comment on column "character".market_auction.ends_at is 'When the auction runs out.';
comment on column "character".market_auction.item_guid is 'The item''s guid, the same it had in the seller''s bags.';
comment on column "character".market_auction.item2_id is 'The item, an Item2 id.';
comment on column "character".market_auction.stack_count is 'How many the stack holds.';
comment on column "character".market_auction.random_stats is 'The item''s random-stat word, as in character_item.';
comment on column "character".market_auction.charges is 'The charges the item has left.';
comment on column "character".market_auction.item_flags is 'The item''s flags byte.';
comment on column "character".market_auction.durability_lost is 'The points of durability the item has lost.';
comment on column "character".market_auction.family is 'The item''s Item2Family.';
comment on column "character".market_auction.category is 'The item''s Item2Category.';
comment on column "character".market_auction.item_type is 'The item''s Item2Type.';
comment on column "character".market_auction.quality is 'The item''s quality.';
comment on column "character".market_auction.item_level is 'The item''s power level.';
comment on column "character".market_auction.race_mask is 'The races that may wear it, one bit each; 0 for any.';
comment on column "character".market_auction.class_mask is 'The classes that may wear it, one bit each; 0 for any.';
comment on column "character".market_auction.faction_id is 'The faction that may wear it; 0 for any.';
comment on column "character".market_auction.required_level is 'The level it asks of its wearer.';
comment on column "character".market_auction.proficiency_mask is 'The proficiency it asks, one bit each; 0 for none.';
comment on column "character".market_auction.rune_types is 'The type of each of its rune slots.';
comment on column "character".market_auction.property_ids is 'The UnitProperty2 ids the item gives.';
comment on column "character".market_auction.property_values is 'The value of each of those properties.';
comment on column "character".character_mail.kind is '0 for a mail a character wrote, 1 for the mail that brings a cash on delivery payment to its seller, 2 to 7 for a letter of the commodity exchange: bought, buy cancelled, buy expired, sold, sell cancelled, sell expired; 8 to 12 for a letter of the auction house: sold, won, outbid, expired, cancelled.';
