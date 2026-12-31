-- Each guild and circle of each of the characters `$1`, by character and then in the order it
-- joined them, with the character's own member record and what its row says of it, the guild's
-- type and member count, the money in its bank, its
-- influence, what it has had of today's (UTC) bonus pool and the names of its bank tabs in
-- their order, its flags word, its banner, and what the character took from the bank today (UTC).
with held as (
  select character_id, guild_id, rank_index, note, joined_at
  from "character".guild_member
  where character_id = any($1::bigint[])
),
-- Once for each guild, however many of the characters are in it.
counted as (
  select other.guild_id, count(*) as member_count
  from "character".guild_member as other
  where other.guild_id in (select guild_id from held)
  group by other.guild_id
)
select
  member.character_id,
  guild.guild_id,
  guild.guild_type,
  guild.name as guild_name,
  guild.message_of_the_day,
  guild.info_message,
  (extract(epoch from guild.created_at) * 1000)::bigint as created_ms,
  counted.member_count,
  member.rank_index,
  character.name,
  character.gender,
  character.class_id,
  character.path,
  character.level,
  (extract(epoch from character.last_saved_at) * 1000)::bigint as last_saved_ms,
  member.note,
  guild.bank_money,
  guild.flags,
  guild.banner,
  guild.influence,
  "character".bonus_used_today(guild.bonus_day, guild.bonus_used) as bonus_used,
  array(
    select tab.name
    from "character".guild_bank_tab as tab
    where tab.guild_id = guild.guild_id
    order by tab.tab
  ) as bank_tabs,
  coalesce(used.money_taken, 0) as money_taken,
  coalesce(used.repair_spent, 0) as repair_spent,
  coalesce(used.items_taken, '{0,0,0,0,0}') as items_taken
from held as member
join counted on counted.guild_id = member.guild_id
join "character".guild as guild on guild.guild_id = member.guild_id
join character on character.character_id = member.character_id
left join "character".guild_bank_use as used
  on used.guild_id = member.guild_id
  and used.character_id = member.character_id
  and used.day = (now() at time zone 'utc')::date
order by member.character_id, member.joined_at, member.guild_id;
