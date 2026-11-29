//! The core's resolvers run through the real adapter on a real git
//! repository, so the build ID and the commit are checked against git
//! itself and not only against the fake's canned output.
//!
//! The repository is made in a temporary directory this test owns, with
//! one empty commit whose committer time is 2001-02-03 04:05:06 UTC, given
//! in another zone, and whose author time is another day: the build ID must
//! be the committer time in UTC. The environment is the empty fake, as
//! with `LEANMACS_BUILD_ID` and `LEANMACS_COMMIT` unset, so git is asked.
//! The commit is compared with `git rev-parse HEAD`, run here directly.
//! git's identity, dates and config for the setup are given to each child
//! alone; the test's own environment, the working directory and the
//! project's repository are not touched. Each child has `GIT_DIR`,
//! `GIT_WORK_TREE` and `GIT_INDEX_FILE` removed, which a git hook exports
//! and which would otherwise point the setup's git at the repository the
//! hook runs in; a test leaks them, pointed at a decoy, into the setup's
//! children and checks the decoy is untouched.

use std::ffi::OsStr;
use std::path::Path;
use std::process::Command;

use editor_release::fake::FakeEnv;
use editor_release::ports::Files;
use editor_release::{build_id, commit};
use editor_release_std::{StdFiles, StdProcess};
use tempfile::TempDir;

/// The variables that would point git elsewhere than `-C`'s directory,
/// which a git hook exports: the setup removes them on each child.
const GIT_LOCATION: [&str; 3] = ["GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE"];

/// Runs git in `repo` with a config and identity of the test's own, and
/// returns its standard output.
fn git(repo: &Path, args: &[&str]) -> String {
    git_inheriting(repo, args, &[])
}

/// [`git`], with `inherited` set on the child first, standing for what the
/// test process might have inherited, as from a git hook.
#[expect(
    clippy::disallowed_methods,
    reason = "the adapter's test runs real git in a temporary repository it owns"
)]
fn git_inheriting(repo: &Path, args: &[&str], inherited: &[(&str, &OsStr)]) -> String {
    let mut command = Command::new("git");
    command.envs(inherited.iter().copied());
    for name in GIT_LOCATION {
        command.env_remove(name);
    }
    let output = command
        .arg("-C")
        .arg(repo)
        .args(args)
        .env("GIT_CONFIG_GLOBAL", "/dev/null")
        .env("GIT_CONFIG_NOSYSTEM", "1")
        .env("GIT_AUTHOR_NAME", "Ada")
        .env("GIT_AUTHOR_EMAIL", "ada@example.invalid")
        .env("GIT_AUTHOR_DATE", "@1700000000 +0000")
        .env("GIT_COMMITTER_NAME", "Ada")
        .env("GIT_COMMITTER_EMAIL", "ada@example.invalid")
        // 2001-02-03 04:05:06 UTC, written in a zone two hours east.
        .env("GIT_COMMITTER_DATE", "2001-02-03T06:05:06+02:00")
        .output()
        .expect("git runs");
    assert!(output.status.success(), "git {args:?}: {output:?}");
    String::from_utf8(output.stdout).expect("UTF-8")
}

#[test]
fn resolve_reads_head_s_committer_time_in_utc_and_its_sha_from_git() {
    let dir = TempDir::new().expect("a temporary directory");
    let repo = dir.path();
    git(repo, &["init", "-q"]);
    git(repo, &empty_commit("one"));

    let id = build_id::resolve(&FakeEnv::default(), &mut StdProcess, repo).expect("a build ID");
    assert_eq!(id.as_str(), "20010203040506");

    let sha = commit::resolve(&FakeEnv::default(), &mut StdProcess, repo).expect("a commit");
    assert_eq!(sha.as_str(), git(repo, &["rev-parse", "HEAD"]).trim());
}

/// The bytes of the file at `path`, read through the real files adapter,
/// or `None` when nothing is there.
fn read(path: &Path) -> Option<Vec<u8>> {
    StdFiles.read(path).ok()
}

/// The arguments of the setup's empty commit, with the subject `subject`.
fn empty_commit(subject: &str) -> [&str; 8] {
    [
        "-c",
        "commit.gpgsign=false",
        "commit",
        "-q",
        "--allow-empty",
        "--no-verify",
        "-m",
        subject,
    ]
}

#[test]
fn the_setup_git_runs_in_its_own_repository_when_a_hook_leaks_git_dir() {
    let decoy_dir = TempDir::new().expect("a temporary directory");
    let decoy = decoy_dir.path();
    git(decoy, &["init", "-q"]);
    git(decoy, &empty_commit("decoy"));
    let decoy_git = decoy.join(".git");
    let decoy_head = git(decoy, &["rev-parse", "HEAD"]);
    let decoy_config = read(&decoy_git.join("config"));
    let decoy_index = read(&decoy_git.join("index"));

    let leaked_index = decoy_git.join("index");
    let leaked: [(&str, &OsStr); 3] = [
        ("GIT_DIR", decoy_git.as_os_str()),
        ("GIT_WORK_TREE", decoy.as_os_str()),
        ("GIT_INDEX_FILE", leaked_index.as_os_str()),
    ];
    assert!(
        leaked
            .iter()
            .all(|(_, path)| Path::new(path).starts_with(decoy)),
        "every leaked path is inside the decoy's temporary directory"
    );
    let dir = TempDir::new().expect("a temporary directory");
    let repo = dir.path();
    git_inheriting(repo, &["init", "-q"], &leaked);
    git_inheriting(repo, &empty_commit("one"), &leaked);

    assert_eq!(git(decoy, &["rev-parse", "HEAD"]), decoy_head);
    assert_eq!(read(&decoy_git.join("config")), decoy_config);
    assert_eq!(read(&decoy_git.join("index")), decoy_index);
    assert_eq!(git(repo, &["log", "-1", "--format=%s"]).trim(), "one");
}

#[test]
fn resolve_outside_a_repository_says_to_set_the_variable() {
    let dir = TempDir::new().expect("a temporary directory");
    let missing = dir.path().join("not-a-repository");
    let error = build_id::resolve(&FakeEnv::default(), &mut StdProcess, &missing)
        .expect_err("no repository");
    assert!(
        error
            .to_string()
            .starts_with("set LEANMACS_BUILD_ID or run inside a git checkout"),
        "{error}"
    );
    let error =
        commit::resolve(&FakeEnv::default(), &mut StdProcess, &missing).expect_err("no repository");
    assert!(
        error
            .to_string()
            .starts_with("set LEANMACS_COMMIT or run inside a git checkout"),
        "{error}"
    );
}
