use super::super::new_run;
use super::super::tests::{SHA_A, SHA_B, split};
use super::*;

const LIST: &str = r"C:\Users\Jo O'Neil\Temp\app-list.json";

fn member(app: &str, sha256: &str) -> Member {
    let file = PathBuf::from(format!(r"C:\Users\Jo O'Neil\downloads\{app}-0.13.0.msi"));
    Member { app: app.into(), package: Package { file, sha256: sha256.into(), version: "0.13.0".into() } }
}

fn copy(folder: Option<&str>) -> Copy {
    Copy { product_code: "{FCC27CE8-9613-4A6D-9FCE-282D055B404A}".into(), confirmed: true, folder: folder.map(PathBuf::from) }
}

#[test]
fn a_batch_round_trips_on_the_command_line() {
    let run = new_run().unwrap();
    let members = vec![member("xdfilm", SHA_A), member("xdphoto", SHA_B)];
    let args = split(&parameters(&run, Path::new(LIST), &members).unwrap());
    assert_eq!(parse_args(&args), Some(Ok((run, PathBuf::from(LIST), members))));
    assert_eq!(super::super::parse_args(&args), None, "a batch is never read as a downgrade");
}

#[test]
fn the_helper_checks_every_part_of_a_batch_again() {
    let run = new_run().unwrap();
    let args = split(&parameters(&run, Path::new(LIST), &[member("xdfilm", SHA_A), member("xdphoto", SHA_B)]).unwrap());
    let refused = |args: &[OsString]| matches!(parse_args(args), Some(Err(_)));
    for (at, bad) in [(1, r"..\x"), (2, ""), (3, "Film Craft"), (4, "0.13.0;"), (5, "ab"), (6, ""), (7, r"..\xdphoto"), (7, "xdfilm")] {
        let mut changed = args.clone();
        changed[at] = bad.into();
        assert!(refused(&changed), "{at}: {bad}");
    }
    assert!(refused(&args[..3]), "no members");
    assert!(refused(&args[..args.len() - 1]), "an incomplete member");
    assert!(parse_args(&[]).is_none());
}

#[test]
fn a_member_that_could_break_out_of_its_quotes_or_overflow_the_line_installs_alone() {
    let mut quoted = member("xdphoto", SHA_A);
    quoted.package.file = PathBuf::from("C:\\a\"b.msi");
    let members = vec![(0, member("xdfilm", SHA_A)), (1, quoted), (2, member("xdwriter", SHA_B))];
    let (fit, alone) = fitting(members.clone(), Path::new(LIST), MAX_LINE);
    assert_eq!(fit.iter().map(|(at, _)| *at).collect::<Vec<_>>(), [0, 2]);
    assert_eq!(alone, [1]);

    let run = new_run().unwrap();
    let both: Vec<Member> = fit.into_iter().map(|(_, m)| m).collect();
    let exact = parameters(&run, Path::new(LIST), &both).unwrap().len();
    assert!(fitting(members.clone(), Path::new(LIST), exact).0.len() == 2 && fitting(members, Path::new(LIST), exact - 1).0.len() == 1, "the limit covers the whole line");
}

/// #2079: the folder comes from the machine's registrations or not at all.
#[test]
fn the_folder_is_the_one_every_all_users_copy_is_in() {
    let film = r"C:\Program Files\XDTools\XDFilm";
    assert_eq!(folder_of(&[]), None, "no all-users copy, so no folder");
    assert_eq!(folder_of(&[copy(Some(film)), copy(Some(&film.to_uppercase()))]), Some(Path::new(film)));
    let unconfirmed = Copy { confirmed: false, ..copy(Some(film)) };
    for unsettled in [vec![copy(None)], vec![copy(Some(film)), copy(Some(r"D:\XDFilm"))], vec![copy(Some(film)), copy(None)], vec![unconfirmed]] {
        assert_eq!(folder_of(&unsettled), None, "{unsettled:?}");
    }
}

#[test]
fn an_app_joins_only_when_the_helper_would_use_the_same_folder() {
    let film = r"C:\Program Files\XDTools\XDFilm";
    let here = Some(Path::new(film));
    assert!(agrees(&[], None), "a new install goes in its package's own folder");
    assert!(!agrees(&[], here), "a new install in a chosen folder goes by itself");
    assert!(agrees(&[copy(Some(film))], here));
    assert!(!agrees(&[copy(Some(r"D:\XDFilm"))], here));
    assert!(!agrees(&[copy(Some(film))], None), "an update must keep its folder");
    assert!(!agrees(&[copy(None)], None));
}

#[test]
fn one_failure_does_not_stop_the_rest_and_each_outcome_is_kept() {
    let dir = tempfile::tempdir().unwrap();
    let members = [member("xdfilm", SHA_A), member("xdphoto", SHA_A), member("xdwriter", SHA_A)];
    let mut ran = Vec::new();
    install_all(dir.path(), &members, &mut |m| {
        ran.push(m.app.clone());
        match m.app.as_str() {
            "xdfilm" => Err("stopped with error 1603".into()),
            "xdphoto" => Ok(Outcome::Alone),
            _ => Ok(Outcome::Installed),
        }
    });
    assert_eq!(ran, ["xdfilm", "xdphoto", "xdwriter"]);
    let read = |id: &str| read_outcome(dir.path(), CraftApp::by_id(id).unwrap());
    assert_eq!(read("xdfilm"), Outcome::Failed("stopped with error 1603".into()));
    assert_eq!(read("xdphoto"), Outcome::Alone);
    assert_eq!(read("xdwriter"), Outcome::Installed);
}

/// A helper stopped part way: what it hadn't recorded is an error, never a success or a retry.
#[test]
fn a_missing_or_incomplete_outcome_is_an_error() {
    let dir = tempfile::tempdir().unwrap();
    let film = CraftApp::by_id("xdfilm").unwrap();
    for data in [None, Some(""), Some("\"Install")] {
        if let Some(data) = data {
            std::fs::write(dir.path().join(result_name(film.id)), data).unwrap();
        }
        assert!(matches!(read_outcome(dir.path(), film), Outcome::Failed(e) if e.contains("Check which version of XDFilm is installed")));
    }
}

#[test]
fn an_old_batch_run_is_cleared_and_other_files_are_not() {
    for name in ["xdfilm.msi", "xdfilm.log", "xdfilm.result"] {
        assert!(is_run_file(name), "{name}");
    }
    for name in ["not ours.txt", "Film Craft.msi", ".msi", "xdfilm", "xdfilm.exe"] {
        assert!(!is_run_file(name), "{name}");
    }
}

/// The helper refuses a job before it makes any folder, so this is safe to run anywhere.
#[cfg(windows)]
#[test]
fn a_launcher_outside_program_files_never_starts_a_batch() {
    let dir = tempfile::tempdir().unwrap();
    let file = dir.path().join("xdfilm.msi");
    std::fs::write(&file, b"not a signed package").unwrap();
    let sha256 = crate::http::sha256_file(&file).unwrap();
    let member = Member { app: "xdfilm".into(), package: Package { file, sha256, version: "0.13.0".into() } };
    let outcomes = call(&command(), &[target(&member).unwrap(), "not a member".into()]);
    assert!(outcomes.iter().all(Result::is_err), "{outcomes:?}");
    assert_eq!(outcomes.get(1), Some(&Err(ALONE.to_string())));
}
