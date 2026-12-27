-- The item rewards of a path that a character has been given, one row for each PathReward row.
--
-- What a character's path levels, missions and finished episodes owe it is worked out from its
-- experience and its mission rows and is not stored. An item is given once because its row's id
-- is stored here in the transaction that stores the item; a title needs no row, since the
-- character owns it. The row outlives the item, so an item sold or destroyed is not given again.
-- The id fits the client's PathReward table; whether a row exists is not decided here.
create table "character".character_path_reward (
  character_id bigint not null,
  path_reward_id integer not null,
  constraint character_path_reward_pkey primary key (character_id, path_reward_id),
  constraint character_path_reward_character_exists
    foreign key (character_id) references "character"."character" (character_id) on delete cascade,
  constraint character_path_reward_id_in_range check (path_reward_id between 1 and 32767)
);
