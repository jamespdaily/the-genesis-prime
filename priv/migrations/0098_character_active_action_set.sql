-- The action set a character plays, of its four (0 to 3, as the client's messages number
-- them). The client's 0x0174 changes it and a place save writes it. A character saved before
-- this migration plays set 0, the set every character starts with.
alter table "character"."character"
  add column active_action_set smallint not null default 0,
  add constraint character_active_action_set_is_one_of_four
    check (active_action_set between 0 and 3);

comment on column "character"."character".active_action_set is
  'The action set the character plays, 0 to 3.';
