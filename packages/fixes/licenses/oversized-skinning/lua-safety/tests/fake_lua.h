// A stand-in for Lua under GMod's ILuaBase, for tests that ask what happens when Lua runs in the middle of a native
// function. Two things are as LuaJIT has them on 64-bit Windows:
//  - Every call that can allocate asks `collector` first, before it uses its arguments: a step of the garbage collector,
//    whose finalizers are Lua functions. The test decides what they do.
//  - An error is a structured exception, not a C++ one. It passes C++ frames built with /EHsc without running their
//    destructors, up to the nearest protected call.
// Values print as text, so that two answers can be compared. An unexpected call ends the test.
#pragma once

#ifndef NOMINMAX
#define NOMINMAX
#endif
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>

#include <GarrysMod/Lua/Interface.h>

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <map>
#include <memory>
#include <string>
#include <utility>
#include <vector>

namespace fake {

namespace Type = GarrysMod::Lua::Type;
using GarrysMod::Lua::CFunc;

struct Value;
using Table = std::map<std::string, Value>;
struct Value {
    int type = Type::Nil;
    double number = 0;
    bool boolean = false;
    std::string string;
    Vector vector;
    CFunc function = nullptr;
    std::shared_ptr<Table> table;
};

inline Value num(double v) {
    Value a;
    a.type = Type::Number;
    a.number = v;
    return a;
}
inline Value flag(bool v) {
    Value a;
    a.type = Type::Bool;
    a.boolean = v;
    return a;
}
inline Value vec(float x, float y, float z) {
    Value a;
    a.type = Type::Vector;
    a.vector = Vector(x, y, z);
    return a;
}
inline Value func(CFunc f) {
    Value a;
    a.type = Type::Function;
    a.function = f;
    return a;
}
inline Value text(std::string v) {
    Value a;
    a.type = Type::String;
    a.string = std::move(v);
    return a;
}

inline std::string print(const Value& v) {
    char buffer[96];
    switch (v.type) {
    case Type::Nil: return "nil";
    case Type::Number: std::snprintf(buffer, sizeof(buffer), "%.9g", v.number); return buffer;
    case Type::Bool: return v.boolean ? "true" : "false";
    case Type::String: return '"' + v.string + '"';
    case Type::Vector:
    case Type::Angle:
        std::snprintf(buffer, sizeof(buffer), "%s(%.9g %.9g %.9g)", v.type == Type::Vector ? "V" : "A", v.vector.x,
                      v.vector.y, v.vector.z);
        return buffer;
    case Type::Function: return "function";
    default: break;
    }
    std::string out = "{";
    for (const auto& [key, value] : *v.table) out += key + '=' + print(value) + ' ';
    return out + '}';
}

constexpr DWORD kLuaError = 0xE24C4A02;

class Lua final : public GarrysMod::Lua::ILuaBase {
public:
    std::vector<Value> stack;       // the running function's
    std::string error;              // the text of the error being raised
    Value globals;
    int steps = 0;                  // calls that can allocate since the test set this to 0
    void (*collector)(Lua&) = nullptr;
    lua_State state{};

    Lua() {
        state.luabase = this;
        globals.type = Type::Table;
        globals.table = std::make_shared<Table>();
    }

    [[noreturn]] static void unexpected(const char* what = "ILuaBase") {
        std::printf("FAIL an unexpected call of %s\n", what);
        std::exit(3);
    }
    // No object with a destructor may be alive where this is called: an error raised in it passes the caller.
    void step() {
        ++steps;
        if (collector) collector(*this);
    }
    [[noreturn]] void raise() {
        RaiseException(kLuaError, EXCEPTION_NONCONTINUABLE, 0, nullptr);
        std::abort();
    }
    int slot(int i) const { return i < 0 ? static_cast<int>(stack.size()) + i : i - 1; }
    Value& at(int i) {
        static Value none;
        none.type = Type::None;
        const int index = slot(i);
        return index < 0 || index >= static_cast<int>(stack.size()) ? none : stack[static_cast<std::size_t>(index)];
    }
    Table& tableAt(int i) {
        if (at(i).type != Type::Table) unexpected("a table function without a table");
        return *at(i).table;
    }
    static std::string keyText(const Value& v) {
        if (v.type == Type::Number) return '[' + print(v) + ']';
        if (v.type != Type::String) unexpected("a key");
        return v.string;
    }

    // Runs `f` with `arguments` as Lua calls a C function: its own stack. True and its results, or false and `error`.
    bool run(CFunc f, std::vector<Value> arguments, std::vector<Value>& results) {
        std::vector<Value> outer = std::move(stack);
        stack = std::move(arguments);
        int count = 0;
        const bool good = protectedCall(f, &state, count);
        results.clear();
        if (good) results.assign(stack.end() - count, stack.end());
        stack = std::move(outer);
        return good;
    }

    int Top() override { return static_cast<int>(stack.size()); }
    void Push(int i) override {
        Value copy = at(i);
        stack.push_back(std::move(copy));
    }
    void Pop(int n = 1) override {
        if (n < 0 || n > Top()) unexpected("Pop");
        stack.resize(stack.size() - static_cast<std::size_t>(n));
    }
    void SetField(int i, const char* key) override {
        step();
        Table& table = tableAt(i);
        table[key] = std::move(stack.back());
        stack.pop_back();
    }
    void SetTable(int i) override {
        step();
        Table& table = tableAt(i);
        table[keyText(at(-2))] = std::move(stack.back());
        Pop(2);
    }
    void CreateTable() override {
        step();
        Value v;
        v.type = Type::Table;
        v.table = std::make_shared<Table>();
        stack.push_back(std::move(v));
    }
    int PCall(int arguments, int results, int handler) override {
        if (handler != 0) unexpected("PCall with a handler");
        const auto base = stack.size() - static_cast<std::size_t>(arguments) - 1;
        const CFunc f = stack[base].function;
        if (stack[base].type != Type::Function) unexpected("PCall without a function");
        std::vector<Value> given(std::make_move_iterator(stack.begin() + static_cast<std::ptrdiff_t>(base) + 1),
                                 std::make_move_iterator(stack.end()));
        stack.resize(base);
        std::vector<Value> answers;
        const bool good = run(f, std::move(given), answers);
        if (!good) {
            stack.push_back(text(error));
            return 2;
        }
        if (results >= 0) answers.resize(static_cast<std::size_t>(results));
        for (auto& v : answers) stack.push_back(std::move(v));
        return 0;
    }
    void Insert(int i) override {
        const int index = slot(i);
        Value v = std::move(stack.back());
        stack.pop_back();
        stack.insert(stack.begin() + index, std::move(v));
    }
    void Remove(int i) override { stack.erase(stack.begin() + slot(i)); }
    [[noreturn]] void ThrowError(const char* message) override {
        error = message;
        raise();
    }
    void CheckType(int i, int type) override {
        if (at(i).type != type) ThrowError("bad argument (type)");
    }
    [[noreturn]] void ArgError(int i, const char* message) override {
        char buffer[160];
        std::snprintf(buffer, sizeof(buffer), "bad argument #%d (%s)", i, message);
        ThrowError(buffer);
    }
    const char* GetString(int i = -1, unsigned int* length = nullptr) override {
        if (at(i).type != Type::String) return nullptr;
        if (length) *length = static_cast<unsigned int>(at(i).string.size());
        return at(i).string.c_str();
    }
    double GetNumber(int i = -1) override { return at(i).number; }
    bool GetBool(int i = -1) override { return at(i).boolean; }
    void PushNil() override { stack.emplace_back(); }
    void PushString(const char* v, unsigned int length = 0) override {
        step();
        stack.push_back(text(std::string(v, length ? length : std::strlen(v))));
    }
    void PushNumber(double v) override { stack.push_back(num(v)); }
    void PushBool(bool v) override { stack.push_back(flag(v)); }
    void PushCFunction(CFunc f) override {
        step();
        stack.push_back(func(f));
    }
    void PushSpecial(int which) override {
        if (which != GarrysMod::Lua::SPECIAL_GLOB) unexpected("PushSpecial");
        stack.push_back(globals);
    }
    bool IsType(int i, int type) override { return at(i).type == type; }
    int GetType(int i) override { return at(i).type; }
    const char* CheckString(int i = -1) override {
        CheckType(i, Type::String);
        return GetString(i);
    }
    double CheckNumber(int i = -1) override {
        CheckType(i, Type::Number);
        return at(i).number;
    }
    const Vector& GetVector(int i = -1) override { return at(i).vector; }
    void PushVector(const Vector& v) override {
        const Vector copy = v;
        step();
        stack.push_back(vec(copy.x, copy.y, copy.z));
    }
    void PushAngle(const QAngle& v) override {
        const QAngle copy = v;
        step();
        stack.push_back(vec(copy.x, copy.y, copy.z));
        stack.back().type = Type::Angle;
    }
    void SetState(lua_State*) override {}

    void GetTable(int) override { unexpected("GetTable"); }
    void GetField(int, const char*) override { unexpected("GetField"); }
    void SetMetaTable(int) override { unexpected("SetMetaTable"); }
    bool GetMetaTable(int) override { unexpected("GetMetaTable"); }
    void Call(int, int) override { unexpected("Call"); }
    int Equal(int, int) override { unexpected("Equal"); }
    int RawEqual(int, int) override { unexpected("RawEqual"); }
    int Next(int) override { unexpected("Next"); }
    void* NewUserdata(unsigned int) override { unexpected("NewUserdata"); }
    void RawGet(int) override { unexpected("RawGet"); }
    void RawSet(int) override { unexpected("RawSet"); }
    CFunc GetCFunction(int = -1) override { unexpected("GetCFunction"); }
    void* GetUserdata(int = -1) override { unexpected("GetUserdata"); }
    void PushCClosure(CFunc, int) override { unexpected("PushCClosure"); }
    void PushUserdata(void*) override { unexpected("PushUserdata"); }
    int ReferenceCreate() override { unexpected("ReferenceCreate"); }
    void ReferenceFree(int) override { unexpected("ReferenceFree"); }
    void ReferencePush(int) override { unexpected("ReferencePush"); }
    const char* GetTypeName(int) override { unexpected("GetTypeName"); }
    void CreateMetaTableType(const char*, int) override { unexpected("CreateMetaTableType"); }
    int ObjLen(int = -1) override { unexpected("ObjLen"); }
    const QAngle& GetAngle(int = -1) override { unexpected("GetAngle"); }
    int CreateMetaTable(const char*) override { unexpected("CreateMetaTable"); }
    bool PushMetaTable(int) override { unexpected("PushMetaTable"); }
    void PushUserType(void*, int) override { unexpected("PushUserType"); }
    void SetUserType(int, void*) override { unexpected("SetUserType"); }

private:
    static bool protectedCall(CFunc f, lua_State* state, int& count) {
        __try {
            count = f(state);
            return true;
        } __except (GetExceptionCode() == kLuaError ? EXCEPTION_EXECUTE_HANDLER : EXCEPTION_CONTINUE_SEARCH) {
            return false;
        }
    }
};

}  // namespace fake
