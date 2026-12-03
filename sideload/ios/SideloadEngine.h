// The Sideload engine (Rust, sideload/engine), linked as a static library.
#pragma once

typedef void (*SideloadEventCallback)(void *context, const char *event_json);

/// Starts an install on a background thread. Events arrive as JSON through the callback.
void sideload_start(const char *request_json, SideloadEventCallback callback, void *context);
/// The answer to a "code" event.
void sideload_reply(const char *json);
/// Packs an installed .app folder into an .ipa. Returns NULL, or error text to free.
char *sideload_pack_app(const char *app_dir, const char *out_ipa);
void sideload_free(char *text);
/// An app file's name, version, bundle_id and size as JSON (free it); its icon is written to icon_out.
char *sideload_app_info(const char *ipa, const char *icon_out);
