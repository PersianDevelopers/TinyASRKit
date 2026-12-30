//! The calls of tinyasr's C interface that do real work, each guarded: an error inside the engine (a Rust panic) comes
//! back as a reason in `err` instead of ending the app. Part of TinyASRKit, not of tinyasr. MIT licence.
//!
//! `err` has `err_len` bytes and stays empty when all went well. After an error the session or file must not be used
//! again, only freed. The models can be.
#![allow(unsafe_code)]

use core::ffi::c_char;
use std::panic::{AssertUnwindSafe, catch_unwind};

use crate::Models;
use crate::ffi::*;

/// # Safety: err is null or has err_len bytes.
unsafe fn guard<R>(err: *mut c_char, err_len: usize, failed: R, body: impl FnOnce() -> R) -> R {
    catch_unwind(AssertUnwindSafe(body)).unwrap_or_else(|panic| {
        let reason = panic.downcast_ref::<String>().map(String::as_str).or(panic.downcast_ref::<&str>().copied());
        unsafe { put_err(reason.filter(|r| !r.is_empty()).unwrap_or("unknown error"), err, err_len) };
        core::mem::forget(panic); // dropping it could panic again
        failed
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn guarded_load_file(asr: *const c_char, vad: *const c_char, threads: u32, err: *mut c_char, err_len: usize) -> *mut Models {
    unsafe {
        guard(err, err_len, core::ptr::null_mut(), || {
            let m = tinyasr_load_file(asr, vad, err, err_len);
            tinyasr_set_threads(m, threads);
            m
        })
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn guarded_free(m: *mut Models) {
    unsafe { guard(core::ptr::null_mut(), 0, (), || tinyasr_free(m)) }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn guarded_session_new(
    m: *const Models,
    lang: *const c_char,
    clock: Option<extern "C" fn() -> f64>,
    beam: u32,
    low_cpu: i32,
    err: *mut c_char,
    err_len: usize,
) -> *mut CSession {
    unsafe { guard(err, err_len, core::ptr::null_mut(), || tinyasr_session_new(m, lang, clock, beam, low_cpu, err, err_len)) }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn guarded_session_push(s: *mut CSession, pcm: *const f32, n: usize, err: *mut c_char, err_len: usize) -> *const c_char {
    unsafe { guard(err, err_len, core::ptr::null(), || tinyasr_session_push(s, pcm, n)) }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn guarded_session_finish(s: *mut CSession, err: *mut c_char, err_len: usize) -> *const c_char {
    unsafe { guard(err, err_len, core::ptr::null(), || tinyasr_session_finish(s)) }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn guarded_session_free(s: *mut CSession) {
    unsafe { guard(core::ptr::null_mut(), 0, (), || tinyasr_session_free(s)) }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn guarded_file_new(m: *const Models, lang: *const c_char, beam: u32, err: *mut c_char, err_len: usize) -> *mut CFile {
    unsafe { guard(err, err_len, core::ptr::null_mut(), || tinyasr_file_new(m, lang, beam, err, err_len)) }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn guarded_file_push(f: *mut CFile, pcm: *const f32, n: usize, err: *mut c_char, err_len: usize) {
    unsafe { guard(err, err_len, (), || tinyasr_file_push(f, pcm, n)) }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn guarded_file_finish(f: *mut CFile, err: *mut c_char, err_len: usize) {
    unsafe { guard(err, err_len, (), || tinyasr_file_finish(f)) }
}

/// NULL also when no piece is ready: look at `err`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn guarded_file_next(f: *mut CFile, err: *mut c_char, err_len: usize) -> *const c_char {
    unsafe { guard(err, err_len, core::ptr::null(), || tinyasr_file_next(f)) }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn guarded_file_free(f: *mut CFile) {
    unsafe { guard(core::ptr::null_mut(), 0, (), || tinyasr_file_free(f)) }
}

/// For the tests: an error on purpose in the models' worker threads. It shows whether this very library was built to
/// survive one, and whether the workers still work afterwards. Without workers nothing happens.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn guarded_fail(m: *const Models, err: *mut c_char, err_len: usize) {
    let task = |_| {
        if std::thread::current().name() == Some("tinyasr") {
            panic!("an error on purpose");
        }
        std::thread::sleep(std::time::Duration::from_millis(1)); // time for the workers to wake up
    };
    unsafe { guard(err, err_len, (), || (*m).with_threads(|| crate::par::run(64, &task))) }
}
