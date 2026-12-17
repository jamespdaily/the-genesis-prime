-- The second half of passing a channel's ownership: the member `$2` of the channel `$1` becomes its
-- owner and no longer a moderator, as an owner is never one. It gives the member's id, one row
-- when the member is in the channel and none otherwise. It runs after change_chat_channel.sql
-- (action 1) answered 0, in the same transaction, when the channel has no owner.
update character_chat_member
set is_owner = true, is_moderator = false
where channel_id = $1 and character_id = $2
returning character_id;
