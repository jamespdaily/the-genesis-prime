-- Deletes the invites past their end that would stand in the way of a new one to the account
-- `$4`: those that wait for it, and one it sent the account `$2`. Only while the character `$1`
-- is the account `$2`'s and at the login `$3`. No account has the id 0, which names nobody.
delete from account_friend_invite as invite
where invite.expires_at <= now()
  and (
    invite.invitee_account_id = $4
    or (invite.inviter_account_id = $4 and invite.invitee_account_id = $2)
  )
  and exists (
    select 1
    from character
    where character.character_id = $1
      and character.account_id = $2
      and character.session_epoch = $3
  );
