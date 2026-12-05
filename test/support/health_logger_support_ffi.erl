%% What the health tests do to Erlang's logger and to the health handler's callback: calls of the
%% callback with events of every shape, a handler of the test's own that counts only the lines of
%% the test's own domain, the changes test 24 makes to the logger's settings, and a guardian that
%% puts the node's logger settings back. No timer and no timed receive.
-module(health_logger_support_ffi).
-export([boot_reason/3, deliver/2, deliver_odd/2, deliver_without/2,
         add_handler_without_counters/2, add_handler/4, add_domain_filter/2, give_counters/2,
         remove_handler/1, listed_times/1, handler_config/2, set_handler_level/2,
         add_handler_filter/3, remove_handler_filter/2, restore_domain_filter/2,
         replace_handler_filter/4, add_primary_probe/2, remove_primary_filter/1,
         replace_primary_filter/3, set_module_level/1, unset_module_level/1,
         log_in_domain/3, hold_logger/0, release_logger/1,
         remove_handler_when_owner_ends/1]).

-define(FILTER_ID, only_here).

%% A reason the logger gives when it refuses a handler, built here so a test holds the term the
%% logger would give, with a counters reference in it where a careless text would print it.
boot_reason(already_exist, Id, _Counters) -> {already_exist, Id};
boot_reason(invalid_handler, _Id, _Counters) ->
    {invalid_handler, {function_not_exported, {some_module, log, 2}}};
boot_reason(other_tuple, _Id, Counters) -> {something_else, #{counters => Counters}};
boot_reason(a_map, _Id, Counters) -> #{counters => Counters}.

%% The callback, given a good event of this level.
deliver(Level, Counters) ->
    outcome(fun() -> genesis_prime_health_ffi:log(event(level(Level)), config(Counters)) end).

%% The callback, given an event that lacks what it reads or holds what it cannot use.
deliver_odd(no_level, Counters) ->
    outcome(fun() -> genesis_prime_health_ffi:log(#{msg => {string, "x"}, meta => #{}}, config(Counters)) end);
deliver_odd(bad_level, Counters) ->
    outcome(fun() -> genesis_prime_health_ffi:log(#{level => loud, msg => {string, "x"}, meta => #{}}, config(Counters)) end);
deliver_odd(no_message, Counters) ->
    outcome(fun() -> genesis_prime_health_ffi:log(#{level => warning, meta => #{}}, config(Counters)) end);
deliver_odd(not_a_map, Counters) ->
    outcome(fun() -> genesis_prime_health_ffi:log(not_an_event, config(Counters)) end).

%% The callback, given a good event and a config that holds no usable counters.
deliver_without(Missing, Level) ->
    Config = case Missing of
                 no_counters -> #{config => #{}};
                 no_config -> #{};
                 counters_not_a_reference -> #{config => #{counters => not_counters}}
             end,
    outcome(fun() -> genesis_prime_health_ffi:log(event(level(Level)), Config) end).

event(Level) -> #{level => Level, msg => {string, "a line"}, meta => #{}}.

config(Counters) -> #{config => #{counters => Counters}}.

outcome(Fun) ->
    try {returned, text(Fun())}
    catch Class:Reason -> {raised, text({Class, Reason})}
    end.

text(Term) -> unicode:characters_to_binary(io_lib:format("~0p", [Term])).

level(<<"all">>) -> all;
level(<<"debug">>) -> debug;
level(<<"info">>) -> info;
level(<<"notice">>) -> notice;
level(<<"warning">>) -> warning;
level(<<"error">>) -> error;
level(<<"critical">>) -> critical;
level(<<"alert">>) -> alert;
level(<<"emergency">>) -> emergency.

%% The filter that keeps every line of other domains out of a handler: it stops the events whose
%% domain is not exactly [Domain] and ignores the others, so the handler's own default (log)
%% lets those through.
domain_filter(Domain) -> {fun logger_filters:domain/2, {stop, not_equal, [Domain]}}.

%% A handler with the health callback and no counters in its config, with the domain filter and
%% the default `stop`, so it sees only the test's own lines.
add_handler_without_counters(Id, Domain) ->
    ok = logger:add_handler(Id, genesis_prime_health_ffi,
                            #{config => #{}, filter_default => log,
                              filters => [{?FILTER_ID, domain_filter(Domain)}]}),
    nil.

%% A handler with the module's callback and these counters and the test's domain filter.
add_handler(Id, Module, Counters, Domain) ->
    ok = logger:add_handler(Id, Module,
                            #{config => #{counters => Counters},
                              filters => [{?FILTER_ID, domain_filter(Domain)}]}),
    nil.

%% Adds the domain filter to a handler that `install` added.
add_domain_filter(Id, Domain) ->
    ok = logger:add_handler_filter(Id, ?FILTER_ID, domain_filter(Domain)),
    nil.

%% Replaces the handler's config with one that holds these counters. The callback reads the
%% counters from the config the logger gave it with the event, so a line that passed the handler
%% before its filter stood is counted in the counters the handler held then, not in these.
give_counters(Id, Counters) ->
    ok = logger:set_handler_config(Id, config, #{counters => Counters}),
    nil.

remove_handler(Id) ->
    _ = logger:remove_handler(Id),
    nil.

%% How many times the logger lists the id.
listed_times(Id) ->
    length([Listed || Listed <- logger:get_handler_ids(), Listed =:= Id]).

%% The handler's module as text and whether its config holds these counters.
handler_config(Id, Counters) ->
    {ok, #{module := Module} = Config} = logger:get_handler_config(Id),
    Held = case maps:get(config, Config, #{}) of
               #{counters := Counters} -> true;
               _ -> false
           end,
    {atom_to_binary(Module), Held}.

set_handler_level(Id, Level) ->
    ok = logger:set_handler_config(Id, level, level(Level)),
    nil.

%% A second handler filter under an id the rule does not know.
add_handler_filter(Id, FilterId, Domain) ->
    ok = logger:add_handler_filter(Id, FilterId, {fun logger_filters:domain/2, {log, super, [Domain]}}),
    nil.

%% The known filter's id with another function, with an anonymous fun that calls the same
%% function with the same arguments, or with the same function and other arguments.
remove_handler_filter(Id, FilterId) ->
    ok = logger:remove_handler_filter(Id, FilterId),
    nil.

%% The domain filter put back as the test added it, whatever stands under its id now.
restore_domain_filter(Id, Domain) ->
    _ = logger:remove_handler_filter(Id, ?FILTER_ID),
    ok = logger:add_handler_filter(Id, ?FILTER_ID, domain_filter(Domain)),
    nil.

replace_handler_filter(Id, other_function, _Domain, _Other) ->
    replace_handler_filter(Id, {fun logger_filters:level/2, {log, eq, emergency}});
replace_handler_filter(Id, anonymous_function, Domain, _Other) ->
    replace_handler_filter(Id, {fun(Event, Arguments) -> logger_filters:domain(Event, Arguments) end,
                                {stop, not_equal, [Domain]}});
replace_handler_filter(Id, other_arguments, _Domain, Other) ->
    replace_handler_filter(Id, {fun logger_filters:domain/2, {stop, not_equal, [Other]}}).

replace_handler_filter(Id, Filter) ->
    ok = logger:remove_handler_filter(Id, ?FILTER_ID),
    ok = logger:add_handler_filter(Id, ?FILTER_ID, Filter),
    nil.

%% A primary filter of the test's own that ignores every event (no event has this domain).
add_primary_probe(FilterId, Domain) ->
    ok = logger:add_primary_filter(FilterId, {fun logger_filters:domain/2, {stop, equal, [Domain]}}),
    nil.

%% The probe re-added with another function or with other arguments.
remove_primary_filter(FilterId) ->
    ok = logger:remove_primary_filter(FilterId),
    nil.

replace_primary_filter(FilterId, other_function, _Other) ->
    replace_primary_filter(FilterId, {fun logger_filters:level/2, {log, eq, emergency}});
replace_primary_filter(FilterId, other_arguments, Other) ->
    replace_primary_filter(FilterId, {fun logger_filters:domain/2, {stop, equal, [Other]}}).

replace_primary_filter(FilterId, Filter) ->
    ok = logger:remove_primary_filter(FilterId),
    ok = logger:add_primary_filter(FilterId, Filter),
    nil.

set_module_level(Module) ->
    ok = logger:set_module_level(Module, error),
    nil.

%% Logs one line of this level with the test's domain.
unset_module_level(Module) ->
    ok = logger:unset_module_level(Module),
    nil.

log_in_domain(Level, Domain, Text) ->
    logger:log(level(Level), "~ts", [Text], #{domain => [Domain]}),
    nil.

%% What a guardian puts back: the primary level and default, the primary filters, the module
%% levels, and the handlers the node holds now (the handlers a test adds are removed).
snapshot() ->
    #{level := Level, filter_default := Default, filters := Filters} = logger:get_primary_config(),
    #{level => Level, filter_default => Default, filters => Filters,
      module_levels => logger:get_module_level(), handlers => logger:get_handler_ids()}.

restore(#{level := Level, filter_default := Default, filters := Filters,
          module_levels := ModuleLevels, handlers := Handlers}) ->
    _ = logger:set_primary_config(level, Level),
    _ = logger:set_primary_config(filter_default, Default),
    #{filters := Now} = logger:get_primary_config(),
    _ = [logger:remove_primary_filter(Id) || {Id, _} = Filter <- Now, not lists:member(Filter, Filters)],
    _ = [logger:add_primary_filter(Id, Fun) || {Id, Fun} = Filter <- Filters,
                                               not lists:member(Filter, Now)],
    NowLevels = logger:get_module_level(),
    _ = [logger:unset_module_level(Module) || {Module, _} <- NowLevels,
                                              not lists:keymember(Module, 1, ModuleLevels)],
    _ = [logger:set_module_level(Module, Level1) || {Module, Level1} = Held <- ModuleLevels,
                                                    not lists:member(Held, NowLevels)],
    _ = [logger:remove_handler(Id) || Id <- logger:get_handler_ids(), not lists:member(Id, Handlers)],
    ok.

%% Holds the logger's settings as they are now, and starts a guardian that puts them back when
%% the calling process ends first (a failed assertion). The test calls `release_logger` at its
%% end, which puts them back and stops the guardian.
hold_logger() ->
    Held = snapshot(),
    Owner = self(),
    Guardian = spawn(fun() ->
                             Monitor = erlang:monitor(process, Owner),
                             receive
                                 {release, Owner} -> ok;
                                 {'DOWN', Monitor, process, Owner, _} -> restore(Held)
                             end
                     end),
    {Held, Guardian}.

release_logger({Held, Guardian}) ->
    restore(Held),
    Guardian ! {release, self()},
    nil.

%% Removes this handler when the calling process ends, for a test that is not serial and so
%% may not put back anything else.
remove_handler_when_owner_ends(Id) ->
    Owner = self(),
    _ = spawn(fun() ->
                      Monitor = erlang:monitor(process, Owner),
                      receive {'DOWN', Monitor, process, Owner, _} -> ok end,
                      _ = logger:remove_handler(Id)
              end),
    nil.
