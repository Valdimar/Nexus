// NexusModule.cpp - the native side of Nexus. The hook, renderer, texture cache and Lua API are nui
// 1.3.1, compiled in from plugin/nui, with one change (see the NEXUS notes in nui/UiHook/UiHook.h):
// this copy's UiHook is revision 2, whose dispatcher draws every nui addon by UiClient::order
// instead of by slot. Being the newest revision, it drives the frame for every nui addon while
// Nexus is loaded. The two functions below let Nexus's Lua read the bus and set those orders.
//
//   bus_list() -> { {slot, name, order, rev, enabled, drives, me}, ... }   every live client
//   bus_order(slot, name, order) -> true | false                             set one client's order
//
// bus_order only writes a slot whose client still has that name (under the bus's register lock),
// so a slot freed and re-taken in between is never touched. Orders are reset to 0 by nui itself
// when an addon leaves; Nexus's Lua puts them back.
#include <windows.h>

#include <cstring>

#include "host.hpp"
#include "UiHook/UiHook.h"

namespace {
// name: what nui's status() and the bus report for this addon (15 characters at most). Other addons
// look for "nexus r" in their own nui.status().describe to know Nexus is running: keep the name.
nui::HostConfig const kConfig {"nexus", "0.1"};

void set_num(lua_State* L, char const* k, double v) {
    nui::lua().pushnumber(L, v);
    nui::lua().setfield(L, -2, k);
}
void set_str(lua_State* L, char const* k, char const* v) {
    nui::lua().pushstring(L, v);
    nui::lua().setfield(L, -2, k);
}
void set_bool(lua_State* L, char const* k, bool v) {
    nui::lua().pushboolean(L, v ? 1 : 0);
    nui::lua().setfield(L, -2, k);
}

int __cdecl l_bus_list(lua_State* L) {
    auto& lua = nui::lua();
    UiBus* bus = uihook_attach();
    lua.createtable(L, UIHOOK_MAX_CLIENTS, 0);
    if (!bus) return 1;
    HMODULE self = nullptr;
    GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                       reinterpret_cast<LPCSTR>(&l_bus_list), &self);
    int n = 0;
    for (int i = 0; i < UIHOOK_MAX_CLIENTS; ++i) {
        UiClient const& c = bus->clients[i];
        if (c.occupied != 2) continue;
        char nm[17];
        std::memcpy(nm, c.name, 16);
        nm[16] = 0;
        lua.createtable(L, 0, 7);
        set_num(L, "slot", i);
        set_str(L, "name", nm);
        set_num(L, "order", static_cast<double>(*static_cast<volatile long const*>(&c.order)));
        set_num(L, "rev", static_cast<double>(c.rev));
        set_bool(L, "enabled", c.enabled != 0);
        set_bool(L, "drives", bus->owner_slot == i);
        set_bool(L, "me", self && c.module == self);
        lua.rawseti(L, -2, ++n);
    }
    return 1;
}

int __cdecl l_bus_order(lua_State* L) {
    auto& lua = nui::lua();
    bool ok = false;
    if (lua.gettop(L) >= 3 && lua.type(L, 1) == nui::kTNumber && lua.type(L, 2) == nui::kTString
        && lua.type(L, 3) == nui::kTNumber) {
        double const slot = lua.tonumber(L, 1);
        double const order = lua.tonumber(L, 3);
        char const* name = lua.tolstring(L, 2, nullptr);
        if (slot >= 0 && slot < UIHOOK_MAX_CLIENTS && order >= -1000000 && order <= 1000000 && name) {
            UiBus* bus = uihook_attach();
            ok = uihook_set_order(bus, static_cast<int>(slot), name, static_cast<long>(order));
        }
    }
    lua.pushboolean(L, ok ? 1 : 0);
    return 1;
}

nui::HostFn const kExtra[] = {{"bus_list", l_bus_list}, {"bus_order", l_bus_order}};
}  // namespace

BOOL WINAPI DllMain(HINSTANCE, DWORD reason, LPVOID) {
    // host_detach() touches no Direct3D, takes no lock and waits on nothing, so it is safe here.
    if (reason == DLL_PROCESS_DETACH) nui::host_detach();
    return TRUE;
}

extern "C" __declspec(dllexport) int __cdecl luaopen__nexus(lua_State* L) {
    return nui::host_open(L, kConfig, kExtra, 2);
}
