-- The places of the characters `$1` in custom chat channels, with each channel's name as first
-- typed, the character's flags and number in it and no password. The rows are in the order of the
-- character's id, then the moment it joined, then the channel's id, so a character's places come
-- in the order it joined them.
select
  member.character_id,
  member.channel_id,
  channel.name,
  member.is_owner,
  member.is_moderator,
  member.is_muted,
  (row_number() over (partition by member.character_id order by member.joined_at, member.channel_id))::int as slot
from character_chat_member as member
join character_chat_channel as channel on channel.channel_id = member.channel_id
where member.character_id = any($1::bigint[])
order by member.character_id, member.joined_at, member.channel_id;
