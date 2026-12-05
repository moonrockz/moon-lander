///|
extern "C" fn ignore_console_signals() = "moonlander_worker_ignore_signals"

///|
/// The largest call limit. The host enforces its own limit, so the plugin in the worker
/// gets this one.
fn largest_limit() -> @lander_core.TimeLimit {
  @lander_core.TimeLimit::millis(2147483647) catch {
    _ => abort("the largest Int is a valid time limit")
  }
}

///|
/// The time between two looks at the wake flag of the plugin.
let wake_poll : Int32 = 50

///|
/// Why a worker stops serving.
#derive(Eq, Debug)
pub suberror WorkerError {
  /// The host sent a frame that is not a call.
  UnexpectedFrame(@plugins.FrameKind)
  /// The input ended in the middle of a frame.
  BrokenInput
}

///|
pub extend WorkerError with Eq::{equal, not_equal}

///|
pub extend WorkerError with @debug.Debug::{to_repr}

///|
/// Text for people that describes the error.
pub fn WorkerError::message(self : WorkerError) -> String {
  match self {
    UnexpectedFrame(kind) =>
      "the host sent a frame of the kind \{kind.name()}; a worker reads only calls"
    BrokenInput => "the input of the worker ended in the middle of a frame"
  }
}

///|
pub impl Show for WorkerError with fn output(self, logger) {
  logger.write_string(self.message())
}

///|
/// Serve `plugin` to the host on standard input and output, until the host closes
/// standard input. It first makes the process ignore the console interrupt and the
/// termination signal, so the host decides when the worker ends: the stub ignores them,
/// and core async no longer takes them as a cancellation of the program.
///
/// Standard output belongs to the frames: other text there breaks the connection.
/// Standard error is free, and the host logs each line. The plugin gets the largest
/// call limit, because the host enforces its own limit.
pub async fn serve(
  plugin : &@plugins.Plugin,
  frame_limit~ : @plugins.FrameLimit = @plugins.FrameLimit::default(),
) -> Unit {
  // The stub first, so no signal gets the default action after core async unblocks it.
  ignore_console_signals()
  @signal.set_global_cancellation_signals([])
  serve_on(plugin, @stdio.stdin, @stdio.stdout, frame_limit)
}

///|
/// The serve loop over any input and output.
async fn serve_on(
  plugin : &@plugins.Plugin,
  input : &@io.BinaryReader,
  output : &@io.BinaryWriter,
  limit : @plugins.FrameLimit,
) -> Unit {
  let writer = @channel.FrameWriter::new(output)
  let entries : Array[@plugins.Frame] = []
  let log = @plugins.PluginLog::new((level, text) => {
    entries.push(Log(level, text))
  })
  plugin.connect(log, largest_limit(), transport => {
    @async.with_task_group(group => {
      if transport.wake_flag() is Some(flag) {
        group.spawn_bg(no_wait=true, () => {
          while true {
            @async.sleep(wake_poll)
            if flag.take() {
              writer.send(Wake)
            }
          }
        })
      }
      while true {
        let frame = @channel.read_frame(input, limit) catch {
          @io.ReaderError::UnexpectedEof => raise BrokenInput
          error => raise error
        }
        match frame {
          None => break
          Some(Call(operation, request)) => {
            let response = transport.call(operation, request) catch {
              fault =>
                { status: Failure, body: @utf8.encode(fault_text(fault)), }
            }
            for entry in entries {
              writer.send(entry)
            }
            entries.clear()
            writer.send(Reply(response.status, response.body))
          }
          Some(other) => raise UnexpectedFrame(other.kind())
        }
      }
    })
  })
}

///|
/// The text of a fault of the plugin in the worker.
fn fault_text(fault : Error) -> String {
  match fault {
    @plugins.TransportFault::Trapped(_) as fault => fault.message()
    @plugins.TransportFault::LimitReached(_) as fault => fault.message()
    @plugins.TransportFault::MemoryLimitReached as fault => fault.message()
    @plugins.TransportFault::Denied(..) as fault => fault.message()
    @plugins.TransportFault::Lost(_) as fault => fault.message()
    error => error.to_string()
  }
}
