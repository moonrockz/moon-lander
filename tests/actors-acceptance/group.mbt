///|
/// Run `body` in a new task group and return its result. The task group of
/// `moonbitlang/core/async` gives no result, so this keeps the one of `body`.
async fn[X] with_group(body : async (@runtime.TaskGroup) -> X) -> X {
  let result : Ref[X?] = { val: None, }
  @runtime.with_task_group(group => result.val = Some(body(group)))
  result.val.unwrap()
}
