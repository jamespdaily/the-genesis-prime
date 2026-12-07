%% What the health report reads from the runtime and no Gleam library gives: the counters, the
%% logger handler's callback, the logger's own settings, the schedulers' wall time and the VM's
%% memory, process count and uptime; and the look file's rename, which no library does without
%% the node's file server (`rename/2`).
%%
%% The counters are one OTP `counters` reference of six slots that no process owns: every logging
%% process adds to the first three, the sampler reads them and owns the other three.
%%
%%     1 warning lines          4 the report's sequence number
%%     2 error lines            5 the sampler's generation
%%     3 critical, alert and    6 the latch `lost`: 0, or 1 once a coverage check has failed
%%       emergency lines
%%
%% Every name that leaves this module is a binary made from an atom, so no atom is made from
%% text and no term is read.
-module(genesis_prime_health_ffi).

-export([new_counters/0, handler_id/0, log/2, counts/1, next_seq/1, next_generation/1,
         is_lost/1, set_lost/1, read_logger/2, install_handler/2, boot_error_text/2,
         read_schedulers/0, enable_wall_time/0, uptime_ms/0, vm/0, children/2, rename/2]).

-define(WARNING, 1).
-define(ERROR, 2).
-define(CRITICAL_OR_WORSE, 3).
-define(SEQ, 4).
-define(GENERATION, 5).
-define(LOST, 6).

new_counters() ->
    counters:new(6, [write_concurrency]).

handler_id() ->
    genesis_prime_health_log.

%% The handler's callback. OTP removes a handler whose callback raises (`logger_backend.erl`),
%% which would lose every later count, so this returns ok for an event it cannot read and for a
%% config that holds no counters. Only the `badarg` that `counters` gives for a term that is not
%% a counters reference is met; anything else is a defect and shows.
log(#{level := Level}, #{config := #{counters := Counters}}) ->
    case slot(Level) of
        none -> ok;
        Slot ->
            try counters:add(Counters, Slot, 1)
            catch error:badarg -> ok
            end
    end;
log(_Event, _Config) ->
    ok.

slot(warning) -> ?WARNING;
slot(error) -> ?ERROR;
slot(critical) -> ?CRITICAL_OR_WORSE;
slot(alert) -> ?CRITICAL_OR_WORSE;
slot(emergency) -> ?CRITICAL_OR_WORSE;
slot(_) -> none.

counts(Counters) ->
    {counts,
     counters:get(Counters, ?WARNING),
     counters:get(Counters, ?ERROR),
     counters:get(Counters, ?CRITICAL_OR_WORSE)}.

next_seq(Counters) ->
    next(Counters, ?SEQ).

next_generation(Counters) ->
    next(Counters, ?GENERATION).

%% Only the sampler, one process at a time, takes these two, so the add and the read cannot
%% interleave with another taker.
next(Counters, Slot) ->
    counters:add(Counters, Slot, 1),
    counters:get(Counters, Slot).

is_lost(Counters) ->
    counters:get(Counters, ?LOST) =/= 0.

set_lost(Counters) ->
    counters:put(Counters, ?LOST, 1),
    nil.

%% Adds the handler with this module's callback and the counters in its config. The logger's
%% refusal is passed on as it is: `{already_exist, Id}` or `{invalid_handler, ..}`.
install_handler(Id, Counters) ->
    case logger:add_handler(Id, ?MODULE, #{config => #{counters => Counters}}) of
        ok -> {ok, nil};
        {error, Reason} -> {error, Reason}
    end.

%% What a refusal says: the handler's id and the reason's tag, and no value of the handler's
%% config, which the logger may hold in the reason.
boot_error_text(Id, Reason) ->
    unicode:characters_to_binary(
      io_lib:format("The health handler ~ts was not added (~ts), so the report has no log counts",
                    [atom_to_binary(Id), reason_tag(Reason)])).

reason_tag(Reason) when is_tuple(Reason), tuple_size(Reason) > 0, is_atom(element(1, Reason)) ->
    atom_to_binary(element(1, Reason));
reason_tag(_) ->
    <<"a reason without a tag">>.

%% What the logger holds that decides whether a warning reaches the handler `Id` with these
%% counters, as the Gleam `LoggerView`. A level or a filter outside what the types hold is
%% `unreadable`, which the report shows as no log counts.
read_logger(Id, Counters) ->
    try
        #{level := Level, filter_default := Default, filters := Filters} = logger:get_primary_config(),
        {logger_view,
         lists:member(Id, logger:get_handler_ids()),
         handler_view(Id, Counters),
         {primary_view, level(Level), action(Default), filters(Filters)},
         module_level_stops_warning()}
    catch throw:outside_the_types -> unreadable
    end.

%% A module level replaces the primary level for the events of its module
%% (`logger_config.erl:56-72`), so only one above warning can stop a warning. A lower one (the
%% `ssl` application sets `ssl_logger` to debug when it starts, `ssl_app.erl:51-52`) lets more
%% through, never fewer, and is no reason to doubt a count.
module_level_stops_warning() ->
    lists:any(fun({_Module, Level}) -> not admits_warning(Level) end, logger:get_module_level()).

admits_warning(all) -> true;
admits_warning(debug) -> true;
admits_warning(info) -> true;
admits_warning(notice) -> true;
admits_warning(warning) -> true;
admits_warning(_) -> false.

handler_view(Id, Counters) ->
    case logger:get_handler_config(Id) of
        {error, _} -> none;
        {ok, #{module := Module, level := Level, filter_default := Default, filters := Filters} = Config} ->
            {some, {handler_view,
                    atom_to_binary(Module),
                    ours(Config, Counters),
                    level(Level),
                    action(Default),
                    filters(Filters)}};
        {ok, _} -> throw(outside_the_types)
    end.

ours(#{config := #{counters := Held}}, Counters) -> Held =:= Counters;
ours(_, _) -> false.

level(all) -> level_all;
level(debug) -> level_debug;
level(info) -> level_info;
level(notice) -> level_notice;
level(warning) -> level_warning;
level(error) -> level_error;
level(critical) -> level_critical;
level(alert) -> level_alert;
level(emergency) -> level_emergency;
level(none) -> level_none;
level(_) -> throw(outside_the_types).

action(log) -> log;
action(stop) -> stop;
action(_) -> throw(outside_the_types).

filters(Filters) ->
    [filter(Filter) || Filter <- Filters].

%% A filter is `{Id, {Fun, Args}}` with an arity-2 fun. The fun is told by its module, name and
%% arity, which for a local named fun are its own and for an anonymous fun a generated name; the
%% arguments are one line of text, compared by the rule and dropped, since they may hold
%% anything.
filter({Id, {Fun, Args}}) when is_atom(Id), is_function(Fun, 2) ->
    {module, Module} = erlang:fun_info(Fun, module),
    {name, Name} = erlang:fun_info(Fun, name),
    {arity, Arity} = erlang:fun_info(Fun, arity),
    {filter,
     atom_to_binary(Id),
     atom_to_binary(Module),
     atom_to_binary(Name),
     Arity,
     unicode:characters_to_binary(io_lib:format("~0P", [Args, 12]))};
filter(_) ->
    throw(outside_the_types).

%% The online count and the schedulers' wall time, `none` while the flag is not yet on. Every
%% entry is passed; the Gleam side keeps those that are online in both readings.
read_schedulers() ->
    Online = erlang:system_info(schedulers_online),
    case erlang:statistics(scheduler_wall_time) of
        undefined -> {reading, Online, none};
        Times -> {reading, Online, {some, Times}}
    end.

%% Turns the wall time on for as long as the calling process lives: each process that enables
%% it is counted, and the flag goes off when the last of them ends.
enable_wall_time() ->
    _ = erlang:system_flag(scheduler_wall_time, true),
    nil.

%% The VM's uptime in milliseconds.
uptime_ms() ->
    {UptimeMs, _SinceLast} = erlang:statistics(wall_clock),
    UptimeMs.

%% The VM's uptime in milliseconds, its memory in use in bytes and its process count.
vm() ->
    {uptime_ms(), erlang:memory(total), erlang:system_info(process_count)}.

%% The number of active children of the supervisor at `Pid`: the `active` entry of its answer to
%% `count_children`, the request `supervisor:count_children/1` makes. That function calls with
%% `infinity` (`supervisor.erl:871-872`), so a supervisor that never answers would hold the
%% caller for good; this call gives up after `BoundMs`. An exit of the call (no such process, the
%% supervisor ending while asked, no answer in time) is no answer. OTP 29's call monitors through
%% an alias it drops on the timeout, so an answer that comes late is not delivered to the caller
%% (`gen.erl:252-257`). The caller asks only a factory supervisor, which answers this request.
children(Pid, BoundMs) ->
    try gen_server:call(Pid, count_children, BoundMs) of
        Answer when is_list(Answer) ->
            case lists:keyfind(active, 1, Answer) of
                {active, Active} when is_integer(Active) -> {ok, Active};
                _ -> {error, nil}
            end;
        _ -> {error, nil}
    catch
        exit:_ -> {error, nil}
    end.

%% The posix errors that simplifile's `FileError` has a constructor for, as atoms (the constructor
%% `Eisdir` is the atom `eisdir`). Another error is `{unknown, Upper}`, as simplifile gives it
%% (`simplifile_erl.erl`, `posix_result/1`, where this list is a private macro).
-define(POSIX_ERRORS,
        [eacces, eagain, ebadf, ebadmsg, ebusy, edeadlk, edeadlock, edquot, eexist, efault,
         efbig, eftype, eintr, einval, eio, eisdir, eloop, emfile, emlink, emultihop,
         enametoolong, enfile, enobufs, enodev, enolck, enolink, enoent, enomem, enospc, enosr,
         enostr, enosys, enotblk, enotdir, enotsup, enxio, eopnotsupp, eoverflow, eperm, epipe,
         erange, erofs, espipe, esrch, estale, etxtbsy, exdev]).

%% Moves the file at `From` onto the name `To` in one step, and gives `{ok, nil}` or
%% `{error, FileError}`. `simplifile:rename_file/2` calls `file:rename/2`, which asks the node's
%% file server, so a mount that hangs would hold every file call of the node behind it; a raw
%% write does not. `prim_file:rename/2` runs in the caller on a dirty IO thread, as a raw write
%% does: measured on OTP 29.1.3 with `file_server_2` suspended, it returned while `file:rename/2`
%% waited (`look_file_test`, "a write completes while the node's file server is held"). It is
%% OTP's own module: the server's handler calls it (`file_server.erl:120-121`) after
%% `file:rename/2` has asked the server (`file.erl:571-572`). It gives `ok` or `{error, Reason}`
%% with an atom, which a path no string could hold (a NUL byte) also gives as `badarg`.
rename(From, To) ->
    case prim_file:rename(From, To) of
        ok -> {ok, nil};
        {error, Reason} when is_atom(Reason) -> {error, file_error(Reason)}
    end.

file_error(Reason) ->
    case lists:member(Reason, ?POSIX_ERRORS) of
        true -> Reason;
        false -> {unknown, string:uppercase(atom_to_binary(Reason))}
    end.
