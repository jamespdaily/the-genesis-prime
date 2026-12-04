-module(soak_log_filter_test_ffi).
-export([log_state/1]).

%% Logs an error report whose state holds a connection's options with this password, as a
%% crashed database process's report does. The marker names the test's own events among the
%% other tests' lines.
log_state(Password) ->
    logger:error(#{label => {soak_filter_test, state},
                   report => #{marker => <<"soak-filter-test">>,
                               state => {state, #{user => <<"postgres">>,
                                                  password => Password}}}}),
    nil.
