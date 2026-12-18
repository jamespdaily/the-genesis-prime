-- The key bindings a player saves in the client's keybind window, kept as the client sent them
-- (opcode.0x56f), and the kind of set the player chose to use.
--
-- A set is one row for each input action the player bound: the action's id (a row of the client's
-- InputAction table, 14 bits in the message) and the twelve numbers the client sent with it, in
-- the order it sent them. The server reads none of the twelve, so a check holds only their
-- count and their 32-bit range. The account keeps one set that every character of it shares, and
-- each character keeps its own. Whether an action id is a row of the client's table is judged
-- before a save, not here. A saved set replaces the earlier one whole, so a set that was never
-- saved, or was saved empty, has no row.
--
-- The kind says which of the two sets the character uses: 3 for the account's and 4 for its own,
-- as the client numbers them in opcode.0x571. A character that never chose one uses the account's.
create table account.account_key_binding (
  account_id bigint not null,
  action_id integer not null,
  words bigint[] not null,
  constraint account_key_binding_pkey primary key (account_id, action_id),
  constraint account_key_binding_account_exists
    foreign key (account_id) references account.account (account_id) on delete cascade,
  constraint account_key_binding_action_id_fits_14_bits
    check (action_id between 0 and 16383),
  constraint account_key_binding_words_fit_32_bits
    check (
      cardinality(words) = 12
      and array_position(words, null) is null
      and 0 <= all (words)
      and 4294967295 >= all (words)
    )
);

create table "character".character_key_binding (
  character_id bigint not null,
  action_id integer not null,
  words bigint[] not null,
  constraint character_key_binding_pkey primary key (character_id, action_id),
  constraint character_key_binding_character_exists
    foreign key (character_id) references "character"."character" (character_id) on delete cascade,
  constraint character_key_binding_action_id_fits_14_bits
    check (action_id between 0 and 16383),
  constraint character_key_binding_words_fit_32_bits
    check (
      cardinality(words) = 12
      and array_position(words, null) is null
      and 0 <= all (words)
      and 4294967295 >= all (words)
    )
);

alter table "character"."character" add column input_key_set integer not null default 3;

alter table "character"."character"
  add constraint character_input_key_set_is_3_or_4
    check (input_key_set in (3, 4));

comment on table account.account_key_binding is
  'The key bindings an account saved, one row for each input action bound; every character of the account uses them while its kind is 3.';
comment on column account.account_key_binding.action_id is
  'The InputAction row the binding is for, as the client''s table numbers it.';
comment on column account.account_key_binding.words is
  'The twelve numbers the client sent with the action, in its order: the device, the key code and the modifier of each of three inputs, then three it writes as 0.';
comment on table "character".character_key_binding is
  'The key bindings one character saved, one row for each input action bound; the character uses them while its kind is 4.';
comment on column "character".character_key_binding.action_id is
  'The InputAction row the binding is for, as the client''s table numbers it.';
comment on column "character".character_key_binding.words is
  'The twelve numbers the client sent with the action, in its order: the device, the key code and the modifier of each of three inputs, then three it writes as 0.';
comment on column "character"."character".input_key_set is
  'Which key set the character uses: 3 for the account''s, 4 for its own; 3 until the player chooses.';
