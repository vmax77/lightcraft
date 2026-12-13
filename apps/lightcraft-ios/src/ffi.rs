//! The C interface Swift calls (declared in `include/lightcraft.h`).
//!
//! Rules for callers: every pointer is either null or one these functions returned; free each
//! one with its own `*_free` function exactly once; an editor is used from one thread at a time
//! (the Swift side keeps it in an actor). No panic crosses into Swift: each entry point runs
//! inside `catch_unwind` and turns a panic into an error.
#![allow(unsafe_code)]

use crate::Editor;
use std::cell::RefCell;
use std::ffi::{CStr, CString, c_char};
use std::panic::{AssertUnwindSafe, catch_unwind};

thread_local! {
    static LAST_ERROR: RefCell<Option<CString>> = const { RefCell::new(None) };
}

fn set_error(msg: &str) {
    // An interior NUL can't go into a C string: drop those bytes rather than lose the message.
    let clean: String = msg.chars().filter(|c| *c != '\0').collect();
    LAST_ERROR.with(|e| *e.borrow_mut() = CString::new(clean).ok());
}

fn guarded<T>(fallback: T, f: impl FnOnce() -> Result<T, String>) -> T {
    match catch_unwind(AssertUnwindSafe(f)) {
        Ok(Ok(v)) => v,
        Ok(Err(e)) => {
            set_error(&e);
            fallback
        }
        Err(_) => {
            set_error("internal error (the engine panicked)");
            fallback
        }
    }
}

/// Open the photo at the UTF-8 path `path`. Null on failure (see `lc_last_error`).
///
/// # Safety
/// `path` is null or a valid NUL-terminated string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn lc_editor_open(path: *const c_char) -> *mut Editor {
    guarded(std::ptr::null_mut(), || {
        if path.is_null() {
            return Err("no file given".into());
        }
        // SAFETY: non-null and, by this function's contract, a valid NUL-terminated string.
        let path = unsafe { CStr::from_ptr(path) }.to_str().map_err(|_| "the path is not UTF-8".to_string())?;
        Editor::open(path).map(|e| Box::into_raw(Box::new(e)))
    })
}

/// Close an editor from `lc_editor_open`. Null does nothing.
///
/// # Safety
/// `editor` is null or from `lc_editor_open`, not freed before, and not used after.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn lc_editor_free(editor: *mut Editor) {
    if !editor.is_null() {
        // SAFETY: from Box::into_raw in lc_editor_open and freed only here, once.
        drop(unsafe { Box::from_raw(editor) });
    }
}

/// Set Exposure (in stops, -5 to 5). Returns false on failure (see `lc_last_error`).
///
/// # Safety
/// `editor` is null or a live editor from `lc_editor_open`, not used by another thread now.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn lc_editor_set_exposure(editor: *mut Editor, stops: f64) -> bool {
    guarded(false, || {
        // SAFETY: null or a live, exclusively used editor (this function's contract).
        let ed = unsafe { editor.as_mut() }.ok_or("no editor")?;
        ed.set_exposure(stops).map(|_| true)
    })
}

/// Run the engine command `id` with JSON `params` (null or empty = `{}`) on the open photo. Returns
/// its JSON result (free with `lc_string_free`), or null on failure (see `lc_last_error`).
///
/// # Safety
/// `editor` as for `lc_editor_set_exposure`; `id` a valid NUL-terminated string; `params` null or one.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn lc_editor_command(editor: *mut Editor, id: *const c_char, params: *const c_char) -> *mut c_char {
    guarded(std::ptr::null_mut(), || {
        if id.is_null() {
            return Err("no command given".into());
        }
        // SAFETY: non-null and, by this function's contract, a valid NUL-terminated string.
        let id = unsafe { CStr::from_ptr(id) }.to_str().map_err(|_| "the command is not UTF-8".to_string())?;
        let params = if params.is_null() {
            ""
        } else {
            // SAFETY: non-null and, by this function's contract, a valid NUL-terminated string.
            unsafe { CStr::from_ptr(params) }.to_str().map_err(|_| "the parameters are not UTF-8".to_string())?
        };
        // SAFETY: null or a live, exclusively used editor (this function's contract).
        let ed = unsafe { editor.as_mut() }.ok_or("no editor")?;
        let out = ed.command(id, params)?;
        CString::new(out).map(CString::into_raw).map_err(|_| "the result has a NUL byte".to_string())
    })
}

/// Render the photo as a JPEG, `long_edge` pixels on its longest side (0 = full size). Returns
/// the bytes and writes their count to `out_len`; free them with `lc_bytes_free`. Null on failure.
///
/// # Safety
/// `editor` as for `lc_editor_set_exposure`; `out_len` is null or valid for one write.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn lc_editor_render_jpeg(editor: *mut Editor, long_edge: u32, quality: u8, out_len: *mut usize) -> *mut u8 {
    guarded(std::ptr::null_mut(), || {
        // SAFETY: null or a valid pointer for one write (this function's contract).
        let len = unsafe { out_len.as_mut() }.ok_or("no length pointer")?;
        // SAFETY: null or a live, exclusively used editor (this function's contract).
        let ed = unsafe { editor.as_mut() }.ok_or("no editor")?;
        let bytes = ed.render_jpeg(long_edge, quality)?.into_boxed_slice();
        *len = bytes.len();
        Ok(Box::into_raw(bytes).cast::<u8>())
    })
}

/// Render the photo with export options as JSON (null = `{}`; format defaults to JPEG), e.g.
/// `{"longEdge": 1600, "hdr": true}`. Returns the bytes (free with `lc_bytes_free`) and writes their
/// count to `out_len`. Null on failure.
///
/// # Safety
/// As for `lc_editor_render_jpeg`; `params` null or a valid NUL-terminated string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn lc_editor_render(editor: *mut Editor, params: *const c_char, out_len: *mut usize) -> *mut u8 {
    guarded(std::ptr::null_mut(), || {
        let params = if params.is_null() {
            ""
        } else {
            // SAFETY: non-null and, by this function's contract, a valid NUL-terminated string.
            unsafe { CStr::from_ptr(params) }.to_str().map_err(|_| "the options are not UTF-8".to_string())?
        };
        // SAFETY: null or a valid pointer for one write (this function's contract).
        let len = unsafe { out_len.as_mut() }.ok_or("no length pointer")?;
        // SAFETY: null or a live, exclusively used editor (this function's contract).
        let ed = unsafe { editor.as_mut() }.ok_or("no editor")?;
        let bytes = ed.render(params)?.into_boxed_slice();
        *len = bytes.len();
        Ok(Box::into_raw(bytes).cast::<u8>())
    })
}

/// The parametric tone curve as JSON (`{"y": [samples + 1 values], "splits": [3 values]}`, all
/// 0..1); free with `lc_string_free`. Null on failure.
///
/// # Safety
/// `editor` as for `lc_editor_set_exposure`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn lc_editor_curve(editor: *mut Editor, samples: u32) -> *mut c_char {
    guarded(std::ptr::null_mut(), || {
        // SAFETY: null or a live, exclusively used editor (this function's contract).
        let ed = unsafe { editor.as_mut() }.ok_or("no editor")?;
        let out = ed.curve(samples)?;
        CString::new(out).map(CString::into_raw).map_err(|_| "the result has a NUL byte".to_string())
    })
}

/// As `lc_editor_render`, but straightened and not cropped, for the crop tool.
///
/// # Safety
/// As for `lc_editor_render`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn lc_editor_render_uncropped(editor: *mut Editor, params: *const c_char, out_len: *mut usize) -> *mut u8 {
    guarded(std::ptr::null_mut(), || {
        let params = if params.is_null() {
            ""
        } else {
            // SAFETY: non-null and, by this function's contract, a valid NUL-terminated string.
            unsafe { CStr::from_ptr(params) }.to_str().map_err(|_| "the options are not UTF-8".to_string())?
        };
        // SAFETY: null or a valid pointer for one write (this function's contract).
        let len = unsafe { out_len.as_mut() }.ok_or("no length pointer")?;
        // SAFETY: null or a live, exclusively used editor (this function's contract).
        let ed = unsafe { editor.as_mut() }.ok_or("no editor")?;
        let bytes = ed.render_uncropped(params)?.into_boxed_slice();
        *len = bytes.len();
        Ok(Box::into_raw(bytes).cast::<u8>())
    })
}

/// The crop as JSON (`{"rect", "frame", "angle", "aspect"}`, see `Editor::crop`); free with
/// `lc_string_free`. Null on failure.
///
/// # Safety
/// `editor` as for `lc_editor_set_exposure`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn lc_editor_crop(editor: *mut Editor) -> *mut c_char {
    guarded(std::ptr::null_mut(), || {
        // SAFETY: null or a live, exclusively used editor (this function's contract).
        let ed = unsafe { editor.as_mut() }.ok_or("no editor")?;
        CString::new(ed.crop()?).map(CString::into_raw).map_err(|_| "the result has a NUL byte".to_string())
    })
}

/// Free bytes from `lc_editor_render_jpeg` or `lc_editor_render`. Null does nothing.
///
/// # Safety
/// `ptr` and `len` are exactly what `lc_editor_render_jpeg` returned, freed once.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn lc_bytes_free(ptr: *mut u8, len: usize) {
    if !ptr.is_null() {
        // SAFETY: a boxed slice of `len` bytes from lc_editor_render_jpeg, freed only here.
        drop(unsafe { Box::from_raw(std::ptr::slice_from_raw_parts_mut(ptr, len)) });
    }
}

/// The last error on this thread, or null when there is none. Free with `lc_string_free`.
#[unsafe(no_mangle)]
pub extern "C" fn lc_last_error() -> *mut c_char {
    LAST_ERROR.with(|e| e.borrow_mut().take()).map_or(std::ptr::null_mut(), CString::into_raw)
}

/// Free a string from `lc_last_error` or `lc_editor_command`. Null does nothing.
///
/// # Safety
/// `s` is null or from `lc_last_error`, freed once.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn lc_string_free(s: *mut c_char) {
    if !s.is_null() {
        // SAFETY: from CString::into_raw in lc_last_error, freed only here.
        drop(unsafe { CString::from_raw(s) });
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn take_error() -> Option<String> {
        let p = lc_last_error();
        if p.is_null() {
            return None;
        }
        // SAFETY: from lc_last_error, read and freed once here.
        let s = unsafe { CStr::from_ptr(p) }.to_string_lossy().into_owned();
        unsafe { lc_string_free(p) };
        Some(s)
    }

    #[test]
    fn null_arguments_give_errors_not_crashes() {
        // SAFETY: null is allowed for every pointer argument.
        unsafe {
            assert!(lc_editor_open(std::ptr::null()).is_null());
            assert!(take_error().is_some());
            assert!(!lc_editor_set_exposure(std::ptr::null_mut(), 1.0));
            assert!(lc_editor_command(std::ptr::null_mut(), c"develop.controls".as_ptr(), std::ptr::null()).is_null());
            assert_eq!(take_error().as_deref(), Some("no editor"));
            let mut len = 0usize;
            assert!(lc_editor_render_jpeg(std::ptr::null_mut(), 100, 90, &mut len).is_null());
            lc_editor_free(std::ptr::null_mut());
            lc_bytes_free(std::ptr::null_mut(), 0);
        }
        assert_eq!(take_error().as_deref(), Some("no editor"));
        assert!(take_error().is_none(), "the error is taken once");
    }

    #[test]
    fn a_missing_file_reports_an_error() {
        let path = CString::new("/nonexistent/lightcraft-ios-ffi.jpg").unwrap();
        // SAFETY: a valid NUL-terminated string.
        assert!(unsafe { lc_editor_open(path.as_ptr()) }.is_null());
        assert!(take_error().is_some());
    }
}
