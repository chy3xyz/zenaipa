//! Persistence for the provider subdomain.

const std = @import("std");
const zent = @import("zent");
const crud = zent.crud_helpers;
const model = @import("model.zig");
const schema = @import("../../../schema.zig");

const graph = zent.codegen.graph.buildGraph(&.{model.AiProvider});
pub const infos = graph.types;
pub const Client = schema.Client;
pub const ProviderInfo = infos[0];

/// Single-table graph used for per-table migration.
pub const provider_infos = infos;

pub const ProviderRow = struct {
    id: i64,
    name: []const u8,
    endpoint: []const u8,
    api_keys_encrypted: []const u8,
    models: []const u8,
    fallback_providers: []const u8,
    enabled: bool,
    created_at: i64,
    updated_at: i64,

    pub fn free(self: ProviderRow, allocator: std.mem.Allocator) void {
        allocator.free(self.name);
        allocator.free(self.endpoint);
        allocator.free(self.api_keys_encrypted);
        allocator.free(self.models);
        allocator.free(self.fallback_providers);
    }
};

pub const ProviderListResult = struct {
    items: []ProviderRow,
    total: i64,
    pub fn free(self: *ProviderListResult, allocator: std.mem.Allocator) void {
        for (self.items) |r| r.free(allocator);
        allocator.free(self.items);
    }
};

pub const ProviderStore = struct {
    allocator: std.mem.Allocator,
    client: Client,

    pub fn init(allocator: std.mem.Allocator, client: Client) ProviderStore {
        return .{ .allocator = allocator, .client = client };
    }

    fn dupProvider(self: *ProviderStore, e: anytype) !ProviderRow {
        const name = try self.allocator.dupe(u8, e.name);
        errdefer self.allocator.free(name);
        const endpoint = try self.allocator.dupe(u8, e.endpoint);
        errdefer self.allocator.free(endpoint);
        const keys = try self.allocator.dupe(u8, e.api_keys_encrypted);
        errdefer self.allocator.free(keys);
        const models = try self.allocator.dupe(u8, e.models);
        errdefer self.allocator.free(models);
        const fb = try self.allocator.dupe(u8, e.fallback_providers);
        errdefer self.allocator.free(fb);
        return .{
            .id = e.id,
            .name = name,
            .endpoint = endpoint,
            .api_keys_encrypted = keys,
            .models = models,
            .fallback_providers = fb,
            .enabled = e.enabled,
            .created_at = e.created_at orelse 0,
            .updated_at = e.updated_at orelse 0,
        };
    }

    pub fn createProvider(self: *ProviderStore, name: []const u8, endpoint: []const u8, api_keys_encrypted: []const u8, models: []const u8, fallback_providers: []const u8, enabled: bool, now: i64) !i64 {
        var b = try self.client.ai_provider.Create();
        defer b.deinit();
        _ = try b.setFieldValue("name", name);
        _ = try b.setFieldValue("endpoint", endpoint);
        _ = try b.setFieldValue("api_keys_encrypted", api_keys_encrypted);
        _ = try b.setFieldValue("models", models);
        _ = try b.setFieldValue("fallback_providers", fallback_providers);
        _ = try b.setFieldValue("enabled", enabled);
        _ = try b.setFieldValue("created_at", now);
        _ = try b.setFieldValue("updated_at", now);
        var row = try b.Save();
        defer zent.codegen.deinitEntity(infos, ProviderInfo, &row, self.allocator);
        return row.id;
    }

    pub fn updateProvider(self: *ProviderStore, id: i64, name: []const u8, endpoint: []const u8, api_keys_encrypted: []const u8, models: []const u8, fallback_providers: []const u8, enabled: bool, now: i64) !void {
        const preds = self.client.ai_provider.predicates;
        var upd = self.client.ai_provider.Update();
        defer upd.deinit();
        _ = try upd.setFieldValue("name", name);
        _ = try upd.setFieldValue("endpoint", endpoint);
        _ = try upd.setFieldValue("api_keys_encrypted", api_keys_encrypted);
        _ = try upd.setFieldValue("models", models);
        _ = try upd.setFieldValue("fallback_providers", fallback_providers);
        _ = try upd.setFieldValue("enabled", enabled);
        _ = try upd.setFieldValue("updated_at", now);
        _ = try upd.Where(.{preds.idEQ(.{ .int = id })});
        _ = try upd.Save();
    }

    pub fn listProviders(self: *ProviderStore, page: usize, page_size: usize) !ProviderListResult {
        var result = try crud.paginatedWithOptions(self.client.ai_provider, .{}, .{ .sort_col = "name" }, page, page_size);
        defer result.deinit(infos, ProviderInfo, self.allocator);
        var out = try self.allocator.alloc(ProviderRow, result.items.items.len);
        var n: usize = 0;
        errdefer {
            for (out[0..n]) |r| r.free(self.allocator);
            self.allocator.free(out);
        }
        for (result.items.items) |e| {
            out[n] = try self.dupProvider(e);
            n += 1;
        }
        return .{ .items = out, .total = result.total };
    }

    pub fn getProvider(self: *ProviderStore, id: i64) !?ProviderRow {
        var entity = (try crud.get(self.client.ai_provider, id)) orelse return null;
        defer zent.codegen.deinitEntity(infos, ProviderInfo, &entity, self.allocator);
        return try self.dupProvider(entity);
    }

    pub fn getProviderByName(self: *ProviderStore, name: []const u8) !?ProviderRow {
        const preds = self.client.ai_provider.predicates;
        var entity = (try crud.first(self.client.ai_provider, .{preds.nameEQ(.{ .string = name })})) orelse return null;
        defer zent.codegen.deinitEntity(infos, ProviderInfo, &entity, self.allocator);
        return try self.dupProvider(entity);
    }

    pub fn deleteProvider(self: *ProviderStore, id: i64) !void {
        const preds = self.client.ai_provider.predicates;
        var d = self.client.ai_provider.Delete();
        defer d.deinit();
        _ = try d.Where(.{preds.idEQ(.{ .int = id })});
        _ = try d.Exec();
    }
};
