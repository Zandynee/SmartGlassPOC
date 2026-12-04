mod ble;
use ble::{ble_connect, ble_disconnect, ble_read_state, ble_write_command, BleState};

/// Writes text (the CSV export) to a path the user picked in the Save dialog.
#[tauri::command]
fn save_text_file(path: String, contents: String) -> Result<(), String> {
  std::fs::write(&path, contents).map_err(|e| e.to_string())
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
  tauri::Builder::default()
    .plugin(tauri_plugin_sql::Builder::default().build())
    .plugin(tauri_plugin_dialog::init())
    .plugin(tauri_plugin_notification::init())
    .manage(BleState::default())
    .invoke_handler(tauri::generate_handler![
      ble_connect,
      ble_disconnect,
      ble_write_command,
      ble_read_state,
      save_text_file
    ])
    .setup(|app| {
      if cfg!(debug_assertions) {
        app.handle().plugin(
          tauri_plugin_log::Builder::default()
            .level(log::LevelFilter::Info)
            .build(),
        )?;
      }
      Ok(())
    })
    .run(tauri::generate_context!())
    .expect("error while running tauri application");
}