// SAN runs without a console window: Sandroid is the whole UI.
#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

fn main() {
    san_lib::run()
}
