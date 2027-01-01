#pragma once
// A strict stand-in for the game's ILuaBase: a stack, tables, references and calls. What the module must not use (calls that raise errors, metamethods) ends
// the test. Any push of a value may run Lua in the game, through its garbage collector: `collect` is called then, and may do what it likes.
#include <GarrysMod/Lua/Interface.h>

#include <cstring>
#include <functional>
#include <map>
#include <memory>
#include <stdexcept>
#include <string>
#include <vector>

namespace nl::fluid::test {
namespace Type = GarrysMod::Lua::Type;

struct Value;
using Table = std::map<std::string, Value>;
struct Value {
  int type = Type::Nil;
  double n = 0;
  bool b = false;
  std::string s;
  GarrysMod::Lua::CFunc f = nullptr;
  std::shared_ptr<Table> table;
  std::shared_ptr<std::function<void()>> call;  // a function of Lua's own
  Vector v{};

  static Value num(double value) { return of(Type::Number, [&](Value& a) { a.n = value; }); }
  static Value boolean(bool value) { return of(Type::Bool, [&](Value& a) { a.b = value; }); }
  static Value text(std::string value) { return of(Type::String, [&](Value& a) { a.s = std::move(value); }); }
  static Value vec(float x, float y, float z) {
    return of(Type::Vector, [&](Value& a) { a.v.x = x, a.v.y = y, a.v.z = z; });
  }
  static Value function(std::function<void()> value) {
    return of(Type::Function, [&](Value& a) { a.call = std::make_shared<std::function<void()>>(std::move(value)); });
  }
  static Value object(std::initializer_list<std::pair<const char*, Value>> fields = {}) {
    return of(Type::Table, [&](Value& a) {
      a.table = std::make_shared<Table>();
      for (const auto& [key, value] : fields) (*a.table)["s" + std::string(key)] = value;
    });
  }
  static Value array(const std::vector<Value>& values) {
    auto a = object();
    for (std::size_t i = 0; i < values.size(); ++i) (*a.table)["n" + std::to_string(i + 1)] = values[i];
    return a;
  }
  // A field of a table; nothing when there is none.
  Value at(const char* key) const {
    const auto found = table ? table->find("s" + std::string(key)) : Table::iterator{};
    return table && found != table->end() ? found->second : Value{};
  }
  Value at(int key) const {
    const auto found = table ? table->find("n" + std::to_string(key)) : Table::iterator{};
    return table && found != table->end() ? found->second : Value{};
  }

 private:
  template <class F>
  static Value of(int type, F&& fill) {
    Value a;
    a.type = type;
    fill(a);
    return a;
  }
};

class Lua final : public GarrysMod::Lua::ILuaBase {
 public:
  std::vector<Value> stack;
  Value globals = Value::object();
  std::map<int, Value> references;
  int next_reference = 1;
  int failed_calls = 0;
  std::function<void()> collect;

  [[noreturn]] static void unexpected() { throw std::runtime_error("unexpected ILuaBase call"); }
  Value& at(int i) {
    static Value none;
    none = Value{};
    none.type = -1;
    const int index = i < 0 ? static_cast<int>(stack.size()) + i : i - 1;
    return index < 0 || index >= static_cast<int>(stack.size()) ? none : stack[static_cast<std::size_t>(index)];
  }
  static std::string key(const Value& v) {
    if (v.type == Type::String) return "s" + v.s;
    if (v.type == Type::Number) return "n" + std::to_string(static_cast<long long>(v.n));
    unexpected();
  }
  // Whatever is pushed: Lua may run before it is there.
  void push(Value v) {
    if (collect && !collecting_) {
      collecting_ = true;
      const auto before = stack.size();
      collect();
      stack.resize(before);
      collecting_ = false;
    }
    stack.push_back(std::move(v));
  }

  int Top() override { return static_cast<int>(stack.size()); }
  void Push(int i) override { push(Value(at(i))); }
  void Pop(int n = 1) override {
    if (n < 0 || static_cast<std::size_t>(n) > stack.size()) unexpected();
    stack.resize(stack.size() - static_cast<std::size_t>(n));
  }
  void CreateTable() override { push(Value::object()); }
  void Insert(int i) override {
    const auto n = i < 0 ? static_cast<int>(stack.size()) + i : i - 1;
    auto v = std::move(stack.back());
    stack.pop_back();
    stack.insert(stack.begin() + n, std::move(v));
  }
  void Remove(int i) override { stack.erase(stack.begin() + (i < 0 ? static_cast<int>(stack.size()) + i : i - 1)); }
  void RawGet(int i) override {
    const auto t = at(i).table;
    if (!t) unexpected();
    const auto k = key(stack.back());
    stack.pop_back();
    const auto found = t->find(k);
    stack.push_back(found == t->end() ? Value{} : found->second);
  }
  void RawSet(int i) override {
    const auto t = at(i).table;
    if (!t) unexpected();
    const auto k = key(stack[stack.size() - 2]);
    if (stack.back().type == Type::Nil) t->erase(k);
    else (*t)[k] = stack.back();
    Pop(2);
  }
  int PCall(int args, int results, int handler) override {
    const bool decal = args == 3 && results == 1;
    if ((!decal && (args || results)) || handler || at(-1-args).type != Type::Function || !at(-1-args).call) unexpected();
    if (decal && (at(-3).type != Type::Vector || at(-2).type != Type::Number || at(-1).type != Type::Number)) unexpected();
    const auto call = at(-1-args).call;
    Remove(-1-args);
    const auto before = stack.size() - static_cast<std::size_t>(args);
    try {
      (*call)();
    } catch (const std::exception& e) {
      stack.resize(before);
      stack.push_back(Value::text(e.what()));
      return ++failed_calls, 2;
    }
    Value answer;
    if (decal && stack.size() > before + 3) answer = stack.back();
    stack.resize(before);
    if (decal) stack.push_back(std::move(answer));
    return 0;
  }
  const char* GetString(int i = -1, unsigned* length = nullptr) override {
    auto& v = at(i);
    if (v.type != Type::String) return nullptr;
    if (length) *length = static_cast<unsigned>(v.s.size());
    return v.s.c_str();
  }
  double GetNumber(int i = -1) override { return at(i).n; }
  bool GetBool(int i = -1) override { return at(i).b; }
  GarrysMod::Lua::CFunc GetCFunction(int i = -1) override { return at(i).f; }
  void PushNil() override { push({}); }
  void PushString(const char* v, unsigned length = 0) override { push(Value::text(std::string(v, length ? length : std::strlen(v)))); }
  void PushNumber(double v) override { push(Value::num(v)); }
  void PushBool(bool v) override { push(Value::boolean(v)); }
  void PushCFunction(GarrysMod::Lua::CFunc f) override {
    Value v;
    v.type = Type::Function;
    v.f = f;
    push(std::move(v));
  }
  void PushVector(const Vector& v) override { push(Value::vec(v.x, v.y, v.z)); }
  int ReferenceCreate() override {
    references[next_reference] = stack.back();
    stack.pop_back();
    return next_reference++;
  }
  void ReferenceFree(int i) override {
    if (!references.erase(i)) unexpected();
  }
  void ReferencePush(int i) override {
    if (!references.contains(i)) unexpected();
    push(Value(references[i]));
  }
  void PushSpecial(int which) override {
    if (which != GarrysMod::Lua::SPECIAL_GLOB) unexpected();
    push(Value(globals));
  }
  bool IsType(int i, int t) override { return at(i).type == t; }
  int GetType(int i) override { return at(i).type; }
  int ObjLen(int i = -1) override {
    const auto t = at(i).table;
    if (!t) unexpected();
    int n = 0;
    while (t->contains("n" + std::to_string(n + 1))) ++n;
    return n;
  }
  const Vector& GetVector(int i = -1) override { return at(i).v; }
  void SetState(lua_State*) override {}

  void GetTable(int) override { unexpected(); }
  void GetField(int, const char*) override { unexpected(); }
  void SetField(int, const char*) override { unexpected(); }
  void SetTable(int) override { unexpected(); }
  void SetMetaTable(int) override { unexpected(); }
  bool GetMetaTable(int) override { unexpected(); }
  void Call(int, int) override { unexpected(); }
  int Equal(int, int) override { unexpected(); }
  int RawEqual(int, int) override { unexpected(); }
  int Next(int) override { unexpected(); }
  void* NewUserdata(unsigned) override { unexpected(); }
  [[noreturn]] void ThrowError(const char*) override { unexpected(); }
  void CheckType(int, int) override { unexpected(); }
  [[noreturn]] void ArgError(int, const char*) override { unexpected(); }
  void* GetUserdata(int = -1) override { unexpected(); }
  void PushCClosure(GarrysMod::Lua::CFunc, int) override { unexpected(); }
  void PushUserdata(void*) override { unexpected(); }
  const char* GetTypeName(int) override { unexpected(); }
  void CreateMetaTableType(const char*, int) override { unexpected(); }
  const char* CheckString(int = -1) override { unexpected(); }
  double CheckNumber(int = -1) override { unexpected(); }
  const QAngle& GetAngle(int = -1) override { unexpected(); }
  void PushAngle(const QAngle&) override { unexpected(); }
  int CreateMetaTable(const char*) override { unexpected(); }
  bool PushMetaTable(int) override { unexpected(); }
  void PushUserType(void*, int) override { unexpected(); }
  void SetUserType(int, void*) override { unexpected(); }

 private:
  bool collecting_ = false;
};
}  // namespace nl::fluid::test
