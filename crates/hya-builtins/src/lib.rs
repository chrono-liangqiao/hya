//! Executable standard tools for hosts opting into local tools.
pub mod tools;
pub(crate) use hya_tool_runtime::tool;
#[cfg(test)]
mod test_alloc;

// Fork cache pilot: change only the built-in tools input.
