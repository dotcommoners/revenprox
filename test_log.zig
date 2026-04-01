const std = @import("std"); pub fn main() !void { const result = std.math.ln(0.01); std.debug.print("{}", .{result}); }
