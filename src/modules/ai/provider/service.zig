//! Provider subdomain service: key encryption, provider selection, and health checks.

const std = @import("std");
const zmodu = @import("zmodu");
const persist = @import("persistence.zig");
const url_guard = @import("../../../http/url_guard.zig");

const ai = zmodu.ai;

pub const ProviderRow = persist.ProviderRow;
pub const ProviderListResult = persist.ProviderListResult;

pub const ResolvedProvider = struct {
    row: ProviderRow,
    keys_json: []u8,
    key: []const u8,
    model: []const u8,
};

pub const ProviderService = struct {
    allocator: std.mem.Allocator,
    io: std.Io,
    store: *persist.ProviderStore,
    key_secret: []const u8,
    http: zmodu.http.HttpClient,

    const KeyLen = 32;
    const NonceLen = 12;
    const TagLen = 16;

    pub fn init(allocator: std.mem.Allocator, io: std.Io, store: *persist.ProviderStore, key_secret: []const u8) ProviderService {
        return .{
            .allocator = allocator,
            .io = io,
            .store = store,
            .key_secret = key_secret,
            .http = zmodu.http.HttpClient.init(allocator, io, 4, 30_000),
        };
    }

    pub fn deinit(self: *ProviderService) void {
        self.http.deinit();
    }

    /// AES-256-GCM over the key secret's SHA-256 digest. Output layout:
    /// `nonce || tag || ciphertext` (base64).
    pub fn encryptKeys(self: *ProviderService, allocator: std.mem.Allocator, plain: []const u8) ![]u8 {
        if (self.key_secret.len == 0) return error.MissingKeySecret;
        var key: [KeyLen]u8 = undefined;
        std.crypto.hash.sha2.Sha256.hash(self.key_secret, &key, .{});

        var nonce: [NonceLen]u8 = undefined;
        try std.Io.randomSecure(self.io, &nonce);
        const raw_len = NonceLen + TagLen + plain.len;
        const raw = try allocator.alloc(u8, raw_len);
        errdefer allocator.free(raw);
        std.crypto.aead.aes_gcm.Aes256Gcm.encrypt(raw[NonceLen + TagLen ..], raw[NonceLen..][0..TagLen], plain, "", nonce, key);
        @memcpy(raw[0..NonceLen], &nonce);

        const b64 = std.base64.standard.Encoder.calcSize(raw.len);
        const out = try allocator.alloc(u8, b64);
        defer allocator.free(raw);
        _ = std.base64.standard.Encoder.encode(out, raw);
        return out;
    }

    pub fn decryptKeys(self: *ProviderService, allocator: std.mem.Allocator, cipher_b64: []const u8) ![]u8 {
        if (self.key_secret.len == 0) return error.MissingKeySecret;
        var key: [KeyLen]u8 = undefined;
        std.crypto.hash.sha2.Sha256.hash(self.key_secret, &key, .{});

        const raw_len = std.base64.standard.Decoder.calcSizeForSlice(cipher_b64) catch return error.InvalidCipher;
        const raw = try allocator.alloc(u8, raw_len);
        defer allocator.free(raw);
        _ = std.base64.standard.Decoder.decode(raw, cipher_b64) catch return error.InvalidCipher;
        if (raw.len < NonceLen + TagLen) return error.InvalidCipher;

        const nonce: [NonceLen]u8 = raw[0..NonceLen].*;
        const tag: [TagLen]u8 = raw[NonceLen..][0..TagLen].*;
        const out = try allocator.alloc(u8, raw.len - NonceLen - TagLen);
        errdefer allocator.free(out);
        std.crypto.aead.aes_gcm.Aes256Gcm.decrypt(out, raw[NonceLen + TagLen ..], tag, "", nonce, key) catch return error.AuthenticationFailed;
        return out;
    }

    /// Resolve the first enabled provider + decrypt its first key. Caller owns
    /// `row`, `keys_json`, and `key`. `endpoint`/`model` borrow from `row`.
    pub fn resolveProvider(self: *ProviderService, allocator: std.mem.Allocator) !?ResolvedProvider {
        var list = try self.store.listProviders(1, 100);
        defer list.free(allocator);
        var chosen: ?ProviderRow = null;
        for (list.items) |r| {
            if (r.enabled) {
                chosen = r;
                break;
            }
        }
        const picked = chosen orelse return null;
        // list.free 会释放原行字符串;选用的行先复制,调用方随后拥有这份拷贝。
        const name = try allocator.dupe(u8, picked.name);
        errdefer allocator.free(name);
        const endpoint = try allocator.dupe(u8, picked.endpoint);
        errdefer allocator.free(endpoint);
        const keys_enc = try allocator.dupe(u8, picked.api_keys_encrypted);
        errdefer allocator.free(keys_enc);
        const models = try allocator.dupe(u8, picked.models);
        errdefer allocator.free(models);
        const fallback = try allocator.dupe(u8, picked.fallback_providers);
        errdefer allocator.free(fallback);
        const row = ProviderRow{
            .id = picked.id,
            .name = name,
            .endpoint = endpoint,
            .api_keys_encrypted = keys_enc,
            .models = models,
            .fallback_providers = fallback,
            .enabled = picked.enabled,
            .created_at = picked.created_at,
            .updated_at = picked.updated_at,
        };
        errdefer row.free(allocator);

        const keys_json = try self.decryptKeys(allocator, row.api_keys_encrypted);
        errdefer allocator.free(keys_json);
        const parsed = try std.json.parseFromSlice(std.json.Value, allocator, keys_json, .{});
        defer parsed.deinit();
        const keys_arr = parsed.value.array.items;
        if (keys_arr.len == 0) return error.EmptyApiKeys;

        var model: []const u8 = "";
        var it = std.mem.splitScalar(u8, row.models, ',');
        while (it.next()) |m| {
            if (m.len > 0) {
                model = m;
                break;
            }
        }
        // `.key` 必须复制:parseFromSlice 的字符串在含转义字符时由 arena
        // 持有,`parsed.deinit()` 后即悬垂。
        const key = try allocator.dupe(u8, keys_arr[0].string);
        errdefer allocator.free(key);
        return .{
            .row = row,
            .keys_json = keys_json,
            .key = key,
            .model = model,
        };
    }

    pub fn listProviders(self: *ProviderService, page: usize, page_size: usize) !ProviderListResult {
        return self.store.listProviders(page, page_size);
    }

    pub fn getProvider(self: *ProviderService, id: i64) !?ProviderRow {
        return self.store.getProvider(id);
    }

    pub fn createProvider(self: *ProviderService, allocator: std.mem.Allocator, name: []const u8, endpoint: []const u8, api_keys: []const u8, models: []const u8, fallback_providers: []const u8, enabled: bool) !i64 {
        const encrypted = try self.encryptKeys(allocator, api_keys);
        defer allocator.free(encrypted);
        const now = zmodu.time.wallClockSeconds(self.io);
        return self.store.createProvider(name, endpoint, encrypted, models, fallback_providers, enabled, now);
    }

    pub fn updateProvider(
        self: *ProviderService,
        allocator: std.mem.Allocator,
        id: i64,
        name: ?[]const u8,
        endpoint: ?[]const u8,
        api_keys: ?[]const u8,
        models: ?[]const u8,
        fallback_providers: ?[]const u8,
        enabled: ?bool,
    ) !void {
        const cur_opt = try self.store.getProvider(id);
        const cur = cur_opt orelse return error.ProviderNotFound;
        defer cur.free(self.store.allocator);

        var encrypted: []const u8 = cur.api_keys_encrypted;
        var encrypted_owned: ?[]u8 = null;
        defer if (encrypted_owned) |e| allocator.free(e);
        if (api_keys) |keys| {
            if (keys.len > 0) {
                encrypted_owned = try self.encryptKeys(allocator, keys);
                encrypted = encrypted_owned.?;
            }
        }

        const now = zmodu.time.wallClockSeconds(self.io);
        try self.store.updateProvider(
            id,
            name orelse cur.name,
            endpoint orelse cur.endpoint,
            encrypted,
            models orelse cur.models,
            fallback_providers orelse cur.fallback_providers,
            enabled orelse cur.enabled,
            now,
        );
    }

    pub fn deleteProvider(self: *ProviderService, id: i64) !void {
        try self.store.deleteProvider(id);
    }

    /// 向 Provider 发送一次最小 chat 请求(max_tokens=1)验证连通性。
    pub fn checkProvider(self: *ProviderService, allocator: std.mem.Allocator, id: i64) ![]const u8 {
        const row_opt = try self.store.getProvider(id);
        const row = row_opt orelse return error.ProviderNotFound;
        defer row.free(allocator);
        if (!row.enabled) return error.ProviderDisabled;
        if (row.api_keys_encrypted.len == 0) return error.EmptyApiKeys;
        if (!url_guard.isAcceptableOutboundUrl(row.endpoint)) {
            std.log.err("[ai] 拒绝连通性检查:provider #{d} endpoint 未通过 SSRF 基线校验", .{row.id});
            return error.EndpointNotAllowed;
        }

        const keys_json = try self.decryptKeys(allocator, row.api_keys_encrypted);
        defer allocator.free(keys_json);
        const parsed = try std.json.parseFromSlice(std.json.Value, allocator, keys_json, .{});
        defer parsed.deinit();
        if (parsed.value.array.items.len == 0) return error.EmptyApiKeys;

        var model: []const u8 = "";
        var it = std.mem.splitScalar(u8, row.models, ',');
        while (it.next()) |m| {
            if (m.len > 0) {
                model = m;
                break;
            }
        }
        if (model.len == 0) return error.EmptyModel;

        var provider = ai.AiProvider{
            .allocator = allocator,
            .http = &self.http,
            .endpoint = row.endpoint,
            .api_key = parsed.value.array.items[0].string,
            .model = model,
        };
        var resp = provider.chat(&.{.{ .role = "user", .content = "ping" }}) catch |err| return err;
        defer provider.freeResponse(&resp);
        return "ok";
    }
};
