// The async-test harness of the directory scenarios. It runs on the
// event loop of `moonbitlang/core/async`; the kernel harness runs the same
// scenarios on wasm-gc.

///|
async test "Discover a named actor: lookup gives a counter reference" {
  directory_discover_a_named_actor_lookup_gives_a_counter_reference()
}

///|
async test "Valid names and boundaries, and invalid names with their rule" {
  directory_valid_names_and_boundaries_and_invalid_names_with_their_rule()
}

///|
async test "Same name in separate directories: each lookup finds its own actor" {
  directory_same_name_in_separate_directories_each_lookup_finds_its_own_actor()
}

///|
async test "Replacement with the same name: old directories keep the old actor" {
  directory_replacement_with_the_same_name_old_directories_keep_the_old_actor()
}

///|
async test "Preserve an earlier directory: add and remove give new values" {
  directory_preserve_an_earlier_directory_add_and_remove_give_new_values()
}

///|
async test "Directory difference: A minus B, A minus empty and A minus A" {
  directory_directory_difference_a_minus_b_a_minus_empty_and_a_minus_a()
}

///|
async test "Compose across owner scopes: scope A ends, B's actor stays, the directory keeps both" {
  directory_compose_across_owner_scopes_scope_a_ends_b_s_actor_stays_the_directory_keeps_both()
}
