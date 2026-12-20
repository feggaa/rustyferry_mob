mod outbox;
mod session;

use serde_json::json;
use std::sync::Mutex;
use session::Session;

static SESSION: Mutex<Option<Session>> = Mutex::new(None);

fn dispatch(input: &str) -> String {
    std::panic::catch_unwind(|| {
        let mut current = SESSION.lock().unwrap_or_else(|e| e.into_inner());
        session::request(&mut current, input)
            .unwrap_or_else(|error| json!({"error":error.to_string()})).to_string()
    }).unwrap_or_else(|_| r#"{"error":"Ferry stopped unexpectedly"}"#.into())
}

#[cfg(target_os = "ios")]
mod ios {
    use std::ffi::{CStr, CString, c_char};

    #[unsafe(no_mangle)]
    pub unsafe extern "C" fn ferry_request(input: *const c_char) -> *mut c_char {
        if input.is_null() { return std::ptr::null_mut(); }
        let request = unsafe { CStr::from_ptr(input) }.to_str().unwrap_or_default();
        CString::new(super::dispatch(request)).unwrap_or_default().into_raw()
    }

    #[unsafe(no_mangle)]
    pub unsafe extern "C" fn ferry_free(output: *mut c_char) {
        if !output.is_null() { drop(unsafe { CString::from_raw(output) }); }
    }
}

#[cfg(target_os = "android")]
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_rustyferry_mob_FerryModule_dispatch(
    mut env: jni::JNIEnv, _: jni::objects::JObject, input: jni::objects::JString,
) -> jni::sys::jstring {
    let request: String = match env.get_string(&input) {
        Ok(text) => text.into(),
        Err(_) => return std::ptr::null_mut(),
    };
    env.new_string(dispatch(&request)).map(|s| s.into_raw()).unwrap_or(std::ptr::null_mut())
}
