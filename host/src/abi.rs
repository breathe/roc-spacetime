//! The WebAssembly side: SpacetimeDB calls `__describe_module__` and `__call_reducer__`, the
//! Roc app calls the `roc_*` functions, and both sides' values are owned as `roc glue` says.

use crate::roc_platform_abi::{
    CallReducerForHostResultTag, HostTableInsert, RocHost, RocListWith, RocStr, roc_call_reducer, roc_describe_module,
    roc_view_sql,
};
use crate::{describe, row};
use spacetimedb_bindings_sys as sys;
use spacetimedb_primitives::{IndexId, TableId};
use std::alloc::{Layout, alloc, dealloc, realloc};
use std::cell::RefCell;
use std::collections::BTreeMap;
use std::ffi::c_void;
use std::ptr::NonNull;
use sys::raw::{BytesSink, BytesSource};

type Bytes = RocListWith<u8, false>;

/// What `__call_reducer__` returns when it wrote an error for the caller.
const HOST_CALL_FAILURE: i16 = 1;

/// Stops the reducer: SpacetimeDB undoes what it did. For what only a mistake can cause.
fn stop(message: &str) -> ! {
    sys::console_log(sys::LogLevel::Panic, Some("roc"), None, None, message);
    std::arch::wasm32::unreachable()
}

/// The functions below, as the generated glue takes them. Its own `make_roc_host` has other
/// allocators, which cannot free what these gave out.
fn roc() -> RocHost {
    unsafe extern "C" fn alloc(_: *mut RocHost, length: usize, alignment: usize) -> NonNull<c_void> {
        unsafe { roc_alloc(length, alignment) }
    }
    unsafe extern "C" fn dealloc(_: *mut RocHost, ptr: *mut c_void, alignment: usize) {
        unsafe { roc_dealloc(ptr, alignment) }
    }
    unsafe extern "C" fn realloc(
        _: *mut RocHost,
        ptr: *mut c_void,
        length: usize,
        alignment: usize,
    ) -> NonNull<c_void> {
        unsafe { roc_realloc(ptr, length, alignment) }
    }
    unsafe extern "C" fn dbg(_: *mut RocHost, bytes: *const u8, len: usize) {
        unsafe { roc_dbg(bytes, len) }
    }
    unsafe extern "C" fn expect_failed(_: *mut RocHost, bytes: *const u8, len: usize) {
        unsafe { roc_expect_failed(bytes, len) }
    }
    unsafe extern "C" fn crashed(_: *mut RocHost, bytes: *const u8, len: usize) {
        unsafe { roc_crashed(bytes, len) }
    }
    RocHost {
        env: std::ptr::null_mut(),
        roc_alloc: alloc,
        roc_dealloc: dealloc,
        roc_realloc: realloc,
        roc_dbg: dbg,
        roc_expect_failed: expect_failed,
        roc_crashed: crashed,
    }
}

// What the Roc app needs of any host.

/// Roc frees memory without its size, so that is kept before what is allocated.
fn block(length: usize, alignment: usize) -> (Layout, usize) {
    let alignment = alignment.max(align_of::<usize>());
    let layout = length.checked_add(alignment).and_then(|size| Layout::from_size_align(size, alignment).ok());
    (layout.unwrap_or_else(|| stop("the module asked for more memory than there is")), alignment)
}

/// The memory after the header of the block at `start`, once the header says its size.
unsafe fn begun(start: *mut u8, layout: Layout, header: usize) -> NonNull<c_void> {
    if start.is_null() {
        stop("the module is out of memory");
    }
    unsafe {
        start.add(header).cast::<usize>().sub(1).write(layout.size());
        NonNull::new_unchecked(start.add(header).cast())
    }
}

unsafe fn whole(ptr: *mut c_void, alignment: usize) -> (*mut u8, Layout) {
    let header = alignment.max(align_of::<usize>());
    unsafe {
        let size = ptr.cast::<usize>().sub(1).read();
        (ptr.cast::<u8>().sub(header), Layout::from_size_align_unchecked(size, header))
    }
}

#[unsafe(no_mangle)]
unsafe extern "C" fn roc_alloc(length: usize, alignment: usize) -> NonNull<c_void> {
    let (layout, header) = block(length, alignment);
    unsafe { begun(alloc(layout), layout, header) }
}

#[unsafe(no_mangle)]
unsafe extern "C" fn roc_dealloc(ptr: *mut c_void, alignment: usize) {
    unsafe {
        let (start, layout) = whole(ptr, alignment);
        dealloc(start, layout)
    }
}

#[unsafe(no_mangle)]
unsafe extern "C" fn roc_realloc(ptr: *mut c_void, length: usize, alignment: usize) -> NonNull<c_void> {
    unsafe {
        let (start, old) = whole(ptr, alignment);
        let (layout, header) = block(length, alignment);
        begun(realloc(start, old, layout.size()), layout, header)
    }
}

unsafe fn text<'a>(bytes: *const u8, len: usize) -> std::borrow::Cow<'a, str> {
    String::from_utf8_lossy(unsafe { std::slice::from_raw_parts(bytes, len) })
}

#[unsafe(no_mangle)]
unsafe extern "C" fn roc_dbg(bytes: *const u8, len: usize) {
    sys::console_log(sys::LogLevel::Debug, Some("dbg"), None, None, &unsafe { text(bytes, len) });
}

#[unsafe(no_mangle)]
unsafe extern "C" fn roc_expect_failed(bytes: *const u8, len: usize) {
    sys::console_log(sys::LogLevel::Error, Some("expect"), None, None, &unsafe { text(bytes, len) });
}

#[unsafe(no_mangle)]
unsafe extern "C" fn roc_crashed(bytes: *const u8, len: usize) {
    stop(&unsafe { text(bytes, len) })
}

// What SpacetimeDB calls.

#[unsafe(no_mangle)]
extern "C" fn __describe_module__(description: BytesSink) {
    let described = unsafe { roc_describe_module() };
    let def = describe::module_def(described.as_slice());
    unsafe { described.decref(&roc()) };
    match def {
        Ok(def) => write(description, &def),
        Err(why) => stop(&why),
    }
}

#[unsafe(no_mangle)]
extern "C" fn __call_reducer__(
    id: usize,
    sender_0: u64,
    sender_1: u64,
    sender_2: u64,
    sender_3: u64,
    connection_0: u64,
    connection_1: u64,
    timestamp: u64,
    args: BytesSource,
    error: BytesSink,
) -> i16 {
    // BSATN of the platform's `Call`: `at`, `connection`, `reducer` and `sender`.
    let mut call = Vec::with_capacity(61);
    call.extend(timestamp.to_le_bytes());
    if (connection_0, connection_1) == (0, 0) {
        call.push(1);
    } else {
        call.push(0);
        call.extend([connection_0, connection_1].iter().flat_map(|part| part.to_le_bytes()));
    }
    call.extend((id as u32).to_le_bytes());
    call.extend([sender_0, sender_1, sender_2, sender_3].iter().flat_map(|part| part.to_le_bytes()));

    let mut result = unsafe { roc_call_reducer(give(&call), give(&read(args))) };
    match result.tag {
        CallReducerForHostResultTag::Ok => 0,
        CallReducerForHostResultTag::Err => {
            let message = unsafe { result.take_payload_err_unchecked() };
            write(error, message.as_slice());
            unsafe { message.decref(&roc()) };
            HOST_CALL_FAILURE
        }
    }
}

/// A view's query: `ViewResultHeader::RawSql`, which is a 1 and then the text.
#[unsafe(no_mangle)]
extern "C" fn __call_view_anon__(id: usize, _args: BytesSource, out: BytesSink) -> i16 {
    let sql = taken_str(unsafe { roc_view_sql(id as u32) });
    let mut header = vec![1];
    header.extend((sql.len() as u32).to_le_bytes());
    header.extend(sql.as_bytes());
    write(out, &header);
    // What says that a header comes first.
    2
}

fn write(sink: BytesSink, mut bytes: &[u8]) {
    while !bytes.is_empty() {
        let mut len = bytes.len();
        if unsafe { sys::raw::bytes_sink_write(sink, bytes.as_ptr(), &mut len) } != 0 {
            stop("SpacetimeDB did not take what the module wrote");
        }
        bytes = &bytes[len..];
    }
}

fn read(source: BytesSource) -> Vec<u8> {
    let mut bytes = Vec::new();
    // No arguments is no source.
    if source == BytesSource::INVALID {
        return bytes;
    }
    loop {
        bytes.reserve(1024);
        let spare = bytes.spare_capacity_mut();
        let mut len = spare.len();
        let code = unsafe { sys::raw::bytes_source_read(source, spare.as_mut_ptr().cast(), &mut len) };
        if code > 0 {
            stop("the reducer's arguments could not be read");
        }
        unsafe { bytes.set_len(bytes.len() + len) };
        // -1: that was all of it.
        if code < 0 {
            return bytes;
        }
    }
}

// What the Roc app calls. It gives up what it passes, and owns what it is given.

fn give(bytes: &[u8]) -> Bytes {
    unsafe { Bytes::from_slice(bytes, &roc()) }
}

fn taken(bytes: Bytes) -> Vec<u8> {
    let copy = bytes.as_slice().to_vec();
    unsafe { bytes.decref(&roc()) };
    copy
}

fn taken_str(text: RocStr) -> String {
    let copy = text.as_str().to_owned();
    unsafe { text.decref(&roc()) };
    copy
}

thread_local! {
    // A name's number is the same for as long as this instance of the module lives.
    static TABLES: RefCell<BTreeMap<String, TableId>> = const { RefCell::new(BTreeMap::new()) };
    static INDEXES: RefCell<BTreeMap<String, IndexId>> = const { RefCell::new(BTreeMap::new()) };
}

fn table(name: RocStr) -> TableId {
    let name = taken_str(name);
    TABLES.with_borrow_mut(|known| {
        *known.entry(name).or_insert_with_key(|name| {
            sys::table_id_from_name(name).unwrap_or_else(|e| stop(&format!("the table {name}: {e}")))
        })
    })
}

fn index(name: RocStr) -> IndexId {
    let name = taken_str(name);
    INDEXES.with_borrow_mut(|known| {
        *known.entry(name).or_insert_with_key(|name| {
            sys::index_id_from_name(name).unwrap_or_else(|e| stop(&format!("the index {name}: {e}")))
        })
    })
}

fn rows(found: Result<sys::RowIter, sys::Errno>) -> Bytes {
    let mut found = found.unwrap_or_else(|e| stop(&format!("rows could not be read: {e}")));
    let mut bytes = Vec::new();
    while !found.is_exhausted() {
        found.read(&mut bytes);
    }
    give(&bytes)
}

#[unsafe(no_mangle)]
extern "C" fn roc_stdb_table_insert(name: RocStr, row: Bytes, ty: Bytes, sequences: Bytes) -> HostTableInsert {
    let (table, row, ty, sequences) = (table(name), taken(row), taken(ty), taken(sequences));
    // SpacetimeDB writes what it generated over the row it was given.
    let mut buffer = row.clone();
    let (code, row) = match sys::datastore_insert_bsatn(table, &mut buffer) {
        Ok(_) if sequences.is_empty() => (0, row),
        Ok(generated) => (0, row::with_generated(&row, &ty, &sequences, generated).unwrap_or_else(|why| stop(&why))),
        Err(e) if e == sys::Errno::UNIQUE_ALREADY_EXISTS => (e.code(), Vec::new()),
        Err(e) => stop(&format!("a row could not be inserted: {e}")),
    };
    HostTableInsert { code, row: give(&row) }
}

#[unsafe(no_mangle)]
extern "C" fn roc_stdb_table_scan(name: RocStr) -> Bytes {
    rows(sys::datastore_table_scan_bsatn(table(name)))
}

#[unsafe(no_mangle)]
extern "C" fn roc_stdb_table_count(name: RocStr) -> u64 {
    sys::datastore_table_row_count(table(name)).unwrap_or_else(|e| stop(&format!("rows could not be counted: {e}")))
}

#[unsafe(no_mangle)]
extern "C" fn roc_stdb_index_scan(name: RocStr, value: Bytes) -> Bytes {
    rows(sys::datastore_index_scan_point_bsatn(index(name), &taken(value)))
}

#[unsafe(no_mangle)]
extern "C" fn roc_stdb_index_delete(name: RocStr, value: Bytes) -> u32 {
    sys::datastore_delete_by_index_scan_point_bsatn(index(name), &taken(value))
        .unwrap_or_else(|e| stop(&format!("rows could not be deleted: {e}")))
}

#[unsafe(no_mangle)]
extern "C" fn roc_stdb_index_update(name: RocStr, by: RocStr, row: Bytes) -> u16 {
    match sys::datastore_update_bsatn(table(name), index(by), &mut taken(row)) {
        Ok(_) => 0,
        Err(e) if e == sys::Errno::UNIQUE_ALREADY_EXISTS || e == sys::Errno::NO_SUCH_ROW => e.code(),
        Err(e) => stop(&format!("a row could not be updated: {e}")),
    }
}

#[unsafe(no_mangle)]
extern "C" fn roc_stdb_log(level: u8, message: RocStr) {
    let level = match level {
        0 => sys::LogLevel::Error,
        1 => sys::LogLevel::Warn,
        2 => sys::LogLevel::Info,
        _ => sys::LogLevel::Debug,
    };
    sys::console_log(level, Some("module"), None, None, &taken_str(message));
}
