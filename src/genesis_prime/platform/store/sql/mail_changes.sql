-- What a list of the mail of the character `$1` says beside the mail itself: the ids in the list
-- `$2`, ascending, that are no longer its due mail, and the milliseconds until the next mail to
-- it is due or one to or from it runs out (-1 when none will). It changes nothing and takes no
-- lock.
select
  coalesce((
    select array_agg(held.mail_id order by held.mail_id)
    from unnest($2::bigint[]) as held (mail_id)
    where not exists (
      select 1
      from character_mail as mail
      where mail.mail_id = held.mail_id
        and mail.recipient_id = $1
        and mail.deliver_at <= now()
        and (mail.expires_at is null or mail.expires_at > now())
    )
  ), '{}')::bigint[] as gone,
  coalesce((
    select ceil(extract(epoch from min(moment) - now()) * 1000)
    from (
      select deliver_at as moment
      from character_mail
      where recipient_id = $1 and deliver_at > now()
      union all
      select expires_at
      from character_mail
      where (recipient_id = $1 or sender_id = $1) and expires_at > now()
    ) as moments
  ), -1)::bigint as next_in_ms;
