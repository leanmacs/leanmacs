import Editor.Command.Call
import Editor.Invocation
import Editor.Test.Driver
import Editor.Test.Keys
import Editor.Test.Prompts
import Workspace.Forget
import Workspace.Remembered
import Workspace.RememberedDisk
import WorkspaceTest.Check
import WorkspaceTest.Kit
import WorkspaceTest.Support.FindFile

/-!
# Model tests: `Workspace/Remembered.lean`

The model tests of the remembered projects: `rememberedChecks`, of the pure
core (`Workspace/Remembered.lean`), of its file through the jobs and
commands (`Workspace/RememberedDisk.lean`) and of `project-forget`
(`Workspace/Forget.lean`). The test driver's root, `WorkspaceTest/Model.lean`,
runs them; its module doc says what each shows.
-/

namespace WorkspaceTest

open Editor
open Editor.Test
open Editor.Workspace.Remembered

namespace RememberedTest

/-- The project of the workspace driver's world, `r`, with its main checkout
`/r` and its worktree `/w`. -/
def rProject : Project :=
  { identity := .remote "github.com/o/r", name := "r" }

/-- A project with no origin, `q`, identified by its common git
directory. -/
def qProject : Project :=
  { identity := .commonDir "/q/.git", name := "q" }

/-- The state directory of the checks. -/
def state : System.FilePath :=
  "/state"

/-- The file the checks' remembered projects are kept in. -/
def storePath : System.FilePath :=
  storeFile state

/-- A document with a record of each identity kind. -/
def everyKind : Document :=
  {
    projects :=
      #[{ identity := .remote "github.com/o/r", name := "r"
          workspaces := #[{ root := "/r", used := 3 }, { root := "/w", used := 1 }] },
        { identity := .commonDir "/q/.git", name := "q",
          workspaces := #[{ root := "/q", used := 2 }] },
        { identity := .root "/x", name := "x", workspaces := #[{ root := "/x", used := 4 }] },
        { identity := .declared "c", name := "c", workspaces := #[] }] }

/-- What the listing says, for comparing: each entry's name, identity, roots
and use. -/
def listingText (entries : Array Entry) : String :=
  "; ".intercalate
    (entries.toList.map fun entry =>
      s!"{entry.name} {entry.identity.describe} {entry.roots.toList} {entry.used}")

/-- The name of the checks' command that says the listing
(`RememberedDisk.listing`, `listingText`). -/
def listingName : String :=
  "remembered-listing"

/-- The jobs of the checks: the finder checks', and the remembered projects'
load and save. -/
def jobs (name : String) : Option (List Argument → Work) :=
  if name == Workspace.RememberedDisk.loadJob then some Workspace.RememberedDisk.loadWork
  else
    if name == Workspace.RememberedDisk.saveJob then some Workspace.RememberedDisk.saveWork
    else FindFileTest.jobs name

/-- The commands of the checks: the finder checks', `project-forget` and the
listing's. -/
def commands : List (String × Dispatched) :=
  FindFileTest.commands ++
    [(Workspace.Forget.forgetName, fun call => do
        Workspace.Forget.forgetCommand call
        return none),
      (listingName, fun _ => do
        message (listingText (← Workspace.RememberedDisk.listing))
        return none)]

/-- The keys of the checks: the finder checks', and `C-o p` runs
`project-forget`. -/
def bindings : List (String × Invocation) :=
  FindFileTest.bindings ++ [("C-o p", invoke Workspace.Forget.forgetName)]

/-- The driver of the checks: the finder checks' with the remembered
projects' jobs and `project-forget`, its state directory `directory`, config's
roots `roots`, and `files` as its world when given. -/
def driver (directory : Option System.FilePath := some state)
    (roots : Array Workspace.ConfigRoot := #[]) (files : Option FileModel := none) :
    Option TestDriver :=
  (FindFileTest.driver (registered := jobs) (commands := commands) (bindings := bindings)).map
    fun driver =>
    { driver with
      loop := { driver.loop with state := { driver.loop.state with stateDirectory := directory } }
      keys :=
        { driver.keys with registered := { driver.keys.registered with workspaceRoots := roots } }
      jobs := { driver.jobs with files := files.getD driver.jobs.files } }

/-- `driver` once every post it holds has arrived and every job it holds has
finished, but those called `but`, oldest first, with those they start. -/
def settledExcept (driver : TestDriver) (but : String := "") : TestDriver :=
  (List.range 64).foldl
    (fun driver _ =>
      match driver.posting[0]? with
      | some job => (driver.posted job.id).1
      | none =>
        match driver.pending.find? (·.name != but) with
        | some job => (driver.finish job.id).1
        | none => driver)
    driver

/-- `driver` once everything it holds is settled. -/
def drained (driver : TestDriver) : TestDriver :=
  settledExcept driver

/-- `driver` once `keys` are pressed, and drained. -/
def after (driver : TestDriver) (keys : String) : TestDriver :=
  drained (fedTo driver (presses keys)).1

/-- `driver` once `command` is invoked with `arguments`, and drained. -/
def ran (driver : TestDriver) (command : String) (arguments : List Argument := []) : TestDriver :=
  drained (driver.stepped (driver.loop.invoke driver.handed { command, arguments })).1

/-- The bytes of the store file in `driver`'s world. -/
def storeBytes (driver : TestDriver) : Option ByteArray :=
  (driver.jobs.files.file? storePath).map (·.bytes)

/-- The document the store file holds in `driver`'s world. -/
def storeOf (driver : TestDriver) : Option Document := do
  (Document.read (← storeBytes driver)).toOption

/-- What `driver` keeps of the remembered projects. -/
def kept (driver : TestDriver) : Kept :=
  keptOf driver.loop.state

/-- A fresh driver over the world `driver` left, as after a restart: a new
state, no buffers, the same files. -/
def restarted (driver : TestDriver) : Option TestDriver :=
  RememberedTest.driver (files := some driver.jobs.files)

/-- The texts and annotations the prompt open in `driver` lists. -/
def listed (driver : TestDriver) : Option (Array (String × Option String)) :=
  (candidatesOf driver).map (·.listed.map fun shown => (shown.text, shown.candidate.annotation))

end RememberedTest

open RememberedTest in
/-- The checks of the remembered projects (`Workspace/Remembered.lean`,
`Workspace/RememberedDisk.lean`, `Workspace/Forget.lean`): the pure core,
then the acceptance criteria of project-switching phase 2 on the finder
checks' driver over the job model, with the state directory `/state`. -/
def rememberedChecks : List Check :=
  [{  name :=
        "a document with a record of each identity kind is its file's text read back, and the text is the JSON the module docs show"
      run :=
        pure <|
          (Document.read everyKind.render.toUTF8).toOption == some everyKind &&
            ({ projects := #[everyKind.projects[0]!] } : Document).render ==
              "{\"version\":1,\"projects\":[{\"identity\":{\"remote\":\"github.com/o/r\"},\"name\":\"r\",\"workspaces\":[{\"root\":\"/r\",\"used\":3},{\"root\":\"/w\",\"used\":1}]}]}" },
    { name :=
        "a document of version 2 is refused as newer than this editor's, and one that is no document is refused"
      run :=
        pure <|
          (match Document.read "{\"version\":2,\"projects\":[]}".toUTF8 with
            | .error reason => reason == "version 2 is newer than this editor's 1"
            | .ok _ => false) &&
            (Document.read "not json".toUTF8).toOption.isNone &&
            (Document.read
                "{\"version\":1,\"projects\":[{\"name\":\"r\"}]}".toUTF8).toOption.isNone },
    { name :=
        "a use of a new project adds a record with its identity, name and root; a use of another root of it adds the root to that record, as the most recent; a use of the most recent root changes nothing; a use of an older root makes it the most recent"
      run :=
        pure <|
          let (first, added) := ({} : Document).use rProject "/r"
          let (second, rooted) := first.use rProject "/w"
          let (third, again) := second.use rProject "/w"
          let (fourth, older) := third.use rProject "/r"
          added && rooted && !again && older &&
            first.projects ==
              #[{ identity := .remote "github.com/o/r", name := "r"
                  workspaces := #[{ root := "/r", used := 1 }] }] &&
            second.projects.size == 1 &&
            second.projects[0]!.workspaces ==
              #[{ root := "/r", used := 1 }, { root := "/w", used := 2 }] &&
            third == second &&
            (fourth.projects[0]!.recent.map (·.root)) == #[("/r" : System.FilePath), "/w"] },
    { name :=
        "the records are listed most recently used first, and a forget drops the record of its identity alone"
      run :=
        pure <|
          let (one, _) := ({} : Document).use rProject "/r"
          let (two, _) := one.use qProject "/q"
          (two.recent.map (·.name)) == #["q", "r"] &&
            ((two.forget rProject.identity).projects.map (·.name)) == #["q"] },
    { name :=
        "the listing is the kept projects, most recently used first, then config's roots: one of a remembered identity added to its entry, others each an entry with no use, declared by name or by root"
      run :=
        pure <|
          let (one, _) := ({} : Document).use rProject "/r"
          let (two, _) := one.use { identity := .declared "c", name := "c" } "/c"
          let (three, _) := two.use rProject "/w"
          let entries :=
            Workspace.Remembered.listed { disk := .read, document := three }
              #[{ root := "/c2/", project := some "c" }, { root := "/e" }, { root := "/r" }]
          entries ==
            #[{ identity := .remote "github.com/o/r", name := "r", roots := #["/w", "/r"]
                used := some 3 },
              { identity := .declared "c", name := "c", roots := #["/c", "/c2"], used := some 2 },
              { identity := .root "/e", name := "e", roots := #["/e"], used := none },
              { identity := .root "/r", name := "r", roots := #["/r"], used := none }] },
    { name :=
        "what the editor keeps is its store's tree read back: the document, the uses and the commands waiting, and each state of the file"
      run :=
        pure <|
          let kept : Kept :=
            { disk := .unreadable "why", document := everyKind
              pending :=
                #[(rProject, "/r"),
                  ({ qProject with
                      remote := some "o", commonDir := some "/q/.git" },
                    "/q")]
              waiting :=
                [{ command := "project-forget",
                   arguments := [.str "r", .nat 1, .int (-1), .bool true] }].toArray
              said := true }
          store.decode (store.encode kept) == some kept &&
            [Disk.notRead, .reading, .read, .memoryOnly].all fun disk =>
              store.decode (store.encode { disk }) == some { disk } },
    { name :=
        "criterion 1 on the models: opening a file in a project never remembered writes a record of its identity, name and workspace root to /state/remembered-projects.json"
      run :=
        pure <|
          match driver with
          | none => false
          | some driver =>
            let opened := after driver "C-o a"
            storeOf opened ==
                some
                  {
                    projects :=
                      #[{ identity := .remote "github.com/o/r", name := "r"
                          workspaces := #[{ root := "/r", used := 1 }] }] } &&
              (kept opened).disk == .read },
    { name :=
        "criterion 2 on the models: opening a file in the second worktree adds its root to the project's one record, as the most recently used; a second file of the first worktree, cached, writes the order again"
      run :=
        pure <|
          match driver with
          | none => false
          | some driver =>
            let both := after (after driver "C-o a") "C-o w"
            let back := after both "C-o b"
            (storeOf both).map (·.projects.size) == some 1 &&
              (storeOf both).map (fun document => document.projects[0]!.recent.map (·.root)) ==
                some #[("/w" : System.FilePath), "/r"] &&
              (storeOf back).map (fun document => document.projects[0]!.recent.map (·.root)) ==
                some #[("/r" : System.FilePath), "/w"] },
    { name :=
        "criterion 3 on the models: after a restart, project-forget with no argument reads the store and opens Forget project: listing r annotated with /w, and the listing is the one before the restart"
      run :=
        pure <|
          match driver with
          | none => false
          | some driver =>
            let both := after (after driver "C-o a") "C-o w"
            let before := ran both listingName
            match restarted both with
            | none => false
            | some fresh =>
              let asked := after fresh "C-o p"
              let listedAfter := ran asked listingName
              FindFileTest.labelOf asked == some Workspace.Forget.forgetPrompt &&
                listed asked == some #[("r", some "/w")] &&
                before.loop.state.echo ==
                  listingText
                    #[{ identity := .remote "github.com/o/r", name := "r", roots := #["/w", "/r"]
                        used := some 2 }] &&
                listedAfter.loop.state.echo == before.loop.state.echo },
    { name :=
        "criterion 4 on the models: roots config declares are listed before any file under them is opened, c by its declared name and e by its root, and nothing is written"
      run :=
        pure <|
          match driver (roots := #[{ root := "/c", project := some "c" }, { root := "/e" }]) with
          | none => false
          | some driver =>
            let listing := ran driver listingName
            listing.loop.state.echo ==
                listingText
                  #[{ identity := .declared "c", name := "c", roots := #["/c"], used := none },
                    { identity := .root "/e", name := "e", roots := #["/e"], used := none }] &&
              storeBytes listing == none },
    { name :=
        "criterion 5 on the models: project-forget r says it forgot r and the file holds no record; after a restart nothing is listed and project-forget says no project is remembered, with no prompt"
      run :=
        pure <|
          match driver with
          | none => false
          | some driver =>
            let forgotten :=
              ran (after (after driver "C-o a") "C-o w") Workspace.Forget.forgetName [.str "r"]
            match restarted forgotten with
            | none => false
            | some fresh =>
              let asked := after fresh "C-o p"
              let listing := ran asked listingName
              forgotten.loop.state.echo == Workspace.Forget.forgot "r" &&
                storeOf forgotten == some {} &&
                asked.loop.state.echo == Workspace.Forget.noneRemembered &&
                asked.loop.state.prompt.isNone &&
                listing.loop.state.echo == "" },
    { name :=
        "a project chosen in the Forget project: prompt is forgotten, and a typed text that matches no remembered project says so and forgets nothing"
      run :=
        pure <|
          match driver with
          | none => false
          | some driver =>
            let opened := after driver "C-o a"
            let chosen := after (after opened "C-o p") "C-o j C-o y"
            let typed := ran opened Workspace.Forget.forgetName [.str "zz"]
            chosen.loop.state.echo == Workspace.Forget.forgot "r" && storeOf chosen == some {} &&
              typed.loop.state.echo == Workspace.Forget.noMatch "zz" &&
              (storeOf typed).map (·.projects.size) == some 1 },
    { name :=
        "two remembered projects of one name are each listed in the Forget project: prompt as r (<identity>), and project-forget with one of those labels forgets that record and leaves the other"
      run :=
        pure <|
          let remote : Record :=
            { identity := .remote "github.com/o/r", name := "r"
              workspaces := #[{ root := "/r", used := 2 }] }
          let rooted : Record :=
            { identity := .root "/x/r", name := "r",
              workspaces := #[{ root := "/x/r", used := 1 }] }
          let remoteLabel := s!"r ({remote.identity.describe})"
          let rootedLabel := s!"r ({rooted.identity.describe})"
          let seeded : Document := { projects := #[remote, rooted] }
          match
            (RememberedTest.driver).bind fun plain =>
              RememberedTest.driver (files :=
                some (plain.jobs.files.withFile storePath seeded.render.toUTF8)) with
          | none => false
          | some driver =>
            let asked := after driver "C-o p"
            let forgotRooted := ran driver Workspace.Forget.forgetName [.str rootedLabel]
            let forgotRemote := ran driver Workspace.Forget.forgetName [.str remoteLabel]
            remoteLabel != rootedLabel &&
              listed asked == some #[(remoteLabel, some "/r"), (rootedLabel, some "/x/r")] &&
              forgotRooted.loop.state.echo == Workspace.Forget.forgot "r" &&
              storeOf forgotRooted == some { projects := #[remote] } &&
              storeOf forgotRemote == some { projects := #[rooted] } },
    { name :=
        "a use made while the load is under way is queued and written with the read document: the second worktree's root opened before the load finished is in the file"
      run :=
        pure <|
          match driver with
          | none => false
          | some driver =>
            let loading :=
              settledExcept (fedTo driver (presses "C-o a")).1 Workspace.RememberedDisk.loadJob
            let both :=
              settledExcept (fedTo loading (presses "C-o w")).1 Workspace.RememberedDisk.loadJob
            let done := drained both
            (kept both).disk == .reading && (kept both).pending.size == 2 &&
              (storeOf done).map (fun document => document.projects[0]!.recent.map (·.root)) ==
                some #[("/w" : System.FilePath), "/r"] },
    { name :=
        "project-forget run while the load a file's open started is under way waits for it and then forgets: it does not say none is remembered, and it is not lost"
      run :=
        pure <|
          match driver with
          | none => false
          | some driver =>
            let loading :=
              settledExcept (fedTo driver (presses "C-o a")).1 Workspace.RememberedDisk.loadJob
            let asking :=
              (loading.stepped
                  (loading.loop.invoke loading.handed
                    { command := Workspace.Forget.forgetName, arguments := [.str "r"] })).1
            let done := drained asking
            (kept asking).disk == .reading && (kept asking).waiting.size == 1 &&
              asking.loop.state.echo != Workspace.Forget.noneRemembered &&
              done.loop.state.echo == Workspace.Forget.forgot "r" &&
              storeOf done == some {} },
    { name :=
        "a store file that does not parse is said once, at the first open, never written over after more opens, and project-forget says it cannot be read"
      run :=
        pure <|
          let garbage := "not json".toUTF8
          match
            (RememberedTest.driver).bind fun plain =>
              RememberedTest.driver (files :=
                some (plain.jobs.files.withFile storePath garbage)) with
          | none => false
          | some driver =>
            let reason :=
              match Document.read garbage with
              | .error reason => reason
              | .ok _ => ""
            let first := after driver "C-o a"
            let second := after first "C-o w"
            let forgot := after second "C-o p"
            first.loop.state.echo == unreadableSentence storePath reason &&
              second.loop.state.echo != first.loop.state.echo &&
              storeBytes second == some garbage &&
              forgot.loop.state.echo == unreadableSentence storePath reason &&
              forgot.loop.state.prompt.isNone },
    { name :=
        "with no state directory nothing is written and opening files still finds their workspaces; project-forget says once that projects are kept for this run only"
      run :=
        pure <|
          match driver (directory := none) with
          | none => false
          | some driver =>
            let opened := after (after driver "C-o a") "C-o w"
            let first := ran opened Workspace.Forget.forgetName [.str "zz"]
            let second := ran first Workspace.Forget.forgetName [.str "zz"]
            (opened.jobs.files.files.filter (·.path.toString.startsWith "/state")).isEmpty &&
              (kept opened).disk == .memoryOnly &&
              (kept opened).document.projects.size == 1 &&
              first.loop.state.echo == s!"{Workspace.Forget.noMatch "zz"}; {memoryOnlySentence}" &&
              second.loop.state.echo == Workspace.Forget.noMatch "zz" }]

end WorkspaceTest
