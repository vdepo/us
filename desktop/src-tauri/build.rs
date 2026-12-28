fn main() {
    println!("cargo:rerun-if-changed=../../shared/direct_site_bridge.js");
    tauri_build::build()
}
