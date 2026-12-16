-- What a loot bag gives when it is opened: for each bag item, the items it gave in a recorded
-- number of openings. A bag has one row for each item it gave; the server rolls one item over
-- the rows' `drops` as weights. A bag with no row here is not opened.

create table content.loot_bag_content (
  bag_item2_id integer not null,
  item2_id integer not null,
  kills integer not null,
  drops integer not null,
  page_url text not null,
  captured text not null,
  source text not null,
  constraint loot_bag_content_pkey primary key (bag_item2_id, item2_id),
  constraint loot_bag_content_source_is_a_content_source
    foreign key (source) references content.content_source (name),
  constraint loot_bag_content_bag_item2_id_is_positive check (bag_item2_id > 0),
  constraint loot_bag_content_item2_id_is_positive check (item2_id > 0),
  constraint loot_bag_content_drops_is_within_kills check (drops between 1 and kills),
  constraint loot_bag_content_captured_is_a_stamp check (captured ~ '^[0-9]{14}$')
);
comment on table content.loot_bag_content is 'One item a loot bag gave in the openings that were recorded, with how often.';
comment on column content.loot_bag_content.bag_item2_id is 'The Item2 id of the bag that is opened.';
comment on column content.loot_bag_content.item2_id is 'The Item2 id of the item the bag gave; a bag can name itself.';
comment on column content.loot_bag_content.kills is 'How many openings of the bag were recorded; the same for every row of a bag.';
comment on column content.loot_bag_content.drops is 'How many of the recorded openings gave this item; the weight of the item among the bag''s items.';
comment on column content.loot_bag_content.page_url is 'The address of the page the bag''s rows were read from.';
comment on column content.loot_bag_content.captured is 'When the page was captured, as 14 digits (year, month, day, hour, minute, second).';
