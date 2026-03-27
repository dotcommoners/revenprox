const std = @import("std");

// LogLevel represents the different levels of logging
pub const LogLevel = enum {
    debug,
    info,
    warn,
    error_,
};

// Logger is responsible for logging messages with different levels
pub const Logger = struct {
    level: LogLevel,
    allocator: std.mem.Allocator,

    pub fn init(allocator: std.mem.Allocator, level: LogLevel) Logger {
        return Logger{
            .allocator = allocator,
            .level = level,
        };
    }

    pub fn debug(self: Logger, comptime message: []const u8, args: anytype) void {
        if (@intFromEnum(self.level) <= @intFromEnum(LogLevel.debug)) {
            std.debug.print("[DEBUG] " ++ message ++ "\n", args);
        }
    }

    pub fn info(self: Logger, comptime message: []const u8, args: anytype) void {
        if (@intFromEnum(self.level) <= @intFromEnum(LogLevel.info)) {
            std.debug.print("[INFO] " ++ message ++ "\n", args);
        }
    }

    pub fn warn(self: Logger, comptime message: []const u8, args: anytype) void {
        if (@intFromEnum(self.level) <= @intFromEnum(LogLevel.warn)) {
            std.debug.print("[WARN] " ++ message ++ "\n", args);
        }
    }

    pub fn error_(self: Logger, comptime message: []const u8, args: anytype) void {
        if (@intFromEnum(self.level) <= @intFromEnum(LogLevel.error_)) {
            std.debug.print("[ERROR] " ++ message ++ "\n", args);
        }
    }

    // Log an error with additional context
    pub fn errorWithContext(self: Logger, comptime message: []const u8, context: []const u8, args: anytype) void {
        if (@intFromEnum(self.level) <= @intFromEnum(LogLevel.error_)) {
            std.debug.print("[ERROR] " ++ message ++ " - Context: {s}\n", args ++ .{context});
        }
    }
};