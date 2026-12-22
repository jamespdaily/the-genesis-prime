-- The action sets a character opened with an unlock item (`SpellEffectType.UnlockActionBar`,
-- effect type 20). A character has four action sets, numbered 0 to 3 as the client's messages
-- number them, and one row says a set is open. The set every character starts with has no row.
--
-- A row is written with the spend of the item that opened the set, in one transaction, so the
-- item and the set never disagree. A second item for one set adds no row.
create table "character".character_action_set_unlock (
  character_id bigint not null,
  action_set smallint not null,
  constraint character_action_set_unlock_pkey
    primary key (character_id, action_set),
  constraint character_action_set_unlock_character_exists
    foreign key (character_id) references "character"."character" (character_id)
    on delete cascade,
  constraint character_action_set_unlock_set_is_one_of_four
    check (action_set between 0 and 3)
);

comment on table "character".character_action_set_unlock is
  'Each action set a character has opened with an unlock item.';
comment on column "character".character_action_set_unlock.action_set is
  'The number of the open action set, 0 to 3, as the client numbers them.';
