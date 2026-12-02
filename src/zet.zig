//! Core vocabulary of the zettelkasten: what a zet id is and where it lives.

const std = @import("std");

/// A zet id is `yymmddhhmm`, e.g. `2609070841`.
pub const id_len = 10;

/// The first two characters of a zet id name the year directory.
pub const year_len = 2;

pub const Id = [id_len]u8;

pub const ParseError = error{InvalidId};

/// Validates that `text` is a well formed zet id and returns it.
pub fn parseId(text: []const u8) ParseError!Id {
    if (text.len != id_len) return error.InvalidId;
    for (text) |ch| {
        if (!std.ascii.isDigit(ch)) return error.InvalidId;
    }
    return text[0..id_len].*;
}

/// The year directory a zet id belongs to, e.g. `26` for `2609070841`.
/// The result borrows from `id`.
pub fn yearOf(id: *const Id) []const u8 {
    return id[0..year_len];
}

/// Scratch space for `relPath`.
pub const PathBuf = [year_len + 1 + id_len + ".md".len]u8;

/// Path of a zet relative to `$ZET_DIR`, e.g. `26/2609070841.md`.
/// The result points into `buf`.
pub fn relPath(buf: *PathBuf, id: Id) []const u8 {
    return std.fmt.bufPrint(buf, "{s}/{s}.md", .{ yearOf(&id), &id }) catch unreachable;
}

/// Reverses `relPath`'s file name half: `2609070841.md` -> the id.
pub fn idFromFileName(name: []const u8) ?Id {
    if (!std.mem.endsWith(u8, name, ".md")) return null;
    return parseId(name[0 .. name.len - 3]) catch null;
}

/// The contents a freshly added zet starts with. Title and body are
/// placeholders meant to be replaced in the editor.
pub fn renderTemplate(writer: *std.Io.Writer, id: Id) std.Io.Writer.Error!void {
    try writer.print(
        \\# {s} TITLE
        \\
        \\tags: #tag
        \\
        \\BODY
        \\
    , .{&id});
}

const c_tm = extern struct {
    tm_sec: c_int,
    tm_min: c_int,
    tm_hour: c_int,
    tm_mday: c_int,
    tm_mon: c_int,
    tm_year: c_int,
    tm_wday: c_int,
    tm_yday: c_int,
    tm_isdst: c_int,
    tm_gmtoff: c_long,
    tm_zone: ?[*:0]const u8,
};

extern "c" fn localtime_r(timer: *const std.c.time_t, result: *c_tm) ?*c_tm;

/// The zet id for the current local time.
pub fn now(io: std.Io) Id {
    const seconds: std.c.time_t = @intCast(std.Io.Timestamp.now(io, .real).toSeconds());
    var tm: c_tm = undefined;
    // `localtime_r` only fails for unrepresentable times, which the system
    // clock does not produce.
    _ = localtime_r(&seconds, &tm).?;

    var buf: Id = undefined;
    _ = std.fmt.bufPrint(buf[0..], "{d:0>2}{d:0>2}{d:0>2}{d:0>2}{d:0>2}", .{
        @as(u32, @intCast(@mod(tm.tm_year + 1900, 100))),
        @as(u32, @intCast(tm.tm_mon + 1)),
        @as(u32, @intCast(tm.tm_mday)),
        @as(u32, @intCast(tm.tm_hour)),
        @as(u32, @intCast(tm.tm_min)),
    }) catch unreachable;
    return buf;
}

test parseId {
    try std.testing.expectEqualStrings("2609070841", &try parseId("2609070841"));
    try std.testing.expectError(error.InvalidId, parseId("260907084"));
    try std.testing.expectError(error.InvalidId, parseId("26090708411"));
    try std.testing.expectError(error.InvalidId, parseId("26090708a1"));
    try std.testing.expectError(error.InvalidId, parseId(""));
}

test relPath {
    var buf: PathBuf = undefined;
    const id = try parseId("2609070841");
    try std.testing.expectEqualStrings("26/2609070841.md", relPath(&buf, id));
}

test idFromFileName {
    try std.testing.expectEqualStrings("2609070841", &idFromFileName("2609070841.md").?);
    try std.testing.expectEqual(null, idFromFileName("2609070841.txt"));
    try std.testing.expectEqual(null, idFromFileName("notes.md"));
    try std.testing.expectEqual(null, idFromFileName(".DS_Store"));
}

test renderTemplate {
    var buf: [256]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&buf);
    try renderTemplate(&writer, try parseId("2609070841"));
    try std.testing.expectEqualStrings(
        \\# 2609070841 TITLE
        \\
        \\tags: #tag
        \\
        \\BODY
        \\
    , writer.buffered());
}
