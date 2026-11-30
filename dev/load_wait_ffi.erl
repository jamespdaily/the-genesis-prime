%% What the wait load run needs of the runtime and no Gleam library exposes
%% (genesis_prime/load_wait): the messages waiting in each of a set of processes,
%% sampled by a process of its own in the server's node.
-module(load_wait_ffi).
-export([start_mailboxes/3, stop_mailboxes/0]).

start_mailboxes(_Find, _EveryMs, _ReadCap) ->
    error(not_built).

stop_mailboxes() ->
    error(not_built).
