///|
test "keep diagnostics from the application and failed helper tests" {
  let start =
    #|----- BEGIN MOON TEST RESULT -----
    #|{"type":"start","file":"helper.mbt","index":0,"typed_results":true}
    #|----- END MOON TEST RESULT -----
    #|
  let failure =
    #|----- BEGIN MOON TEST RESULT -----
    #|{"type":"result","file":"helper.mbt","index":0,"message":"boom","outcome":"panic"}
    #|----- END MOON TEST RESULT -----
    #|
  let output = "unexpected\n" + start + failure
  assert_eq(application_stderr(start + output, file="helper.mbt"), output)
  assert_eq(application_stderr(start, file="other.mbt"), start)
  assert_eq(application_stderr(output, file="helper.mbt"), output)
}
