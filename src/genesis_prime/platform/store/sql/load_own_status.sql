-- The player's own status at a load: the character's block of friend requests, its choice of the
-- guild holomark, its pick for the nameplate and the row of its account, the defaults where the
-- account has none.
select
  character.friend_requests_blocked,
  character.holomark,
  character.nameplate_guild_id,
  account_social.display_name,
  coalesce(account_social.public_note, '') as public_note,
  coalesce(account_social.presence, 0) as presence,
  coalesce(account_social.ignores_strangers, false) as ignores_strangers,
  account_social.busy_reply
from character
left join account_social on account_social.account_id = character.account_id
where character.character_id = $1;
