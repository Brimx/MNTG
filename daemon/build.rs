// El User-Agent de las letras lleva la versión de MNTG, no la del crate.
fn main() {
    let version = std::fs::read_to_string("../VERSION").unwrap_or_default();
    println!("cargo:rustc-env=MNTG_VERSION={}", version.trim());
    println!("cargo:rerun-if-changed=../VERSION");
}
