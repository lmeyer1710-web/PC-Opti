//! Real benchmark capture: repeatable processor, memory and disk timings, kept with a label.
//! A synthetic test of this PC's raw speed, never game fps. See `pcopti_core::bench` for the method
//! (a discarded warm-up, three or more passes, the spread of every metric).

use crate::{blocking, journal_path};
use pcopti_core::bench::{self, Options, Saved, Store};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use tauri::Emitter;

static RUNNING: AtomicBool = AtomicBool::new(false);
static STOP: AtomicBool = AtomicBool::new(false);

fn store_path() -> PathBuf {
    journal_path().with_file_name("bench-captures.json")
}

/// Ends the run flag even when the capture fails or panics.
struct Running;
impl Drop for Running {
    fn drop(&mut self) {
        RUNNING.store(false, Ordering::SeqCst);
    }
}

/// Runs a capture (about a minute for 5 passes), saves it under `label`, and returns it.
/// `tweaks` are the ids of the Lathe tweaks applied right now, as the screen knows them.
/// Progress arrives as `bench-progress` events `{pass, passes, stage}`; pass 0 is the discarded warm-up.
#[tauri::command]
pub async fn bench_run(app: tauri::AppHandle, label: String, tweaks: Vec<String>, passes: Option<u32>) -> Result<Saved, String> {
    blocking(move || {
        if RUNNING.swap(true, Ordering::SeqCst) {
            return Err("A test is already running.".to_string());
        }
        let _flag = Running;
        STOP.store(false, Ordering::SeqCst);
        // Read the saved results first: a damaged file stops the run before any time is spent.
        let mut store = Store::try_load(&store_path())?;
        let dir = std::env::temp_dir();
        // The disk test writes 256 MB six times: it only runs when the temp drive has the room.
        let opts = Options { passes: passes.unwrap_or(5), disk_free_bytes: pcopti_win::diskfree::free_bytes(&dir), disk_dir: Some(dir), ..Options::default() };
        // Read before the run starts, so the processor reading is not the test itself.
        let conditions = pcopti_win::bench_conditions::read();
        let capture = bench::run_until(&opts, &|| STOP.load(Ordering::SeqCst), &mut |p| {
            let _ = app.emit("bench-progress", p);
        })?
        .with_conditions(conditions);
        let saved = store.add(&pcopti_win::now_local(), &label, tweaks, capture);
        store.save(&store_path())?;
        Ok(saved)
    })
    .await
}

/// Every saved capture, oldest first.
#[tauri::command]
pub async fn bench_list() -> Result<Vec<Saved>, String> {
    blocking(|| Ok(Store::try_load(&store_path())?.runs)).await
}

/// Asks the running test to stop. It ends before its next stage (within a second or two), saves
/// nothing, and `bench_run` returns "Stopped. Nothing was saved." Does nothing when no test is running.
#[tauri::command]
pub async fn bench_abort() -> Result<(), String> {
    if RUNNING.load(Ordering::SeqCst) {
        STOP.store(true, Ordering::SeqCst);
    }
    Ok(())
}
