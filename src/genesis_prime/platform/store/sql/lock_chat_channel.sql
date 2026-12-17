-- Takes the channel's row lock until the transaction ends, so a leave, a kick or any other change
-- to the channel's members runs after the one before it and the statement that follows
-- (leave_chat_channel.sql, change_chat_channel.sql, promote_chat_owner.sql) takes its snapshot
-- once the lock is held. The lock is `no key update`, which the insert of a member row (its
-- foreign key check takes `for key share`) does not wait for but which a join to the name waits
-- for (join_or_create_chat_channel.sql), and which the delete of a member's character takes first
-- (lock_character_chat_channels.sql), so a join cannot add a member to a channel its last member
-- is leaving. No row means no such channel, which the statement that follows answers.
select channel_id
from character_chat_channel
where channel_id = $1
for no key update;
