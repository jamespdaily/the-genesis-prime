-- What the item store sells: its categories, its tiles and its offers. No client table
-- holds a price, so the rows come from a list imported from outside the repository
-- (tools/import_store_catalog); the migration holds none of them.
--
-- A new content source, `reported_retail_record`: retail values a contributor reports from
-- recordings that are not published, so nothing in this project can check them against the
-- recordings themselves.

insert into content_source (name) values ('reported_retail_record');

create table content.store_category (
  category_id integer not null,
  parent_id integer not null,
  position integer not null,
  visible boolean not null,
  name text not null,
  description text not null,
  source text not null,
  constraint store_category_pkey primary key (category_id),
  constraint store_category_source_is_a_content_source
    foreign key (source) references content.content_source (name)
);
comment on table content.store_category is 'One category of the item store''s navigation.';
comment on column content.store_category.category_id is 'The number the client names the category by.';
comment on column content.store_category.parent_id is 'The category it stands under; 26 is the root, so a category under 26 is a top one.';
comment on column content.store_category.position is 'Its place among its parent''s categories, the smallest first.';
comment on column content.store_category.visible is 'Whether the client''s navigation shows it.';
comment on column content.store_category.name is 'The name the store window shows.';
comment on column content.store_category.description is 'The text the store window shows with the name.';
comment on column content.store_category.source is 'Where the row came from (content_source).';

create table content.store_group (
  group_id integer not null,
  name text not null,
  description text not null,
  display_flags integer not null,
  display_info_id integer not null,
  category_ids integer[] not null,
  positions integer[] not null,
  source text not null,
  constraint store_group_pkey primary key (group_id),
  constraint store_group_source_is_a_content_source
    foreign key (source) references content.content_source (name),
  constraint store_group_place_per_category
    check (cardinality(category_ids) > 0
      and cardinality(category_ids) = cardinality(positions))
);
comment on table content.store_group is 'One tile of the item store: the offers shown together.';
comment on column content.store_group.group_id is 'The number the client names the tile by.';
comment on column content.store_group.name is 'The name the tile shows.';
comment on column content.store_group.description is 'The text the tile shows.';
comment on column content.store_group.display_flags is 'The bits the client gives the store window as the tile''s flags.';
comment on column content.store_group.display_info_id is 'The StoreDisplayInfo id whose picture or model the tile shows instead of its offers'' own; 0 is none.';
comment on column content.store_group.category_ids is 'The categories that list the tile.';
comment on column content.store_group.positions is 'The tile''s place in each of those categories, in the same order.';
comment on column content.store_group.source is 'Where the row came from (content_source).';

create table content.store_offer (
  offer_id integer not null,
  group_id integer not null,
  name text not null,
  description text not null,
  display_flags integer not null,
  omnibits integer,
  omnibits_list integer,
  omnibits_off real,
  protobucks integer,
  protobucks_list integer,
  protobucks_off real,
  account_item_ids integer[] not null,
  counts integer[] not null,
  source text not null,
  constraint store_offer_pkey primary key (offer_id),
  constraint store_offer_group_exists
    foreign key (group_id) references content.store_group (group_id),
  constraint store_offer_source_is_a_content_source
    foreign key (source) references content.content_source (name),
  constraint store_offer_has_a_price
    check (omnibits is not null or protobucks is not null),
  constraint store_offer_count_per_item
    check (cardinality(account_item_ids) > 0
      and cardinality(account_item_ids) = cardinality(counts))
);
comment on table content.store_offer is 'One offer of the item store: what is bought together, and its prices.';
comment on column content.store_offer.offer_id is 'The number a purchase names the offer by.';
comment on column content.store_offer.group_id is 'The tile the offer belongs to.';
comment on column content.store_offer.name is 'The name the offer shows.';
comment on column content.store_offer.description is 'The text the offer shows.';
comment on column content.store_offer.display_flags is 'The 32-bit number the offer is sent with after its list prices.';
comment on column content.store_offer.omnibits is 'The price asked in OmniBits; null when the offer is not sold for them.';
comment on column content.store_offer.omnibits_list is 'The list price in OmniBits, above the price asked when it is discounted.';
comment on column content.store_offer.omnibits_off is 'The discount in percent of the price in OmniBits; null when there is none.';
comment on column content.store_offer.protobucks is 'The price asked in Protobucks; null when the offer is not sold for them.';
comment on column content.store_offer.protobucks_list is 'The list price in Protobucks, above the price asked when it is discounted.';
comment on column content.store_offer.protobucks_off is 'The discount in percent of the price in Protobucks; null when there is none.';
comment on column content.store_offer.account_item_ids is 'The AccountItem ids of what the offer gives.';
comment on column content.store_offer.counts is 'How many of each of those, in the same order.';
comment on column content.store_offer.source is 'Where the row came from (content_source).';
