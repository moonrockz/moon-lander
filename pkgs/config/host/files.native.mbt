///|
/// Add the answer to one request to the tree.
async fn answer(
  tree : @config.FileTree,
  request : @config.FileRequest,
  platform : @config.Platform,
) -> @config.FileTree {
  answer_with(tree, request, platform, native => {
    @fs.kind(native, follow_symlink=true)
  })
}

///|
/// Add the answer to one request to the tree, with `inspect` for the kind of
/// each path. Tests give an `inspect` that fails as a locked file does.
async fn answer_with(
  tree : @config.FileTree,
  request : @config.FileRequest,
  platform : @config.Platform,
  inspect : async (String) -> @fs.FileKind,
) -> @config.FileTree {
  match request {
    ReadFile(path) => {
      let native = path.to_native(platform)
      guard kind_of(native, inspect) is Some(Regular) else {
        return tree.with_missing(path)
      }
      tree.with_file(path, @fs.read_text(native))
    }
    ListDir(dir) => {
      let native = dir.to_native(platform)
      guard kind_of(native, inspect) is Some(Directory) else {
        return tree.with_missing(dir)
      }
      let entries : Array[@config.DirEntry] = []
      for name in @fs.readdir(native, include_hidden=true, sort=true) {
        // The entry name stays as the system gives it. Only a candidate name
        // has to form a file-tree path, so an odd unrelated name is no error.
        let path = native_join(native, name, platform)
        if entry_kind(path, inspect) is Some(kind) {
          entries.push({ name, kind, })
        }
      }
      tree.with_listing(dir, entries)
    }
  }
}

///|
/// The kind of the file at `native`, through symbolic links, or `None` when
/// nothing is there: the path, or a directory on it, does not exist, or a link
/// points nowhere. Other errors, such as a missing permission, pass out, so an
/// inaccessible file is never reported as absent.
async fn kind_of(
  native : String,
  inspect : async (String) -> @fs.FileKind,
) -> @fs.FileKind? {
  Some(inspect(native)) catch {
    @os_error.OsError(NotFound | NotDirectory, ..) => None
    error => raise error
  }
}

///|
/// The kind of the listed entry at `native`, or `None` when it no longer
/// exists or is a link that points nowhere. An entry that the system cannot inspect, such as a file that another
/// process locks, is `Inaccessible`, so it does not stop the listing. The load
/// reads it only when it is a candidate, and that read reports the error.
async fn entry_kind(
  native : String,
  inspect : async (String) -> @fs.FileKind,
) -> @config.EntryKind? {
  let kind = kind_of(native, inspect) catch {
    @os_error.OsError(_) => return Some(Inaccessible)
    error => raise error
  }
  match kind {
    Some(Regular) => Some(File)
    Some(Directory) => Some(Directory)
    Some(_) => Some(Other)
    None => None
  }
}

///|
/// The operating system that runs the program. A platform that the async
/// runtime adds later is Unix-like, so it uses the POSIX path rules of Linux.
fn running_platform() -> @config.Platform {
  match @async.platform {
    MacOS => MacOs
    Windows => Windows
    _ => Linux
  }
}

///|
/// The native path of the entry `name` in the native directory `dir`.
fn native_join(
  dir : String,
  name : String,
  platform : @config.Platform,
) -> String {
  let separator = match platform {
    Windows => "\\"
    Linux | MacOs => "/"
  }
  if dir.has_suffix("/") || dir.has_suffix("\\") {
    dir + name
  } else {
    dir + separator + name
  }
}
