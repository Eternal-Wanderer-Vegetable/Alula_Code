use std::fmt::Write as _;
use std::{env, fs, path::PathBuf};

fn main() {
    let assets = PathBuf::from(env::var_os("CARGO_MANIFEST_DIR").unwrap())
        .join("../../app/assets/bundled_grammars");
    println!("cargo:rerun-if-changed={}", assets.display());
    let mut grammars = fs::read_dir(&assets)
        .expect("bundled grammar assets")
        .map(|entry| entry.expect("grammar directory entry").path())
        .filter(|path| {
            let name = path.file_name().and_then(|name| name.to_str()).unwrap();
            name.ends_with(".tmLanguage.json") || name.ends_with(".tmLanguage")
        })
        .collect::<Vec<_>>();
    grammars.sort();

    let mut source = String::from("static ASSETS: &[(&str, &str)] = &[\n");
    for path in grammars {
        writeln!(
            source,
            "    ({:?}, include_str!({:?})),",
            path.file_name().unwrap(),
            path,
        )
        .unwrap();
    }
    source.push_str("];\n");
    let output = PathBuf::from(env::var_os("OUT_DIR").unwrap()).join("textmate_assets.rs");
    fs::write(output, source).expect("write bundled grammar asset table");
}
