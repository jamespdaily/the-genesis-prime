-- The number each member is asked to speak with in its custom chat channel, and the channels
-- service's writer epoch.
alter table "character".character_chat_member add column slot smallint;

update "character".character_chat_member as member
set slot = numbered.slot
from (
  select
    channel_id,
    character_id,
    row_number() over (partition by character_id order by joined_at, channel_id) as slot
  from "character".character_chat_member
) as numbered
where numbered.channel_id = member.channel_id
  and numbered.character_id = member.character_id;

alter table "character".character_chat_member
  alter column slot set not null,
  add constraint character_chat_member_slot_fits check (slot between 1 and 99),
  add constraint character_chat_member_one_per_slot unique (character_id, slot);

drop index "character".character_chat_member_by_character;

comment on column "character".character_chat_member.slot is
  'The number the client is asked to give the channel, /1 for 1; kept while the character is a member.';

insert into "character".service_writer (service, epoch)
values ('channels', 0);
