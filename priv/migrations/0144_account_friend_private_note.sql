-- The note a player writes on an account friend, kept on the player's own side of the
-- friendship.

alter table account.account_friendship
  add column private_note text not null default '',
  add constraint account_friendship_private_note_fits_the_client
    check (char_length(private_note) <= 64 and private_note !~ '[\r\n]');

comment on column account.account_friendship.private_note is
  'The note only the owner of the row sees; at most 64 characters (the client''s text rule 19).';
