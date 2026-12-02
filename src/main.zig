const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;

const zet = @import("zet.zig");

const usage =
    \\usage: zettelkasten <command> [args]
    \\
    \\commands:
    \\  add, a             create a new zet and open it in $EDITOR
    \\  ls, l              list every zet by its first line
    \\  view, v <zet_id>   print a zet to stdout
    \\  edit, e <zet_id>   open a zet in $EDITOR
    \\  delete, d <zet_id> delete a zet
    \\  grep, g <regexp>   print every zet matching an extended regexp
    \\
    \\environment:
    \\  ZET_DIR  directory holding the zets
    \\  EDITOR   editor used by `add` and `edit`
    \\
    \\Every command can also be invoked by its first letter, e.g. `a` for `add`.
    \\
;

/// Everything a command needs: the note directory and a place to write.
const Zettelkasten = struct {
    gpa: Allocator,
    io: Io,
    environ: *const std.process.Environ.Map,
    /// `$ZET_DIR`, opened for iteration.
    dir: Io.Dir,
    stdout: *Io.Writer,
};

pub fn main(init: std.process.Init) !void {
    const gpa = init.gpa;
    const io = init.io;
    const arena = init.arena.allocator();

    var stdout_buffer: [4096]u8 = undefined;
    var stdout_writer: Io.File.Writer = .init(.stdout(), io, &stdout_buffer);
    const stdout = &stdout_writer.interface;

    const args = try init.minimal.args.toSlice(arena);
    if (args.len < 2) {
        try stdout.writeAll(usage);
        try stdout.flush();
        return;
    }

    const command = args[1];
    const rest = args[2..];

    const zet_dir_path = init.environ_map.get("ZET_DIR") orelse
        fail("ZET_DIR is not set; point it at your notes directory", .{});

    var dir = Io.Dir.cwd().openDir(io, zet_dir_path, .{ .iterate = true }) catch |err|
        fail("cannot open ZET_DIR '{s}': {t}", .{ zet_dir_path, err });
    defer dir.close(io);

    var zk: Zettelkasten = .{
        .gpa = gpa,
        .io = io,
        .environ = init.environ_map,
        .dir = dir,
        .stdout = stdout,
    };

    if (isCommand(command, "add")) {
        expectArgs(rest, 0, "add");
        try add(&zk);
    } else if (isCommand(command, "ls")) {
        expectArgs(rest, 0, "ls");
        try list(&zk);
    } else if (isCommand(command, "view")) {
        expectArgs(rest, 1, "view <zet_id>");
        try view(&zk, idArg(rest[0]));
    } else if (isCommand(command, "edit")) {
        expectArgs(rest, 1, "edit <zet_id>");
        try edit(&zk, idArg(rest[0]));
    } else if (isCommand(command, "delete")) {
        expectArgs(rest, 1, "delete <zet_id>");
        try delete(&zk, idArg(rest[0]));
    } else if (isCommand(command, "grep")) {
        expectArgs(rest, 1, "grep <regexp>");
        try grep(&zk, rest[0]);
    } else {
        fail("unknown command '{s}'\n\n{s}", .{ command, usage });
    }

    try stdout.flush();
}

/// Creates the zet from the template and opens it in `$EDITOR`. The file only
/// survives if the editor actually wrote something to it.
fn add(zk: *Zettelkasten) !void {
    const id = zet.now(zk.io);
    var path_buf: zet.PathBuf = undefined;
    const path = zet.relPath(&path_buf, id);

    const year = zet.yearOf(&id);
    zk.dir.createDirPath(zk.io, year) catch |err|
        fail("cannot create '{s}' in ZET_DIR: {t}", .{ year, err });

    // A zet already exists for this minute: just edit it.
    if (zk.dir.access(zk.io, path, .{})) |_| {
        if (!openEditor(zk, path)) std.process.exit(1);
        return;
    } else |err| switch (err) {
        error.FileNotFound => {},
        else => fail("cannot access '{s}': {t}", .{ path, err }),
    }

    var template_buf: [128]u8 = undefined;
    var template: Io.Writer = .fixed(&template_buf);
    zet.renderTemplate(&template, id) catch unreachable;

    zk.dir.writeFile(zk.io, .{
        .sub_path = path,
        .data = template.buffered(),
        .flags = .{ .exclusive = true },
    }) catch |err| fail("cannot create '{s}': {t}", .{ path, err });

    // The template is ours until the editor turns it into a note; drop it
    // again if anything goes wrong.
    if (!openEditor(zk, path)) {
        discard(zk, path);
        std.process.exit(1);
    }

    // An untouched file still holds the template, so there is no note to keep.
    // Comparing contents rather than mtime also covers filesystems with
    // coarse timestamps and editors that save without changes.
    const contents = zk.dir.readFileAlloc(zk.io, path, zk.gpa, .unlimited) catch |err| {
        warn("cannot read '{s}': {t}", .{ path, err });
        discard(zk, path);
        std.process.exit(1);
    };
    defer zk.gpa.free(contents);

    if (std.mem.eql(u8, contents, template.buffered())) {
        discard(zk, path);
        return;
    }

    try zk.stdout.print("{s}\n", .{path});
}

/// Prints the first line of every zet, oldest first.
fn list(zk: *Zettelkasten) !void {
    var ids = try collectIds(zk);
    defer ids.deinit(zk.gpa);

    var path_buf: zet.PathBuf = undefined;
    var line_buf: [1024]u8 = undefined;
    for (ids.items) |id| {
        const path = zet.relPath(&path_buf, id);
        const line = firstLine(zk, path, &line_buf) catch |err| {
            warn("skipping '{s}': {t}", .{ path, err });
            continue;
        };
        try zk.stdout.print("{s}\n", .{line});
    }
}

fn view(zk: *Zettelkasten, id: zet.Id) !void {
    var path_buf: zet.PathBuf = undefined;
    const path = zet.relPath(&path_buf, id);

    const contents = zk.dir.readFileAlloc(zk.io, path, zk.gpa, .unlimited) catch |err|
        fail("cannot read '{s}': {t}", .{ path, err });
    defer zk.gpa.free(contents);

    try zk.stdout.writeAll(contents);
}

fn edit(zk: *Zettelkasten, id: zet.Id) !void {
    var path_buf: zet.PathBuf = undefined;
    const path = zet.relPath(&path_buf, id);

    zk.dir.access(zk.io, path, .{}) catch |err|
        fail("cannot open '{s}': {t}", .{ path, err });

    if (!openEditor(zk, path)) std.process.exit(1);
}

fn delete(zk: *Zettelkasten, id: zet.Id) !void {
    var path_buf: zet.PathBuf = undefined;
    const path = zet.relPath(&path_buf, id);

    zk.dir.deleteFile(zk.io, path) catch |err|
        fail("cannot delete '{s}': {t}", .{ path, err });
}

/// Prints every zet containing a match for `pattern`, each at most once.
/// `grep -l -E` does the matching so the regexp dialect is exactly grep's.
fn grep(zk: *Zettelkasten, pattern: []const u8) !void {
    // Recursing from `.` keeps the argument list short no matter how many
    // zets exist, and `-l` makes grep name each matching file only once.
    const result = std.process.run(zk.gpa, zk.io, .{
        .argv = &.{ "grep", "-r", "-l", "-E", "--include=*.md", "-e", pattern, "." },
        .cwd = .{ .dir = zk.dir },
    }) catch |err| fail("cannot run grep: {t}", .{err});
    defer zk.gpa.free(result.stdout);
    defer zk.gpa.free(result.stderr);

    switch (result.term) {
        // 0 is "matched", 1 is "no match"; anything else is a real failure.
        .exited => |code| switch (code) {
            0 => {},
            1 => return,
            else => fail("grep failed: {s}", .{std.mem.trimEnd(u8, result.stderr, "\n")}),
        },
        else => fail("grep {f}", .{result.term}),
    }

    var matches: std.ArrayList(zet.Id) = .empty;
    defer matches.deinit(zk.gpa);

    var lines = std.mem.tokenizeScalar(u8, result.stdout, '\n');
    while (lines.next()) |line| {
        // Keep only real zets, so stray *.md files under ZET_DIR stay hidden.
        const name = std.fs.path.basename(line);
        const id = zet.idFromFileName(name) orelse continue;
        try matches.append(zk.gpa, id);
    }
    std.mem.sort(zet.Id, matches.items, {}, lessThanId);

    var path_buf: zet.PathBuf = undefined;
    for (matches.items) |id| {
        const path = zet.relPath(&path_buf, id);
        const contents = zk.dir.readFileAlloc(zk.io, path, zk.gpa, .unlimited) catch |err| {
            warn("skipping '{s}': {t}", .{ path, err });
            continue;
        };
        defer zk.gpa.free(contents);

        try zk.stdout.writeAll(contents);
        if (!std.mem.endsWith(u8, contents, "\n")) try zk.stdout.writeAll("\n");
    }
}

/// Runs `$EDITOR path` with the terminal attached, relative to `$ZET_DIR`.
/// Returns whether the editor exited successfully, reporting why if not, so
/// the caller can clean up a half-created zet.
fn openEditor(zk: *Zettelkasten, path: []const u8) bool {
    const editor = zk.environ.get("EDITOR") orelse
        fail("EDITOR is not set; point it at your editor", .{});

    var child = std.process.spawn(zk.io, .{
        .argv = &.{ editor, path },
        .cwd = .{ .dir = zk.dir },
    }) catch |err| {
        warn("cannot run editor '{s}': {t}", .{ editor, err });
        return false;
    };

    const term = child.wait(zk.io) catch |err| {
        warn("cannot wait for editor '{s}': {t}", .{ editor, err });
        return false;
    };

    if (!term.success()) {
        warn("editor '{s}' {f}", .{ editor, term });
        return false;
    }
    return true;
}

/// Removes a zet that never became a real note.
fn discard(zk: *Zettelkasten, path: []const u8) void {
    zk.dir.deleteFile(zk.io, path) catch |err|
        warn("cannot remove unsaved '{s}': {t}", .{ path, err });
}

/// Every zet id in `$ZET_DIR`, sorted oldest first. Ids sort as strings
/// because they are fixed-width and most significant digit first.
fn collectIds(zk: *Zettelkasten) !std.ArrayList(zet.Id) {
    var ids: std.ArrayList(zet.Id) = .empty;
    errdefer ids.deinit(zk.gpa);

    var years = zk.dir.iterate();
    while (years.next(zk.io) catch |err| fail("cannot read ZET_DIR: {t}", .{err})) |year| {
        if (year.kind != .directory) continue;

        var year_dir = zk.dir.openDir(zk.io, year.name, .{ .iterate = true }) catch |err| {
            warn("skipping '{s}': {t}", .{ year.name, err });
            continue;
        };
        defer year_dir.close(zk.io);

        var entries = year_dir.iterate();
        while (entries.next(zk.io) catch |err| fail("cannot read '{s}': {t}", .{ year.name, err })) |entry| {
            if (entry.kind == .directory) continue;
            const id = zet.idFromFileName(entry.name) orelse continue;
            try ids.append(zk.gpa, id);
        }
    }

    std.mem.sort(zet.Id, ids.items, {}, lessThanId);
    return ids;
}

fn lessThanId(_: void, a: zet.Id, b: zet.Id) bool {
    return std.mem.lessThan(u8, &a, &b);
}

/// Reads at most `buf.len` bytes and returns the text before the first newline.
fn firstLine(zk: *Zettelkasten, path: []const u8, buf: []u8) ![]const u8 {
    var file = try zk.dir.openFile(zk.io, path, .{});
    defer file.close(zk.io);

    var reader: Io.File.Reader = .init(file, zk.io, buf);
    const line = reader.interface.takeDelimiter('\n') catch |err| switch (err) {
        // A first line longer than the buffer still has a useful prefix.
        error.StreamTooLong => reader.interface.buffered(),
        else => |e| return e,
    };
    return line orelse "";
}

fn idArg(text: []const u8) zet.Id {
    return zet.parseId(text) catch
        fail("'{s}' is not a zet id; expected 10 digits like 2609070841", .{text});
}

/// True when `command` is the full name or its single-letter shortcut. Every
/// command's first letter is unique, so one letter never matches two commands.
fn isCommand(command: []const u8, full: []const u8) bool {
    return std.mem.eql(u8, command, full) or
        (command.len == 1 and command[0] == full[0]);
}

fn expectArgs(args: []const [:0]const u8, count: usize, form: []const u8) void {
    if (args.len != count) fail("usage: zettelkasten {s}", .{form});
}

fn fail(comptime format: []const u8, args: anytype) noreturn {
    warn(format, args);
    std.process.exit(1);
}

fn warn(comptime format: []const u8, args: anytype) void {
    std.debug.print("zettelkasten: " ++ format ++ "\n", args);
}

test {
    _ = zet;
}
