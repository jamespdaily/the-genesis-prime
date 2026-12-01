-module(genesis_prime_writer_ffi).
-export([aliased_reply/0, give_up/1]).

%% A Gleam `Subject` whose owner is an alias of the calling process: a message sent through it
%% reaches the caller until `give_up` ends the alias, and is dropped by the runtime after.
aliased_reply() ->
    Alias = erlang:alias([explicit_unalias]),
    Tag = erlang:make_ref(),
    {{subject, Alias, Tag}, Alias}.

give_up(Alias) ->
    erlang:unalias(Alias),
    nil.
