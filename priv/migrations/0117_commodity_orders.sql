-- The commodity exchange. A row is one waiting order and holds what the order puts up: a sell
-- order's `count_left` items, a buy order's `count_left` x `price_per_unit` credits. A row whose
-- count would be 0 is deleted. A trade is paid by mail, in letters with no sender whose kind
-- says what they are for.
create table "character".market_order (
  order_id bigint generated always as identity,
  owner_id bigint not null,
  item2_id integer not null,
  is_buy boolean not null,
  count_left integer not null,
  price_per_unit bigint not null,
  stack_size integer not null,
  charges integer not null,
  listed_at timestamptz not null default now(),
  expires_at timestamptz not null,
  constraint market_order_pkey primary key (order_id),
  constraint market_order_owner_exists foreign key (owner_id)
    references "character".character (character_id) on delete cascade,
  constraint market_order_item2_id_fits_the_message check (item2_id between 1 and 262143),
  constraint market_order_count_is_1_to_200 check (count_left between 1 and 200),
  -- 2^53 / 200: the client reads money as a double. A server choice.
  constraint market_order_price_fits check (price_per_unit between 1 and 45035996273704),
  constraint market_order_stack_size_is_positive check (stack_size >= 1),
  constraint market_order_charges_are_not_negative check (charges >= 0),
  constraint market_order_expires_later check (expires_at > listed_at)
);

create index market_order_sells on "character".market_order
  (item2_id, price_per_unit, order_id) where not is_buy;
create index market_order_buys on "character".market_order
  (item2_id, price_per_unit desc, order_id) where is_buy;
create index market_order_owner on "character".market_order (owner_id, is_buy);

-- A letter of the exchange: kind 2 a buy order filled, 3 cancelled, 4 expired; 5 a sell order
-- filled, 6 cancelled, 7 expired. It has no texts of its own and no sender.
alter table "character".character_mail
  drop constraint character_mail_kind_is_known,
  add constraint character_mail_kind_is_known check (kind between 0 and 7),
  drop constraint character_mail_subject_fits,
  add constraint character_mail_subject_fits check (
    case
      when kind = 0 then char_length(subject) between 1 and 49 and subject !~ '[\r\n]'
      else subject = ''
    end
  ),
  add constraint character_mail_letter_has_no_sender
    check (kind < 2 or (sender_id is null and not returnable));

comment on table "character".market_order is 'Each waiting order of the commodity exchange.';
comment on column "character".market_order.order_id is 'The order''s number; a lower number is an older order.';
comment on column "character".market_order.owner_id is 'The character whose order it is.';
comment on column "character".market_order.item2_id is 'The commodity, an Item2 id.';
comment on column "character".market_order.is_buy is 'True for a buy order, false for a sell order.';
comment on column "character".market_order.count_left is 'The items not yet traded.';
comment on column "character".market_order.price_per_unit is 'The credits asked or offered for one item.';
comment on column "character".market_order.stack_size is 'The most of the item one stack holds, from its Item2 row when posted: what the stacks of a letter hold.';
comment on column "character".market_order.charges is 'The charges of each stack a sell order holds; 0 for a buy order.';
comment on column "character".market_order.listed_at is 'When the order was posted.';
comment on column "character".market_order.expires_at is 'When the order runs out and what is left of it is sent back.';
comment on column "character".character_mail.kind is '0 for a mail a character wrote, 1 for the mail that brings a cash on delivery payment to its seller, 2 to 7 for a letter of the commodity exchange: bought, buy cancelled, buy expired, sold, sell cancelled, sell expired.';
