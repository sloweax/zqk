const StringIterator = @This();

a: std.mem.Allocator,
r: *std.Io.Reader,
escape: bool,
concat: bool,
arr: std.ArrayList(u8) = .empty,

pub const Options = struct {
    r: *std.Io.Reader,
    a: std.mem.Allocator,
    /// wheter to handle escape sequences
    escape: bool = false,
    /// wheter to concatenate touching strings (ex: "a"bc or 'a'"b"c)
    concat: bool = false,
};

pub const Error = error{
    MissingQuote,
    EscapeSequence,
};

pub fn init(opt: Options) StringIterator {
    return .{
        .a = opt.a,
        .r = opt.r,
        .concat = opt.concat,
        .escape = opt.escape,
    };
}

pub fn deinit(self: *StringIterator) void {
    self.arr.deinit(self.a);
}

pub fn next(self: *StringIterator) (Error ||
    std.Io.Reader.Error ||
    std.mem.Allocator.Error)!?[]u8 {
    self.arr.clearRetainingCapacity();

    var quote: ?u8 = null;
    var empty = false;

    while (true) {
        const c = self.r.peekByte() catch |err| switch (err) {
            error.EndOfStream => {
                if (quote != null) return Error.MissingQuote;
                if (self.arr.items.len == 0 and !empty) return null;
                return self.arr.items;
            },
            else => return err,
        };

        switch (c) {
            ' ', '\t'...'\r' => {
                self.r.toss(1);
                if (quote != null) {
                    try self.arr.append(self.a, c);
                } else if (empty or self.arr.items.len != 0) {
                    return self.arr.items;
                }
            },
            '\\' => {
                self.r.toss(1);
                if (!self.escape) {
                    try self.arr.append(self.a, c);
                    continue;
                }

                const nextc = try self.r.takeByte();
                switch (nextc) {
                    '\\' => try self.arr.append(self.a, '\\'),
                    'n' => try self.arr.append(self.a, '\n'),
                    'r' => try self.arr.append(self.a, '\r'),
                    't' => try self.arr.append(self.a, '\t'),
                    'x' => {
                        const hex = std.fmt.parseInt(u8, try self.r.take(2), 16) catch return Error.EscapeSequence;
                        try self.arr.append(self.a, hex);
                    },
                    else => return Error.EscapeSequence,
                }
            },
            '"', '\'' => {
                if (quote) |q| {
                    self.r.toss(1);
                    if (c == q) {
                        if (!self.concat) return self.arr.items;
                        quote = null;
                        empty = true;
                    } else {
                        try self.arr.append(self.a, c);
                    }
                } else {
                    if (!self.concat and (empty or self.arr.items.len != 0)) return self.arr.items;
                    self.r.toss(1);
                    quote = c;
                }
            },
            else => {
                self.r.toss(1);
                try self.arr.append(self.a, c);
            },
        }
    }
}

test StringIterator {
    const a = std.testing.allocator;
    var r: std.Io.Reader = .fixed(
        \\hello F\x34 'h e l  l o' "'" '"' ''
        \\hello' world' "hello "'wor'ld
    );
    var it = StringIterator.init(.{ .a = a, .r = &r, .escape = true, .concat = true });
    defer it.deinit();

    try expectEqualOptStrings(try it.next(), "hello");
    try expectEqualOptStrings(try it.next(), "F\x34");
    try expectEqualOptStrings(try it.next(), "h e l  l o");
    try expectEqualOptStrings(try it.next(), "'");
    try expectEqualOptStrings(try it.next(), "\"");
    try expectEqualOptStrings(try it.next(), "");
    try expectEqualOptStrings(try it.next(), "hello world");
    try expectEqualOptStrings(try it.next(), "hello world");
    try expectEqualOptStrings(try it.next(), null);

    r = .fixed(
        \\hello F\x34 'h e l  l o' "'" '"' ''
        \\hello' world' "hello "'world'
        \\''""
    );
    it.concat = false;
    try expectEqualOptStrings(try it.next(), "hello");
    try expectEqualOptStrings(try it.next(), "F\x34");
    try expectEqualOptStrings(try it.next(), "h e l  l o");
    try expectEqualOptStrings(try it.next(), "'");
    try expectEqualOptStrings(try it.next(), "\"");
    try expectEqualOptStrings(try it.next(), "");
    try expectEqualOptStrings(try it.next(), "hello");
    try expectEqualOptStrings(try it.next(), " world");
    try expectEqualOptStrings(try it.next(), "hello ");
    try expectEqualOptStrings(try it.next(), "world");
    try expectEqualOptStrings(try it.next(), "");
    try expectEqualOptStrings(try it.next(), "");
    try expectEqualOptStrings(try it.next(), null);

    r = .fixed("'hello");
    try std.testing.expectError(Error.MissingQuote, it.next());
    r = .fixed("\\xgg");
    try std.testing.expectError(Error.EscapeSequence, it.next());
}

fn expectEqualOptStrings(a: ?[]const u8, b: ?[]const u8) !void {
    if (a) |A| {
        if (b) |B| {
            return std.testing.expect(std.mem.eql(u8, A, B));
        }
        return std.testing.expect(false);
    }
    return std.testing.expect(b == null);
}

const std = @import("std");
