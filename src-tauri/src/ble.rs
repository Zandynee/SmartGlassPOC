// ─────────────────────────────────────────────
//  ble.rs  –  BLE link to the smart glasses (btleplug 0.13)
//
//  Firmware = Hierarchical State Machine. Service 19b10000-…
//    tof   19b10001  Read/Notify  {"distance_cm":x,"status":"…"}
//    imu   19b10002  Read/Notify  {"pitch_deg":x,"fhp_status":"…"}
//    ppg   19b10003  Read/Notify  {"ir":x,"red":x,"contact_status":"…"}   (~100 Hz)
//    state 19b10004  Read/Notify  "BASELINE_CREATION" | "WORK_MODE" | "CHECK_MODE"
//    cmd   19b10005  Write        1 = WORK_MODE, 2 = CHECK_MODE
//
//  This file only moves bytes. Every packet is forwarded to the frontend as a
//  UTF-8 string; ALL parsing / maths happens in JS (services/bleService.js).
//
//  Commands : ble_connect, ble_disconnect, ble_write_command, ble_read_state
//  Events   : ble-imu, ble-tof, ble-ppg, ble-state   (payload: String)
//             ble-status                              (payload: {"connected":bool})
// ─────────────────────────────────────────────

use std::time::Duration;

use btleplug::api::{
  Central, CentralEvent, Characteristic, Manager as _, Peripheral as _, ScanFilter, WriteType,
};
use btleplug::platform::{Manager, Peripheral};
use futures::StreamExt;
use serde_json::json;
use tauri::{AppHandle, Emitter, State};
use tokio::sync::Mutex;
use uuid::Uuid;

const DEVICE_NAME: &str = "SmartGlasses";
const SCAN_TIMEOUT: Duration = Duration::from_secs(10);

const UUID_TOF: Uuid = Uuid::from_u128(0x19b10001_e8f2_537e_4f6c_d104768a1214);
const UUID_IMU: Uuid = Uuid::from_u128(0x19b10002_e8f2_537e_4f6c_d104768a1214);
const UUID_PPG: Uuid = Uuid::from_u128(0x19b10003_e8f2_537e_4f6c_d104768a1214);
const UUID_STATE: Uuid = Uuid::from_u128(0x19b10004_e8f2_537e_4f6c_d104768a1214);
const UUID_CMD: Uuid = Uuid::from_u128(0x19b10005_e8f2_537e_4f6c_d104768a1214);

struct Link {
  periph: Peripheral,
  state_char: Characteristic,
  cmd_char: Characteristic,
  tasks: Vec<tauri::async_runtime::JoinHandle<()>>,
}

impl Link {
  fn abort_tasks(&mut self) {
    for t in self.tasks.drain(..) {
      t.abort();
    }
  }
}

#[derive(Default)]
pub struct BleState {
  link: Mutex<Option<Link>>,
}

fn err<E: std::fmt::Display>(e: E) -> String {
  e.to_string()
}

fn status(app: &AppHandle, connected: bool) {
  let _ = app.emit("ble-status", json!({ "connected": connected }));
}

fn text(bytes: &[u8]) -> String {
  String::from_utf8_lossy(bytes).trim_matches(char::from(0)).trim().to_string()
}

fn event_for(uuid: Uuid) -> Option<&'static str> {
  match uuid {
    UUID_TOF => Some("ble-tof"),
    UUID_IMU => Some("ble-imu"),
    UUID_PPG => Some("ble-ppg"),
    UUID_STATE => Some("ble-state"),
    _ => None,
  }
}

async fn find_glasses(central: &impl Central<Peripheral = Peripheral>) -> Result<Peripheral, String> {
  central.start_scan(ScanFilter::default()).await.map_err(err)?;
  let started = std::time::Instant::now();
  let mut found: Option<Peripheral> = None;

  while started.elapsed() < SCAN_TIMEOUT && found.is_none() {
    for p in central.peripherals().await.map_err(err)? {
      if let Ok(Some(props)) = p.properties().await {
        let name = props.local_name.or(props.advertisement_name).unwrap_or_default();
        if name == DEVICE_NAME {
          found = Some(p);
          break;
        }
      }
    }
    if found.is_none() {
      tokio::time::sleep(Duration::from_millis(300)).await;
    }
  }
  let _ = central.stop_scan().await;
  found.ok_or_else(|| format!("'{}' not found", DEVICE_NAME))
}

/// Scan → connect → discover → subscribe. Resolves when the link is usable.
/// Calling it again while connected replaces the old link.
#[tauri::command]
pub async fn ble_connect(app: AppHandle, state: State<'_, BleState>) -> Result<(), String> {
  let mut guard = state.link.lock().await;

  // drop any previous link first
  if let Some(mut old) = guard.take() {
    old.abort_tasks();
    let _ = old.periph.disconnect().await;
  }

  let manager = Manager::new().await.map_err(err)?;
  let adapter = manager
    .adapters()
    .await
    .map_err(err)?
    .into_iter()
    .next()
    .ok_or_else(|| "No Bluetooth adapter".to_string())?;

  let periph = find_glasses(&adapter).await?;

  // Everything after connect() must undo the connection on failure.
  periph.connect().await.map_err(err)?;
  let setup = async {
    periph.discover_services().await.map_err(err)?;
    let chars = periph.characteristics();
    let get = |u: Uuid| chars.iter().find(|c| c.uuid == u).cloned();

    let state_char = get(UUID_STATE).ok_or("stateChar (19b10004) not found – update the firmware")?;
    let cmd_char = get(UUID_CMD).ok_or("cmdChar (19b10005) not found – update the firmware")?;

    // Subscribe to everything that notifies. Tier-2 gating means the firmware
    // simply stays silent on sensors it has powered down, so subscribing once is fine.
    for u in [UUID_TOF, UUID_IMU, UUID_PPG, UUID_STATE] {
      if let Some(c) = get(u) {
        periph.subscribe(&c).await.map_err(err)?;
      }
    }
    Ok::<_, String>((state_char, cmd_char))
  }
  .await;

  let (state_char, cmd_char) = match setup {
    Ok(v) => v,
    Err(e) => {
      let _ = periph.disconnect().await;
      return Err(e);
    }
  };

  let mut tasks = Vec::new();

  // notifications → frontend
  {
    let p = periph.clone();
    let app = app.clone();
    tasks.push(tauri::async_runtime::spawn(async move {
      if let Ok(mut stream) = p.notifications().await {
        while let Some(n) = stream.next().await {
          if let Some(ev) = event_for(n.uuid) {
            let _ = app.emit(ev, text(&n.value));
          }
        }
      }
      // stream ended → link is gone
      status(&app, false);
    }));
  }

  // adapter-level disconnect event (fires faster than the stream ending on some OSes)
  {
    let pid = periph.id();
    let app = app.clone();
    let mut events = adapter.events().await.map_err(err)?;
    tasks.push(tauri::async_runtime::spawn(async move {
      while let Some(e) = events.next().await {
        if let CentralEvent::DeviceDisconnected(id) = e {
          if id == pid {
            status(&app, false);
            break;
          }
        }
      }
    }));
  }

  *guard = Some(Link { periph, state_char, cmd_char, tasks });
  status(&app, true);
  Ok(())
}

#[tauri::command]
pub async fn ble_disconnect(state: State<'_, BleState>) -> Result<(), String> {
  let mut guard = state.link.lock().await;
  if let Some(mut link) = guard.take() {
    link.abort_tasks();
    let _ = link.periph.disconnect().await;
  }
  Ok(())
}

/// Writes ONE byte to cmdChar. 1 = WORK_MODE, 2 = CHECK_MODE, 3 = IDLE.
#[tauri::command]
pub async fn ble_write_command(value: u8, state: State<'_, BleState>) -> Result<(), String> {
  if !(1..=3).contains(&value) {
    return Err(format!("invalid command {}", value));
  }
  let guard = state.link.lock().await;
  let link = guard.as_ref().ok_or("not connected")?;
  link
    .periph
    .write(&link.cmd_char, &[value], WriteType::WithResponse)
    .await
    .map_err(err)
}

/// Reads stateChar once (used right after every (re)connect to sync the UI).
#[tauri::command]
pub async fn ble_read_state(state: State<'_, BleState>) -> Result<String, String> {
  let guard = state.link.lock().await;
  let link = guard.as_ref().ok_or("not connected")?;
  let bytes = link.periph.read(&link.state_char).await.map_err(err)?;
  Ok(text(&bytes))
}
