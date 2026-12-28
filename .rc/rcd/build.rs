//! rcd has no version of its own: it carries that of the .rc it is built from.

fn main() {
    let file = "../../VERSION";
    println!("cargo::rerun-if-changed={file}");
    let version = std::fs::read_to_string(file).expect(file);
    println!("cargo::rustc-env=RC_VERSION={}", version.trim());
}
