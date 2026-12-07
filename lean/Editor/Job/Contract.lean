import Editor.Evaluation.Model
import Editor.File.Model
import Editor.Fuzzy.Contract
import Editor.Grep.Model
import Editor.Job
import Editor.Process.Model
import Editor.SyntaxTree.Registration.Model

/-!
# The contract of the job port

What every implementation of the job port (`Editor/Job.lean`) does, as one
list of properties. A property is a job that returns whether it held, so the
same list runs three ways:

- against the pure model (`Editor/Job/Model.lean`), by `model-test`;
- against the runner over the fake clock (`Editor/Job/Runner.lean`,
  `Editor/Job/Fake.lean`), by `model-test`;
- against the runner over the Rust library's timer service
  (`Editor/Job/Real.lean`), by `contract-test`.

That is what keeps the model, the fake clock and the library from drifting
apart.

The file requests have a list of their own, `fileProperties`, further down,
run the same three ways: against the model, against the runner over the
fake of the file service, and against the runner over the library's file
service on real files in a temporary directory. So do the process requests,
`processProperties`, at the end: against the model and the fake, which a
property's scripts tell what each command does, and against the library's
process service on real processes, each property in a temporary directory,
which is what shows those scripts true. And so do the watch requests,
`fileWatchProperties`, last: against the model and the fake, which each
property's scripts tell what each command changes on disk, and against the
library's watch service on real files, each property in a temporary
directory. A job's posts have a list of their own, `postProperties`, last:
against the model, and against the runner over the fake clock and over the
library's timer service, each with a host that records what it is handed.
The snapshot read has one too, `snapshotProperties`, last: against the
model, the runner over the fake clock and the runner over the library's
published table. A package's service has one of its own, `packageProperties`, last, run on
a rig (`PackageRig`): against the model of package services and against
the runner over the fake package service by `model-test`, and against the
runner over echo's crate by echo's linked test.
The grammar registration has one too, `grammarProperties`, after the fuzzy
request's, over the fixture grammar library (`GrammarFixture`): against the
model and the runner over the fake grammar service, each given a table that
describes the fixture library, and against the runner over the library's
syntax worker, which loads the built fixture library, so all three answer a
registration of its grammar with its name and each refusal alike.
The URL opener request has one too, `urlOpenerProperties`, before the
grammar registration's: against the model's opener, against the runner over
the fake clock given the opener's model, and against the runner given the
library's recording and failing openers, each read back for what it took.
The evaluation request has one too, `evaluationProperties`, after the URL
opener's: against the job model and against the runner over the fake clock
given a handler over the evaluation model, each with the contract's config
installed (`evaluationModel`). It reads no language: what Lean makes of an
input is the evaluation port's own contract (`Editor/Evaluation/Contract.lean`).
The fuzzy request has one too, `fuzzyProperties`, after them: against the
model, against the runner over the fake clock given the fuzzy model's
handler, and against the runner given the library's binding. What needs
equality (that the request registers no wait and moves no clock) is
checked against the model and the fake alone
(`ModelTest.jobModelChecks`, `runnerChecks`).

Every property is an inequality. A real clock only promises "not before": a
wait may return late, and time passes between two requests. So nothing here
says a clock reads exactly some instant, and durations are 0 to 3 ms, so the
run against the real clock takes milliseconds. What needs equality (that a
timer does not drift) is checked against the model alone, where the clock is
exact (`ModelTest.jobModelChecks`).

This module imports only the port. The list is plain data, jobs that have
not run, so it is a constant: nothing in it calls the library when the module
is initialised.
-/

namespace Editor.JobContract

/-- One property of the job port: a job that observes it. -/
structure Property where
  /-- What must hold, as a sentence; printed when it does not. -/
  name : String
  /-- Observes the property; `true` when it holds. A job that fails or is
  cancelled has not held. -/
  holds : JobM Bool

/-- The properties every implementation of the job port has. -/
def properties : List Property :=
  [{ name := "the clock does not go back across a wait",
     holds := do
       let before ← now
       sleep 1
       let between ← now
       waitUntil (between + 1)
       return before ≤ between && between ≤ (← now) },
    { name := "after a sleep the clock has moved by at least its duration, and a sleep of 0 returns"
      holds := do
        let before ← now
        sleep 3
        let after ← now
        sleep 0
        return before + 3 ≤ after && after ≤ (← now) },
    { name := "waitUntil an instant that has passed returns, and does not move the clock back"
      holds := do
        sleep 2
        let before ← now
        waitUntil 0
        waitUntil (before - 1)
        return before ≤ (← now) },
    { name := "after waitUntil the clock reads at least its deadline"
      holds := do
        let deadline := (← now) + 3
        waitUntil deadline
        return deadline ≤ (← now) },
    { name :=
        "a timer's third tick is not before its start plus three periods, with work between the ticks"
      holds := do
        let start ← now
        let timer ← Timer.every 2
        let timer ← timer.tick
        sleep 1
        let timer ← timer.tick
        sleep 1
        discard timer.tick
        return start + 6 ≤ (← now) },
    { name :=
        "a throw after a wait is caught by the job's own handler, with its message, and the job goes on to wait again"
      holds := do
        let caught ←
          try
            sleep 1
            throw "no thanks"
          catch message =>
            pure (message == "no thanks")
        sleep 1
        return caught }]

/-- Runs each of `properties` with `run` and returns the names of those that
did not hold. A property whose job failed or was cancelled has not held, and
is named with how it ended. -/
def failures (run : JobM Bool → IO (Job.Outcome Bool)) (properties : List Property) :
    IO (List String) :=
  properties.filterMapM fun property => do
    match ← run property.holds with
    | .finished true =>
      return none
    | .finished false =>
      return some property.name
    | .failed message =>
      return some s!"{property.name} (the job failed with `{message}`)"
    | .cancelled =>
      return some s!"{property.name} (the job was cancelled)"

/-! ## The file requests

A property of the file requests (`Editor/File.lean`) is the files there are
to start with, a job that is given the directory they are in and returns
whether it held, and every file that must be in that directory afterwards:
so a file that should not have been written, a temporary file left behind
among them, fails the property. Whoever runs the list makes the directory:
the model and the fake of the file service are given a made-up absolute
path, and the library's service a temporary directory.

A stamp is never compared with a literal: what a file's modification time
reads is the file system's. A property compares a stamp with another the
same run got, and a size with the file's length. No property needs two
writes of one length to have different stamps: a file system's clock has a
granularity, and inside it they do not. -/

/-- One property of the job port's file requests. -/
structure FileProperty where
  /-- What must hold, as a sentence; printed when it does not. -/
  name : String
  /-- The files there are to start with, each a name in the directory and
  its bytes. -/
  files : Array (String × ByteArray)
  /-- The directories there are to start with, each a name in the
  directory. -/
  directories : Array String := #[]
  /-- Observes the property, given the directory, an absolute path; `true`
  when it holds. A job that fails or is cancelled has not held. -/
  holds : System.FilePath → JobM Bool
  /-- Every file that must be in the directory afterwards, each a name and
  its bytes, in any order; a directory is named with no bytes. -/
  after : Array (String × ByteArray)

/-- A file with LF line endings: two- and four-byte characters. -/
def lfFile : ByteArray :=
  "héllo\nwörld\n😀\n".toUTF8

/-- The same lines with CRLF line endings. -/
def crlfFile : ByteArray :=
  "héllo\r\nwörld\r\n😀\r\n".toUTF8

/-- A file that is not UTF-8, with mixed endings: "a", a carriage return and
a line feed, "b", a line feed, the bytes `E9` and `FF`, the reserved code
point `U+10DC80` validly encoded, "😀", a carriage return alone, and "z",
with no final newline. Seventeen bytes. -/
def rawFile : ByteArray :=
  ⟨#[0x61, 0x0D, 0x0A, 0x62, 0x0A, 0xE9, 0xFF, 0xF4, 0x8D, 0xB2, 0x80, 0xF0, 0x9F, 0x98, 0x80, 0x0D,
      0x7A]⟩

/-- Another file, of another length: "wörld😀", a line feed and the byte
`FE`. Twelve bytes. -/
def otherFile : ByteArray :=
  ⟨#[0x77, 0xC3, 0xB6, 0x72, 0x6C, 0x64, 0xF0, 0x9F, 0x98, 0x80, 0x0A, 0xFE]⟩

/-- A file of `size` bytes, each "a" but for a NUL byte at `nul`. -/
def withNul (size nul : Nat) : ByteArray :=
  ⟨(Array.replicate size (0x61 : UInt8)).setIfInBounds nul 0⟩

/-- A limit no file here is over, for a load whose limit is not what its
property is about. -/
def roomy : Nat :=
  1000000

/-- Loads the file at `path`; a refusal fails the job, saying which. -/
def loaded (path : System.FilePath) (limit : Nat := roomy) : JobM File.Loaded := do
  match ← File.load path limit with
  | .ok file =>
    return file
  | .error error =>
    throw s!"the load of {path} was refused: {error.describe}"

/-- Saves `source` to `path`; a refusal fails the job, saying which. -/
def saved (source : File.Source) (path : System.FilePath) (expect : File.Expect) :
    JobM File.Stamp := do
  match ← File.save source path expect with
  | .ok stamp =>
    return stamp
  | .error error =>
    throw s!"the save to {path} was refused: {error.describe}"

/-- Whether a load of `path` under `limit` is refused with `error`. -/
def loadRefusedAs (error : FileError) (path : System.FilePath) (limit : Nat := roomy) : JobM Bool :=
  do
  match ← File.load path limit with
  | .ok _ =>
    return false
  | .error refusal =>
    return refusal == error

/-- Whether a save of `source` to `path` expecting `expect` is refused with
`error`. -/
def saveRefusedAs (error : FileError) (source : File.Source) (path : System.FilePath)
    (expect : File.Expect) : JobM Bool := do
  match ← File.save source path expect with
  | .ok _ =>
    return false
  | .error refusal =>
    return refusal == error

/-- Whether the stat `reply` is `expected`: the same stamp, or the same
refusal. -/
def statIs (reply expected : Except FileError File.Stamp) : Bool :=
  match reply, expected with
  | .ok stamp, .ok other => stamp == other
  | .error error, .error other => error == other
  | _, _ => false

/-- The round trip of a file holding `bytes`: loaded, saved to a second path
and saved over itself, with no edit between, it is byte for byte what it
was in both places. -/
def roundTrip (what : String) (bytes : ByteArray) : FileProperty where
  name :=
    s!"a file loaded and saved without edits is byte for byte what it was, saved to a second path and over itself: {what}"
  files := #[("a.txt", bytes)]
  holds root := do
    let file ← loaded (root / "a.txt")
    let copy ← saved (.held file.snapshot) (root / "b.txt") .absent
    let over ← saved (.held file.snapshot) (root / "a.txt") (.unchanged file.stamp)
    return file.stamp.size == bytes.size && copy.size == bytes.size && over.size == bytes.size
  after := #[("a.txt", bytes), ("b.txt", bytes)]

/-- The properties every implementation of the job port's file requests
has. -/
def fileProperties : List FileProperty :=
  [{  name :=
        "a stat answers a load's stamp, and after a save a stamp that differs and that the next save expects; nothing there is notFound, a directory notAFile and a relative path relativePath"
      files := #[("a.txt", rawFile), ("b.txt", otherFile)]
      holds := fun root => do
        let file ← loaded (root / "a.txt")
        let other ← loaded (root / "b.txt")
        let atLoad ← File.stat (root / "a.txt")
        let written ← saved (.held other.snapshot) (root / "a.txt") (.unchanged file.stamp)
        let afterSave ← File.stat (root / "a.txt")
        let again ←
          match afterSave with
          | .ok stamp =>
            saved (.held other.snapshot) (root / "a.txt") (.unchanged stamp)
          | .error error =>
            throw s!"the stat after the save was refused: {error.describe}"
        let missing ← File.stat (root / "none.txt")
        let directory ← File.stat root
        let relative ← File.stat "a.txt"
        return statIs atLoad (.ok file.stamp) && statIs afterSave (.ok written) &&
            written != file.stamp &&
            again.size == otherFile.size &&
            statIs missing (.error .notFound) &&
            statIs directory (.error .notAFile) &&
            statIs relative (.error .relativePath)
      after := #[("a.txt", otherFile), ("b.txt", otherFile)] }, roundTrip "LF line endings" lfFile,
    roundTrip "CRLF line endings" crlfFile,
    roundTrip
      "bytes that are not UTF-8, with mixed endings, a reserved code point, a four-byte character and no final newline"
      rawFile,
    { name :=
        "a load counts the file's line endings and changes none: line feeds alone, line feeds after a carriage return, both, and a carriage return alone as neither"
      files :=
        #[("lf.txt", lfFile), ("crlf.txt", crlfFile), ("mixed.txt", rawFile),
          ("cr.txt", "é\rb".toUTF8)]
      holds := fun root => do
        return (← loaded (root / "lf.txt")).endings == ⟨3, 0⟩ &&
            (← loaded (root / "crlf.txt")).endings == ⟨0, 3⟩ &&
            (← loaded (root / "mixed.txt")).endings == ⟨1, 1⟩ &&
            (← loaded (root / "cr.txt")).endings == ⟨0, 0⟩
      after :=
        #[("lf.txt", lfFile), ("crlf.txt", crlfFile), ("mixed.txt", rawFile),
          ("cr.txt", "é\rb".toUTF8)] },
    { name :=
        "a loaded stamp's size is the file's length in bytes, not its text's: three bytes, two of them not UTF-8, are three"
      files := #[("raw.txt", ⟨#[0x61, 0xFF, 0xE9]⟩)]
      holds := fun root => do
        return (← loaded (root / "raw.txt")).stamp.size == 3
      after := #[("raw.txt", ⟨#[0x61, 0xFF, 0xE9]⟩)] },
    { name :=
        "a file with a NUL byte at offset 7,999 is refused as binary, with the offset, and a file whose first NUL byte is at offset 8,000 loads"
      files := #[("early", withNul 8001 7999), ("late", withNul 8001 8000)]
      holds := fun root => do
        let early ← loadRefusedAs (.binary 7999) (root / "early")
        return early && (← loaded (root / "late")).stamp.size == 8001
      after := #[("early", withNul 8001 7999), ("late", withNul 8001 8000)] },
    { name :=
        "a file one byte over the limit is refused as too large, with its size and the limit, and at the limit it loads"
      files := #[("a.txt", rawFile)]
      holds := fun root => do
        let over ← loadRefusedAs (.tooLarge 17 16) (root / "a.txt") 16
        return over && (← loaded (root / "a.txt") 17).stamp.size == 17
      after := #[("a.txt", rawFile)] },
    { name :=
        "nothing at the path is not found, a directory is not a file, and a path that is not absolute is refused, for a load and for a save"
      files := #[("a.txt", rawFile)]
      holds := fun root => do
        let file ← loaded (root / "a.txt")
        let missing ← loadRefusedAs .notFound (root / "missing.txt")
        let directory ← loadRefusedAs .notAFile root
        let relative ← loadRefusedAs .relativePath "relative.txt"
        let saveRelative ←
          saveRefusedAs .relativePath (.held file.snapshot) "relative.txt" .whatever
        let saveDirectory ← saveRefusedAs .notAFile (.held file.snapshot) root .whatever
        return missing && directory && relative && saveRelative && saveDirectory
      after := #[("a.txt", rawFile)] },
    { name :=
        "a save that expects no file makes one, and one that expects none where there is one is refused as changed, with the stamp of the file there, which is as it was"
      files := #[("a.txt", rawFile), ("b.txt", otherFile)]
      holds := fun root => do
        let file ← loaded (root / "a.txt")
        let there ← loaded (root / "b.txt")
        let made ← saved (.held file.snapshot) (root / "new.txt") .absent
        let refused ←
          saveRefusedAs (.changed (some there.stamp)) (.held file.snapshot) (root / "b.txt") .absent
        return made.size == 17 && refused
      after := #[("a.txt", rawFile), ("b.txt", otherFile), ("new.txt", rawFile)] },
    { name :=
        "a file changed since it was loaded is not overwritten: a save with the stamp it was loaded with is refused as changed, with the stamp now on disk, and the file holds what changed it; saved again whatever is there, it holds what was loaded"
      files := #[("a.txt", rawFile), ("b.txt", otherFile)]
      holds := fun root => do
        let file ← loaded (root / "a.txt")
        let other ← loaded (root / "b.txt")
        let changed ← saved (.held other.snapshot) (root / "a.txt") .whatever
        let refused ←
          saveRefusedAs (.changed (some changed)) (.held file.snapshot) (root / "a.txt")
              (.unchanged file.stamp)
        -- The file is the other's still: twelve bytes, with its endings.
        let between ← loaded (root / "a.txt")
        let forced ← saved (.held file.snapshot) (root / "a.txt") .whatever
        return changed.size == 12 && refused && between.stamp == changed &&
            between.endings == ⟨1, 0⟩ &&
            forced.size == 17
      after := #[("a.txt", rawFile), ("b.txt", otherFile)] },
    { name :=
        "the stamp a save returns is accepted by the next save, and the stamp that one returns by the one after"
      files := #[("a.txt", rawFile)]
      holds := fun root => do
        let file ← loaded (root / "a.txt")
        let first ← saved (.held file.snapshot) (root / "c.txt") .absent
        let second ← saved (.held file.snapshot) (root / "c.txt") (.unchanged first)
        let third ← saved (.held file.snapshot) (root / "c.txt") (.unchanged second)
        return [first, second, third].all (·.size == 17)
      after := #[("a.txt", rawFile), ("c.txt", rawFile)] },
    { name :=
        "a save of a source that names no snapshot is refused before its path is looked at, and writes nothing: a snapshot the job never loaded, and one nothing published"
      files := #[("a.txt", rawFile)]
      holds := fun root => do
        let file ← loaded (root / "a.txt")
        let never : JobSnapshotId := ⟨file.snapshot.number + 1⟩
        -- The path is not absolute, which would be refused as that.
        let held ← saveRefusedAs .noSuchSnapshot (.held never) "relative.txt" .whatever
        let published ← saveRefusedAs .noSuchSnapshot (.snapshot ⟨0⟩) "relative.txt" .whatever
        let nothing ← saveRefusedAs .noSuchSnapshot (.held never) (root / "new.txt") .absent
        let unpublished ← saveRefusedAs .noSuchSnapshot (.snapshot ⟨0⟩) (root / "new.txt") .absent
        return held && published && nothing && unpublished
      after := #[("a.txt", rawFile)] },
    { name :=
        "a save into a directory that is not there is not found, once what it expects is met: expecting a file's stamp there is refused first, as changed with no file found"
      files := #[("a.txt", rawFile)]
      holds := fun root => do
        let file ← loaded (root / "a.txt")
        let absent ← saveRefusedAs .notFound (.held file.snapshot) (root / "none" / "a.txt") .absent
        let whatever ←
          saveRefusedAs .notFound (.held file.snapshot) (root / "none" / "a.txt") .whatever
        let expected ←
          saveRefusedAs (.changed none) (.held file.snapshot) (root / "none" / "a.txt")
              (.unchanged file.stamp)
        return absent && whatever && expected
      after := #[("a.txt", rawFile)] },
    { name :=
        "errors are values: after a load and a save are refused the job goes on, makes further requests, catches an error it threw itself from a refusal's description, and finishes"
      files := #[("a.txt", rawFile)]
      holds := fun root => do
        let .error missing ← File.load (root / "missing.txt") roomy | return false
        let file ← loaded (root / "a.txt")
        let .error taken ← File.save (.held file.snapshot) (root / "a.txt") .absent | return false
        let caught ←
          try
            throw missing.describe
          catch message =>
            pure (message == FileError.notFound.describe)
        let made ← saved (.held file.snapshot) (root / "b.txt") .absent
        sleep 1
        return missing == .notFound && taken == .changed (some file.stamp) && caught &&
            made.size == 17
      after := #[("a.txt", rawFile), ("b.txt", rawFile)] },
    { name :=
        "the stamp of a file is the stamp a load of it answers; of nothing it is none; a directory is refused as notAFile and a relative path as relativePath"
      files := #[("a.txt", rawFile)]
      holds := fun root => do
        let file ← loaded (root / "a.txt")
        let stamp ← File.stamp (root / "a.txt")
        let missing ← File.stamp (root / "missing.txt")
        let directory ← File.stamp root
        let relative ← File.stamp "relative.txt"
        return (match stamp with
            | .ok (some stamp) => stamp == file.stamp
            | _ => false) &&
            (match missing with
            | .ok none => true
            | _ => false) &&
            (match directory with
            | .error .notAFile => true
            | _ => false) &&
            match relative with
            | .error .relativePath => true
            | _ => false
      after := #[("a.txt", rawFile)] },
    { name :=
        "a limit no machine word holds is not cut down: under a limit of 2^64 + 1, which cut down to a 64-bit word is 1, a file of seventeen bytes loads"
      files := #[("a.txt", rawFile)]
      holds := fun root => do
        return (← loaded (root / "a.txt") (2 ^ 64 + 1)).stamp.size == 17
      after := #[("a.txt", rawFile)] },
    { name :=
        "a stamp with a number no machine word holds is no file's stamp: a save that expects the file's stamp with 2^64 added to its size, 2^32 to its nanoseconds or 2^64 to its seconds is refused as changed, with the file's stamp, and the file is as it was"
      files := #[("a.txt", rawFile), ("b.txt", otherFile)]
      holds := fun root => do
        let file ← loaded (root / "a.txt")
        let other ← loaded (root / "b.txt")
        let refusedFor (stamp : File.Stamp) : JobM Bool :=
          saveRefusedAs (.changed (some file.stamp)) (.held other.snapshot) (root / "a.txt")
            (.unchanged stamp)
        let size ← refusedFor { file.stamp with size := file.stamp.size + 2 ^ 64 }
        let nanoseconds ←
          refusedFor { file.stamp with nanoseconds := file.stamp.nanoseconds + 2 ^ 32 }
        let seconds ← refusedFor { file.stamp with seconds := file.stamp.seconds + 2 ^ 64 }
        return size && nanoseconds && seconds
      after := #[("a.txt", rawFile), ("b.txt", otherFile)] },
    { name :=
        "a list answers a directory's entries, each once, sorted by name, a file as file and a directory as directory; a file is refused notADirectory, nothing notFound, and a relative path relativePath"
      files := #[("a.txt", rawFile), ("B.txt", otherFile)]
      directories := #["sub"]
      holds := fun root => do
        let listed ← File.list root
        let file ← File.list (root / "a.txt")
        let missing ← File.list (root / "missing")
        let relative ← File.list "relative"
        return (match listed with
            | .ok entries =>
              entries ==
                #[{ name := "B.txt", kind := .file }, { name := "a.txt", kind := .file },
                  { name := "sub", kind := .directory }]
            | .error _ => false) &&
            (match file with
            | .error .notADirectory => true
            | _ => false) &&
            (match missing with
            | .error .notFound => true
            | _ => false) &&
            match relative with
            | .error .relativePath => true
            | _ => false
      after := #[("a.txt", rawFile), ("B.txt", otherFile), ("sub", ByteArray.empty)] },
    { name :=
        "a directory made makes every directory on the way to it, and one there already is no error; a save in it then succeeds; a file at the path or on the way to it is refused notADirectory, and a relative path relativePath"
      files := #[("a.txt", rawFile)]
      holds := fun root => do
        let deep := root / "made" / "deep"
        let made ← File.makeDirectory deep
        let again ← File.makeDirectory deep
        let file ← loaded (root / "a.txt")
        let savedIn ← File.save (.held file.snapshot) (deep / "c.txt") .absent
        let listed ← File.list (root / "made")
        let atFile ← File.makeDirectory (root / "a.txt")
        let underFile ← File.makeDirectory (root / "a.txt" / "sub")
        let relative ← File.makeDirectory "relative"
        let refusedAs (reply : Except FileError Unit) (error : FileError) : Bool :=
          match reply with
          | .error refusal => refusal == error
          | .ok () => false
        return made.isOk && again.isOk && savedIn.isOk &&
            (match listed with
            | .ok entries => entries == #[{ name := "deep", kind := .directory }]
            | .error _ => false) &&
            refusedAs atFile .notADirectory &&
            refusedAs underFile .notADirectory &&
            refusedAs relative .relativePath
      after := #[("a.txt", rawFile), ("made", ByteArray.empty)] },
    { name :=
        "an append to nothing makes the file holding the bytes, and appends concatenate, a file that was there included"
      files := #[("a.txt", lfFile)]
      holds := fun root => do
        let first ← File.append (root / "log") "one\n".toUTF8
        let second ← File.append (root / "log") rawFile
        let onto ← File.append (root / "a.txt") "more".toUTF8
        return first.isOk && second.isOk && onto.isOk
      after := #[("a.txt", lfFile ++ "more".toUTF8), ("log", "one\n".toUTF8 ++ rawFile)] },
    { name :=
        "an append to a directory, and one through a file, are refused notAFile; one into a directory that is not there notFound, and a relative path relativePath; none writes anything"
      files := #[("a.txt", rawFile)]
      directories := #["sub"]
      holds := fun root => do
        let atDirectory ← File.append (root / "sub") "x".toUTF8
        let throughFile ← File.append (root / "a.txt" / "log") "x".toUTF8
        let missing ← File.append (root / "none" / "log") "x".toUTF8
        let relative ← File.append "relative" "x".toUTF8
        let refusedAs (reply : Except FileError Unit) (error : FileError) : Bool :=
          match reply with
          | .error refusal => refusal == error
          | .ok () => false
        return refusedAs atDirectory .notAFile && refusedAs throughFile .notAFile &&
            refusedAs missing .notFound &&
            refusedAs relative .relativePath
      after := #[("a.txt", rawFile), ("sub", ByteArray.empty)] },
    { name :=
        "a remove removes the file, a remove of nothing is no error, and a relative path is refused relativePath"
      files := #[("a.txt", rawFile), ("B.txt", otherFile)]
      holds := fun root => do
        let removed ← File.remove (root / "a.txt")
        let again ← File.remove (root / "a.txt")
        let nothing ← File.remove (root / "never")
        let relative ← File.remove "relative"
        let gone ← File.stamp (root / "a.txt")
        return removed.isOk && again.isOk && nothing.isOk &&
            (match relative with
            | .error .relativePath => true
            | _ => false) &&
            match gone with
            | .ok none => true
            | _ => false
      after := #[("B.txt", otherFile)] }]

/-- `files` in the order of their names, to compare two sets of files. -/
def byName (files : Array (String × ByteArray)) : Array (String × ByteArray) :=
  files.qsort (·.1 < ·.1)

/-- Runs each of `properties` with `run`, which makes the property's files in
a directory of its own, runs the job with that directory and returns how the
job ended and the files then in the directory. Returns the names of those
that did not hold: a job that did not finish with `true`, and a directory
that does not hold exactly the files the property says, are named with what
was wrong. -/
def fileFailures (run : FileProperty → IO (Job.Outcome Bool × Array (String × ByteArray)))
    (properties : List FileProperty) : IO (List String) :=
  properties.filterMapM fun property => do
    let (outcome, files) ← run property
    match outcome with
    | .finished true =>
      if byName files == byName property.after then
        return none
      return some
          s!"{property.name} (the files afterwards are {(byName files).map (·.1)}, of {(byName files).map (·.2.size)} bytes)"
    | .finished false =>
      return some property.name
    | .failed message =>
      return some s!"{property.name} (the job failed with `{message}`)"
    | .cancelled =>
      return some s!"{property.name} (the job was cancelled)"

/-! ## The diff request

A property of the diff request (`Editor/Diff.lean`) is a file property: its
texts are files the job loads, so both sources are snapshots the job holds,
and the same three runs reach them (the model, the fake of the file service,
whose model answers a diff, and the library's file and diff services on real
files). A text is written as a string: a file holds its bytes as a save
writes them (`FileModel.encode`), so an escape in a text is the one byte it
stands for in the file, and loads back as the escape.

The exact hunks an engine picks may differ between the model (an LCS) and
the library (imara-diff's histogram), so the properties are relational,
as the Rust contract's are (`crates/editor-diff/src/contract.rs`): what a
script gives, what it must keep, and where its steps may start and stop. -/

/-- Pairs of an old and a new text, among them a character that differs only
in its trailing byte (`é` to `è`, `C3 A9` to `C3 A8`), two CJK characters
that share their first two bytes, and an escape of a byte that is not UTF-8
changed to another. -/
def diffPairs : List (String × String) :=
  [("", ""), ("", "a\n"), ("a\n", ""), ("a\nb\nc\n", "a\nX\nc\n"), ("a\nc\n", "a\nb\nc\n"),
    ("a\nb", "a\nb\n"), ("one\ntwo\nthree\n", "one\ntwo and more\nthree\n"),
    ("x\r\ny\r\n", "x\r\nz\r\n"), ("café\n", "cafè\n"), ("日日\n", "日时\n"),
    (("a".push (Char.ofNat 0x10DC80)).push 'b', ("a".push (Char.ofNat 0x10DC81)).push 'b'),
    ("p\nq\nr\ns\nt\n", "t\ns\nr\nq\np\n")]

/-- Kept-block cases: an old text and a new one, and the bytes of the block
`K` in the old text, as a start and a stop. `K` shares no line with the hunks,
and the hunks share no line across it. -/
def keptCases : List (String × String × Nat × Nat) :=
  [("one\nkeep\nthis\ntwo\n", "uno\nkeep\nthis\ndos\n", 4, 14),
    ("a\nb\nK1\nK2\nc\n", "x\nK1\nK2\ny\nz\n", 4, 10), ("é\nkept\nx\n", "è\nkept\ny\n", 3, 8)]

/-- The files of `pairs`, the old text of the `i`th as `o{i}` and its new one
as `n{i}`, each as a save writes it. -/
def pairFiles (pairs : List (String × String)) : Array (String × ByteArray) :=
  (pairs.zipIdx.map fun ((old, new), index) =>
      #[(s!"o{index}", FileModel.encode old), (s!"n{index}", FileModel.encode new)]).toArray.flatten

/-- The script of the diff of the files `o{index}` and `n{index}` in `root`,
under `limit`; a refusal fails the job, saying which. -/
def diffed (root : System.FilePath) (index : Nat) (limit : Nat := roomy) : JobM Diff.Script := do
  let old ← loaded (root / s!"o{index}")
  let new ← loaded (root / s!"n{index}")
  match ← Diff.lines (.held old.snapshot) (.held new.snapshot) limit with
  | .ok script =>
    return script
  | .error error =>
    throw s!"the diff of pair {index} was refused: {error.describe}"

/-- The hunks of the diff of the files `o{index}` and `n{index}` in `root`,
under `limit`; a refusal fails the job, saying which. -/
def hunked (root : System.FilePath) (index : Nat) (limit : Nat := roomy) : JobM Diff.Hunks := do
  let old ← loaded (root / s!"o{index}")
  let new ← loaded (root / s!"n{index}")
  match ← Diff.hunks (.held old.snapshot) (.held new.snapshot) limit with
  | .ok hunks =>
    return hunks
  | .error error =>
    throw s!"the hunks of pair {index} were refused: {error.describe}"

/-- Whether every hunk of `hunks` starts and stops at a line's start or its
text's end in both texts, and none is empty on both sides. -/
def onLines (old new : String) (hunks : Diff.Hunks) : Bool :=
  let (oldBytes, newBytes) := (old.toUTF8, new.toUTF8)
  hunks.all fun hunk =>
    !(hunk.oldStart == hunk.oldStop && hunk.newStart == hunk.newStop) &&
      Diff.onLine oldBytes hunk.oldStart &&
      Diff.onLine oldBytes hunk.oldStop &&
      Diff.onLine newBytes hunk.newStart &&
      Diff.onLine newBytes hunk.newStop

/-- The diff property that `check` holds of the hunks of every pair of
`pairs`. -/
def everyPairHunks (name : String) (pairs : List (String × String))
    (check : String → String → Diff.Hunks → Bool) : FileProperty
    where
  name
  files := pairFiles pairs
  holds root := do
    let mut every := true
    for ((old, new), index) in pairs.zipIdx do
      every := every && check old new (← hunked root index)
    return every
  after := pairFiles pairs

/-- Whether every step of `script` starts and stops at a character boundary of
both texts. -/
def onBoundaries (old new : String) (script : Diff.Script) : Bool :=
  let (oldBytes, newBytes) := (old.toUTF8, new.toUTF8)
  (script.foldl
        (fun (atOld, atNew, holds) step =>
          let (atOld, atNew) :=
            match step with
            | .retain count => (atOld + count, atNew + count)
            | .delete count => (atOld + count, atNew)
            | .insert _ count => (atOld, atNew + count)
          (atOld, atNew, holds && Diff.boundary oldBytes atOld && Diff.boundary newBytes atNew))
        (0, 0, true)).2.2

/-- Whether every byte of the old text from `start` up to `stop` is under one
of the ranges `script` retains. -/
def covered (script : Diff.Script) (start stop : Nat) : Bool :=
  start == stop || script.retained.any fun (from_, to) => from_ ≤ start && stop ≤ to

/-- The longest common prefix of `old` and `new` that ends on a character
boundary of both, and then the longest common suffix of what it leaves that
does: their lengths in bytes. -/
def affixes (old new : String) : Nat × Nat :=
  Id.run do
    let (a, b) := (old.toUTF8, new.toUTF8)
    let shorter := min a.size b.size
    let mut lead := 0
    while lead < shorter && a.get! lead == b.get! lead do
      lead := lead + 1
    while lead > 0 && !(Diff.boundary a lead && Diff.boundary b lead) do
      lead := lead - 1
    let mut trail := 0
    while trail < shorter - lead && a.get! (a.size - 1 - trail) == b.get! (b.size - 1 - trail) do
      trail := trail + 1
    while trail > 0 && !(Diff.boundary a (a.size - trail) && Diff.boundary b (b.size - trail)) do
      trail := trail - 1
    return (lead, trail)

/-- The diff property that `check` holds of the script of every pair of
`pairs`. -/
def everyPair (name : String) (pairs : List (String × String))
    (check : String → String → Diff.Script → Bool) : FileProperty
    where
  name
  files := pairFiles pairs
  holds root := do
    let mut every := true
    for ((old, new), index) in pairs.zipIdx do
      every := every && check old new (← diffed root index)
    return every
  after := pairFiles pairs

/-- The properties every implementation of the job port's diff request has. -/
def diffProperties : List FileProperty :=
  [everyPair "a diff's script applied to the old text gives the new text" diffPairs
      fun old new script => Diff.Script.run old new script == some new,
    everyPair "a diff of equal texts is one retain of the whole"
      [("", ""), ("a\n", "a\n"), ("a\nb\nc\n", "a\nb\nc\n"), ("é\n日\n", "é\n日\n")]
      fun old _ script => script == #[.retain old.utf8ByteSize],
    everyPair
      "every step of a diff's script starts and stops at a character boundary of both texts: a character that differs only in its trailing byte, and an escape, are replaced whole"
      diffPairs onBoundaries,
    everyPair "a diff retains the longest common prefix and suffix that end on a character boundary"
      diffPairs fun old new script =>
      let (lead, trail) := affixes old new
      covered script 0 lead && covered script (old.utf8ByteSize - trail) old.utf8ByteSize,
    { name :=
        "a block both texts keep, sharing no line with the hunks, is under a retain of the diff's script"
      files := pairFiles (keptCases.map fun (old, new, _) => (old, new))
      holds := fun root => do
        let mut kept := true
        for ((_, _, start, stop), index) in keptCases.zipIdx do
          kept := kept && covered (← diffed root index) start stop
        return kept
      after := pairFiles (keptCases.map fun (old, new, _) => (old, new)) },
    { name := "over the line limit a diff's middle is one hunk, and its script still applies"
      files := pairFiles [("h\na\nk\nb\nt\n", "h\nA\nk\nB\nt\n")]
      holds := fun root => do
        let over ← diffed root 0 2
        let under ← diffed root 0 3
        return Diff.Script.run "h\na\nk\nb\nt\n" "h\nA\nk\nB\nt\n" over == some "h\nA\nk\nB\nt\n" &&
            over.changedRuns == 1 &&
            under.changedRuns == 2
      after := pairFiles [("h\na\nk\nb\nt\n", "h\nA\nk\nB\nt\n")] },
    { name :=
        "a diff whose source names no snapshot, one the store never published or one the job does not hold, is refused with noSuchSnapshot"
      files := pairFiles [("a\n", "b\n")]
      holds := fun root => do
        let old ← loaded (root / "o0")
        let published ← Diff.lines (.snapshot ⟨1000⟩) (.held old.snapshot) roomy
        let notHeld ← Diff.lines (.held old.snapshot) (.held ⟨1000000⟩) roomy
        return noSnapshot published && noSnapshot notHeld
      after := pairFiles [("a\n", "b\n")] },
    everyPairHunks "a diff's hunks applied to the old text give the new text" diffPairs
      fun old new hunks => Diff.Hunks.apply old new hunks == some new,
    everyPairHunks "a diff's hunks of equal texts are none"
      [("", ""), ("a", "a"), ("a\n", "a\n"), ("a\nb\nc\n", "a\nb\nc\n"), ("é\n日\n", "é\n日\n")]
      fun _ _ hunks => hunks.isEmpty,
    everyPairHunks
      "a diff's hunks are whole lines of both texts, in order, and none is empty on both sides"
      diffPairs fun old new hunks =>
      onLines old new hunks && (Diff.Hunks.apply old new hunks).isSome,
    { name := "over the line limit a diff's middle is one hunk of whole lines"
      files := pairFiles [("h\na\nk\nb\nt\n", "h\nA\nk\nB\nt\n")]
      holds := fun root => do
        let over ← hunked root 0 2
        return over == #[{ oldStart := 2, oldStop := 8, newStart := 2, newStop := 8 }]
      after := pairFiles [("h\na\nk\nb\nt\n", "h\nA\nk\nB\nt\n")] }]
where
  /-- Whether `reply` is the refusal `noSuchSnapshot`. -/
  noSnapshot : Except DiffError Diff.Script → Bool
    | .error .noSuchSnapshot => true
    | _ => false

/-! ## The search requests

A property of the search requests (`Editor/Grep.lean`) is a file property:
its files are in the directory the job searches, and the same three runs
reach them (the model, whose files and snapshots a search reads; the fake of
the file service, whose model answers a search too; and the library's file
and grep services on real files). The model matches literal patterns only,
and reads a root `.ignore` of names as its stand-in for every ignore file,
so the properties say only what both keep: literal matches, hidden files, a
root `.ignore` of plain names, overlays, refusals, deliveries and limits.
What only the library shows (regex patterns, `.gitignore` at any depth, a
binary file found late) is pinned by its own tests
(`crates/editor-grep-ripgrep`). -/

/-- Limits no property here reaches. -/
def wideLimits : Grep.Limits :=
  { files := 100, found := 1000 }

/-- Every file a search of `pattern` under `root` finds, read to its end, and
how it ended: each file by its name under `root`, its origin and its matches
as (row, start, stop); or the refusal of its start or of a read. The
deliveries are checked on the way: each holds at most `bound` matches, and
only the last holds the end. -/
def searchedAll (root : System.FilePath) (pattern : String)
    (overlays : Array (System.FilePath × File.Source) := #[]) (limits := wideLimits) (bound := 64) :
    JobM (Except GrepError (Array (String × Grep.Origin × Array (Nat × Nat × Nat)) × Grep.End)) :=
  do
  let search ←
    match ← Grep.start root pattern overlays limits bound with
    | .ok search =>
      pure search
    | .error error =>
      return .error error
  let mut found := #[]
  for _ in [0:1000] do
    match ← Grep.next search with
    | .error error =>
      return .error error
    | .ok delivery =>
      let size := delivery.found.foldl (· + ·.found.size) 0
      if size > bound then
        throw s!"a delivery held {size} matches, over the bound {bound}"
      for file in delivery.found do
        let name := (file.path.toString.drop (root.toString.length + 1)).toString
        found := found.push (name, file.origin, file.found.map fun m => (m.row, m.start, m.stop))
      if let some ending := delivery.ended then
        return .ok (found, ending)
  throw "a search never ended"

/-- `found`'s files, each one's pieces across deliveries joined. -/
def joined (found : Array (String × Grep.Origin × Array (Nat × Nat × Nat))) :
    Array (String × Grep.Origin × Array (Nat × Nat × Nat)) :=
  found.foldl (init := #[]) fun acc (name, origin, found) =>
    match acc.back? with
    | some (last, lastOrigin, earlier) =>
      if last == name then acc.pop.push (last, lastOrigin, earlier ++ found)
      else acc.push (name, origin, found)
    | none => acc.push (name, origin, found)

/-- The files of `files` as written. -/
def written (files : List (String × String)) : Array (String × ByteArray) :=
  files.toArray.map fun (name, text) => (name, text.toUTF8)

/-- A search property over `files`, which it leaves as they are. -/
def searchProperty (name : String) (files : List (String × String))
    (holds : System.FilePath → JobM Bool) : FileProperty :=
  { name, files := written files, holds, after := written files }

/-- Whether `reply` is a refusal `check` accepts. -/
def refusedWith {α : Type} (reply : Except GrepError α) (check : GrepError → Bool) : Bool :=
  match reply with
  | .error error => check error
  | .ok _ => false

/-- The properties every implementation of the job port's search requests
has. -/
def grepProperties : List FileProperty :=
  [searchProperty
      "a search answers every literal match under the root, each file in the walk's order by name, with each match's row and byte offsets"
      [("b", "x needle\nneedle needle"), ("a-c", "needle"), ("a.b", "é needle\n\nno"),
        ("none", "nothing")]
      fun root => do
      let reply ← searchedAll root "needle"
      return reply.toOption ==
          some
            (#[("a-c", .disk, #[(0, 0, 6)]), ("a.b", .disk, #[(0, 3, 9)]),
                ("b", .disk, #[(0, 2, 8), (1, 9, 15), (1, 16, 22)])],
              .complete 3 5),
    searchProperty "a hidden file and a file a root `.ignore` names are not searched"
      [(".hidden", "needle"), (".ignore", "skip\n"), ("skip", "needle"), ("keep", "needle")]
      fun root => do
      let reply ← searchedAll root "needle"
      return reply.toOption == some (#[("keep", .disk, #[(0, 0, 6)])], .complete 1 1),
    searchProperty
      "an overlay's snapshot is searched in place of its file, and its matches are the buffer's"
      [("a", "nothing"), ("b", "x needle")] fun root => do
      let b ← loaded (root / "b")
      let reply ← searchedAll root "needle" #[(root / "a", .held b.snapshot)]
      return reply.toOption ==
          some (#[("a", .buffer, #[(0, 2, 8)]), ("b", .disk, #[(0, 2, 8)])], .complete 2 2),
    searchProperty
      "a search whose overlay names no snapshot, one the store never published or one the job does not hold, is refused with noSuchSnapshot"
      [("a", "needle")] fun root => do
      let published ← Grep.start root "needle" #[(root / "a", .snapshot ⟨1000⟩)] wideLimits 64
      let notHeld ← Grep.start root "needle" #[(root / "a", .held ⟨1000000⟩)] wideLimits 64
      return refusedWith published (· == .noSuchSnapshot) &&
          refusedWith notHeld (· == .noSuchSnapshot),
    searchProperty "an unmatched `\\(` is refused as invalid, and a relative root as not absolute"
      [("a", "needle")] fun root => do
      let unmatched ← Grep.start root "\\(" #[] wideLimits 64
      let relative ← Grep.start "relative" "needle" #[] wideLimits 64
      return refusedWith unmatched
            (fun
              | .invalid _ => true
              | _ => false) &&
          refusedWith relative
            (fun
              | .notAbsolute _ => true
              | _ => false),
    searchProperty
      "a pattern that matches a line feed is refused as invalid, with the sentence that says a search decides a row at a time"
      [("a", "foo\nbar")] fun root => do
      let crossing ← Grep.start root "foo\\nbar" #[] wideLimits 64
      return refusedWith crossing
          (fun
            | .invalid sentence =>
              sentence ==
                "a pattern that matches a line feed (\\n, \\_x) is not built in a project search"
            | _ => false),
    searchProperty "a root that is not there is the first read's refusal, notFound"
      [("a", "needle")] fun root => do
      let reply ← searchedAll (root / "missing") "needle"
      return refusedWith reply
          (fun
            | .notFound _ => true
            | _ => false),
    searchProperty
      "a delivery holds at most the bound's matches, a file with more is cut across deliveries, and the end comes last"
      [("a", "n n n n n"), ("b", "n"), ("c", "n n")] fun root => do
      let reply ← searchedAll root "n" (bound := 2)
      return match reply with
        | .ok (found, ending) =>
          joined found ==
              #[("a", .disk, #[(0, 0, 1), (0, 2, 3), (0, 4, 5), (0, 6, 7), (0, 8, 9)]),
                ("b", .disk, #[(0, 0, 1)]), ("c", .disk, #[(0, 0, 1), (0, 2, 3)])] &&
            ending == .complete 3 8
        | .error _ => false,
    searchProperty
      "the files limit and the matches limit stop a search, and its end says it was truncated"
      [("a", "n n"), ("b", "n"), ("c", "n")] fun root => do
      let byFiles ← searchedAll root "n" (limits := { files := 2, found := 100 })
      let byMatches ← searchedAll root "n" (limits := { files := 100, found := 3 })
      let exactly ← searchedAll root "n" (limits := { files := 3, found := 4 })
      return byFiles.toOption ==
            some
              (#[("a", .disk, #[(0, 0, 1), (0, 2, 3)]), ("b", .disk, #[(0, 0, 1)])],
                .truncated 2 3) &&
          byMatches.toOption ==
            some
              (#[("a", .disk, #[(0, 0, 1), (0, 2, 3)]), ("b", .disk, #[(0, 0, 1)])],
                .truncated 2 3) &&
          (exactly.toOption.map (·.2)) == some (.complete 3 4),
    searchProperty "a read of a search the job does not hold is refused with noSuchSearch"
      [("a", "needle")] fun _ => do
      let reply ← Grep.next ⟨999999⟩
      return refusedWith reply (· == .noSuchSearch)]

/-! ## The process requests

A property of the process requests (`Editor/Process.lean`) is the files there
are to start with, the scripts of every command it runs, and a job that is
given the directory the files are in and returns whether it held. Whoever
runs the list makes the directory: the model and the fake of the process
service are given a made-up absolute path and the scripts, and the
library's service a temporary directory, where the commands really run.

Every program is `/bin/sh`, `/bin/ls`, `/usr/bin/env` or a bare `sh` on a
`PATH` the property gives, and every command runs in the property's
directory. So `scripts` is a claim about each command, which the model and
the fake take as true and the library's run puts to the test. -/

/-- One property of the job port's process requests. -/
structure ProcessProperty where
  /-- What must hold, as a sentence; printed when it does not. -/
  name : String
  /-- The files there are to start with, each a name in the directory and
  its bytes. -/
  files : Array (String × ByteArray) := #[]
  /-- What each command the property runs in the directory does. -/
  scripts : System.FilePath → Array Process.Script := fun _ => #[]
  /-- What each command the property starts as a streaming child in the
  directory does. -/
  streams : System.FilePath → Array Process.StreamScript := fun _ => #[]
  /-- Observes the property, given the directory, an absolute path; `true`
  when it holds. A job that fails or is cancelled has not held. -/
  holds : System.FilePath → JobM Bool

/-- `/bin/sh -c script` in `directory`, with `environment`. -/
def sh (directory : System.FilePath) (script : String) (environment : Process.Environment := {}) :
    Process.Command :=
  { program := "/bin/sh", arguments := #["-c", script], environment, directory }

/-- A limit no output of a property is over, but the one whose limit is what
it is about. -/
def roomyOutput : Nat :=
  1000000

/-- A run of a command that ends with the status 0 and writes `stdout` and
nothing else. -/
def wrote (stdout : String) : Except ProcessError Process.Ran :=
  .ok { exit := .code 0, stdout := stdout.toUTF8, stderr := .empty }

/-- Runs `command`; a refusal fails the job, saying which. -/
def ranOk (command : Process.Command) (limit : Nat := roomyOutput) : JobM Process.Ran := do
  match ← Process.run command limit with
  | .ok ran =>
    return ran
  | .error error =>
    throw s!"the run of {command.program} was refused: {error.describe}"

/-- What the first property's command writes to its standard error: `err` and the byte
`FF`, which is not UTF-8. -/
def errBytes : ByteArray :=
  "err".toUTF8.push 0xFF

/-- What the fed run's property feeds `/bin/cat`: lines, a NUL and the byte
`FF`, which is not UTF-8. -/
def fedBytes : ByteArray :=
  ("b\nc\na\n".toUTF8.push 0 |>.push 0xFF).push 10

/-- The script of a child that never stops writing `0123456789`: what a
run that keeps its head cuts. -/
def headScript : String :=
  "while :; do printf 0123456789; done"

/-- The script of the run that keeps its ends: ten bytes on standard output,
eight on standard error, and the status 3. -/
def endsScript : String :=
  "printf 0123456789; printf abcdefgh >&2; exit 3"

/-- `/bin/cat` in `directory`. -/
def cat (directory : System.FilePath) : Process.Command :=
  { program := "/bin/cat", directory }

/-- The script that writes `out` and a line feed, `err` and the byte `FF`, and
ends with the status 3. -/
def runScript : String :=
  "printf 'out\\n'; printf 'err\\377' >&2; exit 3"

/-- The environment that sets one variable. -/
def setOne : Process.Environment :=
  { set := #[("EDITOR_PROCESS_SET", "given")] }

/-- The environment that has only one variable. -/
def onlyOne : Process.Environment :=
  { clear := true, set := #[("ONLY", "x")] }

/-- The environment that removes `PATH`. -/
def noPath : Process.Environment :=
  { unset := #["PATH"] }

/-- `/usr/bin/env`, which writes the environment it was given, in
`directory`, with `environment`. -/
def env (directory : System.FilePath) (environment : Process.Environment) : Process.Command :=
  { program := "/usr/bin/env", environment, directory }

/-- A bare `sh` that writes `found`, on the `PATH` `path`. -/
def bareSh (directory : System.FilePath) (path : String) : Process.Command :=
  { program := "sh", arguments := #["-c", "printf found"]
    environment := { set := #[("PATH", path)] }, directory }

/-- A program that is not there. -/
def missingProgram : String :=
  "/nonexistent/editor-process-contract"

/-- Lines framing on both streams, with `bound`, and the input piped if
`input`. -/
def lines (bound : Nat) (input : Bool := false) : Process.Streaming :=
  { input, bound }

/-- Starts `command` as a streaming child; a refusal fails the job, saying
which. -/
def started (command : Process.Command) (streaming : Process.Streaming) : JobM Process.Id := do
  match ← Process.start command streaming with
  | .ok process =>
    return process
  | .error error =>
    throw s!"the start of {command.program} was refused: {error.describe}"

/-- The next delivery of `process`; a refusal fails the job. -/
def delivered (process : Process.Id) : JobM Process.Delivery := do
  match ← Process.read process with
  | .ok delivery =>
    return delivery
  | .error error =>
    throw s!"a read was refused: {error.describe}"

/-- Every delivery of `process` to its last; a refusal fails the job, and
so does a child that has not ended in `reads` reads. -/
def toTheEnd (process : Process.Id) (reads : Nat := 1000000) : JobM (Array Process.Delivery) := do
  let mut all := #[]
  for _ in [0:reads] do
    let delivery ← delivered process
    all := all.push delivery
    if delivery.ended.isSome then
      return all
  throw s!"the child did not end within {reads} reads"

/-- The frames of `stream` in `delivery`. -/
def framesOf (delivery : Process.Delivery) : Process.Stream → Process.Frames
  | .out => delivery.stdout
  | .err => delivery.stderr

/-- Every line of `stream` in `deliveries`, in order. -/
def linesOf (deliveries : Array Process.Delivery) (stream : Process.Stream) : Array ByteArray :=
  deliveries.foldl (init := #[]) fun all delivery =>
    match framesOf delivery stream with
    | .lines lines => all ++ lines
    | .bytes _ => all

/-- How many bytes `frames` stand for, a line feed counted for each line. -/
def frameBytes : Process.Frames → Nat
  | .lines lines => lines.foldl (fun total line => total + line.size + 1) 0
  | .bytes bytes => bytes.size

/-- The bytes of `stream` in `deliveries`, end to end, a line feed after each
line. -/
def bytesOf (deliveries : Array Process.Delivery) (stream : Process.Stream) : ByteArray :=
  deliveries.foldl (init := .empty) fun all delivery =>
    match framesOf delivery stream with
    | .bytes bytes => all ++ bytes
    | .lines lines => lines.foldl (fun all line => (all ++ line).push 10) all

/-- `text` as lines, for comparing with what a delivery holds. -/
def linesFrom (text : List String) : Array ByteArray :=
  text.toArray.map String.toUTF8

/-- How the last of `deliveries` says the child ended. -/
def endOf (deliveries : Array Process.Delivery) : Option Process.End :=
  deliveries.back?.bind (·.ended)

/-- The script that writes the numbers from 0 below `count`, a line each. -/
def countingScript (count : Nat) : String :=
  s!"i=0; while [ $i -lt {count} ]; do echo $i; i=$((i+1)); done"

/-- What `countingScript count` writes. -/
def counted (count : Nat) : ByteArray :=
  (List.range count).foldl (fun all n => all ++ s!"{n}\n".toUTF8) .empty

/-- The script of the streaming child whose lines arrive as it writes them:
`one`, then the line it reads echoed, then `err` on its standard error, then
it waits for its input to end and exits with the status 4. -/
def linesScript : String :=
  "echo one; read x; echo \"$x\"; echo err >&2; read y; exit 4"

/-- What `linesScript` does, as the model's script. -/
def linesStream (root : System.FilePath) : Process.StreamScript :=
  { command := sh root linesScript
    steps := #[.write .out "one\n".toUTF8, .echoLine .out, .write .err "err\n".toUTF8, .awaitClosed]
    exit := .code 4 }

/-- What a script that writes `bytes` and exits does, as the model's script. -/
def writes (command : Process.Command) (bytes : ByteArray) : Process.StreamScript :=
  { command, steps := #[.write .out bytes] }

/-- The line `printf '%5000s' x` writes: 4999 spaces and `x`, with no line
feed. -/
def longLine : ByteArray :=
  (String.ofList (List.replicate 4999 ' ')).toUTF8 ++ "x".toUTF8

/-- The script of the streaming child that pauses between two lines: `one`,
then it waits, polling every 10 ms, until there is a file `go` in the
directory its first argument names, then `two`. -/
def pausingScript : String :=
  "echo one; while [ ! -e \"$1/go\" ]; do sleep 0.01; done; echo two"

/-- The child that pauses between two lines (`pausingScript`), in and on
`root`. -/
def pausing (root : System.FilePath) : Process.Command :=
  { program := "/bin/sh", arguments := #["-c", pausingScript, "sh", root.toString]
    directory := root }

/-- What releases the pausing child: makes the file `go` in `root`. -/
def release (root : System.FilePath) : Process.Command :=
  sh root "touch go"

/-- What the pausing child does, as the model's script: on the model it is
released when the job clock has passed its pause. -/
def pausingStream (root : System.FilePath) : Process.StreamScript :=
  { command := pausing root
    steps := #[.write .out "one\n".toUTF8, .pause 500, .write .out "two\n".toUTF8] }

/-- The script of a child that writes one `Content-Length` message, `hi`,
and exits. -/
def messageScript : String :=
  "printf 'Content-Length: 2\\r\\n\\r\\nhi'"

/-- What `messageScript` writes. -/
def messageBytes : ByteArray :=
  "Content-Length: 2\r\n\r\nhi".toUTF8

/-- The properties every implementation of the job port's streaming process
requests has. -/
def streamProperties : List ProcessProperty :=
  [{  name := "a job that asked for lines receives each line as the child writes it"
      streams := fun root => #[linesStream root]
      holds := fun root => do
        let child ← started (sh root linesScript) (lines roomyOutput true)
        -- The child waits for its input here: `one` reaches the job first.
        let first ← delivered child
        return first.stdout == .lines (linesFrom ["one"]) && first.stderr == .lines #[] &&
            first.ended.isNone },
    { name :=
        "a line a job writes reaches the child's standard input, a close ends its input, and a write after the close is refused as input closed"
      streams := fun root => #[linesStream root]
      holds := fun root => do
        let child ← started (sh root linesScript) (lines roomyOutput true)
        let first ← delivered child
        let .ok () ← Process.writeLine child "two" | return false
        let mut echoed := #[]
        for _ in [0:10] do
          echoed := echoed.push (← delivered child)
          if
              linesOf echoed .out == linesFrom ["two"] &&
                linesOf echoed .err == linesFrom ["err"] then
            break
        let .ok () ← Process.closeInput child | return false
        let late ← Process.write child "late".toUTF8
        let rest ← toTheEnd child
        return first.stdout == .lines (linesFrom ["one"]) &&
            linesOf echoed .out == linesFrom ["two"] &&
            linesOf echoed .err == linesFrom ["err"] &&
            (match late with
            | .error (.inputClosed _) => true
            | _ => false) &&
            endOf rest == some (.exited (.code 4)) },
    { name :=
        "output from a child faster than the job drains it arrives complete and in order, no delivery over the bound"
      streams := fun root => #[writes (sh root (countingScript 5000)) (counted 5000)]
      holds := fun root => do
        let child ← started (sh root (countingScript 5000)) (lines 64)
        let all ← toTheEnd child
        return bytesOf all .out == counted 5000 && all.all (frameBytes ·.stdout ≤ 64) &&
            endOf all == some (.exited (.code 0)) },
    { name := "a child at the bound is held and continues, with nothing of its output lost"
      streams := fun root => #[writes (sh root (countingScript 20000)) (counted 20000)]
      holds := fun root => do
        let child ← started (sh root (countingScript 20000)) (lines 128)
        let all ← toTheEnd child
        return bytesOf all .out == counted 20000 && endOf all == some (.exited (.code 0)) },
    { name := "bytes are delivered byte for byte, a byte that is not UTF-8 among them"
      streams := fun root =>
        #[writes (sh root "printf 'a\\377b'") ("a".toUTF8.push 0xFF |>.push 98)]
      holds := fun root => do
        let child ←
          started (sh root "printf 'a\\377b'") { stdout := .bytes, stderr := .bytes, bound := 64 }
        let all ← toTheEnd child
        return bytesOf all .out == ("a".toUTF8.push 0xFF |>.push 98) &&
            endOf all == some (.exited (.code 0)) },
    { name := "a line longer than the bound ends the child as lineTooLong"
      streams := fun root => #[writes (sh root "printf '%5000s' x") longLine]
      holds := fun root => do
        let child ← started (sh root "printf '%5000s' x") (lines 1024)
        return endOf (← toTheEnd child) == some (.lineTooLong .out 1024) },
    -- Seen to bite once by hand, on 2026-11-15: over the model as it was,
    -- changed to write a line feed past the bound and to judge a line not
    -- too long when only its line feed is left to write, the case of the
    -- line and its line feed fails on the model and on the fake.
    { name :=
        "a last line exactly the bound long, with no line feed, is delivered whole, and one a byte longer ends the child as lineTooLong, as does one the bound long and its line feed, which counts against the bound"
      streams := fun root =>
        #[writes (sh root "printf abcd") "abcd".toUTF8,
          writes (sh root "printf abcde") "abcde".toUTF8,
          writes (sh root "printf 'abcd\\n'") "abcd\n".toUTF8]
      holds := fun root => do
        let atBound ← toTheEnd (← started (sh root "printf abcd") (lines 4))
        let over ← toTheEnd (← started (sh root "printf abcde") (lines 4))
        let terminated ← toTheEnd (← started (sh root "printf 'abcd\\n'") (lines 4))
        return linesOf atBound .out == linesFrom ["abcd"] &&
            endOf atBound == some (.exited (.code 0)) &&
            linesOf over .out == #[] &&
            endOf over == some (.lineTooLong .out 4) &&
            linesOf terminated .out == #[] &&
            endOf terminated == some (.lineTooLong .out 4) },
    { name := "a process the job does not hold is noSuchProcess, answered without a request"
      holds := fun _ => do
        match ← Process.read ⟨999999⟩ with
        | .error .noSuchProcess =>
          return true
        | _ =>
          return false },
    { name := "a job that ends with its child running leaves no child"
      streams := fun root => #[{ command := sh root "/bin/sleep 600", steps := #[.awaitClosed] }]
      holds := fun root => do
        discard <| started (sh root "/bin/sleep 600") (lines 64 true)
        return true },
    -- Gated, not timed: the real child waits for a file the job makes, and
    -- the model's is released by the job clock passing its pause. The run
    -- that makes the file is a run of the model's that does nothing.
    { name :=
        "a child that pauses between two lines delivers the first, alone and with no end, before it is released, and the second with its end after it"
      streams := fun root => #[pausingStream root]
      scripts := fun root => #[{ command := release root, reply := wrote "" }]
      holds := fun root => do
        let child ← started (pausing root) (lines roomyOutput)
        let first ← delivered child
        discard <| ranOk (release root)
        let rest ← toTheEnd child
        return first.stdout == .lines (linesFrom ["one"]) && first.stderr == .lines #[] &&
            first.ended.isNone &&
            linesOf rest .out == linesFrom ["two"] &&
            endOf rest == some (.exited (.code 0)) },
    -- Seen to bite once by hand, on 2026-11-28: with `editor-ffi`'s
    -- `encoded_stream` sending the delivery's messages as framing word 2,
    -- not as the child's failure, the bindings refuse the read, since a
    -- delivery's framing 2 spells no frames, and the property fails on the
    -- real service.
    { name :=
        "a child opened with Content-Length framing that its job reads itself ends as failed, its stream's frames empty"
      streams := fun root => #[writes (sh root messageScript) messageBytes]
      holds := fun root => do
        let child ← started (sh root messageScript) { stdout := .contentLength, bound := 64 }
        let all ← toTheEnd child
        return (endOf all matches some (.failed _)) && all.all (·.stdout == .bytes .empty) }]

/-- A script that says whether the file `made` is in its directory. -/
def madeScript : String :=
  "test -e made && echo yes || echo no"

/-- The properties every implementation of the job port's process requests
has. -/
def processProperties : List ProcessProperty :=
  [{    name :=
          "a run to its end replies with its exit status 3 and both streams byte for byte, a byte that is not UTF-8 among them"
        scripts := fun root =>
          #[{ command := sh root runScript
              reply := .ok { exit := .code 3, stdout := "out\n".toUTF8, stderr := errBytes } }]
        holds := fun root => do
          let ran ← ranOk (sh root runScript)
          return ran.exit == .code 3 && ran.stdout == "out\n".toUTF8 && ran.stderr == errBytes },
      { name := "a child ended by a signal replies with the signal"
        scripts := fun root =>
          #[{ command := sh root "kill -9 $$"
              reply := .ok { exit := .signal 9, stdout := .empty, stderr := .empty } }]
        holds := fun root => do
          return (← ranOk (sh root "kill -9 $$")).exit == .signal 9 },
      { name := "the child runs in the command's directory: `ls` there lists the property's file"
        files := #[("listed", .empty)]
        scripts := fun root =>
          #[{ command := { program := "/bin/ls", directory := root }, reply := wrote "listed\n" }]
        holds := fun root => do
          return (← ranOk { program := "/bin/ls", directory := root }).stdout ==
              "listed\n".toUTF8 },
      { name :=
          "the environment is the editor's with a variable set, emptied and then set, or with a variable unset"
        scripts := fun root =>
          #[{ command := sh root "printf %s \"$EDITOR_PROCESS_SET\"" setOne,
              reply := wrote "given" },
            { command := env root onlyOne, reply := wrote "ONLY=x\n" },
            { command := env root noPath, reply := wrote "" }]
        holds := fun root => do
          let set ← ranOk (sh root "printf %s \"$EDITOR_PROCESS_SET\"" setOne)
          let only ← ranOk (env root onlyOne)
          let unset ← ranOk (env root noPath)
          let lines := (String.fromUTF8? unset.stdout).getD "PATH=" |>.splitOn "\n"
          return set.stdout == "given".toUTF8 && only.stdout == "ONLY=x\n".toUTF8 &&
              !lines.any (·.startsWith "PATH=") },
      { name := "a bare program name is found on the PATH the child is given"
        scripts := fun root => #[{ command := bareSh root "/bin:/usr/bin", reply := wrote "found" }]
        holds := fun root => do
          return (← ranOk (bareSh root "/bin:/usr/bin")).stdout == "found".toUTF8 },
      { name :=
          "a program that is not there is refused as not found, as a value, and the job goes on to a run that ends"
        scripts := fun root =>
          #[{ command := sh root "exit 0"
              reply := .ok { exit := .code 0, stdout := .empty, stderr := .empty } }]
        holds := fun root => do
          let .error (.notFound _) ←
            Process.run { program := missingProgram, directory := root } roomyOutput | return false
          return (← ranOk (sh root "exit 0")).exit == .code 0 },
      { name :=
          "a directory that is not absolute and a program that names a directory without being absolute are refused before anything is started, and the job goes on"
        scripts := fun root =>
          #[{ command := sh "relative" "exit 0"
              reply := .ok { exit := .code 0, stdout := .empty, stderr := .empty } },
            { command := { program := "bin/sh", directory := root }
              reply := .ok { exit := .code 0, stdout := .empty, stderr := .empty } },
            { command := sh root "exit 0"
              reply := .ok { exit := .code 0, stdout := .empty, stderr := .empty } }]
        holds := fun root => do
          let directory ← Process.run (sh "relative" "exit 0") roomyOutput
          let program ← Process.run { program := "bin/sh", directory := root } roomyOutput
          let after ← ranOk (sh root "exit 0")
          return (match directory with
              | .error .relativeDirectory => true
              | _ => false) &&
              (match program with
              | .error .relativeProgram => true
              | _ => false) &&
              after.exit == .code 0 },
      { name :=
          "a run that outlives its time limit is refused as timedOut, and a run within its limit answers as a run does"
        scripts := fun root =>
          #[{ command := sh root "/bin/sleep 600"
              reply := .ok { exit := .code 0, stdout := .empty, stderr := .empty }
              takes := 600000 },
            { command := sh root "exit 0"
              reply := .ok { exit := .code 0, stdout := .empty, stderr := .empty } }]
        holds := fun root => do
          let late ← Process.runWithin (sh root "/bin/sleep 600") roomyOutput 50
          let inTime ← Process.runWithin (sh root "exit 0") roomyOutput 10000
          return (match late with
              | .error (.timedOut 50) => true
              | _ => false) &&
              match inTime with
              | .ok ran => ran.exit == .code 0
              | .error _ => false },
      { name :=
          "a run fed its standard input hands it to the child whole, then end of file: `/bin/cat` answers it byte for byte"
        scripts := fun root =>
          #[{ command := cat root,
              reply := .ok { exit := .code 0, stdout := fedBytes, stderr := .empty } }]
        holds := fun root => do
          match ← Process.runWithInput (cat root) fedBytes roomyOutput 10000 with
          | .ok ran =>
            return ran.exit == .code 0 && ran.stdout == fedBytes && ran.stderr.isEmpty
          | .error _ =>
            return false },
      { name :=
          "a fed run that outlives its time limit is refused as timedOut, its child killed, and the job goes on"
        scripts := fun root =>
          #[{ command := sh root "/bin/sleep 600"
              reply := .ok { exit := .code 0, stdout := .empty, stderr := .empty }
              takes := 600000 },
            { command := sh root "exit 0"
              reply := .ok { exit := .code 0, stdout := .empty, stderr := .empty } }]
        holds := fun root => do
          let late ← Process.runWithInput (sh root "/bin/sleep 600") fedBytes roomyOutput 50
          let after ← ranOk (sh root "exit 0")
          return (match late with
              | .error (.timedOut 50) => true
              | _ => false) &&
              after.exit == .code 0 },
      { name :=
          "a run that keeps its head answers the first limit bytes of a child that writes forever, as cut"
        scripts := fun root =>
          #[{ command := sh root headScript
              reply := wrote "0123456789" }]
        holds := fun root => do
          match ← Process.runHead (sh root headScript) fedBytes 4 10000 with
          | .ok (.cut stdout _) =>
            return stdout == "0123".toUTF8
          | _ =>
            return false },
      { name := "a run that keeps its head and ends within its limit answers whole"
        scripts := fun root =>
          #[{ command := cat root,
              reply := .ok { exit := .code 0, stdout := fedBytes, stderr := .empty } }]
        holds := fun root => do
          match ← Process.runHead (cat root) fedBytes roomyOutput 10000 with
          | .ok (.whole ran) =>
            return ran.exit == .code 0 && ran.stdout == fedBytes && ran.stderr.isEmpty
          | _ =>
            return false },
      { name :=
          "a run that keeps its head and outlives its time limit is refused as timedOut, its child killed, and the job goes on"
        scripts := fun root =>
          #[{ command := sh root "/bin/sleep 600"
              reply := .ok { exit := .code 0, stdout := .empty, stderr := .empty }
              takes := 600000 },
            { command := sh root "exit 0"
              reply := .ok { exit := .code 0, stdout := .empty, stderr := .empty } }]
        holds := fun root => do
          let late ← Process.runHead (sh root "/bin/sleep 600") fedBytes roomyOutput 50
          let after ← ranOk (sh root "exit 0")
          return (match late with
              | .error (.timedOut 50) => true
              | _ => false) &&
              after.exit == .code 0 },
      { name :=
          "a run that keeps its ends answers the first and last bytes of each stream past its limit, how many bytes it wrote, and how its child ended"
        scripts := fun root =>
          #[{ command := sh root endsScript
              reply :=
                .ok
                  { exit := .code 3, stdout := "0123456789".toUTF8, stderr := "abcdefgh".toUTF8 } }]
        holds := fun root => do
          -- Exit 3, not a signal: the child was not killed at its limit.
          match ← Process.runEnds (sh root endsScript) 4 2 with
          | .ok (.over exit stdout stderr) =>
            return exit == .code 3 && stdout == .ends "01".toUTF8 "89".toUTF8 10 &&
                stderr == .ends "ab".toUTF8 "gh".toUTF8 8
          | _ =>
            return false },
      { name := "a run that keeps its ends and stays within its limit answers whole"
        scripts := fun root =>
          #[{ command := sh root runScript
              reply :=
                .ok
                  { exit := .code 3, stdout := "out\n".toUTF8,
                    stderr := ByteArray.mk #[101, 114, 114, 255] } }]
        holds := fun root => do
          match ← Process.runEnds (sh root runScript) roomyOutput 2 with
          | .ok (.whole ran) =>
            return ran.exit == .code 3 && ran.stdout == "out\n".toUTF8 &&
                ran.stderr == ByteArray.mk #[101, 114, 114, 255]
          | _ =>
            return false },
      { name := "output past the limit is refused as too large, with the stream and the limit"
        scripts := fun root =>
          #[{ command := sh root "printf 0123456789"
              reply := wrote "0123456789" }]
        holds := fun root => do
          match ← Process.run (sh root "printf 0123456789") 4 with
          | .error (.outputTooLarge .out 4) =>
            return true
          | _ =>
            return false },
      -- The world changes under a command: a real one sees the file the
      -- other made, and the model answers by the script whose command has
      -- started (`Process.Script.after`).
      { name :=
          "a command answers as the world is when it runs: before another command has made a file, and after it"
        scripts := fun root =>
          #[{ command := sh root madeScript, reply := wrote "yes\n",
              after := some (sh root "touch made") },
            { command := sh root madeScript, reply := wrote "no\n" },
            { command := sh root "touch made"
              reply := .ok { exit := .code 0, stdout := .empty, stderr := .empty } }]
        holds := fun root => do
          let before ← ranOk (sh root madeScript)
          discard <| ranOk (sh root "touch made")
          let after ← ranOk (sh root madeScript)
          return before.stdout == "no\n".toUTF8 && after.stdout == "yes\n".toUTF8 }] ++
    streamProperties

/-- Runs each of `properties` with `run`, which makes the property's files in a
directory of its own and runs its job there, and returns the names of those
that did not hold, each with how its job ended if it did not finish. -/
def processFailures (run : ProcessProperty → IO (Job.Outcome Bool))
    (properties : List ProcessProperty) : IO (List String) :=
  properties.filterMapM fun property => do
    match ← run property with
    | .finished true =>
      return none
    | .finished false =>
      return some property.name
    | .failed message =>
      return some s!"{property.name} (the job failed with `{message}`)"
    | .cancelled =>
      return some s!"{property.name} (the job was cancelled)"

/-! ## The watch requests

A property of the watch requests (`Editor/FileWatch.lean`) is the
directories and the files there are to start with, the `sh` scripts it runs
in its directory to change them, with what each changes for the model, and a
job that is given the directory and returns whether it held. Whoever runs
the list makes the directory: the model and the fake are given a made-up
absolute path, its directories and what each script touches, and the
library's service a temporary directory, where the scripts really run and
the platform really reports what they did.

On the library a property checks that a kind is *present* in a change, and
reads until the change it looks for arrives, at most `watchReads`
deliveries for each change it looks for: a platform can carry an earlier
change's kind, and can split what one script did across deliveries. On the
model the first delivery is the one, and a second read finds nothing to
answer it and fails the job. The coalescing property is the one exception
to "read until": the five writes must be in the first delivery, and in no
delivery twice; that they all arrive in that one delivery on a real
platform is the library's contract's (`editor_watch::contract::COALESCED`),
which runs on the real adapter in Rust, and the exact window is the
model's (`ModelTest.fileWatchModelChecks`). -/

/-- A script a watch property runs in its directory, and what it changes
there, for the model: each name, relative to the directory, and the kind of
its change, in order. -/
structure FileWatchScript where
  /-- The script, run by `/bin/sh -c` in the directory. -/
  script : String
  /-- What it changes, for the model and the fake. -/
  touches : Array (String × FileWatch.Kind) := #[]

/-- One property of the job port's watch requests. -/
structure FileWatchProperty where
  /-- What must hold, as a sentence; printed when it does not. -/
  name : String
  /-- The subdirectories there are to start with, each a name relative to the
  directory, parents first. -/
  directories : Array String := #[]
  /-- The files there are to start with, each a name in the directory and its
  bytes. -/
  files : Array (String × ByteArray) := #[]
  /-- The scripts it runs. -/
  scripts : Array FileWatchScript := #[]
  /-- Observes the property, given the directory, an absolute path; `true`
  when it holds. A job that fails or is cancelled has not held. -/
  holds : System.FilePath → JobM Bool

/-- How many deliveries a watch property reads for each change it looks for,
at most. -/
def watchReads : Nat :=
  4

/-- The coalescing of every watch property but the coalescing one: a short
window, and room for every path a property changes. -/
def watchCoalescing : FileWatch.Coalescing :=
  { window := 50, bound := 64 }

/-- Runs `script` in `root`; a refusal or a status other than 0 fails the
job, saying which. -/
def changes (root : System.FilePath) (script : String) : JobM Unit := do
  let ran ← ranOk (sh root script)
  unless ran.exit == .code 0 do
    throw s!"`{script}` ended with {repr ran.exit}"

/-- Starts a watch on `target`; a refusal fails the job, saying which. -/
def watching (target : FileWatch.Target) (coalescing : FileWatch.Coalescing := watchCoalescing) :
    JobM FileWatch.Id := do
  match ← FileWatch.start target coalescing with
  | .ok watch =>
    return watch
  | .error error =>
    throw s!"the watch of {target.path} was refused: {error.describe}"

/-- Whether `delivery` has a change of `path` with `kind` among its kinds. -/
def told (delivery : Array FileWatch.Change) (path : System.FilePath) (kind : FileWatch.Kind) :
    Bool :=
  delivery.any fun change => change.path == path && change.kinds.has kind

/-- How many changes of `path` `delivery` holds. -/
def timesIn (delivery : Array FileWatch.Change) (path : System.FilePath) : Nat :=
  (delivery.filter (·.path == path)).size

/-- Reads deliveries of `watch`, up to `watchReads` for each of `wanted`
changes, until `done` holds of every delivery so far: those deliveries, or
`none` if it never did. A refusal fails the job. -/
def readAll (watch : FileWatch.Id) (done : Array (Array FileWatch.Change) → Bool)
    (wanted : Nat := 1) : JobM (Option (Array (Array FileWatch.Change))) := do
  let mut deliveries := #[]
  for _ in [0:watchReads * wanted] do
    match ← FileWatch.next watch with
    | .ok delivery =>
      deliveries := deliveries.push delivery
      if done deliveries then
        return some deliveries
    | .error error =>
      throw s!"a read of the watch was refused: {error.describe}"
  return none

/-- Whether reading `watch` as `readAll` does comes to deliveries of which
`done` holds. -/
def readUntil (watch : FileWatch.Id) (done : Array (Array FileWatch.Change) → Bool)
    (wanted : Nat := 1) : JobM Bool :=
  return (← readAll watch done wanted).isSome

/-- Whether some delivery of `deliveries` has a change of `path` with
`kind`. -/
def toldIn (deliveries : Array (Array FileWatch.Change)) (path : System.FilePath)
    (kind : FileWatch.Kind) : Bool :=
  deliveries.any (told · path kind)

/-- The properties every implementation of the job port's watch requests
has. -/
def fileWatchProperties : List FileWatchProperty :=
  [{  name := "a job watching a file is told when the file is written"
      files := #[("f", "a".toUTF8)]
      scripts := #[{ script := "printf x >> f", touches := #[("f", .written)] }]
      holds := fun root => do
        let watch ← watching (.file (root / "f"))
        changes root "printf x >> f"
        readUntil watch (toldIn · (root / "f") .written) },
    { name := "a job watching a file is told when another file is renamed over it"
      files := #[("f", "a".toUTF8)]
      scripts :=
        #[{ script := "printf y > g && mv g f"
            touches := #[("g", .created), ("g", .written), ("g", .renamed), ("f", .renamed)] }]
      holds := fun root => do
        let watch ← watching (.file (root / "f"))
        changes root "printf y > g && mv g f"
        readUntil watch (toldIn · (root / "f") .renamed) },
    { name := "a job watching a file is told when the file is removed"
      files := #[("f", "a".toUTF8)]
      scripts := #[{ script := "rm f", touches := #[("f", .removed)] }]
      holds := fun root => do
        let watch ← watching (.file (root / "f"))
        changes root "rm f"
        readUntil watch (toldIn · (root / "f") .removed) },
    { name :=
        "a job watching a directory is told the path of each entry created, written, renamed and removed directly inside it"
      files := #[("w", "w".toUTF8), ("a", "a".toUTF8), ("r", "r".toUTF8)]
      scripts :=
        #[{ script := "printf n > n && printf x >> w && mv a b && rm r"
            touches :=
              #[("n", .created), ("n", .written), ("w", .written), ("a", .renamed), ("b", .renamed),
                ("r", .removed)] }]
      holds := fun root => do
        let watch ← watching (.directory root false)
        changes root "printf n > n && printf x >> w && mv a b && rm r"
        let wanted :=
          #[(root / "n", FileWatch.Kind.created), (root / "w", .written), (root / "a", .renamed),
            (root / "b", .renamed), (root / "r", .removed)]
        readUntil (wanted := wanted.size) watch fun deliveries =>
            wanted.all fun (path, kind) => toldIn deliveries path kind },
    { name :=
        "a job with a recursive directory watch is told the path of an entry changed two levels down"
      directories := #["x", "x/y"]
      files := #[("x/y/f", "a".toUTF8)]
      scripts := #[{ script := "printf x >> x/y/f", touches := #[("x/y/f", .written)] }]
      holds := fun root => do
        let watch ← watching (.directory root true)
        changes root "printf x >> x/y/f"
        readUntil watch (toldIn · (root / "x" / "y" / "f") .written) },
    { name :=
        "five writes to one path within the window are in the first delivery, once, and in no delivery twice, and a later write is told"
      files := #[("f", "a".toUTF8)]
      scripts :=
        #[{ script := "for i in 1 2 3 4 5; do printf x >> f; done"
            touches :=
              #[("f", .written), ("f", .written), ("f", .written), ("f", .written),
                ("f", .written)] },
          { script := "printf x > g", touches := #[("g", .created), ("g", .written)] }]
      holds := fun root => do
        let watch ← watching (.directory root false) { window := 300, bound := 64 }
        changes root "for i in 1 2 3 4 5; do printf x >> f; done"
        let .ok first ← FileWatch.next watch | return false
        changes root "printf x > g"
        let some later ← readAll watch (toldIn · (root / "g") .written) | return false
        return timesIn first (root / "f") == 1 && told first (root / "f") .written &&
            later.all (timesIn · (root / "f") ≤ 1) },
    { name :=
        "a job watching a file that is not there yet is told of its creation, and of a write after a rename over it"
      scripts :=
        #[{ script := "printf x > f", touches := #[("f", .created), ("f", .written)] },
          { script := "printf y > g && mv g f"
            touches := #[("g", .created), ("g", .written), ("g", .renamed), ("f", .renamed)] },
          { script := "printf z >> f", touches := #[("f", .written)] }]
      holds := fun root => do
        let watch ← watching (.file (root / "f"))
        changes root "printf x > f"
        let made ← readUntil watch (toldIn · (root / "f") .created)
        changes root "printf y > g && mv g f"
        let saved ← readUntil watch (toldIn · (root / "f") .renamed)
        changes root "printf z >> f"
        let written ← readUntil watch (toldIn · (root / "f") .written)
        return made && saved && written },
    { name :=
        "a watch of a directory that is not there is refused as not found, a relative path as not absolute, and the job goes on"
      holds := fun root => do
        let missing ← FileWatch.start (.directory (root / "missing") false) watchCoalescing
        let relative ← FileWatch.start (.file "relative/f") watchCoalescing
        let after ← FileWatch.start (.file (root / "f")) watchCoalescing
        return (match missing with
            | .error (.notFound _) => true
            | _ => false) &&
            (match relative with
            | .error (.notAbsolute _) => true
            | _ => false) &&
            (match after with
            | .ok _ => true
            | .error _ => false) }]

/-- Runs each of `properties` with `run`, which makes the property's
directories and files in a directory of its own and runs its job there, and
returns the names of those that did not hold, each with how its job ended if
it did not finish. -/
def fileWatchFailures (run : FileWatchProperty → IO (Job.Outcome Bool))
    (properties : List FileWatchProperty) : IO (List String) :=
  properties.filterMapM fun property => do
    match ← run property with
    | .finished true =>
      return none
    | .finished false =>
      return some property.name
    | .failed message =>
      return some s!"{property.name} (the job failed with `{message}`)"
    | .cancelled =>
      return some s!"{property.name} (the job was cancelled)"

/-! ## Posts

A property of a job's posts (`JobRequest.post`) is a job and the posts its
host must have been handed once it has ended, in order. The model records
them (`JobModel.posted`); the runner hands each to what it was spawned with,
which a check records. -/

/-- One property of a job's posts. -/
structure PostProperty where
  /-- What must hold, as a sentence; printed when it does not. -/
  name : String
  /-- The job. -/
  job : JobM Unit
  /-- The posts its host has been handed once it has ended, oldest first. -/
  posted : Array Invocation

/-- The invocation a post property posts, called `name`. -/
def posting (name : String) (arguments : List Argument := []) : Invocation :=
  { command := name, arguments }

/-- The properties every implementation of a job's posts has. -/
def postProperties : List PostProperty :=
  [{  name := "a job's posts reach its host in the order they were made, a wait between them"
      job := do
        post (posting "first" [.nat 1, .str "a"])
        sleep 1
        post (posting "second")
        post (posting "third" [.bool true])
      posted :=
        #[posting "first" [.nat 1, .str "a"], posting "second", posting "third" [.bool true]] },
    { name := "a job that posts and then fails has made its posts"
      job := do
        post (posting "made")
        throw "no thanks"
      posted := #[posting "made"] }]

/-- Runs each of `properties` with `run`, which runs the job to its end and
answers what its host was handed, and returns the names of those whose posts
were not the property's. -/
def postFailures (run : JobM Unit → IO (Array Invocation)) (properties : List PostProperty) :
    IO (List String) :=
  properties.filterMapM fun property => do
    let posted ← run property.job
    if posted == property.posted then
      return none
    else
      return some s!"{property.name} (posted {repr posted})"

/-! ## The matcher

A property of the fuzzy request (`JobRequest.fuzzy`) is a `Property`, run
by `failures`, as the clock's are. Whoever runs the list gives the runner a
matcher: the fuzzy model's handler for the fake, the library's binding for
the real services. The answers are the fuzzy port's own contract
(`Editor/Fuzzy/Contract.lean`) asked from inside a job, so a job is
answered what a command is; and the request waits for nothing. -/

/-- The properties every implementation of the job port's fuzzy request
has. -/
def fuzzyProperties : List Property :=
  {   name :=
        "a fuzzy request is answered without a wait: the job goes on, and the clock has not gone back across it"
      holds := do
        let before ← now
        let ranked ← Job.embedFuzzy (Fuzzy.rank "w" #["wq", "w"])
        return before ≤ (← now) && ranked.size == 2 } ::
    FuzzyContract.properties.map fun property =>
      { name := s!"a fuzzy request in a job: {property.name}"
        holds := Job.embedFuzzy property.holds }

/-! ## The URL opener

A property of the URL opener request (`JobRequest.urlOpener`) is a job that
opens URLs and returns whether it was answered as it should be, with what
the opener must have been handed once it has ended, in order, and the
reason the opener refuses with, if it does. Whoever runs the list gives the
runner an opener that takes every URL, or one that refuses every one with
the property's reason, and reads back what it took: the job model's opener
(`UrlOpenerModel`), the model's handler for the fake (`UrlOpenerModel.fake`),
and the library's recording and failing openers for the real binding, so no
run launches anything. An open waits for nothing on the job clock. -/

/-- One property of the URL opener request. -/
structure UrlOpenerProperty where
  /-- What must hold, as a sentence; printed when it does not. -/
  name : String
  /-- The reason the opener the job runs against refuses every URL with;
  `none` for one that takes every URL. -/
  refusal : Option String := none
  /-- The job: whether its answers were the property's. -/
  job : JobM Bool
  /-- What the opener has taken once the job has ended, oldest first. -/
  opened : Array String

/-- URLs that hold a space, `&`, `#` and characters outside ASCII, the
first twice. -/
def openedUrls : Array String :=
  #["https://example.com/a b?x=1&y=2#frag", "mailto:café@example.com", "https://例え.jp/日本語",
    "https://example.com/a b?x=1&y=2#frag"]

/-- Whether an open was answered that the system took it. -/
def opened? : Except String Unit → Bool
  | .ok () => true
  | .error _ => false

/-- Whether an open was answered the refusal `reason`. -/
def openRefusedWith (reason : String) : Except String Unit → Bool
  | .ok () => false
  | .error said => said == reason

/-- The properties every implementation of the job port's URL opener
request has. -/
def urlOpenerProperties : List UrlOpenerProperty :=
  [{  name :=
        "each URL a job opens reaches the opener once, in order and byte for byte, and each is answered ok"
      job := do
        let answers ← openedUrls.mapM Job.openUrl
        return answers.all opened?
      opened := openedUrls },
    { name :=
        "a URL the opener refuses is answered its reason, as an error the job reads, and the job goes on to open the next"
      refusal := some "aucun gestionnaire: é"
      job := do
        let first ← Job.openUrl "https://example.com"
        let second ← Job.openUrl "mailto:x@example.com"
        return openRefusedWith "aucun gestionnaire: é" first &&
            openRefusedWith "aucun gestionnaire: é" second
      opened := #[] },
    { name :=
        "an open is answered without a wait on the job clock: the job goes on, and the clock has not gone back across it"
      job := do
        let before ← now
        let answer ← Job.openUrl "https://example.com/clock"
        return before ≤ (← now) && opened? answer
      opened := #["https://example.com/clock"] }]

/-- Runs each of `properties` with `run`, which runs the job to its end
against an opener that refuses with the property's reason, if it has one,
and answers whether the job held and what the opener took, and returns the
names of those that did not hold. -/
def urlOpenerFailures (run : Option String → JobM Bool → IO (Option Bool × Array String))
    (properties : List UrlOpenerProperty) : IO (List String) :=
  properties.filterMapM fun property => do
    let (held, opened) ← run property.refusal property.job
    if held == some true && opened == property.opened then
      return none
    else
      return some s!"{property.name} (held {repr held}, opened {repr opened})"

/-! ## Evaluation

A property of the evaluation request (`JobRequest.evaluation`) is a job
that asks the port and returns whether it was answered as it should be.
Whoever runs the list gives the runner a service with the contract's config
installed (`evaluationModel`: the generation `evaluationGeneration`), and
the properties ask only what any implementation answers alike: the
generation, a start, a run of the empty input, which says nothing, and
releases. -/

/-- The generation of the config the properties' service has installed. -/
def evaluationGeneration : Nat :=
  3

/-- The evaluation model with the contract's config installed: the
generation `evaluationGeneration`, declaring `fromConfig`. -/
def evaluationModel : EvaluationModel :=
  EvaluationModel.installed evaluationGeneration #["fromConfig"] {}

/-- Whether a reply was a value `holds` accepts. -/
def answered {α : Type} (holds : α → Bool) : Except String α → Bool
  | .ok value => holds value
  | .error _ => false

/-- The properties every implementation of the job port's evaluation
request has. -/
def evaluationProperties : List Property :=
  [{  name :=
        "an evaluation request from a job is answered by the service the runner was given: the generation in force, and a start of that generation's environment"
      holds := do
        let generation ← Evaluation.generation
        let started ← Evaluation.start
        return answered (· == evaluationGeneration) generation &&
            answered (·.generation == evaluationGeneration) started },
    { name :=
        "a run in a job is answered with a fresh slot after it, which the job can release, and a slot released is refused when named again"
      holds := do
        let .ok started ← Evaluation.start | return false
        let .ok outcome ← Evaluation.run started.slot "" | return false
        let first ← Evaluation.release outcome.after
        let again ← Evaluation.release outcome.after
        let kept ← Evaluation.release started.slot
        return outcome.after != started.slot && outcome.messages.isEmpty &&
            answered (fun _ => true) first &&
            !answered (fun _ => true) again &&
            answered (fun _ => true) kept },
    { name :=
        "an evaluation request is answered without a wait on the job clock: the job goes on, and the clock has not gone back across it"
      holds := do
        let before ← now
        let started ← Evaluation.start
        return before ≤ (← now) && answered (fun _ => true) started }]

/-! ## Grammar registrations

A property of the grammar registration (`JobRequest.grammar`) is a job that
registers and returns whether it was answered as it should be. The
properties are over the fixture grammar library (`GrammarFixture`), and run
against three implementations held to the same answers: the job model and
the runner over the fake grammar service (`FakeGrammars`), each given the
table that describes the fixture library (`GrammarFixture.registry`), and
the runner over the library's syntax worker, whose real adapter loads the
built fixture library from disk. A registration of the fixture's grammar
answers its name, for every policy a source may declare; a library that is
not there, a symbol the library does not export and a grammar of ABI 0 are
each refused as their own refusal.

No property registers a name the core's tests registered before (`json`):
on the real service that would replace that grammar for the rest of the
run. That a service with
no table refuses every registration `unsupported` is the model's, pinned by
`ModelTest.grammarRegistryChecks`. -/

/-- The fixture grammar library: the shared library
`crates/editor-syntax-fixture-ini` builds, a small INI grammar of our own
that no test registers before, exporting the symbols named in this namespace. The
real run is handed the built library's path; the model's run a path it never
reads from disk. -/
structure GrammarFixture where
  /-- The library's path: absolute, for the real run. -/
  library : String

namespace GrammarFixture

/-- The symbol that exports the fixture's grammar. -/
def symbol : String :=
  "tree_sitter_ini"

/-- The name its grammar is registered under. -/
def name : String :=
  "ini"

/-- The symbol that exports the same grammar under the name `json`, which
the core's tests register from their grammars. No property registers it;
the table lists it as the library does. -/
def overridingSymbol : String :=
  "tree_sitter_json"

/-- A symbol the fixture library does not export. -/
def absentSymbol : String :=
  "tree_sitter_absent"

/-- The symbol that exports a language of ABI 0, which no parsing library
speaks. -/
def abi0Symbol : String :=
  "tree_sitter_abi_0"

/-- The table of libraries that describes the fixture library: the one
library, exporting its grammar, the same grammar under `json`'s name, and a
grammar of another ABI. -/
def registry (fixture : GrammarFixture) : GrammarRegistry :=
  {
    libraries :=
      some
        #[(fixture.library,
            .exports
              #[(symbol, .grammar), (overridingSymbol, .grammar), (abi0Symbol, .otherAbi)])] }

end GrammarFixture

/-- The source of `symbol` in `library`, declaring `policy`. -/
def grammarSource (library symbol : String) (policy : Option ReparsePolicy := none) :
    GrammarSource :=
  { library, symbol, policy }

/-- The policies a source may declare. -/
def grammarPolicies : List (Option ReparsePolicy) :=
  [none, some .incremental, some .whole]

/-- The properties every implementation of the job port's grammar
registration has, over `fixture`. -/
def grammarProperties (fixture : GrammarFixture) : List Property :=
  [{  name :=
        "a registration of the fixture library's grammar answers its name, for each declared policy"
      holds :=
        grammarPolicies.allM fun policy => do
          match ← Grammar.register (grammarSource fixture.library GrammarFixture.symbol policy) with
          | .ok name =>
            return name == GrammarFixture.name
          | .error _ =>
            return false },
    { name := "a library that is not there is refused not found, for each declared policy"
      holds :=
        grammarPolicies.allM fun policy => do
          let source :=
            grammarSource "/nonexistent/libtree-sitter-python.so" "tree_sitter_python" policy
          return (← Grammar.register source) matches .error (.refused .notFound) },
    { name := "a symbol the fixture library does not export is refused missing symbol"
      holds := do
        let source := grammarSource fixture.library GrammarFixture.absentSymbol
        return (← Grammar.register source) matches .error (.refused .missingSymbol) },
    { name := "the fixture library's grammar of ABI 0 is refused unsupported ABI"
      holds := do
        let source := grammarSource fixture.library GrammarFixture.abi0Symbol
        return (← Grammar.register source) matches .error (.refused .unsupportedAbi) }]

/-! ## Snapshots

A property of the snapshot read (`JobRequest.snapshot`) is the table of
snapshots published when the job runs, each slot a snapshot's text or `none`
for one released, and a job that returns whether it held. Whoever runs the
list publishes the table: the model as its files' published snapshots, the
runner over the fake clock as a function over the table, and the runner
over the library as the read half of a real table of snapshots, with the
released ones released. What needs equality (that the read registers no
wait and leaves the clock where it was) is checked against the model and
the fake alone (`ModelTest.jobModelChecks`). -/

/-- One property of the snapshot read. -/
structure SnapshotProperty where
  /-- What must hold, as a sentence; printed when it does not. -/
  name : String
  /-- The table published when the job runs: by the snapshot's id, its text,
  or `none` for one that was released. -/
  published : Array (Option String)
  /-- Observes the property; `true` when it holds. -/
  holds : JobM Bool

/-- The table of snapshots the snapshot properties are run with: an ASCII
text, one released, one with a two-byte character and a CRLF, and an empty
one. -/
def snapshotTable : Array (Option String) :=
  #[some "alpha beta", none, some "café\r\nau", some ""]

/-- The properties every implementation of the snapshot read has. -/
def snapshotProperties : List SnapshotProperty :=
  [{  name :=
        "a snapshot's text read in a job is its contents, whatever they hold; a released id and one that names nothing answer none"
      published := snapshotTable
      holds := do
        let first ← readSnapshot ⟨0⟩
        let released ← readSnapshot ⟨1⟩
        let third ← readSnapshot ⟨2⟩
        let empty ← readSnapshot ⟨3⟩
        let missing ← readSnapshot ⟨9⟩
        return first == some "alpha beta" && released.isNone && third == some "café\r\nau" &&
            empty == some "" &&
            missing.isNone },
    { name :=
        "a snapshot read is answered without a wait: the job goes on, and the clock has not gone back across it"
      published := snapshotTable
      holds := do
        let before ← now
        let read ← readSnapshot ⟨0⟩
        return before ≤ (← now) && read.isSome }]

/-- Runs each of `properties` with `run`, which publishes the property's
table and runs its job to its end, and returns the names of those that did
not hold. -/
def snapshotFailures (run : Array (Option String) → JobM Bool → IO (Job.Outcome Bool))
    (properties : List SnapshotProperty) : IO (List String) :=
  failures'
    (properties.map fun (property : SnapshotProperty) =>
      (property.name, run property.published property.holds))
where
  /-- The names of the runs that did not end `true`. -/
  failures' (runs : List (String × IO (Job.Outcome Bool))) : IO (List String) :=
    runs.filterMapM fun (name, run) => do
      match ← run with
      | .finished true =>
        return none
      | .finished false =>
        return some name
      | .failed message =>
        return some s!"{name} (the job failed with `{message}`)"
      | .cancelled =>
        return some s!"{name} (the job was cancelled)"

/-! ## A package's services

A property of a package's service (`JobRequest.package`,
`Editor/PackageService.lean`) runs on a rig (`PackageRig`): a subject, the
service with two requests it answers and what each reply must be, and what
the rig can do with it: run a job to its end, and, where the rig has a
runner, run two jobs whose requests are in flight together, cancel a job
held in its package wait, and flush the service behind a request. A rig
that cannot do one, the model, keeps that property trivially, as a flush
rig that cannot hold work does (`FlushContract.heldBehind`). The same list
runs three ways: against the model of package services (`JobModel.packages`)
and against the runner over the fake (`FakePackageService`), by
`model-test` (`ModelTest.packageServiceChecks`), and against the runner
over a package's own crate, echo's, by its linked test
(`EchoTest.Linked.echoJobChecks`). -/

/-- The service a package property is run on, and two requests it answers,
each with what its reply must be. -/
structure PackageSubject where
  /-- The service's name. -/
  service : String
  /-- A request the service answers. -/
  request : PackageRequest
  /-- Whether a reply is the one `request` must have. -/
  answers : Dynamic → Bool
  /-- Another request it answers, with a reply of its own. -/
  other : PackageRequest
  /-- Whether a reply is the one `other` must have. -/
  otherAnswers : Dynamic → Bool

/-- What a package property is run on: the subject, and what the rig can do
with it. -/
structure PackageRig where
  /-- Which rig, as a failure names it. -/
  name : String
  /-- The service and its requests. -/
  subject : PackageSubject
  /-- Runs a job to its end: how it ended. -/
  run : JobM Bool → IO (Job.Outcome Bool)
  /-- Runs two jobs whose package requests are in flight together, each
  started before either's reply is taken: how each ended. None for a rig
  that runs one job at a time, which runs them in turn. -/
  both : Option (JobM Bool → JobM Bool → IO (Job.Outcome Bool × Job.Outcome Bool)) := none
  /-- Runs a job of the rig's that is held in a package wait the service
  does not end by itself, cancels it there, and says how it ended. None for
  a rig with no runner. -/
  cancelled : Option (IO (Job.Outcome Bool)) := none
  /-- Starts the subject's request at the service as a wait of its own, then
  flushes the service: whether the flush completed, and whether the
  request's wait had ended by then. None for a rig with no runner. -/
  flushed : Option (IO (Bool × Bool)) := none

/-- One property of a package's service. -/
structure PackageProperty where
  /-- What must hold, as a sentence. -/
  name : String
  /-- Observes it on a rig: whether it holds, or why not, thrown. -/
  holds : PackageRig → IO Bool

/-- A job that asks `request` and holds when its reply `answers`. -/
def askedAnswers (request : PackageRequest) (answers : Dynamic → Bool) : JobM Bool := do
  match ← PackageService.ask request with
  | .ok reply =>
    return answers reply
  | .error _ =>
    return false

/-- Whether `outcome` is a job that finished holding. -/
def heldTrue (outcome : Job.Outcome Bool) : Bool :=
  outcome == .finished true

/-- The properties every implementation of a package's service has, run on
a runner. -/
def packageProperties : List PackageProperty :=
  [{  name := "a package's request completes with its reply"
      holds := fun rig => do
        return heldTrue (← rig.run (askedAnswers rig.subject.request rig.subject.answers)) },
    { name := "a request to a service the runner was not given is answered noSuchService"
      holds := fun rig => do
        let unknown := s!"{rig.subject.service}-unknown"
        let job : JobM Bool := do
          match ← PackageService.ask { rig.subject.request with service := unknown } with
          | .error (.noSuchService named) =>
            return named == unknown
          | _ =>
            return false
        return heldTrue (← rig.run job) },
    { name := "two requests in flight each get their own reply"
      holds := fun rig => do
        let first := askedAnswers rig.subject.request rig.subject.answers
        let second := askedAnswers rig.subject.other rig.subject.otherAnswers
        match rig.both with
        | some both =>
          let (one, two) ← both first second
          return heldTrue one && heldTrue two
        | none =>
          return heldTrue (← rig.run first) && heldTrue (← rig.run second) },
    { name := "a job cancelled in its package wait ends cancelled"
      holds := fun rig => do
        let some cancelled := rig.cancelled | return true
        return (← cancelled) == .cancelled },
    { name := "a flush completes after a request started before it"
      holds := fun rig => do
        let some flushed := rig.flushed | return true
        let (completed, before) ← flushed
        return completed && before }]

/-- Runs every package property on each of `rigs`, and returns the failures,
each named `<rig>: <property>`, with what was thrown. -/
def packageFailures (rigs : List PackageRig) : IO (List String) := do
  let mut failed := []
  for rig in rigs do
    for property in packageProperties do
      let name := s!"{rig.name}: {property.name}"
      try
        unless ← property.holds rig do
          failed := failed ++ [name]
      catch error =>
        failed := failed ++ [s!"{name} ({error})"]
  return failed

end Editor.JobContract
