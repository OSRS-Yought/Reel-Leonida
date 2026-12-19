// fish-tap.asi: the VISE plugin wrapper around tap.hpp.
//
// Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
//
// Everything here is glue: check the host, find VISE's tracer, pass ticks and two Luau
// events to the Tap, and clean up on unload. It opens no files, starts no threads, makes
// no network calls and calls no game natives.
#include "tap.hpp"

#include <vise.h>

#include <cstddef>
#include <cstdlib>
#include <string>

#ifdef _WIN32
#  ifndef WIN32_LEAN_AND_MEAN
#    define WIN32_LEAN_AND_MEAN
#  endif
#  ifndef NOMINMAX
#    define NOMINMAX
#  endif
#  include <windows.h>
#endif

namespace {

// The newest host function this plugin calls is emit_event, added in ABI 1.3.
constexpr uint16_t kRequiredAbiMinor = 3;

vise_str_view_t view(std::string_view s) noexcept { return {s.data(), s.size()}; }

bool resolve_tracer(vise_native_tracer_api_v1* out)
{
#ifdef _WIN32
    using BridgeFn = int(VISE_CALL*)(void*, uint32_t);
    const HMODULE core = ::GetModuleHandleW(L"vise_core.dll");
    if (!core)
        return false;
    const auto fn = reinterpret_cast<BridgeFn>(
        reinterpret_cast<void*>(::GetProcAddress(core, "vise_core_get_native_tracer_bridge")));
    return fn && fn(out, sizeof *out) != 0;
#else
    (void)out;
    return false;
#endif
}

class HostSink final : public fishtap::Sink {
public:
    void bind(const vise_host_api_v1* host) noexcept { host_ = host; }

    void emit(std::string_view name, std::string_view json) override
    {
        // Deferred: delivered on the next script tick, never from inside our own callback.
        if (host_)
            host_->emit_event(host_->ctx, view(name), view(json), VISE_EVENT_EMIT_DEFERRED);
    }

    void log(bool warning, std::string_view message) override
    {
        if (host_)
            host_->log(host_->ctx, warning ? VISE_LOG_WARN : VISE_LOG_INFO, view(message));
    }

private:
    const vise_host_api_v1* host_ = nullptr;
};

HostSink g_sink;
fishtap::Tap g_tap{g_sink, &resolve_tracer};
vise_handle_t g_tick{}, g_arm{}, g_query{};

void VISE_CALL on_tick(void*, double dt_seconds) { g_tap.tick(dt_seconds); }

// Payload is one JSON number: the lease in milliseconds. Anything else ends the lease.
void VISE_CALL on_arm(void*, vise_str_view_t, vise_str_view_t payload)
{
    double lease_ms = 0.0;
    if (payload.data && payload.len > 0 && payload.len < 32) {
        const std::string text(payload.data, payload.len);
        char* end = nullptr;
        const double parsed = std::strtod(text.c_str(), &end);
        if (end != text.c_str() && parsed == parsed)
            lease_ms = parsed;
    }
    g_tap.arm(lease_ms);
}

void VISE_CALL on_query(void*, vise_str_view_t, vise_str_view_t) { g_tap.publish_status(); }

bool host_usable(const vise_host_api_v1* host) noexcept
{
    const std::size_t needed = offsetof(vise_host_api_v1, emit_event) + sizeof(host->emit_event);
    return host && host->abi_major == VISE_ABI_MAJOR && host->abi_minor >= kRequiredAbiMinor &&
           host->size >= needed && host->log && host->register_tick && host->unregister_tick &&
           host->subscribe_event && host->unsubscribe_event && host->emit_event;
}

} // namespace

VISE_PLUGIN_ENTRY(const vise_host_api_v1* host, vise_plugin_info_v1* info)
{
    if (!host || !info)
        return VISE_ERR_INVALID_ARG;
    if (!host_usable(host))
        return VISE_ERR_ABI_MISMATCH;

    info->size = sizeof *info;
    info->abi_major = VISE_ABI_MAJOR;
    info->abi_minor = kRequiredAbiMinor;
    info->name = view("fish-tap");
    info->version = view(fishtap::kVersion);
    info->author = view("Reel Leonida (OSRS-Yought, built with Claude)");

    g_sink.bind(host);
    g_tap = fishtap::Tap{g_sink, &resolve_tracer};

    vise_status_t status = host->register_tick(host->ctx, &on_tick, nullptr, &g_tick);
    if (status == VISE_OK)
        status = host->subscribe_event(host->ctx, view(fishtap::kEventArm), &on_arm, nullptr, &g_arm);
    if (status == VISE_OK)
        status = host->subscribe_event(host->ctx, view(fishtap::kEventQuery), &on_query, nullptr,
                                       &g_query);
    if (status != VISE_OK) {
        if (vise_handle_valid(g_query)) host->unsubscribe_event(host->ctx, g_query);
        if (vise_handle_valid(g_arm)) host->unsubscribe_event(host->ctx, g_arm);
        if (vise_handle_valid(g_tick)) host->unregister_tick(host->ctx, g_tick);
        g_tick = g_arm = g_query = {};
        g_sink.bind(nullptr);
        return status;
    }

    g_sink.log(false, std::string("fish-tap ") + fishtap::kVersion +
                          " loaded; idle until a script asks for catch weights");
    g_tap.publish_status();
    return VISE_OK;
}

VISE_PLUGIN_SHUTDOWN(const vise_host_api_v1* host)
{
    g_tap.shutdown();
    if (host) {
        if (vise_handle_valid(g_query)) host->unsubscribe_event(host->ctx, g_query);
        if (vise_handle_valid(g_arm)) host->unsubscribe_event(host->ctx, g_arm);
        if (vise_handle_valid(g_tick)) host->unregister_tick(host->ctx, g_tick);
    }
    g_tick = g_arm = g_query = {};
    g_sink.bind(nullptr);
}
