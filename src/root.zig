//! By convention, root.zig is the root source file when making a package.
pub const StringIterator = @import("StringIterator.zig");

test {
    _ = StringIterator;
}
